import Foundation

/// Gmail Web's "Also apply filter to N matching conversations": the filter's
/// criteria as a Gmail search, and its actions on every conversation that
/// search finds on Gmail, one `threads.modify` (or `threads.trash`) each, as
/// the bulk actions do: Gmail Web acts on whole conversations, and a thread
/// call also reaches messages this Mac has not synced.
enum GmailFilterApply {
    /// The search Gmail Web runs for the criteria (its "Search" button in the
    /// filter dialog): `from:(…) to:(…) subject:(…) words -{words}
    /// has:attachment larger:N`. Spam and Trash are left out by the listing.
    static func query(for c: GFilter.Criteria) -> String {
        var parts: [String] = []
        if let v = c.from { parts.append("from:(\(v))") }
        if let v = c.to { parts.append("to:(\(v))") }
        if let v = c.subject { parts.append("subject:(\(v))") }
        if let v = c.query { parts.append(v) }
        if let v = c.negatedQuery { parts.append("-{\(v)}") }
        if c.hasAttachment == true { parts.append("has:attachment") }
        if let size = c.size, size > 0 {
            parts.append("\(c.sizeComparison == "smaller" ? "smaller" : "larger"):\(size)")
        }
        if c.excludeChats == true { parts.append("-in:chats") }
        return parts.joined(separator: " ")
    }

    /// What the filter's actions do to a conversation that already exists.
    /// "Never send it to Spam" (remove SPAM) is for new mail only; "Delete
    /// it" moves to Trash (`threads.trash`), never a permanent delete; a
    /// category moves the conversation out of the other tabs. Nil: nothing
    /// to apply.
    static func change(for action: GFilter.Action) -> RemoteThreadChange? {
        var add = action.addLabelIds ?? []
        var remove = (action.removeLabelIds ?? []).filter { $0 != "SPAM" }
        let trash = add.contains("TRASH")
        add.removeAll { $0 == "TRASH" }
        let categories = GmailFilterDraft.categories.map(\.id)
        if let category = add.first(where: categories.contains) {
            remove += categories.filter { $0 != category && !remove.contains($0) }
        }
        var steps: [RemoteThreadChange] = []
        if !add.isEmpty || !remove.isEmpty { steps.append(.modify(add: add, remove: remove)) }
        if trash { steps.append(.trash) }
        switch steps.count {
        case 0: return nil
        case 1: return steps[0]
        default: return .sequence(steps)
        }
    }

    /// The same change on a local row (the fictional inbox has no Gmail).
    static func applyLocally(_ change: RemoteThreadChange, to thread: inout MailThread) {
        switch change {
        case .modify(let add, let remove, _):
            thread.applyLabelMutation(add: Set(add), remove: Set(remove))
            if remove.contains("UNREAD") { thread.isUnread = false }
        case .trash:
            thread.applyLabelMutation(add: ["TRASH"], remove: ["INBOX"])
        case .sequence(let steps):
            for step in steps { applyLocally(step, to: &thread) }
        case .modifyMessages:
            break
        }
    }

    /// Conversations counted for the checkbox before "N+" is shown: ten
    /// `threads.list` pages (5 quota units each).
    static let countLimit = 5_000

    /// "Also apply filter to 12 matching conversations." Past `countLimit`,
    /// "5,000+", as Gmail Web writes large result counts ("1–50 of many").
    static func checkboxTitle(count: Int?, more: Bool) -> String {
        guard let count else { return "Also apply filter to matching conversations." }
        let number = (NumberFormatter.localizedString(from: NSNumber(value: count), number: .decimal))
            + (more ? "+" : "")
        let noun = count == 1 && !more ? "conversation" : "conversations"
        return "Also apply filter to \(number) matching \(noun)."
    }

    /// Every thread id the listing returns, page by page (500 per page),
    /// stopping past `limit` (then `more` is true). Throws on a failed page
    /// or a repeated page token.
    static func threadIds(limit: Int? = nil,
                          list: (String?) async throws -> GThreadList) async throws
        -> (ids: [String], more: Bool) {
        var ids: [String] = []
        var token: String?
        var tokens = PageTokens()
        repeat {
            try Task.checkCancellation()
            let page = try await list(token)
            ids += page.threads?.map(\.id) ?? []
            token = try tokens.next(page.nextPageToken)
            if let limit, ids.count >= limit {
                return (Array(ids.prefix(limit)), token != nil || ids.count > limit)
            }
        } while token != nil
        return (ids, false)
    }

    struct Outcome: Equatable {
        var applied = 0
        var failed = 0
        /// Not tried: the run stopped (no network, or the account refused).
        var notTried = 0
        var lastError: String?
        /// The ids counted in `failed`.
        var failedIds: Set<String> = []

        /// The ones of `ids`, as passed to `apply`, that Gmail took: they are
        /// handled in order, so neither the failed nor the untried.
        func appliedIds(of ids: [String]) -> [String] {
            ids.prefix(applied + failed).filter { !failedIds.contains($0) }
        }

        /// The notice after the run; a partial failure says how many.
        var summary: String {
            let total = applied + failed + notTried
            if failed == 0, notTried == 0 {
                return total == 1 ? "Filter applied to 1 conversation."
                    : "Filter applied to \(total) conversations."
            }
            var text = "Filter applied to \(applied) of \(total) conversations; "
                + "\(failed + notTried) couldn't be changed"
            if let lastError { text += " (\(lastError))" }
            return text + "."
        }
    }

    /// Calls in flight at once, as `MailStore.bulkRemoteMaxInFlight`; the
    /// client's quota bucket paces them.
    static let maxInFlight = 4
    /// Tries per conversation on a rate limit or server error.
    static let maxAttempts = 4

    /// Seconds before retry `attempt` (1, 2, 4…).
    static func backoff(attempt: Int) -> Double { Double(1 << min(attempt, 5)) }

    private enum Step { case done, failed(String), stop(String) }

    /// Sends `change` to every id, `maxInFlight` at a time, backing off on a
    /// 429 or 5xx. A conversation already gone (404) needs nothing. No
    /// network, or a 401/403 for the account, stops the run: the rest are
    /// `notTried`. `progress` gets the number handled so far.
    static func apply(_ change: RemoteThreadChange, to ids: [String],
                      via client: any GmailThreadEditing,
                      sleep: @escaping @Sendable (Double) async -> Void = { seconds in
                          try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                      },
                      progress: (Int) async -> Void = { _ in }) async -> Outcome {
        var outcome = Outcome()
        var start = 0
        while start < ids.count {
            let chunk = Array(ids[start..<min(start + maxInFlight, ids.count)])
            let steps = await withTaskGroup(of: (id: String, step: Step).self) { group in
                for id in chunk {
                    group.addTask { (id, await send(change, id: id, via: client, sleep: sleep)) }
                }
                var steps: [(id: String, step: Step)] = []
                for await step in group { steps.append(step) }
                return steps
            }
            var stopped = false
            for (id, step) in steps {
                switch step {
                case .done: outcome.applied += 1
                case .failed(let message):
                    outcome.failed += 1
                    outcome.failedIds.insert(id)
                    outcome.lastError = message
                case .stop(let message):
                    outcome.failed += 1
                    outcome.failedIds.insert(id)
                    outcome.lastError = message
                    stopped = true
                }
            }
            start += chunk.count
            await progress(start)
            if stopped || Task.isCancelled {
                outcome.notTried = ids.count - start
                break
            }
        }
        return outcome
    }

    private static func send(_ change: RemoteThreadChange, id: String,
                             via client: any GmailThreadEditing,
                             sleep: @Sendable (Double) async -> Void) async -> Step {
        var attempt = 0
        while true {
            do {
                try await RemoteThreadSend.send(change, via: client, gmailThreadId: id)
                return .done
            } catch {
                if RemoteThreadSend.isNotFound(error) { return .done }
                let message = error.localizedDescription
                if OfflinePolicy.shouldDefer(error) { return .stop(message) }
                if case GmailError.http(let code, _) = error, code == 401 || code == 403,
                   ThreadEditRetryPolicy.serverFailure(error) == nil {
                    return .stop(message)
                }
                attempt += 1
                guard ThreadEditRetryPolicy.serverFailure(error) != nil, attempt < maxAttempts,
                      !Task.isCancelled else { return .failed(message) }
                await sleep(backoff(attempt: attempt - 1))
            }
        }
    }
}

import Foundation
import GRDB

/// Gmail web's "Select all N conversations" (DEC-262): the banner's state,
/// N, the confirm and the run over every conversation of the list. The
/// rules and texts are `AllConversations`; the Gmail side is
/// `GmailFilterApply` (paging, 4 calls at a time on the quota bucket,
/// back-off, partial failure), as for "Also apply filter" (DEC-213).
extension MailStore {
    var allConversationsKey: AllConversations.Key {
        AllConversations.Key(view: selectedView,
                             search: committedSearch.trimmingCharacters(in: .whitespaces),
                             accountId: activeAccountId)
    }

    /// The Gmail listing behind the list (`AllConversations.spec`); nil
    /// where the banner is not offered. The demo has no Gmail search.
    private var allConversationsSpec: OlderMail.Spec? {
        let key = allConversationsKey
        guard storageState.allowsWrites, !(demoMode && !key.search.isEmpty) else { return nil }
        return AllConversations.spec(view: key.view, search: key.search, chips: chips)
    }

    var allConversationsScope: String {
        AllConversations.scope(view: allConversationsKey.view, search: allConversationsKey.search)
    }

    var allConversationsPhase: AllConversations.Phase {
        // Checks first: the list body reads this, and must not observe the
        // display order while nothing is checked.
        guard !checkedThreadIds.isEmpty, allConversationsSpec != nil else { return .hidden }
        let key = allConversationsKey
        let total = allConversationsTotal.flatMap { $0.key == key ? $0.count : nil }
        return AllConversations.phase(order: selectionOrder, checked: checkedThreadIds, key: key,
                                      total: total, selection: allConversations)
    }

    /// Set while every loaded row is checked in a list that offers the
    /// banner: the list view counts N for it (`loadAllConversationsTotal`).
    var allConversationsCountKey: AllConversations.Key? {
        guard !checkedThreadIds.isEmpty, allConversationsSpec != nil,
              SelectAllState(order: selectionOrder, checked: checkedThreadIds) == .all
        else { return nil }
        return allConversationsKey
    }

    /// Accounts the listing covers: the view's own, the active one, or all
    /// (Promotions and Social of all accounts leave out the accounts that
    /// hide those rows, as the list does: `CategoryRows.restrict`).
    private func allConversationsAccounts(_ spec: OlderMail.Spec) -> [String] {
        if let one = spec.accountId ?? activeAccountId { return [one] }
        let hidden = CategoryRows.isCategoryView(selectedView) && allConversationsKey.search.isEmpty
            ? categoryRowsOff : []
        return accounts.map(\.id).filter { !hidden.contains($0) }
    }

    /// The demo's rows for the list: its whole mailbox is on this Mac.
    private func demoListRequest() -> QueryInterfaceRequest<MailThread> {
        MailStore.listRequest(view: selectedView, savedViews: savedViews, chips: chips,
                              labels: labelsByAccount.values.flatMap { $0 },
                              keepIds: [], starKeepIds: [], categoryRowsOff: categoryRowsOff,
                              activeAccount: activeAccountId)
    }

    /// N: a single label's `threadsTotal` (exact), else Gmail's
    /// `resultSizeEstimate` ("about N"); summed over the accounts. The demo
    /// counts its local rows. On a failure the banner does not show.
    func loadAllConversationsTotal() async {
        guard let spec = allConversationsSpec else { return }
        let key = allConversationsKey
        var total = AllConversations.Count(value: 0, estimate: false)
        var perAccount: [String: AllConversations.Count] = [:]
        do {
            if demoMode {
                let request = demoListRequest()
                total.value = try await db.read { try request.fetchCount($0) }
            } else {
                for account in allConversationsAccounts(spec) {
                    let client = client(for: account)
                    let count: AllConversations.Count
                    if spec.query == nil, spec.labelIds.count == 1,
                       let exact = try await client.labelInfo(spec.labelIds[0]).threadsTotal {
                        count = .init(value: exact, estimate: false)
                    } else {
                        let page = try await client.listThreads(
                            query: spec.query, labelIds: spec.labelIds, pageToken: nil, maxResults: 1)
                        count = .init(value: page.resultSizeEstimate ?? 0, estimate: true)
                    }
                    perAccount[account] = count
                    total = total + count
                }
            }
        } catch {
            return
        }
        guard !Task.isCancelled, allConversationsKey == key else { return }
        allConversationsTotal = (key, total, perAccount)
    }

    /// The banner's "Select all N conversations".
    func selectAllConversations() {
        guard case .page(_, let total) = allConversationsPhase else { return }
        allConversations = AllConversations.Selection(key: allConversationsKey,
                                                      checked: checkedThreadIds, total: total)
    }

    /// With every conversation selected, `action` waits for the confirm and
    /// the caller does nothing more. False: the caller acts on the checks.
    /// `account`: a label's account (labels belong to one account).
    func deferToAllConversations(_ action: AllConversations.Action, account: String? = nil) -> Bool {
        guard allConversationsPhase.isAll else { return false }
        allConversationsPending = action
        allConversationsPendingAccount = account
        return true
    }

    /// The actions that stay on the loaded rows (star, snooze, mute) say so
    /// instead of acting on part of "all".
    func refusesAllConversations() -> Bool {
        guard allConversationsPhase.isAll else { return false }
        showNotice("Not available with all conversations selected. Select the conversations on this page instead.")
        return true
    }

    /// A label's action names its account when the view has several: N is
    /// then that account's own.
    var allConversationsConfirmMessage: String {
        guard case .all(let total) = allConversationsPhase else {
            return "The selection changed: nothing will be changed."
        }
        if let account = allConversationsPendingAccount, let spec = allConversationsSpec,
           allConversationsAccounts(spec).count > 1 {
            let own = allConversationsTotal.flatMap { $0.key == allConversationsKey ? $0.perAccount[account] : nil }
            return AllConversations.confirmMessage(own ?? total, scope: "\(allConversationsScope) of \(account)")
        }
        return AllConversations.confirmMessage(total, scope: allConversationsScope)
    }

    /// "OK" in "Confirm bulk action". The Gmail ids are listed first, whole,
    /// so a change made meanwhile cannot shift the pages; then the loaded
    /// rows go through the list's own path (optimistic, offline queue,
    /// revert on refusal) and the rest to Gmail one conversation at a time.
    /// No undo, as in Gmail.
    func confirmAllConversations() {
        guard let action = allConversationsPending else { return }
        let account = allConversationsPendingAccount
        allConversationsPending = nil
        allConversationsPendingAccount = nil
        guard allConversationsTask == nil else {
            showNotice("Another bulk action is still running. Wait for it to end, or cancel it.")
            return
        }
        guard case .all = allConversationsPhase, let spec = allConversationsSpec else {
            showNotice("The selection changed, so nothing was changed. Select the conversations again.")
            return
        }
        let loaded = actionableCheckedThreads.filter { account == nil || $0.accountId == account }
        let change = action.remote
        clearCheckedThreads()
        allConversationsTotal = nil
        if demoMode {
            let request = demoListRequest()
            Task {
                let rows = ((try? await db.read { try request.fetchAll($0) }) ?? [])
                    .filter { account == nil || $0.accountId == account }
                applyToLoaded(rows, action)
                showNotice(AllConversations.summary(action, .init(applied: rows.count), stopped: false))
            }
            return
        }
        let accounts = allConversationsAccounts(spec).filter { account == nil || $0 == account }
        allConversationsProgress = "\(action.doing): listing the conversations…"
        allConversationsHoldsBlocklist = action == .notSpam
        allConversationsTask = Task {
            defer {
                allConversationsTask = nil
                allConversationsProgress = nil
                if allConversationsHoldsBlocklist {
                    allConversationsHoldsBlocklist = false
                    Task { await applyBlocklist() }
                }
            }
            var listed: [(account: String, ids: [String])] = []
            do {
                for account in accounts {
                    let client = client(for: account)
                    let ids = try await GmailFilterApply.threadIds {
                        try await client.listThreads(query: spec.query, labelIds: spec.labelIds,
                                                     pageToken: $0, maxResults: GmailClient.maxListPageSize)
                    }.ids
                    listed.append((account, ids))
                }
            } catch {
                if Task.isCancelled {
                    showNotice("Stopped. Nothing was changed.")
                } else {
                    lastError = "Couldn't list the conversations: \(error.localizedDescription)"
                }
                return
            }
            // Rows still in the list as they are now: a row moved or deleted
            // during the listing is not written back from its old copy.
            let live = loaded.compactMap { liveThread($0.id) }
            applyToLoaded(live, action)
            var outcome = GmailFilterApply.Outcome(applied: live.count)
            var appliedIds = live.map(\.id)
            let total = live.count + listed.reduce(0) { sum, item in
                sum + AllConversations.remaining(listed: item.ids, loaded: loadedIds(live, item.account)).count
            }
            for item in listed where !Task.isCancelled {
                let ids = AllConversations.remaining(listed: item.ids, loaded: loadedIds(live, item.account))
                let before = outcome.applied + outcome.failed
                let part = await GmailFilterApply.apply(change, to: ids, via: client(for: item.account),
                                                        progress: { done in
                    // About every 2 s at the quota bucket's pace.
                    guard done % 40 == 0 || done == ids.count else { return }
                    await MainActor.run {
                        self.allConversationsProgress = AllConversations.progress(
                            action, done: before + done, of: total)
                    }
                })
                appliedIds += SyncEngine.localThreadIds(accountId: item.account,
                                                        gmailThreadIds: part.appliedIds(of: ids))
                outcome.applied += part.applied
                outcome.failed += part.failed
                outcome.notTried += part.notTried
                outcome.lastError = part.lastError ?? outcome.lastError
            }
            let stopped = Task.isCancelled
            if stopped {
                outcome.notTried = total - outcome.applied - outcome.failed
            }
            let text = AllConversations.summary(action, outcome, stopped: stopped)
            // In a task of its own: after Cancel, its read would fail as cancelled.
            let offer = action == .notSpam
                ? await Task { [appliedIds] in await unblockOffer(ids: appliedIds) }.value : nil
            if !stopped, outcome.failed + outcome.notTried > 0 {
                lastError = text
                if let offer { showUnblockOffer(offer) }
            } else if let offer {
                showUnblockOffer(offer, after: text)
            } else {
                showNotice(text)
            }
            // Not in this task: after Cancel, its requests would fail as
            // cancelled and read as a sync failure.
            Task {
                for account in accounts where self.isKnownAccount(account) {
                    await self.sync(accountId: account)
                }
                // Blocked mail the sync just stored as back in the Inbox.
                if action == .notSpam { await self.applyBlocklist() }
            }
        }
    }

    /// The offer over the conversations stored on this Mac: the senders of
    /// the others are not known here.
    private func unblockOffer(ids: [String]) async -> UnblockOffer? {
        guard !isShuttingDown, !blockedEmails.isEmpty else { return nil }
        let pool = db
        let rows = (try? await pool.read { db in
            try stride(from: 0, to: ids.count, by: 500).flatMap {
                try MailThread.fetchAll(db, keys: ids[$0..<min($0 + 500, ids.count)])
            }
        }) ?? []
        return unblockOffer(for: rows)
    }

    /// The banner's Cancel while a run goes: what was sent stays.
    func cancelAllConversationsRun() {
        allConversationsTask?.cancel()
    }

    private func loadedIds(_ loaded: [MailThread], _ account: String) -> Set<String> {
        Set(loaded.filter { $0.accountId == account }.map(\.gmailThreadId))
    }

    /// The list's own bulk path for rows on this Mac; a trash is chained,
    /// as `trashChecked`.
    private func applyToLoaded(_ rows: [MailThread], _ action: AllConversations.Action) {
        guard !rows.isEmpty else { return }
        let change = action.remote
        if action == .markUnread { markedUnreadSinceOpen.formUnion(rows.map(\.id)) }
        _ = mutateThreads(rows, autoAdvanceAction: action.advance, remote: change,
                          alwaysChained: change == .trash,
                          local: { AllConversations.applyLocally(change, to: &$0) })
    }
}

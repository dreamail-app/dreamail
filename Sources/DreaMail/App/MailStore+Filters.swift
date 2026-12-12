import Foundation

/// Creating, editing and deleting Gmail filters (Settings → Gmail filters).
/// Each call throws a `GmailFilterError` for the sheet to show and updates
/// `filterCache` only with what Gmail confirmed. When the outcome is unknown
/// (timeout, 5xx), the list is read again from Gmail.
extension MailStore {

    func createFilter(_ draft: GmailFilterDraft, account accountId: String) async throws {
        try requireFilterEdits(accountId)
        if demoMode {
            // The fictional inbox keeps its filters in memory, for this launch.
            let filter = GFilter(id: "demo-\(UUID().uuidString)",
                                 criteria: draft.criteria, action: draft.action)
            filterCache.apply(.created(filter), account: accountId)
            return
        }
        do {
            let created = try await client(for: accountId).createFilter(draft.body)
            guard isKnownAccount(accountId) else { return }
            filterCache.apply(.created(created), account: accountId)
        } catch {
            throw await filterEditFailed(error, account: accountId)
        }
    }

    /// Create-then-delete (`GmailClient.replaceFilter`). When the delete
    /// fails both filters are listed, as they both exist on Gmail.
    func replaceFilter(_ original: GFilter, with draft: GmailFilterDraft,
                       account accountId: String) async throws {
        try requireFilterEdits(accountId)
        // Drafts, not bodies: label order and empty fields differ between
        // Gmail's copy and a re-encoding of the same filter.
        guard draft != GmailFilterDraft(original) else { return }
        if demoMode {
            let filter = GFilter(id: "demo-\(UUID().uuidString)",
                                 criteria: draft.criteria, action: draft.action)
            filterCache.apply(.replaced(oldId: original.id, with: filter), account: accountId)
            return
        }
        do {
            let created = try await client(for: accountId)
                .replaceFilter(id: original.id, with: draft.body)
            guard isKnownAccount(accountId) else { return }
            filterCache.apply(.replaced(oldId: original.id, with: created), account: accountId)
        } catch {
            throw await filterEditFailed(error, account: accountId)
        }
    }

    func deleteFilter(_ filter: GFilter, account accountId: String) async throws {
        try requireFilterEdits(accountId)
        if demoMode {
            filterCache.apply(.deleted(id: filter.id), account: accountId)
            return
        }
        do {
            try await client(for: accountId).deleteFilter(id: filter.id)
            guard isKnownAccount(accountId) else { return }
            filterCache.apply(.deleted(id: filter.id), account: accountId)
        } catch {
            throw await filterEditFailed(error, account: accountId)
        }
    }

    /// Local messages the criteria would match, off the main actor. Throws
    /// when the local cache can't be read.
    func previewFilter(_ criteria: GFilter.Criteria,
                       account accountId: String) async throws -> GmailFilterPreview.Result {
        let pool = db
        return try await pool.read { db in
            try GmailFilterPreview.fetch(db, account: accountId, criteria: criteria)
        }
    }

    /// How many conversations the criteria find on Gmail (in the fictional
    /// inbox, on this Mac), up to `GmailFilterApply.countLimit`.
    func countFilterMatches(_ criteria: GFilter.Criteria,
                            account accountId: String) async throws -> (count: Int, more: Bool) {
        if demoMode {
            return (try await previewFilter(criteria, account: accountId).threadIds.count, false)
        }
        let client = client(for: accountId)
        let query = GmailFilterApply.query(for: criteria)
        let found = try await GmailFilterApply.threadIds(limit: GmailFilterApply.countLimit) {
            try await client.listThreads(query: query, labelIds: [], pageToken: $0,
                                         maxResults: GmailClient.maxListPageSize)
        }
        return (found.ids.count, found.more)
    }

    /// Gmail Web's "Also apply filter to matching conversations", after the
    /// filter is saved: its actions on every conversation the criteria find
    /// on Gmail, with progress and the outcome in notices. No undo (DEC-213).
    /// Sync then brings the changes to this Mac.
    func applyFilterToExisting(_ draft: GmailFilterDraft, account accountId: String) {
        guard let change = GmailFilterApply.change(for: draft.action) else { return }
        let criteria = draft.criteria
        if demoMode {
            Task {
                guard let ids = try? await previewFilter(criteria, account: accountId).threadIds,
                      let rows = try? await db.read({ try MailThread.fetchAll($0, keys: Array(ids)) })
                else {
                    lastError = "Couldn't apply the filter to the matching conversations."
                    return
                }
                mutateThreads(rows, remote: change) { GmailFilterApply.applyLocally(change, to: &$0) }
                showNotice(GmailFilterApply.Outcome(applied: rows.count).summary)
            }
            return
        }
        let client = client(for: accountId)
        let query = GmailFilterApply.query(for: criteria)
        Task {
            showNotice("Applying the filter to matching conversations…")
            let ids: [String]
            do {
                ids = try await GmailFilterApply.threadIds {
                    try await client.listThreads(query: query, labelIds: [], pageToken: $0,
                                                 maxResults: GmailClient.maxListPageSize)
                }.ids
            } catch {
                lastError = "The filter was saved, but the matching conversations couldn't be listed: \(error.localizedDescription)"
                return
            }
            let total = ids.count
            let outcome = await GmailFilterApply.apply(change, to: ids, via: client, progress: { done in
                // A notice about every 2 s at the quota bucket's pace.
                guard done % 40 == 0 || done == total else { return }
                await MainActor.run {
                    self.showNotice("Applying the filter: \(done) of \(total) conversations…")
                }
            })
            guard isKnownAccount(accountId) else { return }
            if outcome.failed + outcome.notTried > 0 {
                lastError = outcome.summary
            } else {
                showNotice(outcome.summary)
            }
            await sync(accountId: accountId)
        }
    }

    private func filterEditFailed(_ error: Error, account accountId: String) async -> GmailFilterError {
        let failure = GmailFilterError(error)
        guard isKnownAccount(accountId) else { return failure }
        filterCache.apply(failure: failure, account: accountId)
        if GmailFilterError.outcomeUnknown(error) {
            await ensureFiltersLoaded(for: accountId, force: true)
        }
        return failure
    }

    private func requireFilterEdits(_ accountId: String) throws {
        guard isKnownAccount(accountId) else {
            throw GmailFilterError.other("This account is no longer in DreaMail.")
        }
    }
}

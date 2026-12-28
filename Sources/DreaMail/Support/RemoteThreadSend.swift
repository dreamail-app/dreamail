import Foundation

/// The two Gmail calls a thread edit makes. `GmailClient` is the real one;
/// tests pass a stub to see exactly what reaches Gmail.
protocol GmailThreadEditing: Sendable {
    func modifyThread(id: String, add: [String], remove: [String]) async throws
    func trashThread(id: String) async throws
    /// `messages.batchModify` on exactly `ids`: labels only, never a delete.
    func modifyMessages(ids: [String], add: [String], remove: [String]) async throws
    /// `messages/{id}/modify` on one message; Gmail answers 404 for an id
    /// it no longer has.
    func modifyMessage(id: String, add: [String], remove: [String]) async throws
}

extension GmailClient: GmailThreadEditing {}

/// Sends one optimistic thread edit, and decides what a failure means.
/// `MailStore` owns the queue and the revert; the rules live here.
enum RemoteThreadSend {
    static func send(_ change: RemoteThreadChange, via client: any GmailThreadEditing,
                     gmailThreadId: String) async throws {
        switch change {
        case .modify(let add, let remove, nil):
            try await client.modifyThread(id: gmailThreadId, add: add, remove: remove)
        case .modify(let add, let remove, let only?):
            try await sendToMessages(only, add: add, remove: remove, via: client)
        case .trash:
            try await client.trashThread(id: gmailThreadId)
        case .modifyMessages(let all, let add, let remove):
            // A reply still in its undo window (`SentEcho`) is not on Gmail.
            let ids = all.filter { !$0.hasPrefix(SentEcho.idPrefix) }
            guard !ids.isEmpty, !(add.isEmpty && remove.isEmpty) else { return }
            try await sendToMessages(ids, add: add, remove: remove, via: client)
        case .sequence(let steps):
            for step in steps {
                try await send(step, via: client, gmailThreadId: gmailThreadId)
            }
        }
    }

    /// One request, so that no sync and no undo lands halfway through. One
    /// id: `messages.modify` costs a tenth of `batchModify`'s quota.
    private static func sendToMessages(_ ids: [String], add: [String], remove: [String],
                                       via client: any GmailThreadEditing) async throws {
        if ids.count > 1 {
            do {
                try await client.modifyMessages(ids: ids, add: add, remove: remove)
                return
            } catch let error where isRejectedId(error) {
                // One id Gmail no longer has can fail the whole batch: the
                // others still need the change, one by one.
            }
        }
        // Gone (404) is skipped. Any other refusal (a 400 for a label deleted
        // elsewhere, say) does not stop the others; the last one reaches the
        // caller. No network or quota stops here: the whole edit is queued.
        var refusal: Error?
        for id in ids {
            do {
                try await client.modifyMessage(id: id, add: add, remove: remove)
            } catch let error where isNotFound(error) {
                continue
            } catch {
                guard disposition(for: error) == .revert else { throw error }
                refusal = error
            }
        }
        if let refusal { throw refusal }
    }

    /// A batch Gmail refused for its ids (400 or 404), not for the account.
    static func isRejectedId(_ error: Error) -> Bool {
        guard case GmailError.http(let code, _) = error else { return false }
        return code == 400 || code == 404
    }

    static func isNotFound(_ error: Error) -> Bool {
        guard case GmailError.http(404, _) = error else { return false }
        return true
    }

    enum FailureDisposition: Equatable {
        /// No network: park the edit, mark the app offline.
        case queueOffline
        /// Quota or server error: park the edit for the replay before the
        /// next sync; Gmail is reachable.
        case queue
        /// The account's sign-in is dead (`AccountLifecycle.isReauthRequired`,
        /// what the token refresh throws for a revoked or expired refresh
        /// token): park the edit and ask for sign-in. The replay keeps the
        /// row until then (`ThreadOpReplay`); nothing the user did is
        /// reverted because the sign-in expired.
        case queueReauthorize
        /// Gmail refused the edit: show the error, re-derive the thread from
        /// its message rows (Gmail's last known state) and resync.
        case revert
    }

    static func disposition(for error: Error) -> FailureDisposition {
        if OfflinePolicy.shouldDefer(error) { return .queueOffline }
        if AccountLifecycle.isReauthRequired(error) { return .queueReauthorize }
        if ThreadEditRetryPolicy.shouldRequeue(error) { return .queue }
        return .revert
    }
}

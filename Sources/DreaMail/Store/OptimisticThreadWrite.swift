import Foundation
import GRDB

/// Database side of an optimistic thread edit (archive, star, mark read,
/// labels, snooze). Pure over a `Database` so tests run it in memory.
///
/// An optimistic edit writes the thread row only. Message rows keep Gmail's
/// last known labels until history reports the edit; they are the source a
/// rejected edit reverts from.
enum OptimisticThreadWrite {
    /// One edit: the row before and after it, and what Gmail is sent.
    struct Edit: Sendable {
        let original: MailThread
        let updated: MailThread
        let change: RemoteThreadChange
    }

    /// Stores the edits and returns, per thread id, the change to send:
    /// here, as near to the action as possible, it gets its messages
    /// (`namingKnownMessages`), so a queued edit carries them too. Call
    /// inside one write.
    static func persist(_ db: Database, _ edits: [Edit]) throws -> [String: RemoteThreadChange] {
        var changes: [String: RemoteThreadChange] = [:]
        var missing: [String: MissingMessages] = [:]
        for edit in edits {
            try updateChangedColumns(db, from: edit.original, to: edit.updated)
            let accountId = edit.updated.accountId
            let missed = missing[accountId] ?? MissingMessages.load(accountId: accountId)
            missing[accountId] = missed
            let change = try namingKnownMessages(db, edit.change, accountId: accountId,
                                                 gmailThreadId: edit.updated.gmailThreadId, missing: missed)
            try record(db, change, thread: edit.updated)
            changes[edit.updated.id] = change
        }
        return changes
    }

    /// A backfill still running must derive this thread with the edit
    /// applied, or a later page would put the old labels back. In the edit's
    /// own write: a derive sees both or neither. Not for a removed account.
    static func record(_ db: Database, _ change: RemoteThreadChange, thread: MailThread) throws {
        guard try Account.exists(db, key: thread.accountId) else { return }
        LocalThreadEdits.shared.record(threadIds: [thread.id], change: change)
    }

    /// An archive, a snooze or a mark-read, limited to the messages stored
    /// here: a reply that reached Gmail after the last sync keeps INBOX and
    /// UNREAD, and the next sync shows it (DEC-321). All of them, not only
    /// those with the label: message rows can be behind Gmail.
    ///
    /// Only when no older message can be missing here, since one left out
    /// would keep the conversation in Gmail's Inbox: the window is listed to
    /// its end and holds the conversation's first message (whose id is the
    /// thread's), and no message of it failed to download. Otherwise, and
    /// for these, the whole thread as before:
    /// - Trash and Spam take the conversation as a whole;
    /// - a mute, which files away only mail newer than itself (`MutedThreads`);
    /// - a conversation with a draft, whose message id changes on every save.
    static func namingKnownMessages(_ db: Database, _ change: RemoteThreadChange, accountId: String,
                                    gmailThreadId: String, missing: MissingMessages,
                                    now: Date = Date()) throws -> RemoteThreadChange {
        guard case .modify(let add, let remove, nil) = change,
              remove.contains("INBOX") || remove.contains("UNREAD"),
              Set(add + remove).isDisjoint(with: ["TRASH", "SPAM"]),
              try MutedThreads.record(db, accountId: accountId, gmailThreadId: gmailThreadId) == nil,
              // Nil until the first sync has completed.
              try Account.fetchOne(db, key: accountId)?.historyId != nil,
              !missing.mayLackMessage(ofThread: gmailThreadId)
        else { return change }
        let days = SyncEngine.syncWindowDays(for: accountId)
        guard UserDefaults.standard.object(forKey: WindowBackfill.listedKey(accountId: accountId)) as? Int == days
        else { return change }
        let rows = try Row.fetchAll(db, sql: "SELECT gmailId, labelIds, date FROM message WHERE threadId = ? ORDER BY date",
                                    arguments: ["\(accountId):\(gmailThreadId)"])
        let hasDraft = rows.contains {
            SyncEngine.labelIdsContain($0["labelIds"], "DRAFT") && !SyncEngine.labelIdsContain($0["labelIds"], "TRASH")
        }
        // A day less than the window: Gmail's `newer_than` counts whole days.
        let start = days == 0 ? Date.distantPast : now.addingTimeInterval(-Double(days - 1) * 86_400)
        guard !hasDraft, days == 0 || rows.contains(where: { $0["gmailId"] == gmailThreadId && $0["date"] > start })
        else { return change }
        let ids = rows.map { $0["gmailId"] as String }.filter { !$0.hasPrefix(SentEcho.idPrefix) }
        return ids.isEmpty ? change : .modify(add: add, remove: remove, only: ids)
    }

    /// Persist only columns changed by this user action. A whole-row save can
    /// overwrite a newer sync-derived subject, participant set, or reminder.
    static func updateChangedColumns(
        _ db: Database, from old: MailThread, to updated: MailThread
    ) throws {
        func update(_ column: String, _ value: (any DatabaseValueConvertible)?) throws {
            try db.execute(
                sql: "UPDATE thread SET \(column) = ? WHERE id = ?",
                arguments: [value, updated.id])
        }
        if old.subject != updated.subject { try update("subject", updated.subject) }
        if old.snippet != updated.snippet { try update("snippet", updated.snippet) }
        if old.fromDisplay != updated.fromDisplay { try update("fromDisplay", updated.fromDisplay) }
        if old.lastDate != updated.lastDate { try update("lastDate", updated.lastDate) }
        if old.isUnread != updated.isUnread { try update("isUnread", updated.isUnread) }
        if old.isStarred != updated.isStarred { try update("isStarred", updated.isStarred) }
        if old.inInbox != updated.inInbox { try update("inInbox", updated.inInbox) }
        if old.inTrash != updated.inTrash { try update("inTrash", updated.inTrash) }
        if old.labelIds != updated.labelIds {
            try update("labelIds", updated.labelIds)
            try ThreadLabels.rewrite(db, threadId: updated.id, labelIds: updated.labelIds)
        }
        if old.snoozeUntil != updated.snoozeUntil { try update("snoozeUntil", updated.snoozeUntil) }
        if old.wokeAt != updated.wokeAt { try update("wokeAt", updated.wokeAt) }
        if old.mutedAt != updated.mutedAt {
            try update("mutedAt", updated.mutedAt)
            try MutedThreads.store(db, thread: updated)
        }
        if old.participants != updated.participants { try update("participants", updated.participants) }
        if old.messageCount != updated.messageCount { try update("messageCount", updated.messageCount) }
        if old.hasAttachment != updated.hasAttachment { try update("hasAttachment", updated.hasAttachment) }
        if old.reminderAt != updated.reminderAt { try update("reminderAt", updated.reminderAt) }
        if old.reminderSetAt != updated.reminderSetAt { try update("reminderSetAt", updated.reminderSetAt) }
        if old.inSent != updated.inSent { try update("inSent", updated.inSent) }
        if old.inDrafts != updated.inDrafts { try update("inDrafts", updated.inDrafts) }
        if old.inPromotions != updated.inPromotions { try update("inPromotions", updated.inPromotions) }
        if old.inSocial != updated.inSocial { try update("inSocial", updated.inSocial) }
        if old.inSpam != updated.inSpam { try update("inSpam", updated.inSpam) }
        if old.fromEmail != updated.fromEmail { try update("fromEmail", updated.fromEmail) }
        if old.allFromEmails != updated.allFromEmails { try update("allFromEmails", updated.allFromEmails) }
        if old.lastInboundDate != updated.lastInboundDate {
            try update("lastInboundDate", updated.lastInboundDate)
        }
    }

    /// Undo an optimistic thread edit that Gmail rejected (or an offline
    /// replay that was dropped). Optimistic edits change only the thread row;
    /// message rows keep Gmail's last known labels. Re-deriving the thread
    /// from its messages therefore restores exactly what Gmail holds.
    static func rederiveOrDelete(
        _ db: Database, threadId: String, accountId: String
    ) throws {
        let hasMessages = try Message
            .filter(Column("threadId") == threadId)
            .fetchCount(db) > 0
        if hasMessages {
            try SyncEngine.deriveThreads(db, for: [threadId], accountId: accountId)
        } else {
            _ = try MailThread.deleteOne(db, key: threadId)
            try ThreadLabels.rewrite(db, threadId: threadId, labelIds: "")
        }
    }

}

import Foundation
import GRDB

/// "Block sender" as in Gmail (DEC-313): the block acts once on each message,
/// when it arrives, and never again. What the user takes out of Spam, here or
/// on Gmail, stays out. No state is kept: a message is new when its row is
/// first inserted. Its move to Spam is stored with the row and waits in the
/// edit queue (`PendingThreadOp`), so an offline or failed move is retried.
enum BlockedArrivals {
    /// `message` as first stored. From a blocked sender and in the Inbox: in
    /// Spam, with the same edit queued for Gmail, on that message only.
    /// `arrived`: what the sync knows (Gmail's history says it was added, or
    /// that it was only relabelled); nil goes by the date. Call inside the
    /// write that inserts it.
    static func filed(_ db: Database, _ message: Message, arrived: Bool?) throws -> Message {
        guard arrived != false, SyncEngine.labelIdsContain(message.labelIds, "INBOX") else { return message }
        let from = ThreadRowMenu.normalized(MessageParser.emailAddress(message.fromHeader))
        guard try BlockedSender.exists(db, key: from),
              try !OwnAddresses.of(db, accountId: message.accountId).contains(from) else { return message }
        // Mail from before the last sync is only downloaded again (a search,
        // a wider "Keep mail from"): it had its turn. No sync yet: all is new.
        // shortcut: this Mac's clock against Gmail's date. With a clock that
        // runs ahead, new mail first stored by a search or after an expired
        // history can pass as old; take the time from Gmail if it is seen.
        if arrived == nil,
           let synced = try Account.fetchOne(db, key: message.accountId)?.lastSyncAt,
           message.date <= synced { return message }
        try PendingThreadOp.enqueue(
            db, accountId: message.accountId,
            gmailThreadId: String(message.threadId.dropFirst(message.accountId.count + 1)),
            change: .modifyMessages(ids: [message.gmailId], add: ["SPAM"], remove: ["INBOX"]),
            // Never dated before the message, on a Mac whose clock is behind:
            // the derive lays a queued edit over older messages only.
            now: max(Date(), message.date))
        var filed = message
        filed.labelIds = SyncEngine.applyLabelDelta(labelIds: message.labelIds, add: ["SPAM"], remove: ["INBOX"])
        return filed
    }

    /// Just blocked, while a sync runs: the sender's Inbox messages it has
    /// stored but not yet shown in a conversation row, which
    /// `conversations(from:)` cannot find. Call inside one write, after the
    /// block is saved.
    static func fileUnlisted(_ db: Database, from email: String) throws {
        // The LIKE only narrows the read (`_` matches more); `filed` decides.
        let messages = try Message.fetchAll(db, sql: """
            SELECT message.* FROM message LEFT JOIN thread ON thread.id = message.threadId
            WHERE (thread.id IS NULL OR message.date > thread.lastDate)
              AND message.fromHeader LIKE '%' || ? || '%'
            """, arguments: [email])
        for message in messages {
            try filed(db, message, arrived: true).updateChanges(db, from: message)
        }
    }

    /// What pressing Block moves to Spam: the conversations `email` wrote in
    /// that are in the Inbox, or snoozed and due back there.
    static func conversations(from email: String) -> QueryInterfaceRequest<MailThread> {
        // Exact token match, no LIKE: `_` is common in addresses and a
        // wildcard there.
        MailThread.filter(sql: """
            (inInbox = 1 OR snoozeUntil IS NOT NULL) AND inTrash = 0
            AND (fromEmail = ? OR instr(' ' || allFromEmails || ' ', ' ' || ? || ' ') > 0)
            """, arguments: [email, email])
    }

    /// The messages that place a conversation in the list: a spam message in
    /// a live one does not make it unread, move it up, show as its preview or
    /// notify. Live: another message is in the Inbox or came from someone
    /// else, so an archived or snoozed conversation stays out of Spam. The
    /// user's own replies alone do not count. `messages` for any other.
    static func placing(_ messages: [Message]) -> [Message] {
        let live = messages.filter { !SyncEngine.labelIdsContain($0.labelIds, "SPAM") }
        guard live.contains(where: {
            !SyncEngine.isOwnOutbound($0, accountEmail: $0.accountId.lowercased())
        }) else { return messages }
        return live
    }

    /// `messages` (`TrashedMessages.shown`) hold spam in a live conversation.
    static func isLive(_ messages: [Message]) -> Bool {
        placing(messages).count < messages.count
    }

    /// Per conversation that is spam in part, the Gmail ids of its spam
    /// messages, for the exact undo (`ThreadUndo.undoSpamRemote`); drafts
    /// left out, as in `TrashedMessages.liveIds`. One all in Spam, or just
    /// reported and not synced yet, is not in the result.
    static func spamIds(_ db: Database, threads: [MailThread]) throws -> [String: [String]] {
        var out: [String: [String]] = [:]
        for thread in threads where thread.hasSpam {
            let messages = try Message.filter(Column("threadId") == thread.id)
                .order(Column("date").desc).fetchAll(db)
            let spam = messages.filter { SyncEngine.labelIdsContain($0.labelIds, "SPAM") && !TrashedMessages.isDraft($0) }
            guard !spam.isEmpty, spam.count < messages.count,
                  !thread.inSpam || !isLive(TrashedMessages.shown(messages, threadInTrash: thread.inTrash)) else { continue }
            out[thread.id] = spam.map(\.gmailId)
        }
        return out
    }
}

import XCTest
import GRDB

/// Block sender acts on mail when it arrives, once (DEC-313). Whole sync
/// passes are in `SyncEngineScenarioTests`.
final class BlockedArrivalsTests: XCTestCase {
    private let me = "me@example.com"
    private let other = "bad@example.com"   // the user's second account, blocked from the first
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func makeDB() throws -> DatabaseQueue {
        let q = try DatabaseQueue()
        try AppDatabase.migrator.migrate(q)
        try q.write { db in
            for id in [self.me, self.other] {
                try Account(id: id, displayName: "A", historyId: nil, lastSyncAt: nil, senderName: "").save(db)
            }
            try BlockedSender(email: "bad@example.com").save(db)
        }
        return q
    }

    @discardableResult
    private func store(_ q: DatabaseQueue, _ id: String, thread: String, account: String? = nil,
                       from: String = "Bad <Bad@example.com>", labels: String = "INBOX UNREAD",
                       at offset: TimeInterval = 0, arrived: Bool? = nil) throws -> MailThread {
        let account = account ?? me
        let message = Message(
            id: "\(account):\(id)", accountId: account, gmailId: id, threadId: "\(account):\(thread)",
            fromHeader: from, toHeader: account, ccHeader: "", bccHeader: "", subject: "S",
            date: t0.addingTimeInterval(offset), snippet: id, bodyText: "", bodyHTML: nil,
            messageIdHeader: "", referencesHeader: "", labelIds: labels,
            isUnread: labels.contains("UNREAD"), hasAttachment: false)
        return try q.write { db in
            try SyncEngine.upsertDerivingThreads(
                db, items: [.init(message: message, attachments: [], arrived: arrived)], accountId: account)
            return try XCTUnwrap(MailThread.fetchOne(db, key: message.threadId))
        }
    }

    private func queued(_ q: DatabaseQueue) throws -> [String] {
        try q.read { try PendingThreadOp.fetchAll($0).map { "\($0.accountId):\($0.gmailThreadId)" }.sorted() }
    }

    func testEachAccountFilesItsOwnMailAndNeverItsOwnAddress() throws {
        let q = try makeDB()
        XCTAssertTrue(try store(q, "m1", thread: "t1").inSpam)
        XCTAssertTrue(try store(q, "m2", thread: "t2", account: other).inInbox, "its own address")
        XCTAssertTrue(try store(q, "m3", thread: "t3", from: "ok@example.com").inInbox)
        XCTAssertFalse(try store(q, "m4", thread: "t4", labels: "Label_1").inSpam, "not in the Inbox")
        XCTAssertEqual(try queued(q), ["me@example.com:t1"])
    }

    /// Rescued, then the blocked sender writes again, then someone else
    /// replies: that reply is Inbox mail everywhere, and nothing of the spam.
    func testOthersRepliesInARescuedConversationAreInboxMail() throws {
        let q = try makeDB()
        try store(q, "m1", thread: "t1", labels: "INBOX", arrived: false)
        var state = NewMailNotifications()
        func notified() throws -> [String] {
            let current = try q.read { try NewMailNotifications.unreadInboxCandidates($0, now: self.t0) }
            return state.fresh(current: current, now: t0, demoMode: false, isBlocked: { $0 == "bad@example.com" })
        }
        func counts() throws -> [String: Int] {
            try q.read { try SidebarCounts.fetch(db: $0, activeAccount: nil, badgeAccount: nil, now: self.t0).counts }
        }
        XCTAssertEqual(try notified(), [])
        try store(q, "m2", thread: "t1", at: 60)
        XCTAssertEqual(try notified(), [])
        XCTAssertEqual(try counts()["inbox"], 0)
        let spamBefore = try counts()["spam"]

        let row = try store(q, "good", thread: "t1", from: "Ann <ann@example.com>", at: 120)
        XCTAssertEqual(try notified(), [row.id])
        XCTAssertEqual(try counts()["inbox"], 1)
        XCTAssertEqual(try counts()["spam"], spamBefore)
        // The blocked sender's later mail does not become what Reply answers.
        try store(q, "m3", thread: "t1", at: 180)
        try q.read { db in
            XCTAssertEqual(try NotificationActions.shownMessageIds(db, threads: [row]), [row.id: "\(self.me):good"])
            XCTAssertEqual(try MenuBarContent.fetch(db, badgeAccount: nil, hideCategories: [], categoryRowsOff: [],
                                                    now: self.t0).unread.map(\.id), [row.id])
            func search(_ text: String) throws -> [String] {
                try SearchThreadQuery.fetch(search: text, db: db, context: .init(), limit: 10).map(\.id)
            }
            XCTAssertEqual(try search("from:ann"), [row.id])
            XCTAssertEqual(try search("in:spam"), [row.id])
            XCTAssertEqual(try MCPSearch.local(db, query: "ann", limit: 5, offset: 0, account: nil).map(\.id), [row.id])
            XCTAssertEqual(try MCPSearch.byIds(db, [row.id], query: "ann").map(\.id), [row.id])
            XCTAssertEqual(try ThreadListQuery.spam().fetchAll(db).map(\.id), [row.id])
        }
    }

    /// The row's own edits keep that reading until the next sync.
    func testLocalEditsKeepARescuedConversationLive() throws {
        let q = try makeDB()
        try store(q, "m1", thread: "t1", labels: "INBOX", arrived: false)
        let live = try store(q, "m2", thread: "t1", at: 60)
        var row = live
        row.applyLabelMutation(add: ["Label_1"])
        XCTAssertFalse(row.inSpam)
        ThreadUndo.apply(.archive, &row)
        row.applyLabelMutation(add: ["Label_2"])
        XCTAssertFalse(row.inSpam)
        row = live
        ThreadUndo.apply(.spam, &row)
        XCTAssertTrue(row.inSpam)
        XCTAssertFalse(row.inInbox)
        // A star on one message, before any sync, leaves the spam one alone.
        try q.write { db in
            try TrashedMessages.applyMessageEdit(db, thread: live, ids: ["m1"], add: ["STARRED"], remove: [])
            XCTAssertEqual(try MailThread.fetchOne(db, key: live.id)?.inSpam, false)
            let labels = try String.fetchOne(db, sql: "SELECT labelIds FROM message WHERE gmailId = 'm2'")
            XCTAssertEqual(labels?.contains("SPAM"), true)
        }
    }

    /// What Ask AI, MCP and summaries read.
    func testAssistantsNeverReadTheSpamOfALiveConversation() throws {
        let q = try makeDB()
        for (id, labels) in [("live", "INBOX"), ("spam", "SPAM"), ("draft", "DRAFT")] {
            try store(q, id, thread: "t1", labels: labels, arrived: false)
        }
        let all = try q.read { try Message.order(Column("gmailId")).fetchAll($0) }
        XCTAssertEqual(TrashedMessages.withoutSpam(all).map(\.gmailId), ["draft", "live"])
        XCTAssertEqual(ThreadSummaryPolicy.sentMessages(all).map(\.gmailId), ["live"])
        let onlySpam = all.filter { $0.gmailId != "live" }
        XCTAssertEqual(TrashedMessages.withoutSpam(onlySpam), onlySpam)
    }

    /// Block while a sync runs: stored messages without their row yet.
    func testBlockFilesMessagesStoredWithoutTheirRow() throws {
        let q = try makeDB()
        try q.write { try $0.execute(sql: "DELETE FROM blockedSender") }
        try store(q, "listed", thread: "t1")
        try store(q, "old", thread: "t2", from: "ok@example.com")
        try store(q, "new", thread: "t2", at: 60)
        try store(q, "other", thread: "t3", from: "Not <xbad@example.com>")
        try store(q, "bare", thread: "t4")
        try q.write { db in
            try db.execute(sql: "DELETE FROM thread WHERE gmailThreadId IN ('t3', 't4')")
            try db.execute(sql: "UPDATE thread SET lastDate = ? WHERE gmailThreadId = 't2'", arguments: [self.t0])
            try BlockedSender(email: "bad@example.com").save(db)
            try BlockedArrivals.fileUnlisted(db, from: "bad@example.com")
        }
        let spam = try q.read {
            try String.fetchSet($0, sql: "SELECT gmailId FROM message WHERE labelIds LIKE '%SPAM%'")
        }
        XCTAssertEqual(spam, ["new", "bare"], "the listed one is moved with its conversation")
        XCTAssertEqual(try queued(q), ["me@example.com:t2", "me@example.com:t4"])
    }

    /// A search or "Keep mail from" downloads old mail again: not new.
    func testMailFromBeforeTheLastSyncIsNotNew() throws {
        let q = try makeDB()
        try q.write { [t0, me] in
            try $0.execute(sql: "UPDATE account SET lastSyncAt = ? WHERE id = ?", arguments: [t0, me])
        }
        XCTAssertTrue(try store(q, "old", thread: "t1", at: -60).inInbox)
        XCTAssertTrue(try store(q, "new", thread: "t2", at: 60).inSpam)
        XCTAssertTrue(try store(q, "late", thread: "t3", at: -60, arrived: true).inSpam, "Gmail says it is new")
        XCTAssertTrue(try store(q, "seen", thread: "t4", at: 60, arrived: false).inInbox)
    }

    /// Gmail still says INBOX while the move waits offline.
    func testQueuedMoveSurvivesARefreshAndARefusalPutsItBack() throws {
        let q = try makeDB()
        try store(q, "m1", thread: "t1")
        let refreshed = try store(q, "m1", thread: "t1")
        XCTAssertTrue(refreshed.inSpam)
        XCTAssertFalse(refreshed.inInbox)
        // The message row too: images, Unsubscribe and Ask AI read it.
        func assertFiled(_ moment: String) throws {
            let message = try q.read { try XCTUnwrap(Message.fetchOne($0, key: "\(self.me):m1")) }
            XCTAssertEqual(message.labelIds, "SPAM UNREAD", moment)
            XCTAssertFalse(RemoteImagePolicy.autoLoads(message: message, threadInSpam: false, policy: .always,
                                                       vipEmails: []), moment)
            var good = message
            good.labelIds = "INBOX"
            XCTAssertEqual(TrashedMessages.withoutSpam([good, message]), [good], moment)
        }
        try assertFiled("read again in full")
        try q.write { [me] db in
            var again = try XCTUnwrap(Message.fetchOne(db, key: "\(me):m1"))
            again.labelIds = "INBOX UNREAD"
            try SyncEngine.upsertPending(db, items: [.init(message: again, attachments: [], headersOnly: true)])
        }
        try assertFiled("labels refreshed")
        try q.write { [me] db in
            let row = try XCTUnwrap(Message.fetchOne(db, key: "\(me):m1"))
            let changed = try SystemLabelReconcile.apply(db, accountId: me, changes: [.init(
                id: row.id, threadId: row.threadId, oldLabelIds: row.labelIds, newLabelIds: "INBOX UNREAD")])
            XCTAssertEqual(changed, [])
        }
        try assertFiled("listings reconciled")
        try q.write { [me] db in
            let row = try XCTUnwrap(PendingThreadOp.fetchOne(db))
            try row.delete(db)
            try TrashedMessages.revertStoredRestores(db, accountId: me, change: XCTUnwrap(row.change))
            try SyncEngine.deriveThreads(db, for: ["\(me):t1"], accountId: me)
            XCTAssertEqual(try MailThread.fetchOne(db, key: "\(me):t1")?.inInbox, true)
        }
    }

    func testBlockTakesTheInboxAndSnoozedMailOfThatSenderOnly() throws {
        let q = try makeDB()
        try store(q, "m1", thread: "inbox", arrived: false)
        try store(q, "m2", thread: "mixed", arrived: false)
        try store(q, "m3", thread: "mixed", from: "ok@example.com", at: 60)
        try store(q, "m4", thread: "archived", labels: "")
        try store(q, "m5", thread: "snoozed", labels: "")
        try store(q, "m6", thread: "rescued", from: "worse@example.com")
        try store(q, "m7", thread: "trash", labels: "TRASH")
        try q.write { try $0.execute(sql: "UPDATE thread SET snoozeUntil = ? WHERE gmailThreadId = 'snoozed'",
                                     arguments: [Date.distantFuture]) }
        XCTAssertEqual(try q.read {
            Set(try BlockedArrivals.conversations(from: "bad@example.com").fetchAll($0).map(\.gmailThreadId))
        }, ["inbox", "mixed", "snoozed"])
    }

    /// A rescued conversation, snoozed: the sender's new mail goes to Spam
    /// and the snooze holds; at its time it comes back to the Inbox.
    func testSnoozedRescuedConversationStillWakesInTheInbox() throws {
        let q = try makeDB()
        let wake = t0.addingTimeInterval(3600)
        try store(q, "m1", thread: "t1", labels: "", arrived: false)
        try q.write { try $0.execute(sql: "UPDATE thread SET snoozeUntil = ?", arguments: [wake]) }
        XCTAssertEqual(try store(q, "m2", thread: "t1", at: 60).snoozeUntil, wake)
        let (due, newest) = try q.read { db in
            (try ThreadListQuery.dueSnoozes(now: wake).fetchAll(db),
             try SnoozeWake.newestMessageId(db, threadId: "\(self.me):t1"))
        }
        XCTAssertEqual(due.map(\.gmailThreadId), ["t1"])
        XCTAssertEqual(newest, "m1")
        var row = try XCTUnwrap(due.first)
        SnoozeWake.apply(&row, now: wake)
        XCTAssertTrue(row.inInbox)
    }

    /// Spam reported on Gmail, with the user's own reply left out of it: the
    /// snooze ends, as before.
    func testSpamReportedOnGmailEndsTheSnooze() throws {
        let q = try makeDB()
        try store(q, "m1", thread: "t1", from: me, labels: "SENT")
        try q.write { try $0.execute(sql: "UPDATE thread SET snoozeUntil = ?", arguments: [Date.distantFuture]) }
        XCTAssertNil(try store(q, "m2", thread: "t1", from: "ok@example.com", labels: "SPAM", at: -60).snoozeUntil)
    }

    /// Reply, Forward and the card open on arrival take the newest message
    /// that is not the blocked one; participants leave them out.
    func testTheBlockedMessageIsNotTheOneAnsweredNorListed() throws {
        let q = try makeDB()
        try store(q, "m1", thread: "t1", from: "Ann <ok@example.com>", labels: "INBOX")
        let row = try store(q, "m2", thread: "t1", at: 60)
        XCTAssertEqual(row.participants, "Ann")
        let messages = try q.read { try Message.order(Column("date")).fetchAll($0) }
        XCTAssertEqual(ForwardComposer.newestSentMessage(in: messages)?.gmailId, "m1")
        XCTAssertEqual(ThreadMessageRoles(messages: messages).openExpandedIds, ["\(me):m1"])
        var draft = messages[0]
        draft.labelIds = "DRAFT"
        XCTAssertEqual(ComposeDrafts.replyParent(forDraft: draft, inThread: messages + [draft])?.gmailId, "m1")
    }

    /// "Not spam" and its undo, both still queued, then refused: the blocked
    /// message was in Spam on Gmail all along and its row still says so.
    func testARefusedUndoOfNotSpamLeavesTheMessageInSpam() throws {
        let q = try makeDB()
        try store(q, "m1", thread: "t1", from: "ok@example.com", labels: "INBOX")
        let row = try store(q, "m2", thread: "t1", labels: "SPAM", at: 60)
        try q.write { [me] db in
            let ids = try BlockedArrivals.spamIds(db, threads: [row])[row.id]
            XCTAssertEqual(ids, ["m2"])
            let change = try ThreadUndo.remote(.notSpam)
                .merged(with: XCTUnwrap(ThreadUndo.undoSpamRemote(.notSpam, original: row, spamIds: ids)))
            try TrashedMessages.revertStoredRestores(db, accountId: me, change: change)
            XCTAssertEqual(try Message.fetchOne(db, key: "\(me):m2")?.labelIds, "SPAM")
        }
    }

    /// The spam ids could not be read: no conversation-wide change.
    func testNoUndoWithoutTheSpamIdsOfALiveConversation() throws {
        let q = try makeDB()
        try store(q, "m1", thread: "t1", from: "ok@example.com", labels: "INBOX")
        let row = try store(q, "m2", thread: "t1", labels: "SPAM", at: 60)
        for action in [ThreadUndo.Action.spam, .notSpam] {
            XCTAssertNil(ThreadUndo.undoSpamRemote(action, original: row, spamIds: nil))
        }
    }

    /// A "Not spam" still queued, then new mail of the blocked sender: a
    /// second read of that mail keeps it in Spam.
    func testNewSpamAfterAQueuedNotSpamSurvivesARefresh() throws {
        let q = try makeDB()
        try store(q, "m1", thread: "t1", labels: "SPAM", arrived: false)
        try q.write { db in
            try PendingThreadOp.enqueue(db, accountId: self.me, gmailThreadId: "t1",
                                        change: ThreadUndo.remote(.notSpam), now: self.t0)
        }
        try store(q, "m2", thread: "t1", at: 60)
        try store(q, "m2", thread: "t1", at: 60)
        XCTAssertEqual(try q.read { try Message.fetchOne($0, key: "\(self.me):m2")?.labelIds }, "SPAM UNREAD")
    }

    /// v111: rows stored before DEC-313 take the new `inSpam`, by the rule
    /// a derive applies.
    func testMigrationClearsTheFlagOfLiveConversationsOnly() throws {
        let q = try DatabaseQueue()
        try AppDatabase.migrator.migrate(q, upTo: "v110")
        let conversations: [(id: String, from: String, labels: String, queued: String?)] = [
            ("inbox", "ok@example.com", "INBOX", nil), ("archived", "ok@example.com", "", nil),
            ("own", "Me <Me@example.com>", "SENT", nil), ("trashed", "ok@example.com", "INBOX TRASH", nil),
            ("queued", "ok@example.com", "INBOX", "SPAM"), ("starred", "ok@example.com", "INBOX", "STARRED"),
        ]
        try q.write { db in
            try Account(id: self.me, displayName: "A", historyId: nil, lastSyncAt: nil, senderName: "").insertIntoEarlierSchema(db)
            for c in conversations {
                for (id, from, labels) in [("\(c.id)-b", "bad@example.com", "SPAM"), ("\(c.id)-g", c.from, c.labels)] {
                    try Message(
                        id: "\(self.me):\(id)", accountId: self.me, gmailId: id, threadId: "\(self.me):\(c.id)",
                        fromHeader: from, toHeader: self.me, ccHeader: "", bccHeader: "", subject: "S",
                        date: self.t0, snippet: "", bodyText: "", bodyHTML: nil, messageIdHeader: "",
                        referencesHeader: "", labelIds: labels, isUnread: false, hasAttachment: false).save(db)
                }
                try SyncEngine.deriveThreads(db, for: ["\(self.me):\(c.id)"], accountId: self.me)
                if let label = c.queued {
                    try PendingThreadOp.enqueue(db, accountId: self.me, gmailThreadId: c.id, change: .modify(add: [label]))
                }
            }
        }
        func live() throws -> Set<String> {
            try q.read { Set(try String.fetchAll($0, sql: "SELECT gmailThreadId FROM thread WHERE inSpam = 0")) }
        }
        XCTAssertEqual(try live(), ["inbox", "archived", "queued", "starred"])
        try q.write { try $0.execute(sql: "UPDATE thread SET inSpam = 1") }
        try AppDatabase.migrator.migrate(q)
        XCTAssertEqual(try live(), ["inbox", "archived", "starred"])
    }
}

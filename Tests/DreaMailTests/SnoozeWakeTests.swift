import AppKit
import XCTest
import GRDB

/// A snooze wakes on time, unread, at the top of the Inbox, and no sync
/// takes it back (DEC-292).
@MainActor
final class SnoozeWakeTests: XCTestCase {
    private let account = "ron@example.com"
    private let wake = Date(timeIntervalSince1970: 1_800_000_000)
    private var daysAgo: Date { wake.addingTimeInterval(-5 * 86_400) }

    private func makeDB() throws -> DatabaseQueue {
        let q = try DatabaseQueue()
        try AppDatabase.migrator.migrate(q)
        try q.write { db in
            try Account(id: self.account, displayName: "P", historyId: nil,
                        lastSyncAt: nil, senderName: "").save(db)
        }
        return q
    }

    private func key(_ id: String) -> String { "\(account):\(id)" }

    /// Stores one message and derives its thread.
    private func add(_ q: DatabaseQueue, thread: String, message: String,
                     date: Date, labels: String) throws {
        try q.write { db in
            try Message(id: self.key(message), accountId: self.account,
                        gmailId: message, threadId: self.key(thread),
                        fromHeader: "Ann <ann@example.com>",
                        toHeader: self.account, ccHeader: "", bccHeader: "",
                        subject: "Hello", date: date, snippet: "", bodyText: "",
                        bodyHTML: nil, messageIdHeader: "", referencesHeader: "",
                        labelIds: labels, isUnread: labels.contains("UNREAD"),
                        hasAttachment: false).save(db)
            try SyncEngine.deriveThreads(db, for: [self.key(thread)], accountId: self.account)
        }
    }

    private func row(_ q: DatabaseQueue, _ id: String = "t1") throws -> MailThread {
        try XCTUnwrap(try q.read { try MailThread.fetchOne($0, key: self.key(id)) })
    }

    private func write(_ q: DatabaseQueue, _ id: String = "t1",
                       _ change: (inout MailThread) -> Void) throws {
        let before = try row(q, id)
        var after = before
        change(&after)
        try q.write { try OptimisticThreadWrite.updateChangedColumns($0, from: before, to: after) }
    }

    /// A read conversation from days ago, snoozed (archived) until `wake`.
    private func snoozedThread(_ q: DatabaseQueue) throws {
        try add(q, thread: "t1", message: "m1", date: daysAgo, labels: "")
        try write(q) { ThreadUndo.apply(.snooze(until: self.wake), &$0) }
    }

    /// The wake as `MailStore.fireDueSnoozes` stores it.
    private func wakeThread(_ q: DatabaseQueue) throws -> RemoteThreadChange {
        let newest = try q.read { try SnoozeWake.newestMessageId($0, threadId: self.key("t1")) }
        try write(q) { SnoozeWake.apply(&$0, now: self.wake, markUnread: newest != nil) }
        return SnoozeWake.remote(newestMessageId: newest)
    }

    private func derive(_ q: DatabaseQueue) throws {
        try q.write { try SyncEngine.deriveThreads($0, for: [self.key("t1")], accountId: self.account) }
    }

    // MARK: - The timer

    func testNextDueIsTheEarliestSnoozeOutOfTrashAndSpam() throws {
        let q = try makeDB()
        try add(q, thread: "t1", message: "m1", date: daysAgo, labels: "")
        try add(q, thread: "t2", message: "m2", date: daysAgo, labels: "")
        try add(q, thread: "t3", message: "m3", date: daysAgo, labels: "TRASH")
        try add(q, thread: "t4", message: "m4", date: daysAgo, labels: "SPAM")
        try add(q, thread: "t5", message: "m5", date: daysAgo, labels: "INBOX")
        XCTAssertNil(try q.read { try ThreadListQuery.nextSnoozeDue($0) })
        try write(q, "t1") { $0.snoozeUntil = self.wake.addingTimeInterval(3600) }
        try write(q, "t2") { $0.snoozeUntil = self.wake }
        try write(q, "t3") { $0.snoozeUntil = self.wake.addingTimeInterval(-3600) }
        try write(q, "t4") { $0.snoozeUntil = self.wake.addingTimeInterval(-7200) }
        XCTAssertEqual(try q.read { try ThreadListQuery.nextSnoozeDue($0) }, wake)
    }

    func testDelayIsTheTimeLeftAndOverdueRetriesInAMinute() {
        XCTAssertNil(SnoozeWakeTimer.delay(until: nil, now: wake))
        XCTAssertEqual(SnoozeWakeTimer.delay(until: wake.addingTimeInterval(90), now: wake), 90)
        XCTAssertEqual(SnoozeWakeTimer.delay(until: wake.addingTimeInterval(0.2), now: wake), 1)
        XCTAssertEqual(SnoozeWakeTimer.delay(until: wake, now: wake), SnoozeWakeTimer.overdueRetry)
    }

    func testArmTakesTheEarlierDateAndKeepsASoonerArming() throws {
        let timer = SnoozeWakeTimer(center: NotificationCenter()) {}
        defer { timer.stop() }
        let now = Date()
        func armed() throws -> TimeInterval { try XCTUnwrap(timer.fireDate).timeIntervalSince(now) }
        timer.arm(now.addingTimeInterval(600), now: now)
        XCTAssertEqual(try armed(), 600, accuracy: 0.01)
        // A snooze set for sooner re-arms.
        timer.arm(now.addingTimeInterval(300), now: now)
        XCTAssertEqual(try armed(), 300, accuracy: 0.01)
        // A later one, or none left after a sweep, keeps the sooner arming:
        // firing early only sweeps again.
        timer.arm(now.addingTimeInterval(900), now: now)
        timer.arm(nil, now: now)
        XCTAssertEqual(try armed(), 300, accuracy: 0.01)
        // Once that time has passed, a sweep arms for the next snooze.
        timer.arm(now.addingTimeInterval(900), now: now.addingTimeInterval(400))
        XCTAssertEqual(try armed(), 900, accuracy: 0.01)
        timer.stop()
        XCTAssertNil(timer.fireDate)
    }

    func testTimerFiresAtTheDueTime() {
        let fired = expectation(description: "sweep")
        let timer = SnoozeWakeTimer(center: NotificationCenter()) { fired.fulfill() }
        defer { timer.stop() }
        // The 1 s floor: a snooze due now fires within a second or so.
        timer.arm(Date().addingTimeInterval(0.1))
        wait(for: [fired], timeout: 3)
        XCTAssertNil(timer.fireDate)
    }

    func testSystemWakeSweeps() {
        let center = NotificationCenter()
        let fired = expectation(description: "sweep")
        let timer = SnoozeWakeTimer(center: center) { fired.fulfill() }
        defer { timer.stop() }
        center.post(name: NSWorkspace.didWakeNotification, object: nil)
        wait(for: [fired], timeout: 2)
    }

    // MARK: - The wake

    func testWakeIsUnreadInTheInboxAtTheWakeTime() throws {
        let q = try makeDB()
        try snoozedThread(q)
        // A newer draft is not the message marked unread.
        try add(q, thread: "t1", message: "d1", date: daysAgo.addingTimeInterval(60), labels: "DRAFT")
        let inbound = try row(q).lastInboundDate
        let remote = try wakeThread(q)
        XCTAssertEqual(remote, .sequence([.modify(add: ["INBOX"]),
                                          .modifyMessages(ids: ["m1"], add: ["UNREAD"])]))
        let woken = try row(q)
        XCTAssertNil(woken.snoozeUntil)
        XCTAssertTrue(woken.inInbox)
        XCTAssertTrue(woken.isUnread)
        XCTAssertEqual(woken.lastDate, wake)
        XCTAssertEqual(woken.wokeAt, wake)
        // Reminders and the snooze rules read this one: untouched.
        XCTAssertEqual(woken.lastInboundDate, inbound)
        // Messages keep their own dates.
        let dates = try q.read { try Date.fetchAll($0, sql: "SELECT date FROM message ORDER BY date") }
        XCTAssertEqual(dates, [daysAgo, daysAgo.addingTimeInterval(60)])
    }

    /// No message can carry UNREAD: INBOX only, never a thread-wide UNREAD
    /// that would reach drafts and trashed messages; the row stays read.
    func testWakeWithNoKnownMessageOnlyGoesBackToTheInbox() throws {
        let q = try makeDB()
        try snoozedThread(q)
        let thread = try row(q)
        XCTAssertEqual(SnoozeWake.remote(newestMessageId: nil), .modify(add: ["INBOX"]))
        var woken = thread
        SnoozeWake.apply(&woken, now: wake, markUnread: false)
        XCTAssertTrue(woken.inInbox)
        XCTAssertFalse(woken.isUnread)
    }

    /// Asleep or closed past the snooze: woken later, placed at its time.
    func testLateWakeSortsAtTheSnoozeTime() throws {
        let q = try makeDB()
        try snoozedThread(q)
        var woken = try row(q)
        SnoozeWake.apply(&woken, now: wake.addingTimeInterval(3 * 3600))
        XCTAssertEqual(woken.wokeAt, wake)
        XCTAssertEqual(woken.lastDate, wake)
    }

    /// Muted: it comes back like any other (the snooze is not lost), and
    /// the mute ends, as with "Move to inbox".
    func testMutedConversationWakesAndIsUnmuted() throws {
        let q = try makeDB()
        try snoozedThread(q)
        try write(q) { $0.mutedAt = self.daysAgo }
        XCTAssertEqual(try q.read { try MutedThread.fetchCount($0) }, 1)
        let remote = try wakeThread(q)
        XCTAssertEqual(remote, .sequence([.modify(add: ["INBOX"]),
                                          .modifyMessages(ids: ["m1"], add: ["UNREAD"])]))
        let row = try row(q)
        XCTAssertNil(row.snoozeUntil)
        XCTAssertNil(row.mutedAt)
        XCTAssertTrue(row.inInbox)
        XCTAssertTrue(row.isUnread)
        XCTAssertEqual(row.lastDate, wake)
        XCTAssertEqual(try q.read { try MutedThread.fetchCount($0) }, 0)
    }

    /// A blocked sender's conversation coming due goes to Spam, not the Inbox.
    func testBlockedSendersConversationGoesToSpamInstead() throws {
        let q = try makeDB()
        try snoozedThread(q)
        try write(q) { SnoozeWake.applyBlocked(&$0) }
        let row = try row(q)
        XCTAssertNil(row.snoozeUntil)
        XCTAssertTrue(row.inSpam)
        XCTAssertFalse(row.inInbox)
        XCTAssertNil(row.wokeAt)
        XCTAssertEqual(SnoozeWake.blockedRemote, .modify(add: ["SPAM"], remove: ["INBOX"]))
        XCTAssertNil(try q.read { try ThreadListQuery.nextSnoozeDue($0) })
    }

    // MARK: - The sync

    /// Offline at the wake: the Gmail side waits in the queue, and a derive
    /// from Gmail's last known labels (no INBOX, read) before the replay
    /// keeps the conversation woken, not lost between Snoozed and Inbox.
    func testSyncKeepsTheWakeWhileItsGmailEditIsQueued() throws {
        let q = try makeDB()
        try snoozedThread(q)
        let remote = try wakeThread(q)
        try q.write { db in
            try PendingThreadOp.enqueue(db, accountId: self.account, gmailThreadId: "t1",
                                        change: remote, now: self.wake)
        }
        try derive(q)
        let row = try row(q)
        XCTAssertNil(row.snoozeUntil)
        XCTAssertTrue(row.inInbox)
        XCTAssertTrue(row.isUnread)
        XCTAssertEqual(row.lastDate, wake)
        XCTAssertEqual(try q.read { try ThreadListQuery.inbox(now: self.wake).fetchCount($0) }, 1)
    }

    /// Once Gmail has the wake, the sync keeps the sort date.
    func testSyncAfterGmailTookTheWakeKeepsTheSortDate() throws {
        let q = try makeDB()
        try snoozedThread(q)
        _ = try wakeThread(q)
        try add(q, thread: "t1", message: "m1", date: daysAgo, labels: "INBOX UNREAD")
        let row = try row(q)
        XCTAssertTrue(row.inInbox)
        XCTAssertTrue(row.isUnread)
        XCTAssertEqual(row.lastDate, wake)
    }

    func testNewMailAfterTheWakeOverridesTheSortDate() throws {
        let q = try makeDB()
        try snoozedThread(q)
        _ = try wakeThread(q)
        let reply = wake.addingTimeInterval(600)
        try add(q, thread: "t1", message: "m2", date: reply, labels: "INBOX UNREAD")
        let row = try row(q)
        XCTAssertEqual(row.lastDate, reply)
        XCTAssertTrue(MenuBarContent.isFreshForCode(row, now: reply))
    }

    /// Above mail that arrived after the woken conversation's own messages
    /// but before the wake, in the Inbox and a category list alike.
    func testInboxPutsTheWokenThreadAboveNewerReadMail() throws {
        let q = try makeDB()
        try snoozedThread(q)
        try add(q, thread: "t2", message: "m2", date: wake.addingTimeInterval(-3600),
                labels: "INBOX CATEGORY_PROMOTIONS")
        try add(q, thread: "t3", message: "m3", date: wake.addingTimeInterval(-60), labels: "INBOX")
        _ = try wakeThread(q)
        try write(q) { $0.inPromotions = true }
        let inbox = try q.read {
            try ThreadListQuery.inbox(now: self.wake).order(sql: ThreadListQuery.orderSQL)
                .fetchAll($0).map(\.gmailThreadId)
        }
        XCTAssertEqual(inbox, ["t1", "t3", "t2"])
        let promotions = try q.read {
            try ThreadListQuery.promotions().order(sql: ThreadListQuery.orderSQL)
                .fetchAll($0).map(\.gmailThreadId)
        }
        XCTAssertEqual(promotions, ["t1", "t2"])
    }

    /// Gmail filed the mail in Spam while the wake was still queued: the
    /// queued INBOX does not bring it back to the Inbox list.
    func testQueuedWakeDoesNotPutSpamInTheInbox() throws {
        let q = try makeDB()
        try snoozedThread(q)
        let remote = try wakeThread(q)
        try q.write { db in
            try PendingThreadOp.enqueue(db, accountId: self.account, gmailThreadId: "t1",
                                        change: remote, now: self.wake)
        }
        try add(q, thread: "t1", message: "m1", date: daysAgo, labels: "SPAM")
        let row = try row(q)
        XCTAssertFalse(row.inInbox)
        XCTAssertTrue(row.inSpam)
        XCTAssertEqual(try q.read { try ThreadListQuery.inbox(now: self.wake).fetchCount($0) }, 0)
        // A change that takes the message out of spam still adds INBOX.
        let msg = try XCTUnwrap(try q.read { try Message.fetchOne($0, key: self.key("m1")) })
        let notSpam = SyncEngine.applyingLocalEdit(.modify(add: ["INBOX"], remove: ["SPAM"]), to: msg)
        XCTAssertTrue(SyncEngine.labelIdsContain(notSpam.labelIds, "INBOX"))
        let trashed = SyncEngine.applyingLocalEdit(.modify(add: ["INBOX"]),
                                                   to: { var m = msg; m.labelIds = "TRASH"; return m }())
        XCTAssertFalse(SyncEngine.labelIdsContain(trashed.labelIds, "INBOX"))
    }

    /// The list seal and the MCP staleness read the message's date, not
    /// the wake the row sorts at.
    func testWokenRowKeepsItsMessageDateForTheSeal() throws {
        let q = try makeDB()
        try snoozedThread(q)
        _ = try wakeThread(q)
        let row = try row(q)
        XCTAssertEqual(SnoozeWake.newestMessageDate(row), daysAgo)
        XCTAssertEqual(PGPCenter.ListSealKey(thread: row),
                       PGPCenter.ListSealKey(threadId: row.id, date: daysAgo,
                                             fromHeader: "Ann <ann@example.com>", snippet: row.snippet))
        var replied = row
        replied.lastDate = wake.addingTimeInterval(60)
        XCTAssertEqual(SnoozeWake.newestMessageDate(replied), replied.lastDate)
    }

    /// The menu bar's ten recent rows leave woken-only ones out, so they
    /// cannot push a code that just arrived off the list.
    func testMenuBarRecentLeavesWokenRowsOut() throws {
        let q = try makeDB()
        try snoozedThread(q)
        _ = try wakeThread(q)
        try add(q, thread: "t2", message: "m2", date: wake.addingTimeInterval(-30), labels: "INBOX")
        let recent = try q.read {
            try MenuBarContent.fetch($0, badgeAccount: nil, hideCategories: [], categoryRowsOff: [],
                                     now: self.wake).recent.map(\.gmailThreadId)
        }
        XCTAssertEqual(recent, ["t2"])
    }

    /// The notification copies only a code that just arrived: not a woken
    /// snooze's, nor old mail restored from the Trash elsewhere.
    func testOnlyAFreshCodeIsAutoCopied() throws {
        let q = try makeDB()
        try snoozedThread(q)
        _ = try wakeThread(q)
        var row = try row(q)
        XCTAssertFalse(MenuBarContent.isFreshForCode(row, now: wake))
        row.lastInboundDate = wake.addingTimeInterval(-60)
        XCTAssertTrue(MenuBarContent.isFreshForCode(row, now: wake))
        row.lastInboundDate = wake.addingTimeInterval(-MenuBarContent.codeWindow - 60)
        XCTAssertFalse(MenuBarContent.isFreshForCode(row, now: wake))
        row.lastInboundDate = nil
        XCTAssertFalse(MenuBarContent.isFreshForCode(row, now: wake))
    }

    /// A woken snooze's old sign-in code is not offered as a new one.
    func testWokenCodeIsNotOffered() throws {
        let q = try makeDB()
        try snoozedThread(q)
        _ = try wakeThread(q)
        var woken = try row(q)
        woken.subject = "Your verification code is 482913"
        XCTAssertNil(MenuBarContent.code(in: [woken], detailAccounts: [], now: wake))
        // A reply that just came in has a fresh code.
        woken.lastInboundDate = wake
        XCTAssertNotNil(MenuBarContent.code(in: [woken], detailAccounts: [], now: wake))
    }
}

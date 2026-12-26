import XCTest
import GRDB

/// Spam shows only in Spam, as in Gmail: every other list and sidebar count
/// leaves it out. "Load older" neither skips nor repeats a row.
final class ThreadListSpamTests: XCTestCase {
    private let account = "a@example.com"
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func thread(_ id: String, spam: Bool = false, trash: Bool = false,
                        at date: Date? = nil) -> MailThread {
        MailThread(id: id, accountId: account, gmailThreadId: id, subject: "s", snippet: "", fromDisplay: "F",
                   lastDate: date ?? now, isUnread: true, isStarred: true, inInbox: !spam, inTrash: trash,
                   labelIds: "DRAFT IMPORTANT Label_1 SENT STARRED UNREAD" + (spam ? " SPAM" : " INBOX"),
                   snoozeUntil: nil, participants: "F", messageCount: 1, hasAttachment: false,
                   reminderAt: nil, inSent: true, inDrafts: true, inSpam: spam)
    }

    private func makeDB(_ threads: [MailThread]) throws -> DatabaseQueue {
        let q = try DatabaseQueue()
        try AppDatabase.migrator.migrate(q)
        try q.write { db in
            try Account(id: account, displayName: "A", historyId: nil, lastSyncAt: nil).insert(db)
            for t in threads {
                try t.insert(db)
                try db.execute(sql: "INSERT INTO thread_label (threadId, labelId) VALUES (?, 'Label_1')",
                               arguments: [t.id])
            }
        }
        return q
    }

    func testOnlySpamListsSpam() throws {
        let label = SearchThreadQuery.labelCondition("Label_1")
        let lists: [(String, QueryInterfaceRequest<MailThread>)] = [
            ("inbox", ThreadListQuery.inbox(now: now)),
            ("account", ThreadListQuery.accountInbox(account, now: now)),
            ("show archived", ThreadListQuery.widenedInbox(archived: true)),
            ("show sent", ThreadListQuery.widenedInbox(archived: false)),
            ("important", ThreadListQuery.important()),
            ("starred", ThreadListQuery.starred()),
            ("starred, just unstarred", ThreadListQuery.starred(keepIds: ["spam", "live"])),
            ("sent", ThreadListQuery.sent()),
            ("drafts", ThreadListQuery.drafts()),
            ("labels", ThreadListQuery.labels()),
            ("label", ThreadListQuery.label(account: account, label)),
            ("all mail", ThreadListQuery.allMail()),
            ("saved view", ThreadListQuery.savedViewBase(showArchived: false, now: now)),
            ("saved view, archived", ThreadListQuery.savedViewBase(showArchived: true, now: now)),
        ]
        let db = try makeDB([thread("live"), thread("spam", spam: true), thread("trash", trash: true)])
        try db.read { db in
            for (name, request) in lists {
                XCTAssertEqual(try request.fetchAll(db).map(\.id), ["live"], name)
            }
            XCTAssertEqual(try ThreadListQuery.spam().fetchAll(db).map(\.id), ["spam"])
            func search(_ text: String) throws -> Set<String> {
                Set(try SearchThreadQuery.fetch(search: text, db: db, context: .init(), limit: 10).map(\.id))
            }
            XCTAssertEqual(try search("is:starred"), ["live"])
            XCTAssertEqual(try search("in:spam"), ["spam"])
            XCTAssertEqual(try search("in:anywhere"), ["live", "spam", "trash"])
        }
    }

    /// Snoozed too, and the counts: from the database and optimistic alike.
    func testSnoozedAndCountsLeaveSpamOut() throws {
        var live = thread("live"), spam = thread("spam", spam: true)
        live.snoozeUntil = now.addingTimeInterval(60)
        spam.snoozeUntil = live.snoozeUntil
        try makeDB([live, spam]).read { db in
            XCTAssertEqual(try ThreadListQuery.snoozed(now: now).fetchAll(db).map(\.id), ["live"])
            let counts = try SidebarCounts.fetch(db: db, activeAccount: nil, badgeAccount: nil, now: now).counts
            for key in ["starred", "snoozed", "drafts", "spam"] { XCTAssertEqual(counts[key], 1, key) }
        }
        XCTAssertEqual(SidebarCounts.memberships(of: spam, now: now), ["spam"])
    }

    /// Rows of the same date go on by id across pages; no date is ever NULL.
    func testLoadOlderCrossesEqualDates() throws {
        let rows = (0..<7).map { thread("t\($0)", at: now.addingTimeInterval($0 < 5 ? 0 : -60)) }
        try makeDB(rows).read { db in
            let ordered = ThreadListQuery.allMail().order(sql: ThreadListQuery.orderSQL)
            var got: [String] = []
            var page = try ordered.limit(2).fetchAll(db)
            while let cursor = ThreadListPaging.nextCursor(after: page), got.count < 20 {
                got += page.map(\.id)
                page = try ordered.filter(sql: ThreadListPaging.olderThanSQL,
                                          arguments: [cursor.sortDate, cursor.id]).limit(2).fetchAll(db)
            }
            XCTAssertEqual(got, ["t4", "t3", "t2", "t1", "t0", "t6", "t5"])
            let columns = try db.columns(in: "thread").filter { ["id", "lastDate"].contains($0.name) }
            XCTAssertEqual(columns.count, 2)
            XCTAssertTrue(columns.allSatisfy(\.isNotNull), "a NULL key would drop the row from every later page")
        }
    }
}

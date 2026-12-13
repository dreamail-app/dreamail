import GRDB
import XCTest

/// #456, DEC-223: the menu bar icon counts and lists what the Dock badge
/// counts, and a generic account shows no sender or subject.
final class MenuBarContentTests: XCTestCase {
    private let now = Date()

    private func thread(_ id: String, account: String = "a@example.com",
                        subject: String = "Quarterly figures", snippet: String = "See attached.",
                        minutesAgo: Double = 60, labels: String = "INBOX UNREAD") -> MailThread {
        MailThread(
            id: "\(account):\(id)", accountId: account, gmailThreadId: id,
            subject: subject, snippet: snippet, fromDisplay: "Dana Okafor",
            lastDate: now.addingTimeInterval(-minutesAgo * 60), isUnread: labels.contains("UNREAD"),
            isStarred: false, inInbox: labels.contains("INBOX"), inTrash: false,
            labelIds: labels, snoozeUntil: nil, participants: "Dana Okafor",
            messageCount: 1, hasAttachment: false, reminderAt: nil)
    }

    func testGenericAccountShowsNoSenderOrSubject() {
        let snap = MenuBarContent.snapshot(
            count: 2,
            unread: [thread("t1"), thread("t2", account: "b@example.com")],
            recent: [], detailAccounts: ["b@example.com"], now: now)
        XCTAssertEqual(snap.items.map(\.title), [
            "New mail — a@example.com",
            "Dana Okafor — Quarterly figures",
        ])
        XCTAssertFalse(snap.items[0].title.contains("Dana"))
        XCTAssertFalse(snap.items[0].title.contains("Quarterly"))
    }

    func testCodeOfferedForEveryAccountButDigitsOnlyWithDetails() {
        let mail = thread("t1", subject: "Sign in", snippet: "Your sign-in code is 482913.",
                          minutesAgo: 2)
        let generic = MenuBarContent.code(in: [mail], detailAccounts: [], now: now)
        XCTAssertEqual(generic, .init(value: "482913", title: "Copy code"))
        let detailed = MenuBarContent.code(in: [mail], detailAccounts: ["a@example.com"], now: now)
        XCTAssertEqual(detailed?.title, "Copy code 482913")
        let old = thread("t2", snippet: "Your sign-in code is 482913.", minutesAgo: 30)
        XCTAssertNil(MenuBarContent.code(in: [old], detailAccounts: [], now: now),
                     "a code past the window is not offered")
    }

    func testListsAtMostTheLimitAndTruncatesLongSubjects() {
        let many = (0..<8).map { thread("t\($0)") }
        let snap = MenuBarContent.snapshot(count: 8, unread: many, recent: [],
                                           detailAccounts: [], now: now)
        XCTAssertEqual(snap.items.count, MenuBarContent.messageLimit)
        XCTAssertEqual(snap.count, 8, "the count is the badge's, not the list's")
        let long = MenuBarContent.item(thread("t9", subject: String(repeating: "x", count: 200)),
                                       detailed: true)
        XCTAssertTrue(long.title.hasSuffix("…"))
        XCTAssertLessThan(long.title.count, 100)
    }

    /// The list is the Dock badge's own rows: same predicate, same scope.
    func testFetchMatchesTheDockBadge() throws {
        let q = try DatabaseQueue()
        try AppDatabase.migrator.migrate(q)
        try q.write { db in
            for account in ["a@example.com", "b@example.com"] {
                try Account(id: account, displayName: account, historyId: nil,
                            lastSyncAt: nil, senderName: "").insert(db)
            }
            try thread("t1").insert(db)
            try thread("t2", minutesAgo: 5).insert(db)
            try thread("t3", labels: "INBOX").insert(db)       // read
            try thread("t4", labels: "UNREAD").insert(db)      // archived
            try thread("t5", account: "b@example.com").insert(db)
        }
        for scope in [nil, "a@example.com"] as [String?] {
            let (badge, rows) = try q.read { db in
                (try SidebarCounts.fetch(db: db, activeAccount: nil, badgeAccount: scope,
                                         now: now).badge,
                 try MenuBarContent.fetch(db, badgeAccount: scope, hideCategories: [],
                                          categoryRowsOff: [], now: now))
            }
            XCTAssertEqual(rows.unread.count, badge, "scope \(scope ?? "all")")
            XCTAssertEqual(rows.unread.first?.id, "a@example.com:t2", "newest first")
            XCTAssertEqual(rows.recent.map(\.id), ["a@example.com:t2"],
                           "only mail inside the code window")
        }
    }
}

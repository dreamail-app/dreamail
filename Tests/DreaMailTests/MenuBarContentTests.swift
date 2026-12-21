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
            messageCount: 1, hasAttachment: false, reminderAt: nil,
            lastInboundDate: now.addingTimeInterval(-minutesAgo * 60))
    }

    private func account(_ id: String, label: String, color: String? = nil) -> Account {
        Account(id: id, displayName: label, historyId: nil, lastSyncAt: nil,
                senderName: "", labelColor: color)
    }

    /// DEC-227: one section per account with unread mail, in rail order;
    /// a generic account shows "New mail" once, never sender or subject.
    func testSectionsPerAccountAndGenericAccountShowsNoSenderOrSubject() {
        let accounts = [account("a@example.com", label: "Work", color: "#ff0000"),
                        account("b@example.com", label: "Home"),
                        account("c@example.com", label: "Old")]
        let unread = [thread("t1", account: "b@example.com", minutesAgo: 1),
                      thread("t2", minutesAgo: 2), thread("t3", minutesAgo: 3)]
        let snap = MenuBarContent.snapshot(
            count: 9, unread: unread,
            counts: ["a@example.com": 7, "b@example.com": 2],
            accounts: accounts, recent: [], detailAccounts: ["b@example.com"], now: now)
        XCTAssertEqual(snap.sections.map(\.id), ["a@example.com", "b@example.com"],
                       "rail order; an account without unread mail is left out")
        XCTAssertEqual(snap.sections[0].title, "Work")
        XCTAssertEqual(snap.sections[0].colorHex, "#ff0000")
        XCTAssertEqual(snap.sections[0].count, 7, "the count is the badge's, not the list's")
        XCTAssertEqual(snap.sections[0].items, [.init(id: "a@example.com:t2", title: "New mail")])
        XCTAssertEqual(snap.sections[1].items.map(\.title), ["Dana Okafor — Quarterly figures"])
        XCTAssertEqual(snap.count, 9)
    }

    func testLongSenderAndSubjectAreCut() {
        var long = thread("t1", minutesAgo: 1)
        long.fromDisplay = "Professor Siaw-Teng ST Liaw, Executive Guest Editor"
        long.subject = String(repeating: "Special Issue ", count: 10)
        let title = MenuBarContent.item(long, detailed: true).title
        XCTAssertTrue(title.hasPrefix("Professor Siaw-Teng ST Li… — Special Issue"), title)
        XCTAssertLessThanOrEqual(title.count, MenuBarContent.lineLimit + 2, "two ellipses at most")
    }

    func testSingleScopeIsOneSection() {
        let accounts = [account("a@example.com", label: "Work"), account("b@example.com", label: "Home")]
        let snap = MenuBarContent.snapshot(
            count: 1, unread: [thread("t1")], counts: ["a@example.com": 1],
            accounts: accounts, recent: [], detailAccounts: [], now: now)
        XCTAssertEqual(snap.sections.map(\.id), ["a@example.com"])
    }

    func testCodeOfferedForEveryAccountButDigitsOnlyWithDetails() {
        let mail = thread("t1", subject: "Sign in", snippet: "Your sign-in code is 482913.",
                          minutesAgo: 2)
        let generic = MenuBarContent.code(in: [mail], detailAccounts: [], now: now)
        XCTAssertEqual(generic, .init(value: "482913", title: "Copy code", threadId: mail.id),
                       "the code names its own thread (DEC-248)")
        let detailed = MenuBarContent.code(in: [mail], detailAccounts: ["a@example.com"], now: now)
        XCTAssertEqual(detailed?.title, "Copy code 482913")
        let old = thread("t2", snippet: "Your sign-in code is 482913.", minutesAgo: 30)
        XCTAssertNil(MenuBarContent.code(in: [old], detailAccounts: [], now: now),
                     "a code past the window is not offered")
    }

    func testListsAtMostTheLimitAndTruncatesLongSubjects() {
        let many = (0..<8).map { thread("t\($0)", minutesAgo: Double($0)) }
        let snap = MenuBarContent.snapshot(
            count: 8, unread: many, counts: ["a@example.com": 8],
            accounts: [account("a@example.com", label: "Work")], recent: [],
            detailAccounts: ["a@example.com"], now: now)
        XCTAssertEqual(snap.sections.first?.items.map(\.id),
                       ["a@example.com:t0", "a@example.com:t1", "a@example.com:t2"])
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
            try thread("t6", minutesAgo: 90).insert(db)
            try thread("t7", minutesAgo: 120).insert(db)       // 4th of a: counted, not listed
        }
        for scope in [nil, "a@example.com"] as [String?] {
            let (badge, rows) = try q.read { db in
                (try SidebarCounts.fetch(db: db, activeAccount: nil, badgeAccount: scope,
                                         now: now).badge,
                 try MenuBarContent.fetch(db, badgeAccount: scope, hideCategories: [],
                                          categoryRowsOff: [], now: now))
            }
            let label = "scope \(scope ?? "all")"
            XCTAssertEqual(rows.unread.count, scope == nil ? 4 : 3, label)
            XCTAssertLessThanOrEqual(rows.unread.count, badge, label)
            XCTAssertEqual(rows.unread.filter { $0.accountId == "a@example.com" }.map(\.id),
                           ["a@example.com:t2", "a@example.com:t1", "a@example.com:t6"],
                           "newest first, at most the limit per account")
            XCTAssertEqual(rows.unread.contains { $0.accountId == "b@example.com" }, scope == nil,
                           label)
            XCTAssertEqual(rows.recent.map(\.id), ["a@example.com:t2"],
                           "only mail inside the code window")
        }
    }

    /// DEC-227: the Dock menu lists every account; a count only where the
    /// Dock badge counts it.
    func testDockMenuRows() {
        let accounts = [account("a@example.com", label: "Work", color: "#00ff00"),
                        account("b@example.com", label: "")]
        let all = DockMenuContent.rows(accounts: accounts,
                                       unread: ["a@example.com": 3, "b@example.com": 2],
                                       badgeAccount: nil)
        XCTAssertEqual(all, [
            .init(id: "a@example.com", title: "Work", colorHex: "#00ff00", count: 3),
            .init(id: "b@example.com", title: "b@example.com", colorHex: nil, count: 2),
        ])
        let one = DockMenuContent.rows(accounts: accounts, unread: ["b@example.com": 2],
                                       badgeAccount: "b@example.com")
        XCTAssertEqual(one.map(\.count), [nil, 2], "none for 0 or outside the badge's scope")
        let other = DockMenuContent.rows(accounts: accounts, unread: ["b@example.com": 2],
                                         badgeAccount: "a@example.com")
        XCTAssertEqual(other.map(\.count), [nil, nil])
    }

    /// Menus tint template images like their text: the dot must keep its colour.
    func testAccountDotIsNotATemplate() {
        let dot = AccountLabelColor.dotImage(hex: "#ff0000", accountId: "a@example.com")
        XCTAssertFalse(dot.isTemplate)
        XCTAssertEqual(dot.size, NSSize(width: 10, height: 10))
    }
}

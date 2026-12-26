import XCTest
import GRDB

/// Policy + pure helpers for MCP `search_threads` falling back to Gmail
/// "Search all of Gmail" when the local cache has no hits (old mail).
final class MCPServerSearchFallbackTests: XCTestCase {

    func testShouldPullOnlyWhenLocalEmptyOnFirstPage() {
        XCTAssertTrue(MCPTools.shouldPullServerSearch(localCount: 0, offset: 0))
        XCTAssertFalse(MCPTools.shouldPullServerSearch(localCount: 1, offset: 0))
        XCTAssertFalse(MCPTools.shouldPullServerSearch(localCount: 0, offset: 25))
        XCTAssertFalse(MCPTools.shouldPullServerSearch(localCount: 3, offset: 10))
    }

    func testSearchThreadsDescriptionMentionsServerFallback() {
        let tool = MCPTools.catalog.first { $0.name == "search_threads" }
        XCTAssertNotNil(tool)
        let desc = tool?.description ?? ""
        XCTAssertTrue(desc.localizedCaseInsensitiveContains("Gmail")
                      || desc.localizedCaseInsensitiveContains("server"),
                      "description should advertise server fallback: \(desc)")
        XCTAssertTrue(desc.localizedCaseInsensitiveContains("sync window")
                      || desc.localizedCaseInsensitiveContains("Search all"),
                      "description should mention cache/window or Search all: \(desc)")
    }

    func testOrderedUniqueGmailThreadIdsPreservesRankAndDedupes() {
        let refs: [(id: String, threadId: String)] = [
            ("m1", "tA"),
            ("m2", "tB"),
            ("m3", "tA"), // same thread, later message
            ("m4", "tC"),
            ("m5", "tD"),
        ]
        XCTAssertEqual(
            SyncEngine.orderedUniqueGmailThreadIds(from: refs, limit: 10),
            ["tA", "tB", "tC", "tD"])
        XCTAssertEqual(
            SyncEngine.orderedUniqueGmailThreadIds(from: refs, limit: 2),
            ["tA", "tB"])
        XCTAssertEqual(
            SyncEngine.orderedUniqueGmailThreadIds(from: refs, limit: 0),
            [])
        XCTAssertEqual(
            SyncEngine.orderedUniqueGmailThreadIds(from: [], limit: 5),
            [])
    }

    /// Production `fetchAll` pages through Gmail with a cross-page seen set —
    /// exercise the same helper it calls so coverage can't drift.
    func testAppendUniqueGmailThreadIdsAcrossPages() {
        var out: [String] = []
        var seen = Set<String>()
        SyncEngine.appendUniqueGmailThreadIds(
            into: &out, seen: &seen,
            from: [("m1", "tA"), ("m2", "tB")], limit: 3)
        XCTAssertEqual(out, ["tA", "tB"])
        SyncEngine.appendUniqueGmailThreadIds(
            into: &out, seen: &seen,
            from: [("m3", "tA"), ("m4", "tC"), ("m5", "tD")], limit: 3)
        XCTAssertEqual(out, ["tA", "tB", "tC"], "cap at 3; skip already-seen tA")
        XCTAssertEqual(seen, ["tA", "tB", "tC"])
    }

    func testLocalThreadIdsPrefixAccount() {
        XCTAssertEqual(
            SyncEngine.localThreadIds(accountId: "ron@x.com", gmailThreadIds: ["t1", "t2"]),
            ["ron@x.com:t1", "ron@x.com:t2"])
        XCTAssertEqual(
            SyncEngine.localThreadIds(accountId: "a@b", gmailThreadIds: []),
            [])
    }

    /// Gmail's order wins over SQL order.
    func testThreadsByIdsPreservesCallerOrder() throws {
        let q = try DatabaseQueue()
        try AppDatabase.migrator.migrate(q)
        try q.write { db in
            try db.execute(sql: """
                INSERT INTO account (id, displayName, senderName)
                VALUES ('ron@x.com', 'P', '')
                """)
            for (tid, subject, day) in [
                ("ron@x.com:t1", "First", "2026-01-01 12:00:00"),
                ("ron@x.com:t2", "Second", "2026-06-01 12:00:00"),
                ("ron@x.com:t3", "Third", "2026-03-01 12:00:00"),
            ] as [(String, String, String)] {
                try db.execute(sql: """
                    INSERT INTO thread (id, accountId, gmailThreadId, subject, snippet,
                        fromDisplay, lastDate, isUnread, isStarred, inInbox, inTrash,
                        labelIds, participants, messageCount, hasAttachment)
                    VALUES (?, 'ron@x.com', ?, ?, 'sn', 'Jane', ?, 0, 0, 1, 0,
                        'INBOX', 'Jane', 1, 0)
                    """, arguments: [tid, String(tid.split(separator: ":").last!), subject, day])
            }
        }

        // Also seed a trashed thread that must be dropped.
        try q.write { db in
            try db.execute(sql: """
                INSERT INTO thread (id, accountId, gmailThreadId, subject, snippet,
                    fromDisplay, lastDate, isUnread, isStarred, inInbox, inTrash,
                    labelIds, participants, messageCount, hasAttachment)
                VALUES ('ron@x.com:tTrash', 'ron@x.com', 'tTrash', 'Trashed', 'sn', 'Jane',
                    '2026-07-01 12:00:00', 0, 0, 0, 1, 'TRASH', 'Jane', 1, 0)
                """)
        }

        let order = ["ron@x.com:t2", "ron@x.com:t1", "ron@x.com:t3",
                     "ron@x.com:tTrash", "ron@x.com:missing"]
        func found(_ query: String) throws -> [String] {
            try q.read { try MCPSearch.byIds($0, order, query: query).map(\.subject) }
        }
        XCTAssertEqual(try found("jane"), ["Second", "First", "Third"])

        // Spam only when the query names it, as in the app's search (DEC-312).
        try q.write { try $0.execute(sql: "UPDATE thread SET inSpam = 1 WHERE id = 'ron@x.com:t1'") }
        XCTAssertEqual(try found("jane"), ["Second", "Third"])
        XCTAssertEqual(try found("jane in:spam"), ["Second", "First", "Third"])
    }

    // MARK: - Every account (DEC-302)

    /// Two accounts, one "Invoice" thread each per date given.
    private func makeSearchDB(_ seeds: [(id: String, date: String)]) throws -> DatabaseQueue {
        let q = try DatabaseQueue()
        try AppDatabase.migrator.migrate(q)
        try q.write { db in
            for account in ["a@example.com", "b@example.com"] {
                try db.execute(sql: "INSERT INTO account (id, displayName, senderName) VALUES (?, '', '')",
                               arguments: [account])
            }
            for (id, date) in seeds {
                let account = String(id.split(separator: ":")[0])
                try db.execute(sql: """
                    INSERT INTO thread (id, accountId, gmailThreadId, subject, snippet,
                        fromDisplay, lastDate, isUnread, isStarred, inInbox, inTrash,
                        labelIds, participants, messageCount, hasAttachment)
                    VALUES (?, ?, ?, '#Invoice', '', 'Jane', ?, 0, 0, 1, 0, 'INBOX', 'Jane', 1, 0)
                    """, arguments: [id, account, id, date])
                try db.execute(sql: """
                    INSERT INTO message (id, accountId, gmailId, threadId, date, subject, fromHeader,
                        toHeader, ccHeader, snippet, bodyText, messageIdHeader, referencesHeader,
                        labelIds, isUnread)
                    VALUES (?, ?, ?, ?, ?, '#Invoice', 'Jane', '', '', '', '', '', '', 'INBOX', 0)
                    """, arguments: [id + "m", account, id, id, date])
            }
        }
        return q
    }

    func testLocalSearchCoversEveryAccountUnlessOneIsNamed() throws {
        let q = try makeSearchDB([("a@example.com:1", "2026-01-01 12:00:00"),
                                  ("b@example.com:1", "2026-02-01 12:00:00")])
        try q.read { db in
            // "invoice" goes through FTS5, "#" (no token) through LIKE.
            for query in ["invoice", "#"] {
                func ids(_ account: String?) throws -> [String] {
                    try MCPSearch.local(db, query: query, limit: 10, offset: 0, account: account).map(\.id)
                }
                XCTAssertEqual(try ids(nil), ["b@example.com:1", "a@example.com:1"], query)
                XCTAssertEqual(try ids("a@example.com"), ["a@example.com:1"], query)
            }
        }
    }

    /// As the app's default search and `list_threads`: no spam (DEC-312).
    func testLocalSearchLeavesSpamOut() throws {
        let q = try makeSearchDB([("a@example.com:1", "2026-01-01 12:00:00"),
                                  ("a@example.com:2", "2026-02-01 12:00:00")])
        try q.write { try $0.execute(sql: "UPDATE thread SET inSpam = 1, inInbox = 0 WHERE id = 'a@example.com:2'") }
        try q.read { db in
            for query in ["invoice", "#"] {
                XCTAssertEqual(try MCPSearch.local(db, query: query, limit: 1, offset: 0, account: nil).map(\.id),
                               ["a@example.com:1"], query)
            }
        }
    }

    func testPlanAsksGmailOnlyForAccountsWithNoLocalMatch() throws {
        let q = try makeSearchDB([("a@example.com:1", "2026-01-01 12:00:00")])
        try q.read { db in
            func plan(_ query: String, offset: Int = 0, named: String? = nil) throws -> [[String]] {
                let plan = try MCPSearch.plan(db, query: query, limit: 10, offset: offset, named: named)
                return [plan.local.map(\.id), plan.askGmail.sorted()]
            }
            XCTAssertEqual(try plan("invoice"), [["a@example.com:1"], ["b@example.com"]])
            XCTAssertEqual(try plan("nothing"), [[], ["a@example.com", "b@example.com"]])
            XCTAssertEqual(try plan("nothing", offset: 10), [[], []], "later pages stay local")
            XCTAssertEqual(try plan("invoice", named: "a@example.com"), [["a@example.com:1"], ["a@example.com"]],
                           "a named account is asked while its rows leave room")
            XCTAssertEqual(try plan("invoice", offset: 10, named: "a@example.com"), [[], []])
            XCTAssertEqual(try plan("invoice", named: " B@Example.COM\n"), [[], ["b@example.com"]])
            XCTAssertEqual(try plan("invoice", named: " "), try plan("invoice"), "blank names no account")
            XCTAssertThrowsError(try plan("invoice", named: "c@example.com")) {
                XCTAssertEqual($0.localizedDescription, "Unknown account: c@example.com")
            }
        }
    }

    /// Account A has a local hit, B has the mail only on Gmail: both answer.
    func testLocalHitInOneAccountDoesNotHideGmailHitsInAnother() async throws {
        let q = try makeSearchDB([("a@example.com:1", "2026-01-01 12:00:00")])
        let plan = try await q.read {
            try MCPSearch.plan($0, query: "invoice", limit: 10, offset: 0, named: nil)
        }
        let onGmail = try await makeSearchDB([("b@example.com:1", "2025-01-01 12:00:00")])
            .read { try MailThread.fetchAll($0) }
        let found = try await MCPSearch.firstPage(asking: plan.askGmail, limit: 10) { account in
            onGmail.filter { $0.accountId == account }
        } local: { plan.local }
        XCTAssertEqual(found.map(\.id), ["a@example.com:1", "b@example.com:1"])
    }

    func testServerHitsMergeNewestFirstWithinTheLimit() async throws {
        let threads = try await makeSearchDB([
            ("a@example.com:1", "2026-01-03 12:00:00"), ("a@example.com:2", "2026-01-01 12:00:00"),
            ("b@example.com:1", "2026-01-02 12:00:00"),
        ]).read { try MailThread.fetchAll($0) }
        let merged = try await MCPSearch.firstPage(
            asking: ["a@example.com", "b@example.com"], limit: 2
        ) { account in threads.filter { $0.accountId == account } } local: { [] }
        XCTAssertEqual(merged.map(\.id), ["a@example.com:1", "b@example.com:1"],
                       "an account that fills the limit does not hide the other")
    }

    /// The first account answers only once the second was asked, which hangs
    /// if they run in turn; equal dates still come out in one order.
    func testServerAccountsAreAskedAtOnceAndMergeInAFixedOrder() async throws {
        let threads = try await makeSearchDB([
            ("a@example.com:1", "2026-01-01 12:00:00"), ("b@example.com:1", "2026-01-01 12:00:00"),
        ]).read { try MailThread.fetchAll($0) }
        let secondAsked = expectation(description: "second account asked while the first waits")
        let (gate, open) = AsyncStream<Void>.makeStream()
        let search = Task {
            try await MCPSearch.firstPage(
                asking: ["a@example.com", "b@example.com"], limit: 5
            ) { account in
                if account == "a@example.com" {
                    for await _ in gate { break }
                } else {
                    secondAsked.fulfill()
                }
                return threads.filter { $0.accountId == account }
            } local: { [] }
        }
        await fulfillment(of: [secondAsked], timeout: 5)
        open.yield()
        open.finish()
        let found = try await search.value
        XCTAssertEqual(found.map(\.id), ["a@example.com:1", "b@example.com:1"])
    }

    /// `pullServerSearchMatches` turns a failed account into no hits.
    func testAccountWithNoServerHitsDoesNotBlockTheOthers() async throws {
        let threads = try await makeSearchDB([("b@example.com:1", "2026-01-02 12:00:00")])
            .read { try MailThread.fetchAll($0) }
        let found = try await MCPSearch.firstPage(
            asking: ["a@example.com", "b@example.com"], limit: 5
        ) { account in threads.filter { $0.accountId == account } } local: { [] }
        XCTAssertEqual(found.map(\.id), ["b@example.com:1"])
    }

    /// Page 2 skips `limit` rows of the local index, so page 1 must show them
    /// all: a newer hit the index cannot match (body text) may not push one out.
    func testServerHitsNeverPushALocalRowOffBothPages() async throws {
        let q = try makeSearchDB((1...5).map { ("a@example.com:\($0)", "2026-01-0\($0) 12:00:00") }
                                 + [("b@example.com:1", "2026-02-01 12:00:00")])
        let bodyOnly = try await q.write { db in
            try db.execute(sql: "UPDATE message SET subject = 'Hello' WHERE accountId = 'b@example.com'")
            return try MailThread.filter(key: "b@example.com:1").fetchAll(db)
        }
        func page(limit: Int, offset: Int) async throws -> [String] {
            let plan = try await q.read {
                try MCPSearch.plan($0, query: "invoice", limit: limit, offset: offset, named: nil)
            }
            guard !plan.askGmail.isEmpty else { return plan.local.map(\.id) }
            XCTAssertEqual(plan.askGmail, ["b@example.com"])
            return try await MCPSearch.firstPage(asking: plan.askGmail, limit: limit) { _ in
                bodyOnly
            } local: {
                try await q.read {
                    try MCPSearch.local($0, query: "invoice", limit: limit, offset: 0, account: nil)
                }
            }.map(\.id)
        }
        let first = try await page(limit: 3, offset: 0)
        let second = try await page(limit: 3, offset: 3)
        XCTAssertEqual(first + second, (1...5).reversed().map { "a@example.com:\($0)" })
        let roomy = try await page(limit: 6, offset: 0)
        XCTAssertEqual(roomy.first, "b@example.com:1", "with room left the hit is there, newest first")
        XCTAssertEqual(roomy.count, 6)
    }

    /// A search of every account indexed B's one header match and left its body
    /// hits out; naming B still asks Gmail for them, until B's rows fill the page.
    func testNamingAnAccountReachesHitsAnEarlierSearchLeftOut() async throws {
        let q = try makeSearchDB((1...3).map { ("a@example.com:\($0)", "2026-03-0\($0) 12:00:00") }
                                 + (1...5).map { ("b@example.com:\($0)", "2026-01-0\($0) 12:00:00") })
        let onGmail = try await q.write { db in
            try db.execute(sql: """
                UPDATE message SET subject = 'Hello'
                WHERE accountId = 'b@example.com' AND id <> 'b@example.com:1m'
                """)
            return try MailThread.filter(Column("accountId") == "b@example.com").fetchAll(db)
        }
        func plan(limit: Int, named: String?) async throws -> (local: [MailThread], askGmail: [String]) {
            let plan = try await q.read {
                try MCPSearch.plan($0, query: "invoice", limit: limit, offset: 0, named: named)
            }
            return (plan.local, plan.askGmail)
        }
        let everywhere = try await plan(limit: 3, named: nil)
        XCTAssertEqual(everywhere.askGmail, [], "both accounts have a local match")
        let full = try await plan(limit: 1, named: "b@example.com")
        XCTAssertEqual(full.askGmail, [], "no room left")
        let named = try await plan(limit: 5, named: "b@example.com")
        XCTAssertEqual(named.askGmail, ["b@example.com"])
        let found = try await MCPSearch.firstPage(asking: named.askGmail, limit: 5) { _ in
            onGmail
        } local: { named.local }
        XCTAssertEqual(found.map(\.id), (1...5).reversed().map { "b@example.com:\($0)" })
    }

    /// A downloaded hit the index matches comes back from both passes.
    func testHitAlsoInTheLocalIndexShowsOnce() async throws {
        let threads = try await makeSearchDB([("a@example.com:1", "2026-01-01 12:00:00")])
            .read { try MailThread.fetchAll($0) }
        let found = try await MCPSearch.firstPage(asking: ["a@example.com"], limit: 5) { _ in
            threads
        } local: { threads }
        XCTAssertEqual(found.map(\.id), ["a@example.com:1"])
    }

    func testExactAccountNameWinsOverAnotherCase() throws {
        let q = try makeSearchDB([])
        try q.write { db in
            try db.execute(sql: "INSERT INTO account (id, displayName, senderName) VALUES ('B@example.com', '', '')")
            for name in ["b@example.com", "B@example.com"] {
                XCTAssertEqual(try MCPSearch.plan(db, query: "x", limit: 1, offset: 0, named: name).account, name)
            }
        }
    }

    func testSearchToolSaysItCoversEveryAccount() throws {
        let tool = try XCTUnwrap(MCPTools.catalog.first { $0.name == "search_threads" })
        XCTAssertTrue(tool.description.contains("every linked account"))
        guard case .object(let properties)? = tool.inputSchema["properties"] else {
            return XCTFail("no properties")
        }
        XCTAssertNotNil(properties["account"])
    }
}

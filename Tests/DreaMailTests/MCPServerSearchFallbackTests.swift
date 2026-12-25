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

    /// Mirrors MCPBridge.threadsByIds ordering: caller order wins over SQL order.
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

        // Also seed a trashed thread that must be dropped (matches MCPBridge.threadsByIds).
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
        let found = try q.read { db -> [String] in
            // Mirrors MCPBridge.threadsByIds: by-id + hide trash + caller order.
            let rows = try MailThread
                .filter(order.contains(Column("id")))
                .filter(Column("inTrash") == false)
                .fetchAll(db)
            let byId = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })
            return order.compactMap { byId[$0]?.subject }
        }
        XCTAssertEqual(found, ["Second", "First", "Third"])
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

    func testServerSearchMergesAccountsNewestFirstWithinTheLimit() async throws {
        let threads = try await makeSearchDB([
            ("a@example.com:1", "2026-01-03 12:00:00"), ("a@example.com:2", "2026-01-01 12:00:00"),
            ("b@example.com:1", "2026-01-02 12:00:00"),
        ]).read { try MailThread.order(Column("id")).fetchAll($0) }
        let merged = await MCPSearch.server(accounts: ["a@example.com", "b@example.com"], limit: 2) { account in
            threads.filter { $0.accountId == account }
        }
        XCTAssertEqual(merged.map(\.id), ["a@example.com:1", "b@example.com:1"],
                       "an account that fills the limit does not hide the other")
    }

    func testServerSearchAnswersWhenOneAccountIsOffline() async throws {
        let threads = try await makeSearchDB([("b@example.com:1", "2026-01-02 12:00:00")])
            .read { try MailThread.fetchAll($0) }
        var asked: [String] = []
        // A failed account comes back from the store as no hits.
        let found = await MCPSearch.server(accounts: ["a@example.com", "b@example.com"], limit: 5) { account in
            asked.append(account)
            return account == "a@example.com" ? [] : threads
        }
        XCTAssertEqual(asked, ["a@example.com", "b@example.com"])
        XCTAssertEqual(found.map(\.id), ["b@example.com:1"])
    }

    func testServerSearchOfOneAccountKeepsGmailRank() async throws {
        let ranked = try await makeSearchDB([
            ("a@example.com:1", "2026-01-01 12:00:00"), ("a@example.com:2", "2026-01-03 12:00:00"),
        ]).read { try MailThread.order(Column("id")).fetchAll($0) }
        let found = await MCPSearch.server(accounts: ["a@example.com"], limit: 5) { _ in ranked }
        XCTAssertEqual(found.map(\.id), ["a@example.com:1", "a@example.com:2"])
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

import XCTest
import GRDB

/// Whole sync passes of `SyncEngine` against a stub Gmail (answers per path,
/// in sequence) and a migrated in-memory database: history expired and
/// rebuilt, an error on a later page, the account removed mid-pass, a
/// repeated page token (A8) and history ids that must not be adopted (A9,
/// DEC-158). Ideas from Postie bb09ec2, Tests/GmailSyncTests.swift.
final class SyncEngineScenarioTests: XCTestCase {

    private var account = ""
    private var dbQueue: DatabaseQueue!
    private var session: URLSession!
    private var arrival = Date.distantPast

    override func setUpWithError() throws {
        account = "sync-\(UUID().uuidString.prefix(8))@example.com"
        SyncStubProtocol.state.reset()
        dbQueue = try DatabaseQueue()
        try AppDatabase.migrator.migrate(dbQueue)
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [SyncStubProtocol.self]
        session = URLSession(configuration: config)
        // Only the history path runs: the window is listed, starred mail is
        // in, and the one-shot repairs are done.
        let d = UserDefaults.standard
        d.set(90, forKey: "syncWindowDays.\(account)")
        d.set(90, forKey: "backfill.window.\(account)")
        d.set(90, forKey: WindowBackfill.listedKey(accountId: account))
        for key in ["backfill.starred.\(account)",
                    SyncEngine.attachmentRepairDefaultsKey(accountId: account),
                    SyncEngine.embeddedMessageRepairDefaultsKey(accountId: account),
                    SyncEngine.pgpStructureRepairDefaultsKey(accountId: account),
                    SyncEngine.revivedTrashRepairKey(accountId: account)] {
            d.set(true, forKey: key)
        }
    }

    override func tearDown() { cleanUp() }

    private func cleanUp() {
        session.invalidateAndCancel()
        let d = UserDefaults.standard
        for key in d.dictionaryRepresentation().keys where key.hasSuffix(account) {
            d.removeObject(forKey: key)
        }
        SyncStubProtocol.state.reset()
    }

    // MARK: - Fixtures

    private func engine() -> SyncEngine {
        SyncEngine(accountId: account,
                   client: GmailClient(accountEmail: account, testSession: session,
                                       testAccessToken: "test-token"),
                   db: dbQueue)
    }

    private func seed(historyId: String?, messages: [String] = ["m1"]) throws {
        try dbQueue.write { db in
            try Account(id: self.account, displayName: "A", historyId: historyId,
                        lastSyncAt: nil, senderName: "").save(db)
            let rows = messages.map { id in
                Message(
                    id: "\(self.account):\(id)", accountId: self.account, gmailId: id,
                    threadId: "\(self.account):t-\(id)", fromHeader: "Sam <sam@example.com>",
                    toHeader: self.account, ccHeader: "", subject: "Example",
                    date: Date().addingTimeInterval(-86_400), snippet: "", bodyText: "hi",
                    bodyHTML: nil, messageIdHeader: "<\(id)@example.com>",
                    referencesHeader: "", labelIds: "INBOX", isUnread: false,
                    hasAttachment: false)
            }
            _ = try SyncEngine.upsertPending(db, items: rows.map { .init(message: $0, attachments: []) })
            try SyncEngine.deriveThreads(db, for: Set(rows.map(\.threadId)), accountId: self.account)
        }
        SyncStubProtocol.state.route("GET /labels", .json(#"{"labels":[{"id":"INBOX","name":"INBOX","type":"system"}]}"#))
    }

    private func storedHistoryId() throws -> String? {
        try dbQueue.read { db in
            try String.fetchOne(db, sql: "SELECT historyId FROM account WHERE id = ?",
                                arguments: [self.account])
        }
    }

    private func labelIds(_ gmailId: String) throws -> String? {
        try dbQueue.read { db in
            try String.fetchOne(db, sql: "SELECT labelIds FROM message WHERE id = ?",
                                arguments: ["\(self.account):\(gmailId)"])
        }
    }

    private func storedGmailIds() throws -> [String] {
        try dbQueue.read { db in
            try String.fetchAll(db, sql: "SELECT gmailId FROM message WHERE accountId = ? ORDER BY gmailId",
                                arguments: [self.account])
        }
    }

    private func starred(_ id: String, record: String) -> String {
        #"{"id":"\#(record)","labelsAdded":[{"message":{"id":"\#(id)","threadId":"t-\#(id)"},"labelIds":["STARRED"]}]}"#
    }

    private func startHistoryIds() -> [String?] {
        SyncStubProtocol.state.requests
            .filter { $0.path.hasSuffix("/history") }
            .map { url in
                URLComponents(url: url, resolvingAgainstBaseURL: false)?
                    .queryItems?.first { $0.name == "startHistoryId" }?.value
            }
    }

    // MARK: - History expired

    /// 404 on history.list: the window is listed again, a row Gmail no
    /// longer lists goes, the profile's id is committed, and the next pass
    /// reads history from that id.
    func testExpiredHistoryRebuildsThenResumesFromTheNewId() async throws {
        try seed(historyId: "100", messages: ["m1", "gone"])
        let stub = SyncStubProtocol.state
        stub.route("GET /history", .status(404, "{}"), .json(#"{"historyId":"600"}"#))
        stub.route("GET /profile", .json(#"{"emailAddress":"x@example.com","historyId":"500"}"#))
        stub.route("GET /messages", .json(#"{"messages":[{"id":"m1","threadId":"t-m1"}]}"#))
        // The label refresh of the cached rows the listing kept.
        stub.route("GET /messages/m1", .json("""
            {"id":"m1","threadId":"t-m1","labelIds":["INBOX"],"internalDate":"1700000000000",
             "payload":{"mimeType":"text/plain","headers":[{"name":"Subject","value":"Example"}]}}
            """))
        let engine = engine()

        _ = try await engine.syncNow()
        XCTAssertEqual(try storedHistoryId(), "500")
        XCTAssertEqual(try storedGmailIds(), ["m1"], "the cached row Gmail no longer lists is gone")

        _ = try await engine.syncNow()
        XCTAssertEqual(try storedHistoryId(), "600")
        XCTAssertEqual(startHistoryIds(), ["100", "500"])
        XCTAssertEqual(stub.unmatched, [])
    }

    /// While the window is listed again it does not count as listed: an
    /// archive then changes the whole thread (`namingKnownMessages`). Cut
    /// short, it stays so until a listing ends.
    func testTheWindowIsNotListedDuringARebuild() async throws {
        try seed(historyId: "100")
        let key = WindowBackfill.listedKey(accountId: account)
        let stub = SyncStubProtocol.state
        stub.route("GET /history", .status(404, "{}"))
        stub.route("GET /profile", .json(#"{"emailAddress":"x@example.com","historyId":"500"}"#))
        stub.route("GET /messages", .status(400, "{}"), .json(#"{"messages":[{"id":"m1","threadId":"t-m1"}]}"#))
        stub.route("GET /messages/m1", .json("""
            {"id":"m1","threadId":"t-m1","labelIds":["INBOX"],"internalDate":"1700000000000",
             "payload":{"mimeType":"text/plain","headers":[{"name":"Subject","value":"Example"}]}}
            """))
        let engine = engine()
        _ = try? await engine.syncNow()
        XCTAssertNil(UserDefaults.standard.object(forKey: key))
        _ = try await engine.syncNow()
        XCTAssertEqual(UserDefaults.standard.object(forKey: key) as? Int, 90)
    }

    // MARK: - Error on a later page

    /// Pages are all read before any record is applied: a failure on page 2
    /// leaves the checkpoint and the rows as they were.
    func testErrorOnSecondHistoryPageKeepsCheckpointAndRows() async throws {
        try seed(historyId: "100")
        SyncStubProtocol.state.route(
            "GET /history",
            .json(#"{"history":[\#(starred("m1", record: "150"))],"nextPageToken":"p2","historyId":"200"}"#),
            .status(500, "{}"))

        do {
            _ = try await engine().syncNow()
            XCTFail("the pass must fail")
        } catch GmailError.http(let code, _) {
            XCTAssertEqual(code, 500)
        }
        XCTAssertEqual(try storedHistoryId(), "100")
        XCTAssertEqual(try labelIds("m1"), "INBOX")
        XCTAssertEqual(SyncStubProtocol.state.unmatched, [])
    }

    // MARK: - Account removed during a pass

    /// The account is purged while history.list is answered and the pass
    /// goes on to download a new message: nothing comes back for it.
    func testAccountRemovedDuringPassWritesNothingForIt() async throws {
        try seed(historyId: "100")
        let stub = SyncStubProtocol.state
        let queue: DatabaseQueue = dbQueue
        let id = account
        stub.route("GET /history",
                   .json(#"{"history":[{"id":"150","messagesAdded":[{"message":{"id":"m9","threadId":"t9"}}]}],"historyId":"200"}"#))
        stub.onRequest("GET /history") {
            try! queue.write { db in _ = try AccountLifecycle.purgeAccountReturningSnoozes(db, id: id) }
        }
        stub.route("GET /messages/m9", .json("""
            {"id":"m9","threadId":"t9","labelIds":["INBOX"],"snippet":"new",
             "internalDate":"1700000000000","historyId":"150",
             "payload":{"mimeType":"text/plain","headers":[
               {"name":"From","value":"Sam <sam@example.com>"},{"name":"Subject","value":"New"}],
               "body":{"data":"aGk"}}}
            """))

        _ = try? await engine().syncNow()
        XCTAssertEqual(startHistoryIds().count, 1)
        XCTAssertTrue(stub.requests.contains { $0.path.hasSuffix("/messages/m9") },
                      "the pass went on to download the new message")
        let leftovers = try await dbQueue.read { db in try Self.rowsMentioning(db, accountId: id) }
        XCTAssertEqual(leftovers, [:], "no table keeps a row of the removed account")
    }

    /// Row counts per table whose `accountId` (or, for `account`, `id`) is
    /// the given account. Empty when none is left.
    private static func rowsMentioning(_ db: Database, accountId: String) throws -> [String: Int] {
        var found: [String: Int] = [:]
        let tables = try String.fetchAll(db, sql: """
            SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'
              AND name NOT LIKE 'grdb_%'
            """)
        for table in tables {
            let columns = try db.columns(in: table).map(\.name)
            let column = table == "account" ? "id" : "accountId"
            guard columns.contains(column) else { continue }
            let n = try Int.fetchOne(db, sql: "SELECT COUNT(*) FROM \"\(table)\" WHERE \"\(column)\" = ?",
                                     arguments: [accountId]) ?? 0
            if n > 0 { found[table] = n }
        }
        return found
    }

    // MARK: - A8: a repeated page token stops the listing

    func testRepeatedHistoryPageTokenStopsThePass() async throws {
        try seed(historyId: "100")
        SyncStubProtocol.state.route(
            "GET /history",
            .json(#"{"history":[\#(starred("m1", record: "150"))],"nextPageToken":"p1","historyId":"200"}"#),
            .json(#"{"nextPageToken":"p2","historyId":"200"}"#),
            .json(#"{"nextPageToken":"p1","historyId":"200"}"#),
            .json(#"{"historyId":"200"}"#))

        do {
            _ = try await engine().syncNow()
            XCTFail("the pass must stop")
        } catch GmailError.repeatedPageToken {}
        XCTAssertEqual(startHistoryIds().count, 3)
        XCTAssertEqual(try storedHistoryId(), "100")
        XCTAssertEqual(try labelIds("m1"), "INBOX", "nothing of the loop is applied")
    }

    func testRepeatedDraftsPageTokenStopsTheListing() async throws {
        SyncStubProtocol.state.route(
            "GET /drafts",
            .json(#"{"drafts":[{"id":"d1","message":{"id":"m1","threadId":"t1"}}],"nextPageToken":"p1"}"#),
            .json(#"{"drafts":[{"id":"d2","message":{"id":"m2","threadId":"t2"}}],"nextPageToken":"p1"}"#),
            .json(#"{"drafts":[]}"#))
        let client = GmailClient(accountEmail: account, testSession: session, testAccessToken: "t")
        do {
            _ = try await client.listDrafts()
            XCTFail("the listing must stop")
        } catch GmailError.repeatedPageToken {}
        XCTAssertEqual(SyncStubProtocol.state.requests.count, 2)
    }

    // MARK: - A9: which history ids are adopted (DEC-158)

    func testHistoryIdAcceptedOnlyIfNumericAndNotLower() {
        XCTAssertFalse(SyncEngine.acceptsHistoryId("abc", over: "100"))
        XCTAssertFalse(SyncEngine.acceptsHistoryId("", over: "100"))
        XCTAssertFalse(SyncEngine.acceptsHistoryId("-1", over: "100"))
        XCTAssertFalse(SyncEngine.acceptsHistoryId("18446744073709551616", over: "100"),
                       "past UInt64")
        XCTAssertFalse(SyncEngine.acceptsHistoryId("99", over: "100"))
        XCTAssertTrue(SyncEngine.acceptsHistoryId("100", over: "100"))
        XCTAssertTrue(SyncEngine.acceptsHistoryId("101", over: "100"))
        XCTAssertTrue(SyncEngine.acceptsHistoryId("1000", over: "999"), "numbers, not strings")
        XCTAssertFalse(SyncEngine.acceptsHistoryId("999", over: "1000"))
    }

    /// A rejected id is not adopted and the pass still applies the records
    /// it read. The checkpoint is then the last record read (when that is
    /// newer), else the one the pass started from.
    func testRejectedHistoryIdKeepsCheckpointAndPassGoesOn() async throws {
        let cases = [("abc", "100", "100"), ("99", "100", "100"), ("100", "100", "100"),
                     ("101", "100", "101"), ("abc", "150", "150"), ("99", "150", "150")]
        for (received, record, expected) in cases {
            let label = "received \(received), record \(record)"
            cleanUp()
            try setUpWithError()
            try seed(historyId: "100")
            SyncStubProtocol.state.route(
                "GET /history",
                .json(#"{"history":[\#(starred("m1", record: record))],"historyId":"\#(received)"}"#))
            _ = try await engine().syncNow()
            XCTAssertEqual(try storedHistoryId(), expected, label)
            XCTAssertTrue(try labelIds("m1")?.contains("STARRED") == true, label)
        }
    }

    /// Two slices: the first is committed at its last record; a rejected
    /// page id then must not take the checkpoint back to where it started.
    func testRejectedHistoryIdAfterSliceCommitKeepsLastRecord() async throws {
        let count = SyncEngine.historySliceMessages + 1
        let ids = (0..<count).map { "m\($0)" }
        try seed(historyId: "100", messages: ids)
        let records = ids.enumerated().map { starred($1, record: String(101 + $0)) }
        SyncStubProtocol.state.route(
            "GET /history",
            .json(#"{"history":[\#(records.joined(separator: ","))],"historyId":"abc"}"#))
        _ = try await engine().syncNow()
        XCTAssertEqual(try storedHistoryId(), String(100 + count))
        XCTAssertTrue(try labelIds(ids.last!)?.contains("STARRED") == true)
    }

    // MARK: - Messages over `GmailLimits`

    private func nested(_ id: String, thread: String, depth: Int) -> String {
        #"{"id":"\#(id)","threadId":"\#(thread)","payload":"#
            + String(repeating: #"{"parts":["#, count: depth) + "{}"
            + String(repeating: "]}", count: depth) + "}"
    }

    /// One message this app cannot read does not hold the history id, also
    /// when Gmail refuses all the others: every one is kept for a retry.
    func testUnreadableMessageDoesNotHoldTheHistory() async throws {
        try seed(historyId: "100")
        let stub = SyncStubProtocol.state
        let added = ["d1", "e1", "e2"].map { #"{"message":{"id":"\#($0)","threadId":"t-\#($0)"}}"# }
        stub.route("GET /history", .json(
            #"{"history":[{"id":"150","messagesAdded":[\#(added.joined(separator: ","))]}],"historyId":"200"}"#))
        stub.route("GET /messages/d1", .json(nested("d1", thread: "t-d1", depth: 300)))
        stub.route("GET /messages/e1", .status(400, "{}"))
        stub.route("GET /messages/e2", .status(400, "{}"))
        _ = try await engine().syncNow()
        XCTAssertEqual(try storedHistoryId(), "200")
        XCTAssertEqual(Set(MissingMessages.load(accountId: account).entries.keys), ["d1", "e1", "e2"])
    }

    /// Nor does it stop the older mail at its page, or take the rest of its
    /// conversation with it.
    func testUnreadableMessageLeavesOnlyItselfOutOfOlderMail() async throws {
        try seed(historyId: "100")
        let stub = SyncStubProtocol.state
        stub.route("GET /threads", .json(#"{"threads":[{"id":"deep"}],"nextPageToken":"n2"}"#))
        stub.route("GET /threads/deep", .json(
            #"{"id":"deep","messages":[\#(nested("d1", thread: "deep", depth: 300))]}"#),
            .json(#"{"id":"deep","messages":[{"id":"d1","threadId":"deep"},{"id":"ok","threadId":"deep"}]}"#))
        stub.route("GET /messages/d1", .json(nested("d1", thread: "deep", depth: 300)))
        routeInboxMail("ok", thread: "deep")
        let page = try await engine().fetchOlderPage(query: nil, labelIds: ["INBOX"], pageToken: nil)
        XCTAssertEqual(page.nextPageToken, "n2")
        XCTAssertEqual(try storedGmailIds(), ["m1", "ok"])
    }

    // MARK: - Idle passes

    private func labelListReads() -> Int {
        SyncStubProtocol.state.requests.filter { $0.path.hasSuffix("/labels") }.count
    }

    private func totalChanges() throws -> Int {
        try dbQueue.read { $0.totalChangesCount }
    }

    private func scalar(_ sql: String) throws -> String? {
        try dbQueue.read { try String.fetchOne($0, sql: sql) }
    }

    private func execute(_ sql: String) throws {
        try dbQueue.write { try $0.execute(sql: sql) }
    }

    /// A pass that finds nothing new writes nothing: the history id is the
    /// same, `lastSyncAt` is not due, the label list is not read again. An
    /// idle database keeps its log empty, so no checkpoint runs for it.
    func testIdlePassWritesNothingAndSkipsTheLabelList() async throws {
        try seed(historyId: "100")
        SyncStubProtocol.state.route("GET /history", .json(#"{"historyId":"100"}"#))
        let engine = engine()
        _ = try await engine.syncNow()
        XCTAssertNotNil(try scalar("SELECT lastSyncAt FROM account"), "the first pass stores lastSyncAt")
        let before = try totalChanges()
        for _ in 0..<3 { _ = try await engine.syncNow() }
        XCTAssertEqual(try totalChanges() - before, 0, "idle passes write no row")
        XCTAssertEqual(labelListReads(), 1, "the label list once per interval")
        XCTAssertEqual(try storedHistoryId(), "100")
    }

    /// History naming a label the table does not hold (made in Gmail since)
    /// reads the label list at once; a known label does not.
    func testHistoryWithAnUnknownLabelReadsTheLabelList() async throws {
        try seed(historyId: "100")
        let stub = SyncStubProtocol.state
        stub.route("GET /history",
                   .json(#"{"historyId":"100"}"#),
                   .json(#"{"historyId":"102","history":[{"id":"101","labelsAdded":[{"message":{"id":"m1","threadId":"t-m1"},"labelIds":["INBOX"]}]}]}"#),
                   .json(#"{"historyId":"104","history":[{"id":"103","labelsAdded":[{"message":{"id":"m1","threadId":"t-m1"},"labelIds":["Label_9"]}]}]}"#),
                   .json(#"{"historyId":"106","history":[{"id":"105","messagesAdded":[{"message":{"id":"m1","threadId":"t-m1","labelIds":["Label_7"]}}]}]}"#))
        stub.route("GET /messages/m1", .json("""
            {"id":"m1","threadId":"t-m1","labelIds":["INBOX","Label_7"],"internalDate":"1700000000000",
             "payload":{"mimeType":"text/plain","headers":[{"name":"Subject","value":"Example"}]}}
            """))
        let engine = engine()
        _ = try await engine.syncNow()
        _ = try await engine.syncNow()
        XCTAssertEqual(labelListReads(), 1, "a known label: no label read")
        _ = try await engine.syncNow()
        XCTAssertEqual(labelListReads(), 2, "an unknown label: the list is read")
        XCTAssertEqual(try labelIds("m1"), "INBOX Label_9")
        XCTAssertEqual(try storedHistoryId(), "104")
        _ = try await engine.syncNow()
        XCTAssertEqual(labelListReads(), 3, "new mail with an unknown label: the list is read")
        XCTAssertEqual(try storedHistoryId(), "106")
    }

    func testLastSyncAtIsStoredOnChangeOrOncePerInterval() {
        let t0 = Date()
        XCTAssertTrue(SyncEngine.persistsLastSync(previous: nil, now: t0, changed: false))
        XCTAssertFalse(SyncEngine.persistsLastSync(previous: t0, now: t0 + 60, changed: false))
        XCTAssertTrue(SyncEngine.persistsLastSync(previous: t0, now: t0 + 60, changed: true))
        XCTAssertTrue(SyncEngine.persistsLastSync(
            previous: t0, now: t0 + SyncEngine.idleWriteInterval, changed: false))
    }

    /// A history label change that leaves a message's labels as they are
    /// writes no message row.
    func testNoOpLabelChangeWritesNoMessageRow() async throws {
        try seed(historyId: "100")
        SyncStubProtocol.state.route("GET /history",
            .json(#"{"historyId":"102","history":[{"id":"101","labelsAdded":[{"message":{"id":"m1","threadId":"t-m1"},"labelIds":["INBOX"]}]}]}"#))
        try execute("""
            CREATE TEMP TABLE hits(n);
            CREATE TEMP TRIGGER count_message_updates AFTER UPDATE OF labelIds ON message
            BEGIN INSERT INTO hits VALUES (1); END
            """)
        _ = try await engine().syncNow()
        XCTAssertEqual(try scalar("SELECT COUNT(*) FROM hits"), "0")
        XCTAssertEqual(try storedHistoryId(), "102")
    }

    // MARK: - Blocked senders (DEC-313)

    private func block(_ email: String) throws {
        try dbQueue.write { try BlockedSender(email: email).save($0) }
    }

    private func added(_ id: String, record: String, thread: String) -> String {
        #"{"id":"\#(record)","messagesAdded":[{"message":{"id":"\#(id)","threadId":"\#(thread)"}}]}"#
    }

    private func outOfSpam(_ id: String, record: String, thread: String) -> String {
        #"{"id":"\#(record)","labelsRemoved":[{"message":{"id":"\#(id)","threadId":"\#(thread)"},"labelIds":["SPAM"]}]}"#
    }

    private func routeInboxMail(_ id: String, thread: String, from: String = "bad@example.com", date: Date = Date()) {
        SyncStubProtocol.state.route("GET /messages/\(id)", .json("""
            {"id":"\(id)","threadId":"\(thread)","labelIds":["INBOX","UNREAD"],
             "internalDate":"\(Int(date.timeIntervalSince1970 * 1000))",
             "payload":{"mimeType":"text/plain","headers":[{"name":"From","value":"Bad <\(from)>"},{"name":"Subject","value":"Example"}]}}
            """))
    }

    private func thread(_ id: String) throws -> MailThread? {
        try dbQueue.read { try MailThread.fetchOne($0, key: "\(self.account):\(id)") }
    }

    private func queued() throws -> [String: RemoteThreadChange] {
        try dbQueue.read { db in
            Dictionary(uniqueKeysWithValues: try PendingThreadOp.fetchAll(db).compactMap { row in
                row.change.map { (row.gmailThreadId, $0) }
            })
        }
    }

    /// Mail that arrived since the last pass, seconds or days ago, goes to
    /// Spam once: the move waits in the edit queue until Gmail takes it, and
    /// "Not spam" then holds, also after a restart.
    func testBlockedSendersNewMailGoesToSpamOnce() async throws {
        try seed(historyId: "100")
        try block("bad@example.com")
        let stub = SyncStubProtocol.state
        stub.route("GET /history",
            .json(#"{"historyId":"102","history":[\#(added("n1", record: "101", thread: "t-n1")),\#(added("ok", record: "102", thread: "t-ok"))]}"#),
            // "Not spam" on gmail.com or a phone.
            .json(#"{"historyId":"104","history":[\#(outOfSpam("n1", record: "103", thread: "t-n1")),{"id":"104","labelsAdded":[{"message":{"id":"n1","threadId":"t-n1"},"labelIds":["INBOX"]}]}]}"#),
            .json(#"{"historyId":"104"}"#))
        routeInboxMail("n1", thread: "t-n1", date: Date().addingTimeInterval(-5 * 86_400))
        routeInboxMail("ok", thread: "t-ok", from: "ok@example.com")
        _ = try await engine().syncNow()
        XCTAssertEqual(try thread("t-n1")?.inSpam, true)
        XCTAssertEqual(try thread("t-n1")?.inInbox, false)
        XCTAssertEqual(try thread("t-ok")?.inInbox, true)
        XCTAssertEqual(try queued(), ["t-n1": .modifyMessages(ids: ["n1"], add: ["SPAM"], remove: ["INBOX"])])

        try execute("DELETE FROM pendingThreadOp") // Gmail took it
        _ = try await engine().syncNow()
        XCTAssertEqual(try thread("t-n1")?.inInbox, true)
        _ = try await engine().syncNow()
        XCTAssertEqual(try thread("t-n1")?.inInbox, true)
        XCTAssertEqual(try thread("t-n1")?.inSpam, false)
        XCTAssertEqual(try queued(), [:])
    }

    /// Only the new message goes to Spam: the conversation stays where it
    /// was in the Inbox, read, with its own preview.
    func testBlockedSendersNewMailInARescuedConversation() async throws {
        try seed(historyId: "100")
        try block("sam@example.com")
        let before = try XCTUnwrap(thread("t-m1"))
        SyncStubProtocol.state.route("GET /history",
            .json(#"{"historyId":"101","history":[\#(added("n1", record: "101", thread: "t-m1"))]}"#))
        routeInboxMail("n1", thread: "t-m1", from: "sam@example.com")
        _ = try await engine().syncNow()
        let after = try XCTUnwrap(thread("t-m1"))
        XCTAssertTrue(after.inInbox)
        XCTAssertFalse(after.inSpam, "live, not a spam conversation")
        XCTAssertTrue(after.hasSpam)
        XCTAssertFalse(after.isUnread)
        XCTAssertEqual(after.lastDate, before.lastDate)
        XCTAssertEqual(after.lastInboundDate, before.lastInboundDate)
        XCTAssertEqual(try labelIds("m1"), "INBOX")
        XCTAssertEqual(try labelIds("n1"), "SPAM UNREAD")
        XCTAssertEqual(try queued(), ["t-m1": .modifyMessages(ids: ["n1"], add: ["SPAM"], remove: ["INBOX"])])
    }

    /// Mail this Mac never stored, taken out of Spam elsewhere: a label
    /// change alone, or received and rescued since the last pass.
    func testMailRescuedElsewhereBeforeItWasStoredStays() async throws {
        try seed(historyId: "100")
        try block("bad@example.com")
        SyncStubProtocol.state.route("GET /history",
            .json(#"{"historyId":"103","history":[\#(outOfSpam("old", record: "101", thread: "t-old")),\#(added("new", record: "102", thread: "t-new")),\#(outOfSpam("new", record: "103", thread: "t-new"))]}"#))
        routeInboxMail("old", thread: "t-old")
        routeInboxMail("new", thread: "t-new")
        _ = try await engine().syncNow()
        XCTAssertEqual(try thread("t-old")?.inInbox, true)
        XCTAssertEqual(try thread("t-new")?.inInbox, true)
        XCTAssertEqual(try queued(), [:])
    }

    /// The app was closed so long that Gmail's history expired: mail since
    /// the last sync is new, older mail listed again is not.
    func testExpiredHistoryFilesOnlyMailSinceTheLastSync() async throws {
        try seed(historyId: "100")
        try block("bad@example.com")
        let lastSync = Date().addingTimeInterval(-20 * 86_400)
        try await dbQueue.write { [account] db in
            try db.execute(sql: "UPDATE account SET lastSyncAt = ? WHERE id = ?", arguments: [lastSync, account])
        }
        let stub = SyncStubProtocol.state
        stub.route("GET /history", .status(404, "{}"))
        stub.route("GET /profile", .json(#"{"emailAddress":"x@example.com","historyId":"500"}"#))
        stub.route("GET /messages", .json(#"{"messages":[{"id":"new","threadId":"t-new"},{"id":"old","threadId":"t-old"}]}"#))
        routeInboxMail("new", thread: "t-new", date: lastSync.addingTimeInterval(86_400))
        routeInboxMail("old", thread: "t-old", date: lastSync.addingTimeInterval(-86_400))
        _ = try await engine().syncNow()
        XCTAssertEqual(try thread("t-new")?.inInbox, false)
        XCTAssertEqual(try thread("t-new")?.inSpam, true)
        XCTAssertEqual(try thread("t-old")?.inInbox, true)
        XCTAssertEqual(Set(try queued().keys), ["t-new"])
    }

    /// Mail that arrives while a pass runs is newer than `lastSyncAt`: a
    /// search that stores it first does not take it for old mail.
    func testLastSyncAtIsFromBeforeTheHistoryRead() async throws {
        try seed(historyId: "100")
        try block("bad@example.com")
        SyncStubProtocol.state.route("GET /history", .json(#"{"historyId":"100"}"#))
        SyncStubProtocol.state.onRequest("GET /history") { self.arrival = Date() }
        _ = try await engine().syncNow()
        let stored = try await dbQueue.read { [account] in try Account.fetchOne($0, key: account)?.lastSyncAt }
        let synced = try XCTUnwrap(stored)
        XCTAssertLessThan(synced, arrival)
    }

    // MARK: - A8 for every listing (shared guard)

    func testPageTokensStopOnAnyRepeat() throws {
        var tokens = PageTokens()
        XCTAssertNil(try tokens.next(nil))
        XCTAssertEqual(try tokens.next("p1"), "p1")
        XCTAssertEqual(try tokens.next("p2"), "p2")
        XCTAssertNil(try tokens.next(nil), "the last page")
        XCTAssertThrowsError(try tokens.next("p1")) { error in
            guard case GmailError.repeatedPageToken = error else {
                return XCTFail("unexpected \(error)")
            }
        }
    }
}

/// Stub Gmail for whole passes: answers per "METHOD path" (the path after
/// `/users/me`), in sequence, the last one repeating. Records every URL and
/// the requests no route answered (they get a 404).
final class SyncStubProtocol: URLProtocol {
    enum Outcome { case json(String), status(Int, String) }

    final class State: @unchecked Sendable {
        private let lock = NSLock()
        private var routes: [String: [Outcome]] = [:]
        private var hooks: [String: () -> Void] = [:]
        private var urls: [URL] = []
        private var missed: [String] = []

        func reset() {
            lock.withLock { routes = [:]; hooks = [:]; urls = []; missed = [] }
        }
        func route(_ key: String, _ outcomes: Outcome...) { lock.withLock { routes[key] = outcomes } }
        /// Runs once, on the first request to `key`, before it is answered.
        func onRequest(_ key: String, _ hook: @escaping () -> Void) { lock.withLock { hooks[key] = hook } }
        var requests: [URL] { lock.withLock { urls } }
        var unmatched: [String] { lock.withLock { missed } }

        fileprivate func take(_ method: String, _ url: URL) -> (Outcome, (() -> Void)?) {
            lock.withLock {
                urls.append(url)
                let path = url.path.components(separatedBy: "/users/me").last ?? url.path
                let key = "\(method) \(path)"
                let hook = hooks.removeValue(forKey: key)
                guard var queue = routes[key], let first = queue.first else {
                    missed.append(key)
                    return (.status(404, "{}"), hook)
                }
                if queue.count > 1 { queue.removeFirst(); routes[key] = queue }
                return (first, hook)
            }
        }
    }

    static let state = State()

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let url = request.url else { return }
        let (outcome, hook) = Self.state.take(request.httpMethod ?? "GET", url)
        hook?()
        let (code, body): (Int, String)
        switch outcome {
        case .json(let b): (code, body) = (200, b)
        case .status(let c, let b): (code, body) = (c, b)
        }
        let response = HTTPURLResponse(url: url, statusCode: code, httpVersion: "HTTP/1.1",
                                       headerFields: ["Content-Type": "application/json"])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

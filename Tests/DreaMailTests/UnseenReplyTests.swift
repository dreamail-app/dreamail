import XCTest
import GRDB

/// A reply that reached Gmail after the last sync is not archived, snoozed
/// or marked read with the messages the user saw (DEC-321).
final class UnseenReplyTests: XCTestCase {
    private var account = ""
    private var q: DatabaseQueue!
    private let now = Date()
    private var key: String { "\(account):a" }

    override func setUpWithError() throws {
        account = "unseen-\(UUID().uuidString.prefix(8))@example.com"
        q = try DatabaseQueue()
        try AppDatabase.migrator.migrate(q)
        try q.write { try Account(id: self.account, displayName: "You", historyId: "1", lastSyncAt: nil, senderName: "").save($0) }
        window(90, listed: 90)
    }

    override func tearDown() {
        for key in UserDefaults.standard.dictionaryRepresentation().keys where key.hasSuffix(account) {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    // MARK: - Fixtures

    private func window(_ days: Int, listed: Int?) {
        UserDefaults.standard.set(days, forKey: "syncWindowDays.\(account)")
        UserDefaults.standard.set(listed, forKey: WindowBackfill.listedKey(accountId: account))
    }

    private func message(_ id: String, _ labels: String, daysAgo: Double) -> Message {
        Message(id: "\(account):\(id)", accountId: account, gmailId: id, threadId: key,
                fromHeader: "Ann <ann@example.com>", toHeader: account, ccHeader: "", bccHeader: "",
                subject: "Plans", date: now.addingTimeInterval(-daysAgo * 86_400), snippet: "", bodyText: "",
                bodyHTML: nil, messageIdHeader: "", referencesHeader: "", labelIds: labels,
                isUnread: labels.contains("UNREAD"), hasAttachment: false)
    }

    /// What a sync does with the messages Gmail reports.
    private func sync(_ messages: [Message]) throws {
        try q.write { db in
            _ = try SyncEngine.upsertDerivingThreads(
                db, items: messages.map { .init(message: $0, attachments: []) }, accountId: self.account)
        }
    }

    private func thread() throws -> MailThread { try XCTUnwrap(q.read { try MailThread.fetchOne($0, key: self.key) }) }

    /// The local side of an action as `MailStore` writes it; the change to send.
    @discardableResult
    private func act(_ change: RemoteThreadChange, _ local: (inout MailThread) -> Void) throws -> RemoteThreadChange {
        let original = try thread()
        var updated = original
        local(&updated)
        return try XCTUnwrap(q.write {
            try OptimisticThreadWrite.persist($0, [.init(original: original, updated: updated, change: change)])
        }[key])
    }

    private func archive() throws -> RemoteThreadChange {
        try act(ThreadUndo.remote(.archive)) { ThreadUndo.apply(.archive, &$0) }
    }

    private func enqueue(_ change: RemoteThreadChange) throws {
        try q.write { try PendingThreadOp.enqueue($0, accountId: self.account, gmailThreadId: "a", change: change) }
    }

    private func queued() throws -> RemoteThreadChange? { try q.read { try PendingThreadOp.fetchOne($0)?.change } }

    /// Messages a (read) and b (unread) synced; c reached only Gmail.
    private func conversationWithAnUnseenReply() throws -> FakeGmail {
        try sync([message("a", "INBOX", daysAgo: 2), message("b", "INBOX UNREAD", daysAgo: 1)])
        return FakeGmail(["a": "INBOX", "b": "INBOX UNREAD", "c": "INBOX UNREAD"])
    }

    // MARK: - The bug

    func testArchiveLeavesTheUnseenReplyInTheInbox() async throws {
        let gmail = try conversationWithAnUnseenReply()
        try await RemoteThreadSend.send(try archive(), via: gmail, gmailThreadId: "a")
        let labels = await gmail.labels
        XCTAssertEqual(labels, ["a": "", "b": "UNREAD", "c": "INBOX UNREAD"])
    }

    func testMarkReadLeavesTheUnseenReplyUnread() async throws {
        let gmail = try conversationWithAnUnseenReply()
        let change = try act(.modify(remove: ["UNREAD"])) { $0.isUnread = false }
        try await RemoteThreadSend.send(change, via: gmail, gmailThreadId: "a")
        let labels = await gmail.labels
        XCTAssertEqual(labels, ["a": "INBOX", "b": "INBOX", "c": "INBOX UNREAD"])
    }

    func testSnoozeLeavesTheUnseenReplyInTheInbox() async throws {
        let gmail = try conversationWithAnUnseenReply()
        let change = try act(ThreadUndo.snoozeRemote(try thread())) {
            ThreadUndo.apply(.snooze(until: self.now.addingTimeInterval(86_400)), &$0)
        }
        try await RemoteThreadSend.send(change, via: gmail, gmailThreadId: "a")
        let labels = await gmail.labels
        XCTAssertEqual(labels, ["a": "", "b": "UNREAD", "c": "INBOX UNREAD"])
    }

    /// Queued offline, replayed after the reply arrived.
    func testAQueuedArchiveLeavesTheUnseenReplyInTheInbox() async throws {
        let gmail = try conversationWithAnUnseenReply()
        try enqueue(try archive())
        try await RemoteThreadSend.send(try XCTUnwrap(queued()), via: gmail, gmailThreadId: "a")
        let labels = await gmail.labels
        XCTAssertEqual(labels, ["a": "", "b": "UNREAD", "c": "INBOX UNREAD"])
    }

    // MARK: - The next sync

    /// Gmail's history then brings the archive of a and b, and c: back in
    /// the Inbox, unread, and a notification is due.
    func testTheReplyBringsTheConversationBackAndNotifies() throws {
        _ = try conversationWithAnUnseenReply()
        var news = NewMailNotifications()
        news.seed(try q.read { try NewMailNotifications.unreadInboxCandidates($0, now: self.now) })
        _ = try act(ThreadUndo.snoozeRemote(try thread())) {
            ThreadUndo.apply(.snooze(until: self.now.addingTimeInterval(86_400)), &$0)
        }
        XCTAssertFalse(try thread().inInbox)
        try sync([message("a", "", daysAgo: 2), message("b", "UNREAD", daysAgo: 1), message("c", "INBOX UNREAD", daysAgo: 0.1)])
        let row = try thread()
        XCTAssertTrue(row.inInbox && row.isUnread)
        XCTAssertNil(row.snoozeUntil, "a reply ends the snooze")
        let current = try q.read { try NewMailNotifications.unreadInboxCandidates($0, now: self.now) }
        XCTAssertEqual(news.fresh(current: current, now: now, demoMode: false, isBlocked: { _ in false }), [key])
    }

    /// The archive still queued (a server error) when the reply syncs: it is
    /// laid over its own messages only, though the reply is older than it.
    func testAQueuedArchiveDoesNotHideTheReplyHere() throws {
        _ = try conversationWithAnUnseenReply()
        try enqueue(try archive())
        try sync([message("a", "INBOX", daysAgo: 2)])
        XCTAssertFalse(try thread().inInbox)
        try sync([message("c", "INBOX UNREAD", daysAgo: 0.1)])
        XCTAssertTrue(try thread().inInbox)
    }

    /// The same for an archive made while a backfill runs.
    func testAnArchiveDuringABackfillDoesNotHideTheReplyHere() throws {
        _ = try conversationWithAnUnseenReply()
        let mark = LocalThreadEdits.shared.beginPass()
        defer { LocalThreadEdits.shared.endPass(mark) }
        let change = try archive()
        let edits = LocalThreadEdits.shared.changes(since: mark, threadIds: [key])
        XCTAssertEqual(edits[key]?.map(\.change), [change])
        let messages = [message("a", "INBOX", daysAgo: 2), message("c", "INBOX UNREAD", daysAgo: 0.1)]
        XCTAssertEqual(SyncEngine.applyingLocalEdits(edits[key] ?? [], to: messages).map(\.labelIds), ["", "INBOX UNREAD"])
    }

    // MARK: - When a message may be missing here

    private func assertThreadWide(_ why: String, line: UInt = #line) throws {
        let wide = RemoteThreadChange.modify(remove: ["INBOX"])
        XCTAssertEqual(try q.write {
            try OptimisticThreadWrite.namingKnownMessages($0, wide, accountId: self.account, gmailThreadId: "a",
                                                          missing: .load(accountId: self.account))
        }, wide, why, line: line)
    }

    func testTheWholeThreadWhenAnOlderMessageMayBeMissing() throws {
        try sync([message("b", "INBOX", daysAgo: 1)])
        try assertThreadWide("the first message is not here")
        window(0, listed: 0)
        XCTAssertEqual(try archive(), .modify(remove: ["INBOX"], only: ["b"]), "Everything is listed: it was deleted")
        window(90, listed: 90)
        try sync([message("a", "INBOX", daysAgo: 89.5)])
        try assertThreadWide("the first message is at the window's edge: later ones may be outside")
        try sync([message("a", "INBOX", daysAgo: 2)])
        XCTAssertEqual(try archive(), .modify(remove: ["INBOX"], only: ["a", "b"]))
        window(90, listed: nil)
        try assertThreadWide("the window is still downloading")
        window(365, listed: 90)
        try assertThreadWide("a wider window is not listed yet")
        window(90, listed: 90)
        try q.write { try $0.execute(sql: "UPDATE account SET historyId = NULL") }
        try assertThreadWide("the first sync has not completed")
    }

    func testTheWholeThreadWhenAMessageFailedToDownload() throws {
        _ = try conversationWithAnUnseenReply()
        var missing = MissingMessages()
        missing.noteMissed(["x"], notFound: false, now: now, threadIds: ["x": "other"])
        missing.save(accountId: account)
        XCTAssertEqual(try archive(), .modify(remove: ["INBOX"], only: ["a", "b"]), "another conversation's")
        missing.noteMissed(["y"], notFound: false, now: now, threadIds: ["y": "a"])
        missing.save(accountId: account)
        try assertThreadWide("one of this conversation")
        missing.expire(now: now.addingTimeInterval(MissingMessages.maxAge))
        XCTAssertEqual(missing.count, 0)
        missing.save(accountId: account)
        try assertThreadWide("given up: Gmail still has it")
        var old = MissingMessages()
        old.noteMissed(["z"], notFound: false, now: now)
        old.save(accountId: account)
        try assertThreadWide("noted by a version that did not record the conversation")
    }

    func testTheWholeThreadForADraftAMuteTrashAndSpam() throws {
        _ = try conversationWithAnUnseenReply()
        for change in [RemoteThreadChange.trash, ThreadUndo.remote(.spam), .modify(add: ["INBOX"]),
                       ConversationAction.moveTo(labelId: "Label_1", alsoRemove: ["TRASH"]).remote] {
            XCTAssertEqual(try act(change) { _ in }, change)
        }
        let mute = ConversationAction.mute
        XCTAssertEqual(try act(mute.remote) { mute.apply(&$0) }, mute.remote)
        try act(.modify()) { ConversationAction.unmute.apply(&$0) }
        try sync([message("d", "DRAFT TRASH", daysAgo: 1)])
        XCTAssertEqual(try archive(), .modify(remove: ["INBOX"], only: ["a", "b", "d"]), "a discarded draft keeps its id")
        try sync([message("e", "DRAFT", daysAgo: 1)])
        try assertThreadWide("a live draft")
    }

    // MARK: - The queue

    func testQueuedEditsEndInTheRightState() async throws {
        func result(_ changes: [RemoteThreadChange]) async throws -> [String: String] {
            let gmail = FakeGmail(["a": "INBOX", "b": "INBOX UNREAD", "c": "INBOX UNREAD"])
            for change in changes { try enqueue(change) }
            if let change = try queued() { try await RemoteThreadSend.send(change, via: gmail, gmailThreadId: "a") }
            try await q.write { _ = try PendingThreadOp.deleteAll($0) }
            return await gmail.labels
        }
        _ = try conversationWithAnUnseenReply()
        let archive = try archive()
        let undo = ThreadUndo.undoRemote(.archive, wasInInbox: true)
        let star = RemoteThreadChange.modifyMessages(ids: ["b"], add: ["STARRED"])
        let untouched = ["a": "INBOX", "b": "INBOX UNREAD", "c": "INBOX UNREAD"]
        var labels = try await result([archive, undo])
        XCTAssertEqual(labels, untouched)
        // Gmail took the archive but its answer was lost: the undo still goes.
        let archived = FakeGmail(["a": "", "b": "UNREAD", "c": "INBOX UNREAD"])
        try enqueue(archive)
        try enqueue(undo)
        try await RemoteThreadSend.send(try XCTUnwrap(queued()), via: archived, gmailThreadId: "a")
        labels = await archived.labels
        XCTAssertEqual(labels, untouched)
        try await q.write { _ = try PendingThreadOp.deleteAll($0) }
        labels = try await result([.modify(remove: ["INBOX"], only: ["a"]), archive, undo])
        XCTAssertEqual(labels, untouched, "two archives of different messages, then the undo")
        labels = try await result([archive, undo, archive])
        XCTAssertEqual(labels, ["a": "", "b": "UNREAD", "c": "INBOX UNREAD"])
        labels = try await result([archive, star, undo])
        XCTAssertEqual(labels, ["a": "INBOX", "b": "INBOX STARRED UNREAD", "c": "INBOX UNREAD"])
        labels = try await result([archive, .modify(add: ["Label_1"])])
        XCTAssertEqual(labels, ["a": "Label_1", "b": "Label_1 UNREAD", "c": "INBOX Label_1 UNREAD"])
        labels = try await result([archive, .trash])
        XCTAssertEqual(labels, ["a": "TRASH", "b": "TRASH UNREAD", "c": "TRASH UNREAD"])
        labels = try await result([archive, ThreadUndo.remote(.spam)])
        XCTAssertEqual(labels, ["a": "SPAM", "b": "SPAM UNREAD", "c": "SPAM UNREAD"])
        labels = try await result([archive, SnoozeWake.remote(newestMessageId: "b")])
        XCTAssertEqual(labels, untouched)
        // The reply synced in between: the second mark-read names it too.
        labels = try await result([.modify(remove: ["UNREAD"], only: ["a", "b"]),
                                   .modify(remove: ["UNREAD"], only: ["a", "b", "c"])])
        XCTAssertEqual(labels, ["a": "INBOX", "b": "INBOX", "c": "INBOX"])
    }

    func testRowsQueuedByAnOlderVersionStillDecode() throws {
        let old = Data(#"{"modify":{"add":[],"remove":["INBOX"]}}"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode(RemoteThreadChange.self, from: old), .modify(remove: ["INBOX"]))
        let new = RemoteThreadChange.modify(remove: ["INBOX"], only: ["a"])
        XCTAssertEqual(try JSONDecoder().decode(RemoteThreadChange.self, from: PendingThreadOp.encode(new)), new)
    }

    // MARK: - Not a mute's archive, not a restore

    func testARefusedArchiveIsUndoneFromTheMessageRows() throws {
        _ = try conversationWithAnUnseenReply()
        let change = try archive()
        XCTAssertTrue(TrashedMessages.storedRestores(in: change).isEmpty)
        try q.write { db in
            XCTAssertFalse(try TrashedMessages.revertStoredRestores(db, accountId: self.account, change: change))
            try OptimisticThreadWrite.rederiveOrDelete(db, threadId: self.key, accountId: self.account)
        }
        XCTAssertTrue(try thread().inInbox)
    }

    /// A user's archive queued, then the conversation muted and a reply
    /// filed: the mute's archive is a step of its own.
    func testAQueuedArchiveIsNotTakenForTheMutes() throws {
        _ = try conversationWithAnUnseenReply()
        let change = try archive()
        try enqueue(change)
        try act(.modify()) { ConversationAction.mute.apply(&$0, now: self.now.addingTimeInterval(-3600)) }
        var reply = message("c", "INBOX UNREAD", daysAgo: 0.01)
        reply.toHeader = "\(account), bob@example.com"
        try sync([reply])
        XCTAssertEqual(try queued(), .sequence([change, .modifyMessages(ids: ["c"], remove: ["INBOX"])]))
        try q.write { try MutedThreads.keep($0, accountId: self.account, gmailThreadId: "a", refused: change) }
        XCTAssertNil(try q.read { try MutedThreads.record($0, accountId: self.account, gmailThreadId: "a") }?.keptThrough)
    }

    // MARK: - Requests

    /// One request whatever the number of messages; an id Gmail no longer
    /// has does not stop the others.
    func testOneActionIsOneRequest() async throws {
        for (count, units) in [(1, 5)] + (2...9).map({ ($0, 50) }) + [(40, 50)] {
            let ids = (0..<count).map { "m\($0)" }
            let gmail = FakeGmail(Dictionary(uniqueKeysWithValues: ids.map { ($0, "INBOX") }))
            try await RemoteThreadSend.send(.modify(remove: ["INBOX"], only: ids), via: gmail, gmailThreadId: "a")
            let (labels, spent, requests) = await (gmail.labels, gmail.units, gmail.requests)
            XCTAssertEqual(Set(labels.values), [""])
            XCTAssertEqual(requests, 1, "\(count) messages")
            XCTAssertEqual(spent, units, "\(count) messages")
        }
        let gmail = FakeGmail(["a": "INBOX", "b": "INBOX"])
        try await RemoteThreadSend.send(.modify(remove: ["INBOX"], only: ["a", "gone", "b"]), via: gmail, gmailThreadId: "a")
        let labels = await gmail.labels
        XCTAssertEqual(labels, ["a": "", "b": ""])
    }

    /// Mark read, then unread before Gmail has answered: all unread.
    func testMarkUnreadRightAfterMarkReadWins() async throws {
        let ids = (0..<5).map { "m\($0)" }
        let gmail = FakeGmail(Dictionary(uniqueKeysWithValues: ids.map { ($0, "UNREAD") }), latency: 50_000_000)
        let read = Task {
            try await RemoteThreadSend.send(.modify(remove: ["UNREAD"], only: ids), via: gmail, gmailThreadId: "a")
        }
        while await gmail.requests == 0 { await Task.yield() }
        try await RemoteThreadSend.send(.modify(add: ["UNREAD"]), via: gmail, gmailThreadId: "a")
        try await read.value
        let labels = await gmail.labels
        XCTAssertEqual(Set(labels.values), ["UNREAD"])
    }
}

/// Which conversations of a bulk edit share a request.
final class SharedThreadEditsTests: XCTestCase {
    private func member(_ id: String, account: String = "you@example.com", messages: Int = 1,
                        add: [String] = [], remove: [String] = ["INBOX"]) -> SharedThreadEdits.Member {
        .init(accountId: account, gmailThreadId: id,
              change: .modify(add: add, remove: remove, only: (0..<messages).map { "\(id)-\($0)" }))
    }

    private func ids(_ members: [SharedThreadEdits.Member]) -> [[String]] {
        SharedThreadEdits.groups(members).map { $0.map(\.gmailThreadId) }
    }

    func testSameAccountAndLabelsShare() {
        XCTAssertEqual(ids([member("a"), member("b", messages: 3), member("c", account: "ann@example.com"),
                            member("d", add: ["Label_1"]), member("e", remove: ["UNREAD"]),
                            member("f", account: "ann@example.com"), member("g")]),
                       [["a", "b", "g"], ["c", "f"], ["d"], ["e"]])
        XCTAssertEqual(ids([]), [])
    }

    func testAtMostAThousandIdsAndNoConversationSplit() {
        XCTAssertEqual(ids([member("a", messages: 600), member("b", messages: 400), member("c")]), [["a", "b"], ["c"]])
        XCTAssertEqual(ids([member("a", messages: 600), member("b", messages: 401), member("c")]), [["a"], ["b", "c"]])
        XCTAssertEqual(ids([member("a", messages: 1_001), member("b")]), [["a"], ["b"]])
    }

    func testOtherChangesStandAlone() {
        func other(_ id: String, _ change: RemoteThreadChange) -> SharedThreadEdits.Member {
            .init(accountId: "you@example.com", gmailThreadId: id, change: change)
        }
        XCTAssertEqual(ids([member("a"), other("b", .modify(remove: ["INBOX"])), other("c", .modify(remove: ["INBOX"])),
                            other("d", .trash), other("e", .modifyMessages(ids: ["x"], remove: ["INBOX"])), member("f")]),
                       [["a", "f"], ["b"], ["c"], ["d"], ["e"]])
    }

    /// The replay's groups carry their rows; a row alone, or one that is not
    /// a named edit, is left to the loop. A row edited since is not deleted.
    func testReplayGroupsAndTheirRows() throws {
        let q = try DatabaseQueue()
        try AppDatabase.migrator.migrate(q)
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let queued: [(String, String, RemoteThreadChange)] = [
            ("you@example.com", "a", .modify(remove: ["INBOX"], only: ["a"])),
            ("you@example.com", "b", .trash),
            ("ann@example.com", "a", .modify(remove: ["INBOX"], only: ["a"])),
            ("you@example.com", "c", .modify(remove: ["INBOX"], only: ["c", "d"])),
            ("you@example.com", "e", .sequence([.modify(remove: ["INBOX"], only: ["e"]), .modify(add: ["Label_1"])])),
        ]
        try q.write { db in
            for (n, item) in queued.enumerated() {
                try PendingThreadOp.enqueue(db, accountId: item.0, gmailThreadId: item.1, change: item.2,
                                            now: start.addingTimeInterval(Double(n)))
            }
        }
        let rows = try q.read { try PendingThreadOp.order(Column("createdAt")).fetchAll($0) }
        let groups = SharedThreadEdits.replayGroups(rows)
        XCTAssertEqual(groups.map { $0.map(\.threadId) }, [["you@example.com:a", "you@example.com:c"]])
        XCTAssertEqual(groups.first?.map(\.row), [rows[0], rows[3]])

        try q.write { db in
            try PendingThreadOp.enqueue(db, accountId: "you@example.com", gmailThreadId: "c",
                                        change: .modify(add: ["STARRED"]), now: start.addingTimeInterval(60))
            XCTAssertTrue(try rows[0].isUnchanged(db))
            XCTAssertTrue(try rows[0].deleteIfUnchanged(db))
            XCTAssertFalse(try rows[0].isUnchanged(db), "deleted")
            XCTAssertFalse(try rows[3].deleteIfUnchanged(db), "edited meanwhile")
            XCTAssertEqual(try PendingThreadOp.fetchCount(db), 4)
        }
    }

    /// An undo queued while Gmail answers the replay stays queued and wins;
    /// one queued before the replay leaves its conversation out of it.
    func testAnUndoDuringTheReplayWins() async throws {
        let q = try DatabaseQueue()
        try AppDatabase.migrator.migrate(q)
        let account = "you@example.com"
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        let undo = RemoteThreadChange.modify(add: ["INBOX"])
        @Sendable func enqueue(_ id: String, _ change: RemoteThreadChange, _ seconds: Double) async throws {
            try await q.write {
                try PendingThreadOp.enqueue($0, accountId: account, gmailThreadId: id, change: change,
                                            now: start.addingTimeInterval(seconds))
            }
        }
        func queued() async throws -> [String: RemoteThreadChange?] {
            Dictionary(uniqueKeysWithValues: try await q.read { try PendingThreadOp.fetchAll($0) }
                .map { ($0.gmailThreadId, $0.change) })
        }
        for id in ["a", "b", "c"] { try await enqueue(id, .modify(remove: ["INBOX"], only: [id]), 0) }
        let rows = try await q.read { try PendingThreadOp.order(Column("id")).fetchAll($0) }
        let group = try XCTUnwrap(SharedThreadEdits.replayGroups(rows).first)
        try await enqueue("c", undo, 1)

        let gmail = FakeGmail(["a": "INBOX", "b": "INBOX", "c": "INBOX"], latency: 200_000_000)
        let replay = Task { try await SharedThreadEdits.replay(group, db: q, via: gmail) }
        while await gmail.requests == 0 { await Task.yield() }
        try await enqueue("a", undo, 2)
        let sent = try await replay.value
        XCTAssertEqual(sent.map(\.gmailThreadId), ["a", "b"])
        let left = try await queued()
        XCTAssertEqual(left, ["a": undo, "c": undo])
        var labels = await gmail.labels
        XCTAssertEqual(labels, ["a": "", "b": "", "c": "INBOX"])
        try await RemoteThreadSend.send(undo, via: gmail, gmailThreadId: "a")
        labels = await gmail.labels
        XCTAssertEqual(labels["a"], "INBOX")
    }

    /// 500 conversations of 3 messages archived offline: two requests.
    func testAnOfflineBulkArchiveReplaysInTwoRequests() async throws {
        let rows = (0..<500).map { n in
            PendingThreadOp(id: Int64(n), accountId: "you@example.com", gmailThreadId: "t\(n)",
                            changeJSON: PendingThreadOp.encode(member("t\(n)", messages: 3).change),
                            createdAt: Date(), updatedAt: Date())
        }
        let gmail = FakeGmail(Dictionary(uniqueKeysWithValues: (0..<500).flatMap { t in
            (0..<3).map { ("t\(t)-\($0)", "INBOX") }
        }))
        for group in SharedThreadEdits.replayGroups(rows) { try await SharedThreadEdits.send(group, via: gmail) }
        let (labels, units, requests) = await (gmail.labels, gmail.units, gmail.requests)
        XCTAssertEqual(Set(labels.values), [""])
        XCTAssertEqual(units, 100)
        XCTAssertEqual(requests, 2)
    }

    /// 100 conversations of 3 messages: one request, 50 units.
    func testAGroupIsOneRequest() async throws {
        let members = (0..<100).map { member("t\($0)", messages: 3) }
        let all = (0..<100).flatMap { t in (0..<3).map { "t\(t)-\($0)" } }
        let gmail = FakeGmail(Dictionary(uniqueKeysWithValues: (all + ["unseen"]).map { ($0, "INBOX") }))
        for group in SharedThreadEdits.groups(members) { try await SharedThreadEdits.send(group, via: gmail) }
        let (labels, units, requests) = await (gmail.labels, gmail.units, gmail.requests)
        XCTAssertEqual(labels.filter { $0.value == "INBOX" }.map(\.key), ["unseen"])
        XCTAssertEqual(units, 50)
        XCTAssertEqual(requests, 1)
    }
}

/// One conversation as Gmail holds it: a thread edit changes every message,
/// a message edit only the named ones, 404 for an id it does not have.
private actor FakeGmail: GmailThreadEditing {
    private(set) var labels: [String: String]
    private(set) var units = 0
    private(set) var requests = 0
    /// Between the edit and its answer, in nanoseconds.
    private let latency: UInt64

    init(_ labels: [String: String], latency: UInt64 = 0) {
        self.labels = labels
        self.latency = latency
    }

    private func edit(_ ids: [String], _ add: [String], _ remove: [String]) async {
        requests += 1
        for id in ids { labels[id] = SyncEngine.applyLabelDelta(labelIds: labels[id] ?? "", add: add, remove: remove) }
        if latency > 0 { try? await Task.sleep(nanoseconds: latency) }
    }

    func modifyThread(id: String, add: [String], remove: [String]) async {
        units += GmailClient.quotaCost(method: "POST", path: "/threads/\(id)/modify")
        await edit(Array(labels.keys), add, remove)
    }

    func trashThread(id: String) async { await edit(Array(labels.keys), ["TRASH"], ["INBOX"]) }

    func modifyMessages(ids: [String], add: [String], remove: [String]) async throws {
        units += GmailClient.quotaCost(method: "POST", path: "/messages/batchModify")
        guard ids.allSatisfy({ labels[$0] != nil }) else { throw GmailError.http(404, "") }
        await edit(ids, add, remove)
    }

    func modifyMessage(id: String, add: [String], remove: [String]) async throws {
        units += GmailClient.quotaCost(method: "POST", path: "/messages/\(id)/modify")
        guard labels[id] != nil else { throw GmailError.http(404, "") }
        await edit([id], add, remove)
    }
}

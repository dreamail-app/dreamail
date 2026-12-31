import GRDB
import XCTest

/// The pace of Google Chat's polling (DEC-339): the open conversation is
/// read on time whatever the list round does, and the two never undo each
/// other. The loop runs on a clock that jumps from one due time to the next.
@MainActor
final class ChatPaceTests: XCTestCase {
    typealias Fake = ChatSyncTests.FakeChat
    nonisolated static let first = ChatConnectTests.account
    nonisolated static let second = "bo@gmail.com"

    /// Holds the requests to `path` until opened.
    final class Gate: @unchecked Sendable {
        private let lock = NSLock()
        private var held: String?
        private var arrivals = 0

        var arrived: Int { lock.lock(); defer { lock.unlock() }; return arrivals }
        func close(_ path: String) { lock.lock(); held = path; arrivals = 0; lock.unlock() }
        func open() { lock.lock(); held = nil; lock.unlock() }
        private func holds(_ path: String) -> Bool { lock.lock(); defer { lock.unlock() }; return held == path }
        private func arrive() { lock.lock(); arrivals += 1; lock.unlock() }

        func pass(_ request: URLRequest) async {
            guard let path = request.url?.path, holds(path) else { return }
            arrive()
            while holds(path) { try? await Task.sleep(nanoseconds: 1_000_000) }
        }
    }

    /// The loop's clock: a sleep jumps to its end, up to `end`.
    @MainActor
    final class Clock {
        var now = ChatConnectTests.clock
        var end = ChatConnectTests.clock
        private(set) var parked = false
        /// A round held by a gate lets time go on; otherwise it takes none.
        var roundsTakeTime = false
        weak var chat: ChatIntegration?

        func sleep(_ seconds: TimeInterval) async {
            while !Task.isCancelled, !roundsTakeTime && chat?.listRound != nil || now.addingTimeInterval(seconds) > end {
                parked = chat?.listRound == nil
                try? await Task.sleep(nanoseconds: 1_000_000)
            }
            parked = false
            if !Task.isCancelled { now.addTimeInterval(seconds) }
        }
    }

    /// Two connected accounts with the same ten conversations, all cached;
    /// the last three unread.
    @MainActor
    final class Pace {
        let h: ChatConnectTests.Harness
        let clock = Clock()
        let gate = Gate()
        let fake = Fake()
        var context = ChatPollContext(accountIds: [first, second], panelShown: true, openSpace: nil,
                                      appActive: true, lowPower: false, offline: false)
        /// When each request was sent, by the loop's clock.
        private(set) var sent: [(path: String, at: Date)] = []
        var chat: ChatIntegration { h.chat }

        init() async throws {
            let clock = clock
            h = try ChatConnectTests.Harness(now: { clock.now }, sleep: { await clock.sleep($0) })
            clock.chat = h.chat
            for i in 0..<10 {
                fake.spaces.append(ChatSyncTests.space("S\(i)", name: "Space \(i)"))
                fake.messages["spaces/S\(i)"] = [Self.message(i, "1", minute: 0)]
                if i < 7 { fake.readStates["spaces/S\(i)"] = "2026-12-01T10:00:00Z" }
            }
            let (fake, gate) = (fake, gate)
            h.net.respond = { request, _ in
                // Google keeps what is marked read.
                if request.httpMethod == "PATCH", let body = request.httpBody,
                   let time = (try? JSONDecoder().decode([String: String].self, from: body))?["lastReadTime"] {
                    let space = request.url!.path.components(separatedBy: "/").suffix(3).prefix(2).joined(separator: "/")
                    fake.readStates[space] = time
                }
                return fake.answer(request)
            }
            try h.connectedAccount()
            try await h.db.write { db in
                try Account(id: second, displayName: "Bo", historyId: nil, lastSyncAt: nil, senderName: "Bo").insert(db)
                try ChatStore.connect(db, accountId: second, userName: "users/1")
            }
            chat.load(accountId: second)
            for id in [first, second] { await chat.refresh(accountId: id) }
            h.net.onRequest = { [weak self] request in
                await self?.note(request)
                await gate.pass(request)
            }
        }

        static func message(_ space: Int, _ id: String, minute: Int) -> String {
            ChatSyncTests.message("S\(space)", id, from: "users/2",
                                  at: String(format: "2026-12-01T10:%02d:00Z", minute), text: "text \(id)")
        }

        private func note(_ request: URLRequest) { sent.append((request.url!.path, clock.now)) }

        /// Someone writes in space `i`.
        func arrives(_ i: Int, _ id: String, minute: Int) {
            fake.messages["spaces/S\(i)"]?.insert(Self.message(i, id, minute: minute), at: 0)
            fake.spaces[i] = ChatSyncTests.space("S\(i)", name: "Space \(i)",
                                                 active: String(format: "2026-12-01T10:%02d:00Z", minute))
        }

        func times(_ path: String) -> [Date] { sent.filter { $0.path == path }.map(\.at) }
        func forget() { sent = [] }

        func start() { let c = { [unowned self] in self.context }; chat.startSync(context: c) }
        func stop() async { gate.open(); await chat.stopSync()?.value }

        /// Lets the loop run for `seconds` of its clock.
        func run(_ seconds: TimeInterval) async {
            clock.end = clock.now.addingTimeInterval(seconds)
            chat.wakeSync()
            await until("the loop reached its end") { self.clock.parked }
        }

        func until(_ what: String, file: StaticString = #filePath, line: UInt = #line,
                   _ done: () throws -> Bool) async rethrows {
            for _ in 0..<5_000 {
                if try done() { return }
                try? await Task.sleep(nanoseconds: 1_000_000)
            }
            XCTFail("never: \(what)", file: file, line: line)
        }

        func names(_ i: Int, account: String = first) throws -> [String] {
            try h.db.read {
                try String.fetchAll($0, sql: """
                    SELECT name FROM googleChatMessage WHERE accountId = ? AND spaceName = ? ORDER BY name
                    """, arguments: [account, "spaces/S\(i)"])
            }.map { String($0.split(separator: "/").last!) }
        }
    }

    private static func key(_ i: Int, account: String = first) -> ChatSpaceItem.Key {
        ChatSpaceItem.Key(accountId: account, space: "spaces/S\(i)")
    }

    private func gaps(_ times: [Date]) -> [TimeInterval] {
        zip(times.dropFirst(), times).map { ($0.timeIntervalSince($1) * 1000).rounded() / 1000 }
    }

    // MARK: - The open conversation and a slow list round

    /// The list round stuck on one account's listing: the conversation in
    /// view, of that account or of the other, is still read every 3 s.
    func testTheOpenConversationIsReadOnTimeDuringASlowListRound() async throws {
        for account in [Self.first, Self.second] {
            let p = try await Pace()
            p.context.openSpace = Self.key(0, account: account)
            p.clock.roundsTakeTime = true
            p.gate.close("/v1/spaces")
            p.start()
            p.clock.end = p.clock.now.addingTimeInterval(60)
            await p.until("20 reads in a minute") { p.times("/v1/spaces/S0/messages").count >= 20 }
            XCTAssertNotNil(p.chat.listRound, "the round is still running")
            XCTAssertEqual(Set(gaps(p.times("/v1/spaces/S0/messages"))), [3], account)
            await p.stop()
            XCTAssertNil(p.chat.listRound, "stopped with the loop, before the database closes")
        }
    }

    /// Another app frontmost, the window still in view: every 5 s, and
    /// nothing is marked read. Frontmost: every 3 s, and marked read.
    func testVisibleButNotFrontmostIsReadAndNotMarkedRead() async throws {
        for (active, period, marks) in [(false, 5.0, 0), (true, 3.0, 1)] {
            let p = try await Pace()
            p.context.openSpace = Self.key(9)
            p.context.appActive = active
            p.start()
            await p.run(60)
            await p.stop()
            let reads = p.times("/v1/spaces/S9/messages")
            XCTAssertEqual(Double(reads.count), 60 / period, accuracy: 1)
            XCTAssertEqual(Set(gaps(reads)), [period])
            XCTAssertEqual(p.h.net.requests.filter { $0.httpMethod == "PATCH" }.count, marks)
            XCTAssertEqual(p.chat.spaces.first { $0.key == Self.key(9) }?.unread, !active)
        }
    }

    func testNotVisibleReadsNoMessage() async throws {
        for active in [false, true] {
            let p = try await Pace()
            p.context.openSpace = Self.key(0)
            p.context.panelShown = false
            p.context.appActive = active
            p.start()
            await p.run(300)
            await p.stop()
            XCTAssertEqual(p.times("/v1/spaces/S0/messages"), [])
            XCTAssertFalse(p.times("/v1/spaces").isEmpty, "the list still goes, slower")
        }
    }

    // MARK: - Rate limits

    /// Google says wait 30 s to the list: the conversation in view waits
    /// too (the quota is one), then goes on within one period.
    func testAPausedAccountReadsNothingUntilThePauseEnds() async throws {
        let p = try await Pace()
        p.context.accountIds = [Self.first]
        p.context.openSpace = Self.key(0)
        let fake = p.fake
        p.h.net.respond = { request, _ in
            request.url!.path == "/v1/spaces" ? (429, "{}", ["Retry-After": "30"]) : fake.answer(request)
        }
        let start = p.clock.now
        p.start()
        await p.run(60)
        await p.stop()
        let reads = p.times("/v1/spaces/S0/messages").map { $0.timeIntervalSince(start) }
        XCTAssertFalse(reads.contains { $0 > 0 && $0 < 30 }, "\(reads)")
        let back = try XCTUnwrap(reads.first { $0 >= 30 })
        XCTAssertLessThanOrEqual(back, 33)
    }

    /// The conversation in view meets the limit while a list round runs: the
    /// round stops there, and its end does not lift the pause. What it had
    /// still to read is read by the next one.
    func testAPauseStopsTheRoundRunningAndLosesNothing() async throws {
        let p = try await Pace()
        p.context.accountIds = [Self.first]
        p.arrives(1, "2", minute: 30)
        p.arrives(2, "2", minute: 20)
        p.gate.close("/v1/users/me/spaces/S1/spaceReadState")
        let round = Task { await p.chat.refresh(accountId: Self.first) }
        await p.until("the round reached S1") { p.gate.arrived == 1 }
        p.fake.status = ["/v1/spaces/S0/messages": 429]
        await p.chat.refreshOpen(Self.key(0))
        XCTAssertTrue(p.chat.isPaused(Self.first))
        p.forget()
        p.gate.open()
        await round.value
        XCTAssertTrue(p.chat.isPaused(Self.first), "still paused")
        XCTAssertEqual(p.sent.map(\.path), [], "nothing more is asked")
        p.clock.now.addTimeInterval(65)
        await p.chat.refresh(accountId: Self.first)
        XCTAssertEqual(try p.names(1), ["1", "2"])
        XCTAssertEqual(try p.names(2), ["1", "2"], "not lost, though its activity moved a round ago")
    }

    /// A second failure in flight never shortens Google's Retry-After.
    func testAPauseIsNeverShortened() async throws {
        let p = try await Pace()
        await p.chat.noteFailure(ChatError.rateLimited(retryAfter: 300), accountId: Self.first)
        await p.chat.noteFailure(ChatError.http(503, reason: nil), accountId: Self.first)
        p.clock.now.addTimeInterval(299)
        XCTAssertTrue(p.chat.isPaused(Self.first))
    }

    // MARK: - Two readers of one conversation

    /// The answer to the first read of `path` is the one of now, whenever
    /// it arrives.
    private func freezeFirstAnswer(_ p: Pace, _ path: String) {
        let old = p.fake.answer(URLRequest(url: URL(string: "https://chat.googleapis.com" + path)!))
        let fake = p.fake
        final class Once: @unchecked Sendable { var used = false }
        let once = Once()
        p.h.net.respond = { request, _ in
            guard request.url!.path == path, !once.used else { return fake.answer(request) }
            once.used = true
            return old
        }
    }

    /// The list round's older answer lands after the tick of the
    /// conversation in view: the new message stays, once.
    func testAnOlderListAnswerNeverUndoesTheOpenConversation() async throws {
        let p = try await Pace()
        let path = "/v1/spaces/S0/messages"
        p.arrives(0, "2", minute: 10)
        freezeFirstAnswer(p, path)
        p.gate.close(path)
        let round = Task { await p.chat.refresh(accountId: Self.first) }
        await p.until("the round reads S0") { p.gate.arrived == 1 }
        p.arrives(0, "3", minute: 11)
        await p.chat.refreshOpen(Self.key(0))
        p.gate.open()
        await round.value
        await p.chat.refreshOpen(Self.key(0))
        XCTAssertEqual(try p.names(0), ["1", "2", "3"])
        XCTAssertEqual(p.times(path).count, 2, "never two at once")
    }

    /// The other way round: the round waits for the tick in flight, then
    /// reads what the tick had missed.
    func testTheListRoundWaitsForTheOpenConversationsRead() async throws {
        let p = try await Pace()
        let path = "/v1/spaces/S0/messages"
        freezeFirstAnswer(p, path)
        p.gate.close(path)
        let tick = Task { await p.chat.refreshOpen(Self.key(0)) }
        await p.until("the tick reads S0") { p.gate.arrived == 1 }
        p.arrives(0, "2", minute: 10)
        let round = Task { await p.chat.refresh(accountId: Self.first) }
        await p.until("the round reached S0") { p.times("/v1/users/me/spaces/S0/spaceReadState").count == 1 }
        XCTAssertEqual(p.times(path).count, 1)
        p.gate.open()
        await tick.value
        await round.value
        XCTAssertEqual(p.times(path).count, 2)
        XCTAssertEqual(try p.names(0), ["1", "2"])
    }

    /// Marked read here while the round asks Google for the read time: the
    /// older answer does not make it unread again.
    func testAnOlderReadStateNeverUndoesMarkRead() async throws {
        let p = try await Pace()
        let path = "/v1/users/me/spaces/S9/spaceReadState"
        freezeFirstAnswer(p, path)
        p.gate.close(path)
        let round = Task { await p.chat.refresh(accountId: Self.first) }
        await p.until("the round asks S9's read state") { p.gate.arrived == 1 }
        let mark = Task { await p.chat.markRead(Self.key(9)) }
        await p.until("marked here") { p.chat.spaces.first { $0.key == Self.key(9) }?.unread == false }
        p.gate.open()
        await round.value
        await mark.value
        await p.chat.reload()
        XCTAssertEqual(p.chat.spaces.first { $0.key == Self.key(9) }?.unread, false)
    }

    // MARK: - Changes during a read

    func testSwitchingConversationDuringAReadShowsOnlyTheNewOne() async throws {
        let p = try await Pace()
        await p.chat.open(Self.key(0))
        p.arrives(0, "2", minute: 10)
        p.gate.close("/v1/spaces/S0/messages")
        let tick = Task { await p.chat.refreshOpen(Self.key(0)) }
        await p.until("S0 is being read") { p.gate.arrived == 1 }
        await p.chat.open(Self.key(1))
        p.gate.open()
        await tick.value
        XCTAssertEqual(Array(p.chat.messages.keys), [Self.first + "|spaces/S1"])
        XCTAssertEqual(try p.names(0), ["1", "2"], "kept for when it is opened again")
    }

    func testDisconnectingDuringAReadWritesNothingBack() async throws {
        let p = try await Pace()
        await p.chat.open(Self.key(0))
        p.gate.close("/v1/spaces/S0/messages")
        let tick = Task { await p.chat.refreshOpen(Self.key(0)) }
        await p.until("S0 is being read") { p.gate.arrived == 1 }
        try await p.chat.disconnect(accountId: Self.first)
        p.gate.open()
        await tick.value
        XCTAssertEqual(try p.names(0), [])
        XCTAssertTrue(p.chat.messages.isEmpty)
        XCTAssertTrue(p.chat.reading.isEmpty)
        XCTAssertEqual(try p.names(0, account: Self.second), ["1"], "the other account keeps its own")
    }

    // MARK: - Diagnostics

    /// The report says how long a round takes and how often the open
    /// conversation is read, in numbers only.
    func testTheReportSaysThePaceInNumbersOnly() async throws {
        let p = try await Pace()
        p.context.openSpace = Self.key(0)
        p.start()
        await p.run(60)
        await p.stop()
        let text = p.chat.pace.text
        XCTAssertTrue(text.contains("time between open conversation reads n="), text)
        XCTAssertTrue(text.contains("average=3.0s longest=3.0s"), text)
        XCTAssertFalse(text.contains("@") || text.contains("S0") || text.contains("spaces/"), text)
        let report = DiagnosticsReport.build(.init(
            version: "1", build: "1", commit: "c", macOS: "m", appleSilicon: true, ai: false, aiProviderKinds: [],
            calendar: false, chat: true, chatPace: text, pgp: false, mcp: false, offline: false, accounts: [],
            logLines: [], now: p.clock.now, salt: "s"))
        XCTAssertTrue(report.contains("Chat: on (\(text))\n"), report)
    }
}

import GRDB
import Observation
import XCTest

/// The pace of Google Chat's polling (DEC-339): the open conversation is
/// read on time whatever the list round does, and the two never undo each
/// other. The loop runs on a clock that jumps from one due time to the next.
@MainActor
final class ChatPaceTests: XCTestCase {
    typealias Fake = ChatSyncTests.FakeChat
    nonisolated static let first = ChatConnectTests.account
    nonisolated static let second = "bo@gmail.com"

    /// Holds the requests to `path` until opened, 5 s at most: a regression
    /// that never opens it fails the test, not the CI job's time limit.
    final class Gate: @unchecked Sendable {
        private let lock = NSLock()
        private var held: String?
        private var method: String?
        private var arrivals = 0

        var arrived: Int { lock.lock(); defer { lock.unlock() }; return arrivals }
        /// `method` nil: any.
        func close(_ path: String, method: String? = nil) {
            lock.lock(); held = path; self.method = method; arrivals = 0; lock.unlock()
        }
        func open() { lock.lock(); held = nil; lock.unlock() }
        private func holds(_ request: URLRequest) -> Bool {
            lock.lock(); defer { lock.unlock() }
            return held != nil && held == request.url?.path && (method == nil || method == request.httpMethod)
        }
        private func arrive() { lock.lock(); arrivals += 1; lock.unlock() }

        func pass(_ request: URLRequest) async {
            guard holds(request) else { return }
            arrive()
            let limit = Date().addingTimeInterval(5)
            while holds(request) {
                guard Date() < limit else {
                    XCTFail("the gate on \(request.url!.path) was never opened")
                    return open()
                }
                try? await Task.sleep(nanoseconds: 1_000_000)
            }
        }
    }

    /// The loop's clock: a sleep jumps to its end, up to `end`.
    @MainActor
    final class Clock {
        var now = ChatConnectTests.clock
        var end = ChatConnectTests.clock
        /// The loop sleeps past `end`: set after a few looks in a row, as a
        /// round that just ended wakes the loop a moment later.
        private(set) var parked = false
        /// Each `run`: only a sleep begun after it can end it.
        private var runs = 0

        func extend(by seconds: TimeInterval) {
            end = now.addingTimeInterval(seconds)
            runs += 1
            parked = false
        }

        /// A round held by a gate lets time go on; otherwise it takes none.
        var roundsTakeTime = false
        weak var chat: ChatIntegration?

        func sleep(_ seconds: TimeInterval) async {
            let run = runs
            var looks = 0
            while !Task.isCancelled, !roundsTakeTime && chat?.listRound != nil || now.addingTimeInterval(seconds) > end {
                looks = chat?.listRound == nil ? looks + 1 : 0
                if run == runs { parked = looks > 5 }
                try? await Task.sleep(nanoseconds: 1_000_000)
            }
            if run == runs { parked = false }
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

        /// Each request takes a second of the clock.
        func slow(_ request: URLRequest) { note(request); clock.now.addTimeInterval(1) }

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
            clock.extend(by: seconds)
            chat.wakeSync()
            await until("the loop reached its end") { self.clock.parked }
            clock.now = clock.end
        }

        func until(_ what: String, file: StaticString = #filePath, line: UInt = #line,
                   _ done: () throws -> Bool) async rethrows {
            let limit = Date().addingTimeInterval(5)
            while Date() < limit {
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

    /// Another app frontmost, the window still in view: every 5 s;
    /// frontmost: every 3 s. The loop marks nothing as read: coming to the
    /// front for a moment would, without the panel's dwell.
    func testVisibleButNotFrontmostIsReadAndTheLoopMarksNothing() async throws {
        for (active, period) in [(false, 5.0), (true, 3.0)] {
            let p = try await Pace()
            p.context.openSpace = Self.key(9)
            p.context.appActive = active
            p.start()
            await p.run(60)
            await p.stop()
            let reads = p.times("/v1/spaces/S9/messages")
            XCTAssertEqual(Double(reads.count), 60 / period, accuracy: 1)
            XCTAssertEqual(Set(gaps(reads)), [period])
            XCTAssertEqual(p.h.net.requests.filter { $0.httpMethod == "PATCH" }.count, 0)
            XCTAssertEqual(p.chat.spaces.first { $0.key == Self.key(9) }?.unread, true)
        }
    }

    /// The panel marks read after 1 s in front: not when the app is behind,
    /// the window covered or the screen locked at the end of that second.
    func testThePanelMarksReadOnlyWhatStaysInFront() async throws {
        let p = try await Pace()
        let shell = ChatShell(demo: false, integration: p.chat)
        var inFront = false
        var asked = 0
        shell.inFront = { asked += 1; return inFront }
        shell.panelShown = true
        func unread() -> Bool? { p.chat.spaces.first { $0.key == Self.key(9) }?.unread }
        shell.open(Self.first + "|spaces/S9")
        await p.until("the dwell of the opening ended") { asked == 1 }
        shell.markSeen()
        await p.until("the dwell of a message seen ended") { asked == 2 }
        XCTAssertEqual(p.h.net.requests.filter { $0.httpMethod == "PATCH" }.count, 0)
        XCTAssertEqual(unread(), true)
        inFront = true
        shell.markSeen()
        XCTAssertEqual(unread(), true, "not before the dwell")
        await p.until("marked read") { unread() == false }
        XCTAssertEqual(asked, 3)
    }

    /// The app quits during the first purge: no round begins.
    func testStoppingDuringThePurgeStartsNoRound() async throws {
        let p = try await Pace()
        let held = DispatchSemaphore(value: 0), db = p.h.db
        final class Flag: @unchecked Sendable { var set = false }
        let writing = Flag()
        DispatchQueue.global().async {
            try? db.write { _ in
                writing.set = true
                _ = held.wait(timeout: .now() + 5)
            }
        }
        await p.until("the database is busy") { writing.set }
        // From here the loop goes on by itself up to the purge's write, which waits.
        var looked = false
        p.chat.startSync { looked = true; return p.context }
        await p.until("the loop started") { looked }
        let stopped = p.chat.stopSync()
        held.signal()
        await stopped?.value
        XCTAssertEqual(p.sent.map(\.path), [])
        XCTAssertNil(p.chat.listRound)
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
        let before = p.h.net.requests.filter { $0.url!.path == "/v1/spaces" }.count
        p.h.net.respond = { [net = p.h.net] request, _ in
            // The first list only.
            request.url!.path == "/v1/spaces" && net.requests.filter { $0.url!.path == "/v1/spaces" }.count == before + 1
                ? (429, "{}", ["Retry-After": "30"]) : fake.answer(request)
        }
        let start = p.clock.now
        p.start()
        await p.run(60)
        await p.stop()
        let reads = p.times("/v1/spaces/S0/messages").map { $0.timeIntervalSince(start) }
        XCTAssertFalse(reads.contains { $0 > 0 && $0 < 30 }, "\(reads)")
        let back = try XCTUnwrap(reads.first { $0 >= 30 })
        XCTAssertLessThanOrEqual(back, 30 * 1.25 + 3)
        XCTAssertTrue(p.chat.pace.text.hasSuffix("longest=3.0s"), "a pause is no gap: \(p.chat.pace.text)")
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

    /// The limit met during the round's very last read: its end does not
    /// lift the pause.
    func testTheEndOfARoundDoesNotLiftAPause() async throws {
        let p = try await Pace()
        for i in 7..<10 { p.fake.readStates["spaces/S\(i)"] = "2026-12-01T10:00:00Z" }
        await p.chat.refresh(accountId: Self.first)
        p.arrives(1, "2", minute: 30)
        p.gate.close("/v1/spaces/S1/messages")
        let round = Task { await p.chat.refresh(accountId: Self.first) }
        await p.until("the round's last read") { p.gate.arrived == 1 }
        p.fake.status = ["/v1/spaces/S0/messages": 429]
        await p.chat.refreshOpen(Self.key(0))
        p.gate.open()
        await round.value
        XCTAssertEqual(try p.names(1), ["1", "2"], "what was read is kept")
        XCTAssertTrue(p.chat.isPaused(Self.first))
    }

    /// A second failure in flight never shortens Google's Retry-After.
    func testAPauseIsNeverShortened() async throws {
        let p = try await Pace()
        await p.chat.noteFailure(ChatError.rateLimited(retryAfter: 300), accountId: Self.first)
        await p.chat.noteFailure(ChatError.http(503, reason: nil), accountId: Self.first)
        p.clock.now.addTimeInterval(299)
        XCTAssertTrue(p.chat.isPaused(Self.first))
    }

    /// Google refuses the token refresh (a rate limit, a server failure, the
    /// client): named, and backed off, not asked again at every check.
    func testATokenRefreshThatKeepsFailingPausesTheAccount() async throws {
        let p = try await Pace()
        await p.chat.tokenSource(Self.first).invalidate()
        p.h.refreshError = OAuthError.tokenExchangeFailed("x")
        await p.chat.refresh(accountId: Self.first, full: false)
        XCTAssertFalse(p.chat.isPaused(Self.first), "one skips a round")
        await p.chat.refresh(accountId: Self.first, full: false)
        XCTAssertTrue(p.chat.isPaused(Self.first))
        XCTAssertNotNil(p.chat.failures[Self.first])
        XCTAssertEqual(p.sent.map(\.path), [])
        p.h.refreshError = nil
        p.clock.now.addTimeInterval(65)
        await p.chat.refresh(accountId: Self.first)
        XCTAssertNil(p.chat.failures[Self.first])
        XCTAssertFalse(p.chat.isPaused(Self.first))
    }

    /// The grant lost while a round runs: the round asks nothing more, and
    /// the 7 days after which the cache is deleted keep counting (DEC-119).
    func testAGrantLostDuringARoundStopsItAndKeepsItsClock() async throws {
        for path in ["/v1/users/me/spaces/S7/spaceReadState", "/v1/spaces/S1/messages"] {
            let p = try await Pace()
            // With S1's messages, the round's last read of all.
            if path.hasSuffix("/messages") {
                for i in 7..<10 { p.fake.readStates["spaces/S\(i)"] = "2026-12-01T10:00:00Z" }
                await p.chat.refresh(accountId: Self.first)
                p.arrives(1, "2", minute: 30)
            }
            p.gate.close(path)
            let round = Task { await p.chat.refresh(accountId: Self.first) }
            await p.until("the round reads \(path)") { p.gate.arrived == 1 }
            await p.chat.noteFailure(ChatError.notGranted, accountId: Self.first)
            p.forget()
            p.gate.open()
            await round.value
            XCTAssertEqual(p.sent.map(\.path), [], "nothing more is asked")
            let lost = try await p.h.db.read { try ChatStore.account($0, accountId: Self.first)?.lostAt }
            XCTAssertNotNil(lost, path)
        }
    }

    // MARK: - One conversation that fails

    /// One 503 on a conversation that moved: the next check has the message.
    func testAConversationThatFailsOnceIsReadByTheNextCheck() async throws {
        let p = try await Pace()
        p.arrives(1, "2", minute: 10)
        p.fake.status = ["/v1/spaces/S1/messages": 503]
        await p.chat.refresh(accountId: Self.first, full: false)
        XCTAssertEqual(try p.names(1), ["1"])
        p.fake.status = [:]
        await p.chat.refresh(accountId: Self.first, full: false)
        XCTAssertEqual(try p.names(1), ["1", "2"])
    }

    /// An answer that cannot be read, a request always refused, or a server
    /// failure twice in a row: that conversation waits, the others and the
    /// account go on, and it is read once Google answers well.
    func testAConversationThatKeepsFailingHoldsNothingBack() async throws {
        for (code, failing) in [(200, 0), (400, 0), (403, 0), (503, 1)] {
            let p = try await Pace()
            p.arrives(2, "2", minute: 10)
            p.arrives(1, "2", minute: 20)
            let fake = p.fake, path = "/v1/spaces/S1/messages"
            p.h.net.respond = { request, _ in
                request.url!.path == path ? (code, "[odd", [:]) : fake.answer(request)
            }
            for _ in 0..<failing { await p.chat.refresh(accountId: Self.first, full: false) }
            await p.chat.refresh(accountId: Self.first, full: false)
            XCTAssertEqual(try p.names(2), ["1", "2"], "\(code)")
            p.forget()
            await p.chat.refresh(accountId: Self.first, full: false)
            XCTAssertEqual(p.sent.map(\.path), ["/v1/spaces"], "not asked again at each check: \(code)")

            // Open in the panel too, for ten minutes of whole rounds and checks.
            await p.chat.open(Self.key(1))
            await p.chat.refresh(accountId: Self.first)
            XCTAssertEqual(p.chat.failures[Self.first], ChatIntegration.conversationMessage,
                           "a good round leaves the notice: \(code)")
            await p.chat.open(Self.key(2))
            XCTAssertNil(p.chat.failures[Self.first], "another conversation, read well: \(code)")
            await p.chat.open(Self.key(1))
            p.context.accountIds = [Self.first]
            p.context.openSpace = Self.key(1)
            p.forget()
            p.start()
            await p.run(600)
            XCTAssertFalse(p.chat.isPaused(Self.first), "\(code)")
            XCTAssertLessThan(p.times(path).count, 20, "\(code)")
            XCTAssertGreaterThan(p.times("/v1/spaces").count, 600 / 11, "\(code)")
            XCTAssertEqual(p.chat.failures[Self.first], ChatIntegration.conversationMessage, "\(code)")
            p.h.net.respond = { request, _ in fake.answer(request) }
            await p.run(110)
            await p.stop()
            XCTAssertEqual(try p.names(1), ["1", "2"], "\(code)")
            XCTAssertNil(p.chat.failures[Self.first], "\(code)")
        }
    }

    /// A round cut short stored a message: its sound plays all the same.
    func testARoundCutShortStillPlaysTheSound() async throws {
        let p = try await Pace()
        var played = 0
        p.chat.sound = ChatSound(enabled: { true }, chosen: { "Blow" }, sounds: { ["Blow"] }, play: { _ in played += 1 })
        p.arrives(1, "2", minute: 20)
        p.arrives(2, "2", minute: 10)
        p.fake.status = ["/v1/spaces/S2/messages": 429]
        await p.chat.refresh(accountId: Self.first, full: false)
        XCTAssertEqual(try p.names(1), ["1", "2"])
        XCTAssertEqual(played, 1)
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

    /// The mark still on its way to Google, which answers the old read time:
    /// the conversation stays read.
    func testAReadStateAskedDuringAMarkReadIsNotStored() async throws {
        let p = try await Pace()
        let path = "/v1/users/me/spaces/S9/spaceReadState"
        p.gate.close(path, method: "PATCH")
        let mark = Task { await p.chat.markRead(Self.key(9)) }
        await p.until("the mark is on its way") { p.gate.arrived == 1 }
        // As after a new message: the round asks for S9 again.
        p.arrives(9, "2", minute: 0)
        p.chat.behind[Self.first] = ["spaces/S9"]
        await p.chat.refresh(accountId: Self.first)
        XCTAssertEqual(p.h.net.requests.last { $0.url!.path == path }?.httpMethod, "GET")
        p.gate.open()
        await mark.value
        await p.chat.reload()
        XCTAssertEqual(p.chat.spaces.first { $0.key == Self.key(9) }?.unread, false)
    }

    /// A message sent while the conversation is being read: the answer
    /// asked before it lacks it, and must not delete it.
    func testAnOlderAnswerNeverDeletesTheMessageJustSent() async throws {
        let p = try await Pace()
        await p.chat.tokenSource(Self.first).invalidate()
        p.h.grantedScope = ChatScope.consent.joined(separator: " ")
        let path = "/v1/spaces/S0/messages"
        p.gate.close(path, method: "GET")
        let fake = p.fake
        p.h.net.respond = { request, _ in
            request.httpMethod == "POST"
                ? (200, ChatSyncTests.message("S0", "sent", from: "users/1", at: "2026-12-01T10:30:00Z", text: "hi"), [:])
                : fake.answer(request)
        }
        let tick = Task { await p.chat.refreshOpen(Self.key(0)) }
        await p.until("S0 is being read") { p.gate.arrived == 1 }
        _ = try await p.chat.send(Self.key(0), text: "hi", thread: nil, messageId: "client-1")
        XCTAssertEqual(try p.names(0), ["1", "sent"])
        p.gate.open()
        await tick.value
        XCTAssertEqual(try p.names(0), ["1", "sent"])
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

    /// Google refuses the mark: the panel does not try again every second,
    /// but after the backoff; the menu tries at once. The cache stays.
    func testARefusedMarkReadWaitsBeforeTheNextAutomaticOne() async throws {
        for code in [403, 503] {
            let p = try await Pace()
            let fake = p.fake
            p.h.net.respond = { request, _ in
                request.httpMethod == "PATCH" ? (code, #"{"error":{"status":"X"}}"#, [:]) : fake.answer(request)
            }
            func marks() -> Int { p.h.net.requests.filter { $0.httpMethod == "PATCH" }.count }
            func unread() -> Bool? { p.chat.spaces.first { $0.key == Self.key(9) }?.unread }
            await p.chat.open(Self.key(9))
            await p.chat.markRead(Self.key(9), automatic: true)
            XCTAssertEqual(marks(), 1)
            XCTAssertEqual(unread(), true)
            XCTAssertGreaterThanOrEqual(p.chat.markWait(Self.key(9)), 2)
            let before = try changes(p)
            await p.chat.markRead(Self.key(9), automatic: true)
            XCTAssertEqual(marks(), 1, "\(code)")
            XCTAssertEqual(try changes(p), before, "nothing changes here either")
            await p.chat.markRead(Self.key(9))
            XCTAssertEqual(marks(), 2, "the menu does not wait")
            p.clock.now.addTimeInterval(3.5)
            await p.chat.markRead(Self.key(9), automatic: true)
            XCTAssertEqual(marks(), 2, "longer after the second")
            p.clock.now.addTimeInterval(2)
            p.h.net.respond = { request, _ in fake.answer(request) }
            await p.chat.markRead(Self.key(9), automatic: true)
            XCTAssertEqual(marks(), 3)
            XCTAssertEqual(unread(), false)
            XCTAssertEqual(p.chat.markWait(Self.key(9)), 0)
            XCTAssertEqual(try p.names(9), ["1"], "a refused mark wipes nothing")
            XCTAssertEqual(p.chat.status(for: Self.first), .connected)
        }
    }

    /// The panel waits the backoff instead of its 1 s dwell.
    func testThePanelWaitsAfterARefusedMark() async throws {
        let p = try await Pace()
        let shell = ChatShell(demo: false, integration: p.chat)
        var asked = 0
        shell.inFront = { asked += 1; return true }
        await p.chat.open(Self.key(9))
        shell.openedId = Self.first + "|spaces/S9"
        p.chat.markStumbles[Self.key(9)] = (1, p.clock.now.addingTimeInterval(2))
        shell.panelShown = true
        try await Task.sleep(nanoseconds: 1_300_000_000)
        XCTAssertEqual(asked, 0)
        p.clock.now.addTimeInterval(2)
        await p.until("marked after the wait") { p.chat.spaces.first { $0.key == Self.key(9) }?.unread == false }
        XCTAssertEqual(asked, 1)
    }

    // MARK: - Marked read while the account is paused

    /// S9 marked read here during a pause, with nothing sent.
    private func markedInAPause() async throws -> Pace {
        let p = try await Pace()
        await p.chat.noteFailure(ChatError.rateLimited(retryAfter: nil), accountId: Self.first)
        await p.chat.markRead(Self.key(9))
        XCTAssertEqual(unread(p, 9), false, "read here at once")
        XCTAssertEqual(marks(p), [])
        p.clock.now.addTimeInterval(65)
        return p
    }

    private func unread(_ p: Pace, _ i: Int) -> Bool? { p.chat.spaces.first { $0.key == Self.key(i) }?.unread }

    private func marks(_ p: Pace) -> [String] {
        p.h.net.requests.filter { $0.httpMethod == "PATCH" }.map { String(data: $0.httpBody ?? Data(), encoding: .utf8)! }
    }

    /// Google learns of it when the pause ends, once, up to what was read:
    /// a message that came meanwhile stays unread.
    func testAMarkMadeInAPauseIsSentWhenItEnds() async throws {
        let p = try await markedInAPause()
        p.arrives(9, "2", minute: 30)
        // In the cache before the mark goes: the open conversation can be read first.
        await p.chat.refreshOpen(Self.key(9))
        XCTAssertEqual(try p.names(9), ["1", "2"])
        await p.chat.refresh(accountId: Self.first, full: false)
        XCTAssertEqual(marks(p).count, 1)
        XCTAssertTrue(marks(p).first?.contains("2026-12-01T10:00:00.001Z") == true, "\(marks(p))")
        XCTAssertEqual(unread(p, 9), true, "the new message")
        await p.chat.refresh(accountId: Self.first)
        XCTAssertEqual(marks(p).count, 1, "once")
    }

    /// Read further on the phone meanwhile: the older time is not sent.
    func testAMarkMadeInAPauseNeverMovesGoogleBack() async throws {
        let p = try await markedInAPause()
        p.fake.readStates["spaces/S9"] = "2026-12-01T10:20:00Z"
        await p.chat.refresh(accountId: Self.first)
        XCTAssertEqual(marks(p), [])
        XCTAssertEqual(unread(p, 9), false)
    }

    /// Google refuses it: unread again here, as for any mark.
    func testAMarkMadeInAPauseAndRefusedIsUnreadAgain() async throws {
        let p = try await markedInAPause()
        let fake = p.fake
        p.h.net.respond = { request, _ in
            request.httpMethod == "PATCH" ? (503, "{}", [:]) : fake.answer(request)
        }
        await p.chat.refresh(accountId: Self.first, full: false)
        XCTAssertEqual(marks(p).count, 1)
        XCTAssertEqual(unread(p, 9), true)
    }

    /// Google answers 429 to the mark itself: read here throughout, whatever
    /// a round reads, and sent once after the pause.
    func testAMarkAnsweredWithARateLimitIsSentLater() async throws {
        let p = try await Pace()
        let fake = p.fake, respond = p.h.net.respond
        p.h.net.respond = { request, _ in
            request.httpMethod == "PATCH" ? (429, "{}", [:]) : fake.answer(request)
        }
        await p.chat.markRead(Self.key(9))
        XCTAssertTrue(p.chat.isPaused(Self.first))
        XCTAssertEqual(unread(p, 9), false, "still read here")
        XCTAssertEqual(p.chat.failures[Self.first], ChatIntegration.busyMessage)
        p.clock.now.addTimeInterval(65)
        // The conversation is read before the mark is sent: Google's older time is not stored.
        await p.chat.open(Self.key(9))
        XCTAssertEqual(unread(p, 9), false, "Google's time is the old one")
        p.h.net.respond = respond
        await p.chat.refresh(accountId: Self.first)
        XCTAssertEqual(marks(p).count, 2, "one refused, one sent")
        XCTAssertEqual(unread(p, 9), false)
        XCTAssertTrue(p.chat.unsentMarks.isEmpty)
        await p.chat.refresh(accountId: Self.first)
        XCTAssertEqual(marks(p).count, 2)
    }

    /// Google keeps answering 429 to the mark alone: every poll still lists
    /// and reads, and the mark stays in the queue.
    func testARateLimitOnMarksAloneNeverStopsTheList() async throws {
        let p = try await markedInAPause()
        let fake = p.fake
        p.h.net.respond = { request, _ in
            request.httpMethod == "PATCH" ? (429, "{}", [:]) : fake.answer(request)
        }
        for i in 1...4 {
            p.forget()
            if i == 3 { p.arrives(2, "2", minute: 20) }
            await p.chat.refresh(accountId: Self.first, full: i == 2)
            XCTAssertEqual(p.times("/v1/spaces").count, 1, "poll \(i)")
            XCTAssertEqual(marks(p).count, i)
            XCTAssertEqual(p.chat.unsentMarks.count, 1)
            XCTAssertEqual(unread(p, 9), false)
            p.clock.now.addTimeInterval(65)
        }
        XCTAssertEqual(try p.names(2), ["1", "2"])
    }

    /// Two marks wait and the first is held on its way; the account is
    /// disconnected and connected again: the second is never sent.
    func testAMarkWaitingBehindAHeldOneGoesWithTheAccount() async throws {
        let p = try await markedInAPause()
        await p.chat.noteFailure(ChatError.rateLimited(retryAfter: nil), accountId: Self.first)
        await p.chat.markRead(Self.key(8))
        XCTAssertEqual(p.chat.unsentMarks.count, 2)
        p.clock.now.addTimeInterval(65)
        final class First: @unchecked Sendable { var path: String?, open = false }
        let first = First()
        p.h.net.onRequest = { request in
            let marked = ["/v1/users/me/spaces/S8/spaceReadState", "/v1/users/me/spaces/S9/spaceReadState"]
            guard marked.contains(request.url!.path), first.path == nil else { return }
            first.path = request.url!.path
            let limit = Date().addingTimeInterval(5)
            while !first.open, Date() < limit { try? await Task.sleep(nanoseconds: 1_000_000) }
        }
        let round = Task { await p.chat.refresh(accountId: Self.first) }
        await p.until("the first mark is held") { first.path != nil }
        try await p.chat.disconnect(accountId: Self.first)
        let connected = try await p.chat.connect(accountId: Self.first)
        XCTAssertTrue(connected)
        first.open = true
        await round.value
        XCTAssertEqual(marks(p), [])
    }

    /// Marked again, further, while the older mark asks Google's read time:
    /// the older one is not sent any more.
    func testANewerMarkIsNotOvertakenByTheOneWaiting() async throws {
        let p = try await markedInAPause()
        // Not in the list yet: the poll itself asks nothing about S9.
        p.fake.messages["spaces/S9"]?.insert(Pace.message(9, "2", minute: 30), at: 0)
        await p.chat.refreshOpen(Self.key(9))
        let path = "/v1/users/me/spaces/S9/spaceReadState"
        p.gate.close(path, method: "GET")
        // Google's answer to that question is from before the newer mark.
        final class Once: @unchecked Sendable { var used = false }
        let once = Once(), respond = p.h.net.respond
        p.h.net.respond = { request, index in
            guard request.httpMethod == "GET", request.url!.path == path, !once.used else { return respond(request, index) }
            once.used = true
            return (200, "{}", [:])
        }
        let round = Task { await p.chat.refresh(accountId: Self.first, full: false) }
        await p.until("the older mark asks Google's time") { p.gate.arrived == 1 }
        await p.chat.reload()
        await p.chat.markRead(Self.key(9))
        p.gate.open()
        await round.value
        XCTAssertEqual(marks(p).count, 1)
        XCTAssertTrue(marks(p).last?.contains("2026-12-01T10:30:00.001Z") == true, "\(marks(p))")
        XCTAssertEqual(unread(p, 9), false)
    }

    /// Many marks made in one pause: 20 a poll, none lost, and those still
    /// waiting stay read here.
    func testAPollSendsAtMostTwentyMarks() async throws {
        let p = try await Pace()
        for i in 10..<35 {
            p.fake.spaces.append(ChatSyncTests.space("S\(i)", name: "Space \(i)"))
            p.fake.messages["spaces/S\(i)"] = [Pace.message(i, "1", minute: 0)]
        }
        await p.chat.refresh(accountId: Self.first)
        await p.chat.noteFailure(ChatError.rateLimited(retryAfter: nil), accountId: Self.first)
        for i in 10..<35 { await p.chat.markRead(Self.key(i)) }
        XCTAssertEqual(p.chat.unsentMarks.count, 25)
        p.clock.now.addTimeInterval(65)
        await p.chat.refresh(accountId: Self.first)
        XCTAssertEqual(marks(p).count, 20)
        XCTAssertEqual((10..<35).filter { unread(p, $0) != false }, [])
        await p.chat.refresh(accountId: Self.first)
        XCTAssertEqual(marks(p).count, 25)
    }

    /// As a conversation just listed: no message in the cache, none read yet.
    private func neverLoaded(_ p: Pace, _ i: Int) async throws {
        try await p.h.db.write {
            try $0.execute(sql: "DELETE FROM googleChatMessage WHERE spaceName = ?", arguments: ["spaces/S\(i)"])
            try $0.execute(sql: "UPDATE googleChatSpace SET reconciledAt = NULL WHERE name = ?", arguments: ["spaces/S\(i)"])
        }
    }

    /// Opened with nothing to show (a pause, a failed load): not seen, so
    /// not marked, here or on Google, where the sender may be told. Once its
    /// messages load it is, up to the newest one loaded.
    func testAConversationWithNothingLoadedIsNotMarkedRead() async throws {
        let p = try await Pace()
        try await neverLoaded(p, 9)
        await p.chat.reload()
        await p.chat.noteFailure(ChatError.rateLimited(retryAfter: nil), accountId: Self.first)
        let shell = ChatShell(demo: false, integration: p.chat)
        var asked = 0
        shell.inFront = { asked += 1; return true }
        shell.panelShown = true
        shell.open(Self.first + "|spaces/S9")
        await p.until("the dwell of the opening ended") { asked == 1 }
        shell.markSeen()
        await p.until("the dwell of the panel ended") { asked == 2 }
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertTrue(p.chat.unsentMarks.isEmpty)
        XCTAssertEqual(marks(p), [])
        XCTAssertEqual(unread(p, 9), true)

        p.clock.now.addTimeInterval(65)
        await p.chat.refreshOpen(Self.key(9))
        // As the panel does when the first messages show. One more, not loaded yet, is only listed.
        p.arrives(9, "2", minute: 30)
        shell.markSeen()
        await p.until("marked and sent") { self.marks(p).count == 1 }
        XCTAssertTrue(marks(p).first?.contains("2026-12-01T10:00:00.001Z") == true, "\(marks(p))")
        XCTAssertEqual(unread(p, 9), false)
    }

    /// Scrolled up, a new message is below the view: not seen, so the sender
    /// is not told. Seen once the end is in view.
    func testANewMessageBelowTheViewIsMarkedReadOnlyAtTheEnd() async throws {
        let p = try await Pace()
        let shell = ChatShell(demo: false, integration: p.chat)
        var asked = 0
        shell.inFront = { asked += 1; return true }
        shell.panelShown = true
        shell.open(Self.first + "|spaces/S9")
        await p.until("the opening marks") { self.marks(p).count == 1 && self.unread(p, 9) == false }
        shell.atEnd = false
        p.arrives(9, "2", minute: 30)
        await p.chat.refresh(accountId: Self.first)
        await p.chat.refreshOpen(Self.key(9))
        shell.markSeen()
        await p.until("the dwell ended") { asked == 2 }
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(marks(p).count, 1)
        XCTAssertEqual(unread(p, 9), true)
        shell.atEnd = true
        shell.markSeen()
        await p.until("marked at the end") { self.marks(p).count == 2 }
        XCTAssertEqual(unread(p, 9), false)
    }

    /// Opening marks everything, also below the "Unread" line: tried again
    /// when Google refused it, and when the messages load later.
    func testTheOpeningMarksAlsoWhatIsBelowTheView() async throws {
        for empty in [false, true] {
            let p = try await Pace()
            if empty {
                try await neverLoaded(p, 9)
                await p.chat.reload()
                p.fake.status = ["/v1/spaces/S9/messages": 500]
            }
            let fake = p.fake
            p.h.net.respond = { request, _ in
                request.httpMethod == "PATCH" ? (503, "{}", [:]) : fake.answer(request)
            }
            let shell = ChatShell(demo: false, integration: p.chat)
            var asked = 0
            shell.inFront = { asked += 1; return true }
            shell.panelShown = true
            shell.open(Self.first + "|spaces/S9")
            shell.atEnd = false
            await p.until("the dwell of the opening ended") { asked == 1 }
            if !empty { await p.until("refused") { p.chat.markWait(Self.key(9)) > 0 && self.unread(p, 9) == true } }
            let refused = marks(p).count
            XCTAssertEqual(refused, empty ? 0 : 1)
            p.fake.status = [:]
            p.h.net.respond = { request, _ in fake.answer(request) }
            p.clock.now.addTimeInterval(65)
            await p.chat.refreshOpen(Self.key(9))
            shell.markSeen()
            await p.until("marked, empty \(empty)") { self.marks(p).count == refused + 1 }
            XCTAssertEqual(unread(p, 9), false)
        }
    }

    /// The panel in front with S9 opened in it, `asked` counting the dwells
    /// that ended.
    private func openPanel(_ p: Pace, restored: Bool = false) -> (shell: ChatShell, asked: () -> Int) {
        let shell = ChatShell(demo: false, integration: p.chat)
        var asked = 0
        shell.inFront = { asked += 1; return true }
        shell.panelShown = true
        shell.open(Self.first + "|spaces/S9", restored: restored)
        return (shell, { asked })
    }

    /// Put back by an account switch, not opened: what came meanwhile may be
    /// below the view, and is read at the end only.
    func testARestoredConversationIsMarkedReadOnlyAtTheEnd() async throws {
        let p = try await Pace()
        let (shell, asked) = openPanel(p, restored: true)
        shell.atEnd = false
        await p.until("the dwell ended") { asked() == 1 }
        shell.markSeen()
        await p.until("the dwell of the panel ended") { asked() == 2 }
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(marks(p), [])
        XCTAssertEqual(unread(p, 9), true)
        shell.atEnd = true
        shell.markSeen()
        await p.until("marked at the end") { self.marks(p).count == 1 }
        XCTAssertEqual(unread(p, 9), false)
    }

    /// Opened with only the user's own messages in it: the first reply is
    /// new, not part of the opening.
    func testTheFirstReplyBelowTheViewIsNotPartOfTheOpening() async throws {
        let p = try await Pace()
        try await neverLoaded(p, 9)
        p.fake.messages["spaces/S9"] = [
            ChatSyncTests.message("S9", "1", from: "users/1", at: "2026-12-01T10:00:00Z", text: "mine")]
        await p.chat.reload()
        let (shell, asked) = openPanel(p)
        await p.until("the dwell of the opening ended") { asked() == 1 }
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(p.chat.messages[Self.first + "|spaces/S9"]?.map(\.isOwn), [true])
        let before = marks(p).count
        shell.atEnd = false
        p.arrives(9, "2", minute: 30)
        await p.chat.refresh(accountId: Self.first)
        await p.chat.refreshOpen(Self.key(9))
        XCTAssertEqual(unread(p, 9), true)
        shell.markSeen()
        await p.until("the dwell of the panel ended") { asked() == 2 }
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(marks(p).count, before)
        XCTAssertEqual(unread(p, 9), true)
    }

    /// Its row clicked again while it is open, scrolled up: the view does not
    /// move, so a newer message is still below it.
    func testOpeningTheOpenConversationAgainDoesNotMarkWhatIsBelow() async throws {
        let p = try await Pace()
        let (shell, asked) = openPanel(p)
        // A double click: the second opening is still the first one.
        shell.open(Self.first + "|spaces/S9")
        await p.until("the opening marks") { self.marks(p).count == 1 && self.unread(p, 9) == false }
        XCTAssertEqual(asked(), 1)
        shell.atEnd = false
        p.arrives(9, "2", minute: 30)
        await p.chat.refresh(accountId: Self.first)
        shell.open(Self.first + "|spaces/S9")
        await p.until("the dwell ended") { asked() == 2 }
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(p.chat.messages[Self.first + "|spaces/S9"]?.count, 2)
        XCTAssertEqual(marks(p).count, 1)
        XCTAssertEqual(unread(p, 9), true)
    }

    /// Two windows, the last one at its end: the message is below the view in
    /// the other, which may be the one in front.
    func testAMessageBelowOneOfTwoWindowsIsNotMarkedRead() async throws {
        let p = try await Pace()
        let (shell, asked) = openPanel(p)
        await p.until("the opening marks") { self.marks(p).count == 1 && self.unread(p, 9) == false }
        let cards = [ChatCard(), ChatCard()]
        let windows = cards.map { card in
            let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 9, height: 9), styleMask: .borderless,
                                  backing: .buffered, defer: true)
            card.view = window.contentView
            shell.cards.add(card)
            return window
        }
        cards[1].atEnd = true
        XCTAssertTrue(shell.atEnd)
        p.arrives(9, "2", minute: 30)
        await p.chat.refresh(accountId: Self.first)
        await p.chat.refreshOpen(Self.key(9))
        shell.markSeen()
        await p.until("the dwell ended") { asked() == 2 }
        try await Task.sleep(nanoseconds: 100_000_000)
        XCTAssertEqual(marks(p).count, 1)
        XCTAssertEqual(unread(p, 9), true)
        cards[0].atEnd = true
        shell.markSeen()
        await p.until("marked at the end") { self.marks(p).count == 2 }
        XCTAssertEqual(unread(p, 9), false)
        withExtendedLifetime(windows) {}
    }

    /// Really empty (its messages expired): opening it marks it, as before.
    /// Not when the load was paused or failed: something may be there.
    func testAnEmptyConversationIsMarkedReadOnlyAfterAGoodLoad() async throws {
        for (paused, code, marked) in [(false, 200, true), (true, 200, false), (false, 500, false)] {
            let p = try await Pace()
            p.clock.now = ISO8601DateFormatter().date(from: "2026-12-02T10:00:00Z")!
            try await neverLoaded(p, 9)
            await p.chat.reload()
            p.fake.messages["spaces/S9"] = []
            if code != 200 { p.fake.status = ["/v1/spaces/S9/messages": code] }
            if paused { await p.chat.noteFailure(ChatError.rateLimited(retryAfter: nil), accountId: Self.first) }
            XCTAssertEqual(unread(p, 9), true)
            await p.chat.open(Self.key(9))
            await p.chat.markRead(Self.key(9), automatic: true)
            XCTAssertEqual(unread(p, 9), !marked, "\(paused) \(code)")
            XCTAssertEqual(marks(p).count, marked ? 1 : 0, "\(paused) \(code)")
            XCTAssertTrue(p.chat.unsentMarks.isEmpty)
        }
    }

    /// Read further already (on the phone): what the panel shows does not
    /// move the read time back, here or on Google. A mark waiting stays.
    func testAnAutomaticMarkNeverGoesBack() async throws {
        let p = try await Pace()
        await p.chat.open(Self.key(9))
        let later = ISO8601DateFormatter().date(from: "2026-12-01T10:20:00Z")!
        try await p.h.db.write {
            try ChatStore.saveReadState($0, accountId: Self.first, space: "spaces/S9", lastRead: later)
        }
        p.chat.unsentMarks[Self.key(9)] = (nil, later)
        XCTAssertEqual(unread(p, 9), true, "not shown yet")
        await p.chat.markRead(Self.key(9), automatic: true)
        XCTAssertEqual(marks(p), [])
        XCTAssertEqual(unread(p, 9), false, "shown now")
        XCTAssertEqual(p.chat.unsentMarks[Self.key(9)]?.upTo, later)
        let read = try await p.h.db.read {
            try ChatSpaceRecord.fetchOne($0, key: ["accountId": Self.first, "name": "spaces/S9"])?.lastRead
        }
        XCTAssertEqual(read, later)
    }

    /// In the cache but not in the panel yet: the automatic mark stops at
    /// what the panel shows, the menu's goes on.
    func testAnAutomaticMarkStopsAtTheNewestMessageLoaded() async throws {
        let p = try await Pace()
        await p.chat.open(Self.key(9))
        let shown = p.chat.messages
        p.arrives(9, "2", minute: 30)
        await p.chat.refresh(accountId: Self.first)
        p.chat.messages = shown
        await p.chat.markRead(Self.key(9), automatic: true)
        XCTAssertTrue(marks(p).last?.contains("2026-12-01T10:00:00.001Z") == true, "\(marks(p))")
        XCTAssertEqual(unread(p, 9), true, "the message not shown")
        await p.chat.markRead(Self.key(9))
        XCTAssertTrue(marks(p).last?.contains("2026-12-01T10:30:00.001Z") == true, "\(marks(p))")
        XCTAssertEqual(unread(p, 9), false)
    }

    /// Disconnected or removed in the pause: nothing is sent, not even once
    /// connected again.
    func testAMarkMadeInAPauseGoesWithTheAccount() async throws {
        let p = try await markedInAPause()
        XCTAssertEqual(p.chat.unsentMarks.count, 1)
        try await p.chat.disconnect(accountId: Self.first)
        XCTAssertTrue(p.chat.unsentMarks.isEmpty)
        let connected = try await p.chat.connect(accountId: Self.first)
        XCTAssertTrue(connected)
        await p.chat.refresh(accountId: Self.first)
        XCTAssertEqual(marks(p), [])
    }

    /// Disconnected during a mark-as-read, then connected again: the read
    /// states are stored as before.
    func testDisconnectingDuringAMarkReadLeavesNoPairOpen() async throws {
        let p = try await Pace()
        p.gate.close("/v1/users/me/spaces/S9/spaceReadState", method: "PATCH")
        let mark = Task { await p.chat.markRead(Self.key(9)) }
        await p.until("the mark is on its way") { p.gate.arrived == 1 }
        await p.chat.forget(accountId: Self.first)
        p.gate.open()
        await mark.value
        let pair = p.chat.readMarks[Self.key(9)] ?? (0, 0)
        XCTAssertEqual(pair.begun, pair.ended)
        await p.chat.forget(accountId: Self.first)
        XCTAssertTrue(p.chat.readMarks.isEmpty)
    }

    /// Connected again while a round of the connection before is held, at
    /// its list or in its conversations, late enough for its own check: the
    /// account's list goes on.
    func testConnectingAgainDuringARoundLeavesTheListGoing() async throws {
        for path in ["/v1/spaces", "/v1/users/me/spaces/S8/spaceReadState"] {
            let p = try await Pace()
            final class First: @unchecked Sendable { var held = false, open = false }
            let first = First()
            p.h.net.onRequest = { request in
                guard request.url!.path == path, !first.held else { return }
                first.held = true
                let limit = Date().addingTimeInterval(5)
                while !first.open, Date() < limit { try? await Task.sleep(nanoseconds: 1_000_000) }
            }
            let round = Task { await p.chat.refresh(accountId: Self.first, checkEvery: 8) }
            await p.until("the old round is held") { first.held }
            let connected = try await p.chat.connect(accountId: Self.first)
            XCTAssertTrue(connected)
            p.clock.now.addTimeInterval(9)
            first.open = true
            await round.value
            XCTAssertFalse(p.chat.refreshing.contains(Self.first), path)
            let before = p.h.net.requests.count
            await p.chat.refresh(accountId: Self.first)
            XCTAssertEqual(p.h.net.requests.dropFirst(before).first?.url?.path, "/v1/spaces", path)
        }
    }

    // MARK: - The list's quick check (DEC-339)

    private func changes(_ p: Pace) throws -> Int { try p.h.db.write { $0.totalChangesCount } }

    /// Nothing moved: one request, nothing written, nothing redrawn. The
    /// unread conversations' read states are the whole round's.
    func testACheckWithoutChangesOnlyListsAndTheRoundReadsTheUnread() async throws {
        let p = try await Pace()
        final class Flag: @unchecked Sendable { var set = false }
        let redrawn = Flag()
        withObservationTracking({
            _ = (p.chat.spaces, p.chat.messages, p.chat.members, p.chat.failures, p.chat.grants, p.chat.polledAt)
            _ = (p.chat.connected, p.chat.needingConsent, p.chat.needingUpgrade, p.chat.refused, p.chat.avatars)
        }, onChange: { redrawn.set = true })
        let before = try changes(p)
        await p.chat.refresh(accountId: Self.first, full: false)
        XCTAssertEqual(p.sent.map(\.path), ["/v1/spaces"])
        XCTAssertEqual(try changes(p), before)
        XCTAssertFalse(redrawn.set)

        p.forget()
        await p.chat.refresh(accountId: Self.first)
        XCTAssertEqual(Set(p.sent.map(\.path)), ["/v1/spaces", "/v1/users/me/spaces/S7/spaceReadState",
                                                 "/v1/users/me/spaces/S8/spaceReadState",
                                                 "/v1/users/me/spaces/S9/spaceReadState"])
    }

    func testACheckReadsOnlyTheConversationThatMoved() async throws {
        let p = try await Pace()
        p.arrives(3, "2", minute: 10)
        // An app's DM moves too: never read, and it must not keep the checks busy.
        p.fake.spaces.append(ChatSyncTests.space("BOT", type: "DIRECT_MESSAGE", extra: #","singleUserBotDm":true"#))
        await p.chat.refresh(accountId: Self.first, full: false)
        XCTAssertEqual(p.sent.map(\.path), ["/v1/spaces", "/v1/users/me/spaces/S3/spaceReadState",
                                            "/v1/spaces/S3/messages"])
        XCTAssertEqual(p.chat.spaces.first { $0.key == Self.key(3) }?.unread, true)
        p.forget()
        await p.chat.refresh(accountId: Self.first, full: false)
        XCTAssertEqual(p.sent.map(\.path), ["/v1/spaces"], "read once")
        XCTAssertEqual(p.chat.behind[Self.first], [], "nothing left to read")
    }

    /// Many conversations moved at once: 20 a check, the newest first, and
    /// none is lost.
    func testACheckReadsAtMostTwentyConversations() async throws {
        let p = try await Pace()
        for i in 10..<35 {
            p.fake.spaces.append(ChatSyncTests.space("S\(i)", name: "Space \(i)",
                                                     active: "2026-12-01T10:\(i):00Z"))
            p.fake.messages["spaces/S\(i)"] = [Pace.message(i, "1", minute: i)]
        }
        func read() -> Set<String> { Set(p.sent.map(\.path).filter { $0.hasSuffix("/messages") }) }
        await p.chat.refresh(accountId: Self.first, full: false)
        XCTAssertEqual(read(), Set((15..<35).map { "/v1/spaces/S\($0)/messages" }))
        p.forget()
        await p.chat.refresh(accountId: Self.first, full: false)
        XCTAssertEqual(read(), Set((10..<15).map { "/v1/spaces/S\($0)/messages" }))
        XCTAssertEqual(p.chat.behind[Self.first], [])
    }

    /// Renamed or left without a new message: shown by the check.
    func testACheckShowsAConversationRenamedOrLeft() async throws {
        let p = try await Pace()
        p.fake.spaces[3] = ChatSyncTests.space("S3", name: "New name")
        p.fake.spaces.remove(at: 5)
        await p.chat.refresh(accountId: Self.first, full: false)
        XCTAssertEqual(p.sent.map(\.path), ["/v1/spaces"])
        XCTAssertEqual(p.chat.spaces.first { $0.key == Self.key(3) }?.displayName, "New name")
        XCTAssertNil(p.chat.spaces.first { $0.key == Self.key(5) })
    }

    /// The list's times come with microseconds, the cache keeps
    /// milliseconds: the same time is never news.
    func testAnUnchangedTimeWithMicrosecondsIsNotNews() async throws {
        let p = try await Pace()
        try await p.h.db.write { db in
            let spaces = (0..<1000).map { ms in
                GChatSpace(name: "spaces/T\(ms)", spaceType: "SPACE", singleUserBotDm: nil,
                           lastActiveTime: String(format: "2026-12-01T10:00:00.%03d457Z", ms), displayName: "T")
            }
            XCTAssertEqual(try ChatStore.saveSpaces(db, accountId: Self.first, spaces: spaces).count, 1000)
            let before = db.totalChangesCount
            XCTAssertEqual(try ChatStore.saveSpaces(db, accountId: Self.first, spaces: spaces), [])
            XCTAssertEqual(db.totalChangesCount, before, "and nothing is written")
        }
    }

    /// The panel on screen: a list every 8 s (±10 %), whatever app is
    /// frontmost; Low Power: every 30 s; not on screen: as mail, no check.
    func testTheListsPaceFollowsWhatCanBeSeen() async throws {
        for (shown, active, low, range) in [(true, true, false, 12...21), (true, false, false, 12...21),
                                            (true, true, true, 4...6), (false, true, false, 2...3),
                                            (false, false, false, 1...1)] {
            let p = try await Pace()
            p.context.accountIds = [Self.first]
            (p.context.panelShown, p.context.appActive, p.context.lowPower) = (shown, active, low)
            p.start()
            await p.run(120)
            await p.stop()
            let lists = p.times("/v1/spaces")
            XCTAssertTrue(range.contains(lists.count), "\(lists.count) in 2 minutes: \(shown) \(active) \(low)")
            if shown, !low { XCTAssertTrue(gaps(lists).allSatisfy { $0 <= 8.8 }, "\(gaps(lists))") }
            let unread = p.times("/v1/users/me/spaces/S9/spaceReadState").count
            XCTAssertTrue((shown && !low ? 3...6 : 1...3).contains(unread), "the whole round keeps its pace: \(unread)")
        }
    }

    /// Hidden for a while, then in view again: checked at once.
    func testAPanelShownAgainIsCheckedAtOnce() async throws {
        let p = try await Pace()
        p.context.panelShown = false
        p.context.appActive = false
        p.start()
        await p.run(60)
        p.forget()
        p.context.panelShown = true
        await p.run(0.5)
        await p.stop()
        XCTAssertEqual(p.times("/v1/spaces").count, 2, "one for each account")
    }

    /// A check due while a whole round runs waits for it: one list at a time
    /// per account, and what moved meanwhile is read by the next check. The
    /// accounts are read side by side.
    func testACheckNeverOverlapsAWholeRound() async throws {
        let p = try await Pace()
        p.clock.roundsTakeTime = true
        p.context.openSpace = Self.key(0)
        let slow = "/v1/users/me/spaces/S9/spaceReadState"
        p.gate.close(slow)
        p.start()
        p.clock.end = p.clock.now.addingTimeInterval(60)
        await p.until("both accounts are at S9, a minute goes by") {
            p.gate.arrived == 2 && p.times("/v1/spaces/S0/messages").count >= 20
        }
        XCTAssertEqual(p.times("/v1/spaces").count, 2)
        p.arrives(4, "2", minute: 10)
        await p.chat.refresh(accountId: Self.first, full: false)
        XCTAssertEqual(p.times("/v1/spaces").count, 2, "the account is being listed")
        p.clock.roundsTakeTime = false
        p.gate.open()
        await p.run(11)
        await p.stop()
        XCTAssertEqual(try p.names(4), ["1", "2"])
        XCTAssertEqual(try p.names(4, account: Self.second), ["1", "2"])
        XCTAssertEqual(p.times("/v1/spaces/S4/messages").count, 2, "once for each account")
    }

    /// The next check is counted from the start of the round before it: 6 s
    /// of round are not added to the wait.
    func testARoundsLengthDoesNotDelayTheNextCheck() async throws {
        let p = try await Pace()
        p.context.accountIds = [Self.first]
        p.context.openSpace = Self.key(0)
        p.clock.roundsTakeTime = true
        p.gate.close("/v1/users/me/spaces/S9/spaceReadState")
        p.start()
        p.clock.end = p.clock.now.addingTimeInterval(6)
        await p.until("6 s of round went by") { p.times("/v1/spaces/S0/messages").count == 3 }
        p.clock.roundsTakeTime = false
        p.gate.open()
        await p.run(4)
        await p.stop()
        XCTAssertEqual(p.times("/v1/spaces").count, 2)
        // 9: the test's clock jumps by the 3 s of the open conversation. From the end it would be 13 at least.
        XCTAssertTrue(gaps(p.times("/v1/spaces")).allSatisfy { (7.2...9).contains($0) }, "\(gaps(p.times("/v1/spaces")))")
    }

    /// A round longer than the check's pace, one second a request: it lists
    /// again by itself and reads what moved before going on.
    func testALongRoundChecksTheListByItself() async throws {
        let p = try await Pace()
        for i in 10..<35 { p.fake.spaces.append(ChatSyncTests.space("S\(i)", name: "Space \(i)")) }
        await p.chat.refresh(accountId: Self.first)
        XCTAssertEqual(p.chat.spaces.filter { $0.accountId == Self.first && $0.unread }.count, 28)
        p.forget()
        let clock = p.clock, fake = p.fake, news = Pace.message(2, "2", minute: 40)
        let moved = ChatSyncTests.space("S2", name: "Space 2", active: "2026-12-01T10:40:00Z")
        p.h.net.onRequest = { [weak p] request in await p?.slow(request) }
        p.h.net.respond = { request, index in
            // Written right after the round's own list.
            defer {
                if request.url!.path == "/v1/spaces", fake.spaces[2] != moved {
                    fake.messages["spaces/S2"]?.insert(news, at: 0)
                    fake.spaces[2] = moved
                }
            }
            return fake.answer(request)
        }
        let start = clock.now
        await p.chat.refresh(accountId: Self.first, checkEvery: 8)
        let lists = p.times("/v1/spaces").map { $0.timeIntervalSince(start) }
        XCTAssertEqual(lists.first, 0)
        XCTAssertGreaterThan(lists.count, 3)
        XCTAssertEqual(Set(gaps(p.times("/v1/spaces"))), [8], "\(lists)")
        let read = try XCTUnwrap(p.times("/v1/spaces/S2/messages").first).timeIntervalSince(start)
        XCTAssertLessThanOrEqual(read, 11, "before the rest of the round")
        XCTAssertEqual(p.times("/v1/spaces/S2/messages").count, 1)
        XCTAssertEqual(try p.names(2), ["1", "2"])
        XCTAssertFalse(p.chat.refreshing.contains(Self.first))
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
        XCTAssertTrue(text.contains("list rounds n=") && text.contains("list checks n="), text)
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

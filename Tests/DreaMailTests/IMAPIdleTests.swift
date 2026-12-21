import XCTest

/// A scripted IMAP server: answers each command line with what `respond`
/// gives, holds a read until it has bytes, and ends it on `close`.
private final class FakeIMAPServer: SMTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private let respond: (String) -> String?
    private var lines: [String] = []
    private var inbound = Data()
    private var outbound: Data
    private var waiter: CheckedContinuation<Data, Error>?
    private var isClosed = false
    private var closesAfterIdling = false

    func close(afterIdling: Bool) { lock.withLock { closesAfterIdling = afterIdling } }

    init(greeting: String = "* OK Gimap ready\r\n", respond: @escaping (String) -> String?) {
        self.respond = respond
        outbound = Data(greeting.utf8)
    }

    /// The standard dialogue: sign-in accepted, Inbox examined, IDLE accepted.
    static func idling(authOK: Bool = true) -> FakeIMAPServer {
        FakeIMAPServer { line in
            if line.hasPrefix("a1 AUTHENTICATE") {
                return authOK ? "a1 OK Success\r\n" : "+ eyJzdGF0dXMiOiI0MDAifQ==\r\n"
            }
            if line.isEmpty { return "a1 NO [AUTHENTICATIONFAILED] Invalid credentials\r\n" }
            if line == "a2 EXAMINE INBOX" { return "* 12 EXISTS\r\n* 0 RECENT\r\na2 OK [READ-ONLY] done\r\n" }
            if line.hasSuffix(" IDLE") { return "+ idling\r\n" }
            return nil
        }
    }

    var commands: [String] { lock.withLock { lines } }
    var closed: Bool { lock.withLock { isClosed } }

    func push(_ text: String) {
        lock.withLock { outbound.append(Data(text.utf8)) }
        deliver()
    }

    func send(_ data: Data, timeout: Duration) async throws {
        try lock.withLock {
            guard !isClosed else { throw URLError(.networkConnectionLost) }
            inbound.append(data)
            while let end = inbound.range(of: Data("\r\n".utf8)) {
                let line = String(decoding: inbound.subdata(in: inbound.startIndex..<end.lowerBound), as: UTF8.self)
                inbound.removeSubrange(inbound.startIndex..<end.upperBound)
                lines.append(line)
                if let reply = respond(line) { outbound.append(Data(reply.utf8)) }
                if closesAfterIdling, line.hasSuffix(" IDLE") { isClosed = true }
            }
        }
        deliver()
    }

    func receive(maxLength: Int, timeout: Duration) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            lock.withLock { waiter = continuation }
            deliver()
        }
    }

    func close() {
        lock.withLock { isClosed = true }
        deliver()
    }

    private func deliver() {
        let (waiter, data): (CheckedContinuation<Data, Error>?, Data?) = lock.withLock {
            guard let waiter else { return (nil, nil) }
            if !outbound.isEmpty {
                let chunk = outbound
                outbound = Data()
                self.waiter = nil
                return (waiter, chunk)
            }
            if isClosed {
                self.waiter = nil
                return (waiter, Data())
            }
            return (nil, nil)
        }
        if let waiter, let data { waiter.resume(returning: data) }
    }
}

final class IMAPResponseReaderTests: XCTestCase {
    private func feed(_ chunks: String...) throws -> [IMAPResponse] {
        var reader = IMAPResponseReader()
        return try chunks.flatMap { try reader.feed(Data($0.utf8)) }
    }

    func testResponsesIDLENeeds() throws {
        XCTAssertEqual(try feed("* OK Gimap ready\r\n"), [.ok])
        XCTAssertEqual(try feed("a1 OK Success\r\na2 NO nope\r\na3 BAD what\r\n"),
                       [.tagged("a1", .ok), .tagged("a2", .no), .tagged("a3", .bad)])
        XCTAssertEqual(try feed("+ idling\r\n"), [.continuation])
        XCTAssertEqual(try feed("* 13 EXISTS\r\n* 4 EXPUNGE\r\n* 2 FETCH (FLAGS (\\Seen))\r\n"),
                       [.mailboxChanged(newMail: true), .mailboxChanged(newMail: false),
                        .mailboxChanged(newMail: false)])
        XCTAssertEqual(try feed("* BYE see you\r\n"), [.bye])
        XCTAssertEqual(try feed("* 0 RECENT\r\n* FLAGS (\\Seen)\r\n\r\n"), [.other, .other, .other])
        // Keywords are case-insensitive; a count must be digits.
        XCTAssertEqual(try feed("* 3 exists\r\n* x EXISTS\r\n"), [.mailboxChanged(newMail: true), .other])
    }

    func testSplitReads() throws {
        XCTAssertEqual(try feed("* 1", "3 EXI", "STS\r", "\n+ id", "ling\r\n"), [.mailboxChanged(newMail: true), .continuation])
        XCTAssertEqual(try feed("a1 O", "K\r\n"), [.tagged("a1", .ok)])
    }

    func testOverlongLineFails() {
        let long = String(repeating: "x", count: IMAPResponseReader.maxLineBytes + 1)
        // Without its end yet: the buffer itself is bounded.
        XCTAssertThrowsError(try feed("* OK " + long))
        XCTAssertThrowsError(try feed("* OK " + long + "\r\n"))
    }

    func testLiteralIsSkippedNotAllocated() throws {
        // The literal holds a CRLF and a fake tagged line: neither counts.
        XCTAssertEqual(try feed("* 2 FETCH (BODY[] {14}\r\n", "a9 OK x\r\n", "abc", "de)\r\n* 3 EXISTS\r\n"),
                       [.mailboxChanged(newMail: false), .mailboxChanged(newMail: true)])
        // A huge length is only a count: what follows is skipped as it comes.
        var reader = IMAPResponseReader()
        XCTAssertEqual(try reader.feed(Data("* 2 FETCH (X {999999999}\r\n".utf8)), [])
        XCTAssertEqual(try reader.feed(Data(repeating: 0x41, count: 4096)), [])
        XCTAssertThrowsError(try feed("* 2 FETCH (X {1234567890}\r\n"))
    }
}

@MainActor
final class IMAPIdleSessionTests: XCTestCase {
    func testSignsInExaminesAndIdles() async throws {
        let server = FakeIMAPServer.idling()
        var idling = 0
        var changes = 0
        let run = Task {
            try await IMAPIdle.run(over: server, user: "user@example.com", accessToken: "tok",
                                   reidleAfter: .seconds(3600),
                                   onIdling: { idling += 1 }, onChange: { _ in changes += 1 })
        }
        try await waitUntil { idling == 1 }
        // The EXISTS of EXAMINE is not a change.
        XCTAssertEqual(changes, 0)
        server.push("* 13 EXISTS\r\n* 3 EXPUNGE\r\n")
        try await waitUntil { changes == 2 }
        server.push("* 13 FETCH (FLAGS ())\r\n")
        try await waitUntil { changes == 3 }
        server.push("* BYE closing\r\n")
        do { try await run.value; XCTFail("BYE must end the run") } catch {
            XCTAssertEqual(error as? IMAPIdleError, .closed)
        }
        XCTAssertEqual(server.commands, [
            "a1 AUTHENTICATE XOAUTH2 " + GmailSMTP.xoauth2(user: "user@example.com", accessToken: "tok"),
            "a2 EXAMINE INBOX", "a3 IDLE"])
    }

    func testReissuesIDLEAfterDONE() async throws {
        var idles = 0
        let server = FakeIMAPServer { line in
            if line.hasPrefix("a1 ") { return "a1 OK\r\n" }
            if line.hasPrefix("a2 ") { return "a2 OK\r\n" }
            if line == "a3 IDLE" { return "+ idling\r\n" }
            if line == "DONE" { return "a3 OK IDLE terminated\r\n" }
            if line == "a4 IDLE" { return "+ idling\r\n* BYE\r\n" }
            return nil
        }
        var idling = 0
        do {
            try await IMAPIdle.run(over: server, user: "u@example.com", accessToken: "t",
                                   reidleAfter: .seconds(25 * 60),
                                   sleep: { duration in
                                       XCTAssertEqual(duration, .seconds(25 * 60))
                                       idles += 1
                                       // The second IDLE waits for the BYE.
                                       if idles > 1 { try await Task.sleep(for: .seconds(60)) }
                                   },
                                   onIdling: { idling += 1 }, onChange: { _ in })
            XCTFail("BYE must end the run")
        } catch {
            XCTAssertEqual(error as? IMAPIdleError, .closed)
        }
        XCTAssertEqual(Array(server.commands.dropFirst(2)), ["a3 IDLE", "DONE", "a4 IDLE"])
        XCTAssertEqual(idling, 1, "one sync per connection, not per IDLE")
    }

    func testRefusedTokenAnswersTheChallengeAndFails() async {
        let server = FakeIMAPServer.idling(authOK: false)
        do {
            try await IMAPIdle.run(over: server, user: "u@example.com", accessToken: "t",
                                   onIdling: {}, onChange: { _ in })
            XCTFail("expected a failure")
        } catch {
            XCTAssertEqual(error as? IMAPIdleError, .authenticationFailed)
        }
        XCTAssertEqual(server.commands.last, "")
    }

    func testGreetingMustBeOK() async {
        let server = FakeIMAPServer(greeting: "* BYE busy\r\n") { _ in nil }
        do {
            try await IMAPIdle.run(over: server, user: "u", accessToken: "t", onIdling: {}, onChange: { _ in })
            XCTFail("expected a failure")
        } catch {
            XCTAssertEqual(error as? IMAPIdleError, .closed)
        }
        XCTAssertEqual(server.commands, [], "no token goes to a server that said BYE")
    }

    func testBackoffDoublesToACap() {
        XCTAssertEqual((1...10).map { IMAPIdle.backoff(failures: $0) },
                       [2, 4, 8, 16, 32, 64, 128, 256, 300, 300].map { .seconds($0) })
    }
}

@MainActor
final class IMAPIdleCenterTests: XCTestCase {
    private var servers: [FakeIMAPServer] = []
    private var syncs: [String] = []
    private var pauses: [Duration] = []
    private var connectFailures = 0
    private var tokenError: Error?
    /// Each new server: the standard one unless set.
    private var makeServer: () -> FakeIMAPServer = { FakeIMAPServer.idling() }
    /// Syncs wait here until released, when set.
    private var holdSyncs = false
    private var held: [CheckedContinuation<Void, Never>] = []

    private func makeCenter(debounce: Duration = .milliseconds(50),
                            quietDebounce: Duration = .milliseconds(400),
                            stableAfter: Duration = .seconds(60)) -> IMAPIdleCenter {
        IMAPIdleCenter(environment: .init(
            accessToken: { [unowned self] _ in
                if let tokenError { throw tokenError }
                return "token"
            },
            connect: { [unowned self] in
                if connectFailures > 0 {
                    connectFailures -= 1
                    throw URLError(.notConnectedToInternet)
                }
                let server = makeServer()
                servers.append(server)
                return server
            },
            sync: { [unowned self] in
                syncs.append($0)
                if holdSyncs { await withCheckedContinuation { self.held.append($0) } }
            },
            pause: { [unowned self] in
                pauses.append($0)
                // Debounce waits as given (milliseconds here); backoffs scaled down.
                try await Task.sleep(for: $0 < .seconds(1) ? $0 : $0 / 200)
            },
            reidleAfter: .seconds(3600), debounce: debounce, quietDebounce: quietDebounce,
            stableAfter: stableAfter))
    }

    func testOneSyncAfterConnectingThenOnePerBurst() async throws {
        let center = makeCenter()
        center.update(accounts: ["a@example.com"])
        try await waitUntil { self.syncs == ["a@example.com"] }
        // Three nudges in one read: one sync, soon, for the new mail.
        servers[0].push("* 13 EXISTS\r\n* 13 FETCH (FLAGS ())\r\n* 12 EXPUNGE\r\n")
        try await waitUntil { self.syncs.count == 2 }
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(syncs.count, 2)
        XCTAssertEqual(center.running, ["a@example.com"])
        _ = center.stopAll()
    }

    func testBacksOffThenSyncsOnceAfterReconnecting() async throws {
        connectFailures = 3
        let center = makeCenter(stableAfter: .milliseconds(100))
        center.update(accounts: ["a@example.com"])
        try await waitUntil { self.syncs.count == 1 }
        // The debounce waits are recorded too.
        var backoffs: [Duration] { pauses.filter { $0 >= .seconds(1) } }
        XCTAssertEqual(backoffs, [.seconds(2), .seconds(4), .seconds(8)])
        // A connection that worked a while, then dropped: reconnect,
        // backoff reset, one more sync.
        try await Task.sleep(for: .milliseconds(150))
        servers[0].close()
        try await waitUntil { self.servers.count == 2 && self.syncs.count == 2 }
        XCTAssertEqual(backoffs, [.seconds(2), .seconds(4), .seconds(8), .seconds(2)])
        _ = center.stopAll()
    }

    func testFlagChangesWaitUntilQuietNewMailDoesNot() async throws {
        let center = makeCenter()
        center.update(accounts: ["a@example.com"])
        try await waitUntil { self.syncs.count == 1 }
        // Archive and read actions: nothing until they have been quiet.
        for _ in 0..<3 {
            servers[0].push("* 4 FETCH (FLAGS (\\Seen))\r\n* 5 EXPUNGE\r\n")
            try await Task.sleep(for: .milliseconds(150))
        }
        XCTAssertEqual(syncs.count, 1)
        try await waitUntil { self.syncs.count == 2 }
        // New mail while a flag change waits: synced soon.
        servers[0].push("* 6 FETCH (FLAGS ())\r\n")
        try await Task.sleep(for: .milliseconds(20))
        servers[0].push("* 7 EXISTS\r\n")
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(syncs.count, 3)
        _ = center.stopAll()
    }

    func testAServerThatDropsIDLEAtOnceBacksOffFurther() async throws {
        makeServer = {
            let server = FakeIMAPServer.idling()
            server.close(afterIdling: true)
            return server
        }
        let center = makeCenter()
        center.update(accounts: ["a@example.com"])
        try await waitUntil { self.pauses.filter { $0 >= .seconds(1) }.count >= 4 }
        XCTAssertEqual(Array(pauses.filter { $0 >= .seconds(1) }.prefix(4)),
                       [.seconds(2), .seconds(4), .seconds(8), .seconds(16)])
        _ = center.stopAll()
    }

    func testARunningSyncStaysTrackedAcrossStopAndRestart() async throws {
        holdSyncs = true
        let center = makeCenter()
        center.update(accounts: ["a@example.com"])
        try await waitUntil { self.held.count == 1 }
        // Stopped and connected again while that sync runs.
        center.update(accounts: [])
        center.update(accounts: ["a@example.com"])
        try await waitUntil { self.servers.count == 2 }
        // The first sync ends; the reconnect's sync follows it, still tracked.
        held.removeFirst().resume()
        try await waitUntil { self.held.count == 1 }
        let tracked = center.stopAll()
        XCTAssertEqual(tracked.count, 1, "quit waits for the sync still running")
        held.removeFirst().resume()
        for task in tracked { await task.value }
        XCTAssertEqual(syncs.count, 2)
    }

    func testStopsWhenTheAccountGoes() async throws {
        let center = makeCenter()
        center.update(accounts: ["a@example.com", "b@example.com"])
        try await waitUntil { self.syncs.count == 2 }
        center.update(accounts: ["b@example.com"])
        XCTAssertEqual(center.running, ["b@example.com"])
        // Its socket closes; the other stays.
        try await waitUntil { self.servers.filter(\.closed).count == 1 }
        try await Task.sleep(for: .milliseconds(150))
        XCTAssertEqual(servers.filter(\.closed).count, 1)
        XCTAssertEqual(syncs.count, 2)
        _ = center.stopAll()
        try await waitUntil { self.servers.allSatisfy(\.closed) }
        XCTAssertEqual(center.running, [])
    }

    func testRevokedGrantStopsWithoutLooping() async throws {
        tokenError = SMTPSendPermissionError.notGranted
        let center = makeCenter()
        center.update(accounts: ["a@example.com"])
        try await waitUntil { center.running.isEmpty }
        XCTAssertTrue(servers.isEmpty)
        XCTAssertTrue(pauses.isEmpty)
        XCTAssertEqual(center.revoked, ["a@example.com"])
    }

    func testRefusedSignInRetriesOnceThenStops() async throws {
        var connects = 0
        let center = IMAPIdleCenter(environment: .init(
            accessToken: { _ in "token" },
            connect: { connects += 1; return FakeIMAPServer.idling(authOK: false) },
            sync: { _ in XCTFail("no sync") },
            pause: { _ in XCTFail("no backoff") }))
        center.update(accounts: ["a@example.com"])
        try await waitUntil { center.refused.contains("a@example.com") }
        XCTAssertEqual(connects, 2)
        XCTAssertEqual(center.running, [])
        // Still wanted: not started again until retried.
        center.update(accounts: ["a@example.com"])
        XCTAssertEqual(center.running, [])
        center.retry("a@example.com")
        center.update(accounts: ["a@example.com"])
        XCTAssertEqual(center.running, ["a@example.com"])
        _ = center.stopAll()
    }
}

final class FullMailGrantTests: XCTestCase {
    private var defaults: UserDefaults!
    private var granted = true
    private var forgotten: [String] = []
    private let id = "a@example.com"

    override func setUp() {
        defaults = UserDefaults(suiteName: "FullMailGrantTests-\(UUID())")
        granted = true
        forgotten = []
    }

    private func isGranted(_: String) -> Bool { granted }
    private func forget(_ key: String) { forgotten.append(key) }

    func testNoListMeansNoUseEvenWithAToken() {
        XCTAssertEqual(FullMailGrant.uses(accountId: id, defaults: defaults), [])
        XCTAssertFalse(FullMailGrant.isOn(.openPGPSending, accountId: id, defaults: defaults, isGranted: isGranted))
        XCTAssertFalse(FullMailGrant.isOn(.instantMail, accountId: id, defaults: defaults, isGranted: isGranted))
    }

    func testANewGrantForInstantMailGoesWhenItIsTurnedOff() {
        FullMailGrant.add(.instantMail, accountId: id, defaults: defaults)
        FullMailGrant.release(.instantMail, accountId: id, defaults: defaults, forget: forget)
        XCTAssertEqual(forgotten, [SMTPSendAuthorization.keychainKey(accountId: id)])
    }

    func testANewGrantForSigningDoesNotTurnOnInstantMail() {
        FullMailGrant.add(.openPGPSending, accountId: id, defaults: defaults)
        XCTAssertEqual(FullMailGrant.uses(accountId: id, defaults: defaults), [.openPGPSending])
    }

    func testMigrationGivesAnOldTokenSigningOnly() {
        let key = SMTPSendAuthorization.keychainKey(accountId: id)
        FullMailGrant.migrate(accountIds: [id, "b@example.com"], defaults: defaults,
                              read: { $0 == key ? .value("r") : .notFound })
        XCTAssertEqual(FullMailGrant.uses(accountId: id, defaults: defaults), [.openPGPSending])
        XCTAssertNil(defaults.object(forKey: FullMailGrant.defaultsKey(accountId: "b@example.com")))
        // Done: a later launch reads nothing and writes nothing.
        FullMailGrant.migrate(accountIds: ["b@example.com"], defaults: defaults, read: { _ in
            XCTFail("read after the migration was done")
            return .value("r")
        })
        XCTAssertNil(defaults.object(forKey: FullMailGrant.defaultsKey(accountId: "b@example.com")))
    }

    func testAnUnreadableKeychainMigratesNothingAndTriesAgain() {
        FullMailGrant.migrate(accountIds: [id], defaults: defaults, read: { _ in .unavailable(-25308) })
        XCTAssertNil(defaults.object(forKey: FullMailGrant.defaultsKey(accountId: id)))
        XCTAssertFalse(defaults.bool(forKey: FullMailGrant.migratedKey))
        FullMailGrant.migrate(accountIds: [id], defaults: defaults, read: { _ in .value("r") })
        XCTAssertEqual(FullMailGrant.uses(accountId: id, defaults: defaults), [.openPGPSending])
    }

    func testWithdrawnForgetsTheTokenAndTurnsInstantMailOff() {
        FullMailGrant.add(.openPGPSending, accountId: id, defaults: defaults)
        FullMailGrant.add(.instantMail, accountId: id, defaults: defaults)
        FullMailGrant.withdrawn(accountId: id, defaults: defaults, forget: forget)
        XCTAssertEqual(forgotten, [SMTPSendAuthorization.keychainKey(accountId: id)])
        XCTAssertEqual(FullMailGrant.uses(accountId: id, defaults: defaults), [.openPGPSending])
    }

    func testTheTokenGoesOnlyWithTheLastUse() {
        FullMailGrant.add(.openPGPSending, accountId: id, defaults: defaults)
        FullMailGrant.add(.instantMail, accountId: id, defaults: defaults)
        FullMailGrant.release(.openPGPSending, accountId: id, defaults: defaults, forget: forget)
        XCTAssertEqual(forgotten, [], "instant new mail still uses it")
        XCTAssertFalse(FullMailGrant.isOn(.openPGPSending, accountId: id, defaults: defaults, isGranted: isGranted))
        XCTAssertTrue(FullMailGrant.isOn(.instantMail, accountId: id, defaults: defaults, isGranted: isGranted))
        FullMailGrant.release(.instantMail, accountId: id, defaults: defaults, forget: forget)
        XCTAssertEqual(forgotten, [SMTPSendAuthorization.keychainKey(accountId: id)])
    }

    func testAWithdrawnTokenShowsForEachUseItHad() {
        FullMailGrant.add(.instantMail, accountId: id, defaults: defaults)
        granted = false
        XCTAssertTrue(FullMailGrant.isRevoked(.instantMail, accountId: id, defaults: defaults, isGranted: isGranted))
        XCTAssertFalse(FullMailGrant.isRevoked(.openPGPSending, accountId: id, defaults: defaults, isGranted: isGranted))
    }

    /// A browser consent the test ends: it saves a token or fails.
    private final class Consent: @unchecked Sendable {
        let lock = NSLock()
        var opened = 0
        var saved = false
        var waiting: [CheckedContinuation<Bool, Never>] = []

        var steps: SMTPSendAuthorization.Steps {
            SMTPSendAuthorization.Steps(
                authorize: { _, _ in
                    let ok = await withCheckedContinuation { continuation in
                        self.lock.withLock {
                            self.opened += 1
                            self.waiting.append(continuation)
                        }
                    }
                    guard ok else { throw SMTPSendPermissionError.notGranted }
                    return .init(refreshToken: "r", accessToken: "a", grantedScopes: SMTPSendAuthorization.scope)
                },
                signedInEmail: { _ in "a@example.com" },
                saveRefreshToken: { _, _ in self.lock.withLock { self.saved = true } })
        }

        func end(granting ok: Bool) {
            let next = lock.withLock { waiting.isEmpty ? nil : waiting.removeFirst() }
            next?.resume(returning: ok)
        }
    }

    @MainActor
    func testOverlappingConsentsShareOneBrowserTab() async throws {
        let consent = Consent()
        let first = Task { @MainActor in
            try await FullMailGrant.allow(.openPGPSending, accountId: self.id, steps: consent.steps,
                                          defaults: self.defaults, isGranted: { _ in consent.lock.withLock { consent.saved } },
                                          forget: self.forget)
        }
        let second = Task { @MainActor in
            try await FullMailGrant.allow(.instantMail, accountId: self.id, steps: consent.steps,
                                          defaults: self.defaults, isGranted: { _ in consent.lock.withLock { consent.saved } },
                                          forget: self.forget)
        }
        while consent.lock.withLock({ consent.waiting.isEmpty }) { try await Task.sleep(for: .milliseconds(10)) }
        try await Task.sleep(for: .milliseconds(50))
        consent.end(granting: true)
        try await first.value
        try await second.value
        XCTAssertEqual(consent.opened, 1)
        XCTAssertTrue(consent.saved)
        XCTAssertEqual(FullMailGrant.uses(accountId: id, defaults: defaults), [.openPGPSending, .instantMail])
        XCTAssertEqual(forgotten, [])
        XCTAssertNil(defaults.stringArray(forKey: FullMailGrant.pendingKey(accountId: id)).flatMap { $0.isEmpty ? nil : $0 })
    }

    @MainActor
    func testAFailedConsentKeepsAUseWhoseTokenCameMeanwhile() async throws {
        // The first consent fails, but by then another one saved a token
        // (granted flips): the use stays and the token is not deleted.
        let consent = Consent()
        var tokenThere = false
        let first = Task { @MainActor in
            try await FullMailGrant.allow(.instantMail, accountId: self.id, steps: consent.steps,
                                          defaults: self.defaults, isGranted: { _ in tokenThere },
                                          forget: self.forget)
        }
        while consent.lock.withLock({ consent.waiting.isEmpty }) { try await Task.sleep(for: .milliseconds(10)) }
        tokenThere = true
        consent.end(granting: false)
        do { try await first.value; XCTFail("refused") } catch {}
        XCTAssertEqual(FullMailGrant.uses(accountId: id, defaults: defaults), [.instantMail])
        XCTAssertEqual(forgotten, [])
    }

    @MainActor
    func testAFailedConsentTakesItsUseBack() async throws {
        let consent = Consent()
        let first = Task { @MainActor in
            try await FullMailGrant.allow(.instantMail, accountId: self.id, steps: consent.steps,
                                          defaults: self.defaults, isGranted: { _ in false }, forget: self.forget)
        }
        while consent.lock.withLock({ consent.waiting.isEmpty }) { try await Task.sleep(for: .milliseconds(10)) }
        consent.end(granting: false)
        do { try await first.value; XCTFail("refused") } catch {}
        XCTAssertEqual(FullMailGrant.uses(accountId: id, defaults: defaults), [])
    }

    func testAnAbandonedConsentsUseGoesAtLaunch() {
        FullMailGrant.add(.instantMail, accountId: id, defaults: defaults)
        defaults.set(["instantMail"], forKey: FullMailGrant.pendingKey(accountId: id))
        // Keychain unreadable: kept for the next launch.
        FullMailGrant.dropAbandoned(accountIds: [id], defaults: defaults, read: { _ in .unavailable(-25308) })
        XCTAssertEqual(FullMailGrant.uses(accountId: id, defaults: defaults), [.instantMail])
        FullMailGrant.dropAbandoned(accountIds: [id], defaults: defaults, read: { _ in .notFound })
        XCTAssertEqual(FullMailGrant.uses(accountId: id, defaults: defaults), [])
        XCTAssertNil(defaults.object(forKey: FullMailGrant.pendingKey(accountId: id)))
    }

    func testAConsentEndingDuringARemovalTouchesNothing() {
        FullMailGrant.add(.instantMail, accountId: id, defaults: defaults)
        defaults.set(["x"], forKey: ExternalSenders.defaultsKey(accountId: id))
        AccountLifecycle.markRemovalPending(id, defaults: defaults)
        FullMailGrant.forgetAfterRemoval(accountId: id, defaults: defaults, forget: forget)
        XCTAssertEqual(forgotten, [])
        XCTAssertEqual(FullMailGrant.uses(accountId: id, defaults: defaults), [.instantMail])
        XCTAssertNotNil(defaults.object(forKey: ExternalSenders.defaultsKey(accountId: id)))
    }

    func testAConsentEndingAfterTheRemovalDeletesOnlyWhatItSaved() {
        FullMailGrant.add(.instantMail, accountId: id, defaults: defaults)
        defaults.set(["instantMail"], forKey: FullMailGrant.pendingKey(accountId: id))
        defaults.set(["x"], forKey: ExternalSenders.defaultsKey(accountId: id))
        defaults.set(30, forKey: "syncWindowDays.\(id)")
        FullMailGrant.forgetAfterRemoval(accountId: id, defaults: defaults, forget: forget)
        XCTAssertEqual(forgotten, [SMTPSendAuthorization.keychainKey(accountId: id)])
        XCTAssertNil(defaults.object(forKey: FullMailGrant.defaultsKey(accountId: id)))
        XCTAssertNil(defaults.object(forKey: FullMailGrant.pendingKey(accountId: id)))
        XCTAssertNotNil(defaults.object(forKey: ExternalSenders.defaultsKey(accountId: id)))
        XCTAssertEqual(defaults.integer(forKey: "syncWindowDays.\(id)"), 30)
    }

    func testForgetAllDeletesTheGrantWhateverIsPending() {
        FullMailGrant.add(.openPGPSending, accountId: id, defaults: defaults)
        defaults.set(["instantMail"], forKey: FullMailGrant.pendingKey(accountId: id))
        defaults.set(["x"], forKey: ExternalSenders.defaultsKey(accountId: id))
        AccountLifecycle.markRemovalPending(id, defaults: defaults)
        FullMailGrant.forgetAll(accountId: id, defaults: defaults, forget: forget)
        XCTAssertEqual(forgotten, [SMTPSendAuthorization.keychainKey(accountId: id)])
        XCTAssertNil(defaults.object(forKey: FullMailGrant.defaultsKey(accountId: id)))
        XCTAssertNil(defaults.object(forKey: FullMailGrant.pendingKey(accountId: id)))
        XCTAssertNotNil(defaults.object(forKey: ExternalSenders.defaultsKey(accountId: id)))
    }

    func testAccountRemovalClearsTheList() {
        let keys = AccountLifecycle.accountDefaultsKeys(accountId: id, in: defaults)
        XCTAssertTrue(keys.contains(FullMailGrant.defaultsKey(accountId: id)))
        XCTAssertTrue(keys.contains(FullMailGrant.pendingKey(accountId: id)))
    }
}

@MainActor
private func waitUntil(timeout: Duration = .seconds(5), _ condition: () -> Bool) async throws {
    let deadline = ContinuousClock.now + timeout
    while !condition() {
        guard ContinuousClock.now < deadline else { return XCTFail("timed out") }
        try await Task.sleep(for: .milliseconds(10))
    }
}

import Foundation
import Observation

/// Instant new mail (DEC-295): one IMAP connection per account to
/// imap.gmail.com, in IDLE on the Inbox, that only says when to sync. All
/// mail still comes from the Gmail API (`MailStore.sync(accountId:)`);
/// nothing the IMAP server sends is parsed for data or stored.
///
/// Sign-in is XOAUTH2 with the account's full-mail grant, the one signed and encrypted
/// sending uses (`SMTPSendAuthorization`, `FullMailGrant`). It runs over the
/// SMTP code's transport (`NWSMTPTransport`: TLS 1.2+ from the first byte,
/// system trust, no plaintext fallback). Nothing here logs: not the token,
/// not what the server sends.
enum IMAPIdle {
    static let host = "imap.gmail.com"
    static let port: UInt16 = 993
    /// RFC 2177: a client re-issues IDLE at least every 29 minutes.
    static let reidleInterval: Duration = .seconds(25 * 60)
    static let commandTimeout: Duration = .seconds(30)

    /// Signs in, examines the Inbox (read-only) and idles until the
    /// connection fails, the server says BYE, or the task is cancelled.
    /// `onIdling` runs once, the first time the server accepts IDLE;
    /// `onChange` for each untagged EXISTS (`newMail`), EXPUNGE or FETCH
    /// while idling.
    /// On the main actor, as the callbacks are: the transport does its own
    /// waiting on its queue.
    @MainActor
    static func run(over transport: SMTPTransport, user: String, accessToken: String,
                    reidleAfter: Duration = reidleInterval,
                    sleep: @escaping (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
                    onIdling: () -> Void, onChange: (_ newMail: Bool) -> Void) async throws {
        var connection = IMAPConnection(transport: transport)
        switch try await connection.next(until: .now + commandTimeout) {
        case .ok: break
        case .bye: throw IMAPIdleError.closed
        default: throw IMAPIdleError.protocolError
        }
        try await connection.send("a1 AUTHENTICATE XOAUTH2 "
                                  + GmailSMTP.xoauth2(user: user, accessToken: accessToken))
        // A refused token gets a "+ <error>" challenge, answered with an
        // empty line; the tagged NO follows.
        guard try await connection.tagged("a1", answeringChallenge: true) == .ok else {
            throw IMAPIdleError.authenticationFailed
        }
        try await connection.send("a2 EXAMINE INBOX")
        guard try await connection.tagged("a2") == .ok else { throw IMAPIdleError.protocolError }

        var counter = 3
        var announced = false
        while true {
            let tag = "a\(counter)"
            counter += 1
            try await connection.send("\(tag) IDLE")
            let accepted = ContinuousClock.now + commandTimeout
            waiting: while true {
                switch try await connection.next(until: accepted) {
                case .continuation: break waiting
                case .mailboxChanged(let newMail): onChange(newMail)
                case .bye: throw IMAPIdleError.closed
                case .tagged: throw IMAPIdleError.protocolError
                case .ok, .other: continue
                }
            }
            if !announced {
                announced = true
                onIdling()
            }
            // DONE goes out while the read below is still waiting; the
            // server ends IDLE with the tagged OK.
            let done = Task {
                try await sleep(reidleAfter)
                try await transport.send(Data("DONE\r\n".utf8), timeout: commandTimeout)
            }
            defer { done.cancel() }
            // Nothing at all past DONE's time plus a reply's: the connection is dead.
            let deadline = ContinuousClock.now + reidleAfter + commandTimeout
            idling: while true {
                switch try await connection.next(until: deadline) {
                case .mailboxChanged(let newMail): onChange(newMail)
                case .tagged(tag, .ok): break idling
                case .tagged: throw IMAPIdleError.protocolError
                case .bye: throw IMAPIdleError.closed
                case .ok, .continuation, .other: continue
                }
            }
        }
    }

    /// The wait before reconnecting after the `failures`-th failure in a
    /// row: 2 s, doubling, at most 5 minutes.
    static func backoff(failures: Int) -> Duration {
        .seconds(min(300, 2 << min(max(failures - 1, 0), 8)))
    }
}

enum IMAPIdleError: Error, Equatable {
    /// AUTHENTICATE refused the token.
    case authenticationFailed
    /// A response the protocol does not allow there, a line or literal
    /// over the bounds, or a command refused.
    case protocolError
    /// BYE, or the server closed the connection.
    case closed
}

/// The responses IDLE needs, and nothing of their content.
enum IMAPResponse: Equatable {
    enum Status: Equatable { case ok, no, bad }

    /// `* OK …`, the greeting among others.
    case ok
    case bye
    /// `* n EXISTS` (`newMail`), `* n EXPUNGE`, `* n FETCH …`.
    case mailboxChanged(newMail: Bool)
    /// `+ …`
    case continuation
    case tagged(String, Status)
    case other
}

/// Server bytes in, whole responses out. Untrusted input: a line longer
/// than `maxLineBytes` fails, a literal `{n}` is skipped as its bytes
/// arrive and never allocated, and at most a line plus one chunk is held.
struct IMAPResponseReader {
    static let maxLineBytes = 8192
    /// Up to 999,999,999 bytes, all skipped.
    static let maxLiteralDigits = 9

    private var buffer = Data()
    private var literalLeft = 0
    /// The first line of a response that goes on after a literal.
    private var head: Data?

    mutating func feed(_ data: Data) throws -> [IMAPResponse] {
        buffer.append(data)
        var responses: [IMAPResponse] = []
        while true {
            if literalLeft > 0 {
                let skipped = min(literalLeft, buffer.count)
                buffer.removeSubrange(buffer.startIndex..<buffer.startIndex + skipped)
                literalLeft -= skipped
                if literalLeft > 0 { break }
            }
            guard let end = buffer.range(of: Data("\r\n".utf8)) else {
                guard buffer.count <= Self.maxLineBytes else { throw IMAPIdleError.protocolError }
                break
            }
            let line = buffer.subdata(in: buffer.startIndex..<end.lowerBound)
            buffer.removeSubrange(buffer.startIndex..<end.upperBound)
            guard line.count <= Self.maxLineBytes else { throw IMAPIdleError.protocolError }
            if let length = try Self.literalLength(line) {
                if head == nil { head = line }
                literalLeft = length
                continue
            }
            responses.append(Self.classify(head ?? line))
            head = nil
        }
        return responses
    }

    /// `n` when the line ends with `{n}`: n bytes follow, then the rest of
    /// the response.
    static func literalLength(_ line: Data) throws -> Int? {
        guard line.last == UInt8(ascii: "}"),
              let open = line.lastIndex(of: UInt8(ascii: "{")) else { return nil }
        let digits = line[line.index(after: open)..<line.index(before: line.endIndex)]
        guard !digits.isEmpty, digits.allSatisfy({ (0x30...0x39).contains($0) }) else { return nil }
        guard digits.count <= maxLiteralDigits else { throw IMAPIdleError.protocolError }
        return Int(String(decoding: digits, as: UTF8.self))
    }

    static func classify(_ line: Data) -> IMAPResponse {
        let text = String(decoding: line, as: UTF8.self)
        if text.hasPrefix("+") { return .continuation }
        let words = text.split(separator: " ", maxSplits: 3).map { $0.uppercased() }
        guard words.count >= 2 else { return .other }
        if words[0] == "*" {
            switch words[1] {
            case "OK": return .ok
            case "BYE": return .bye
            default:
                guard words.count >= 3, words[1].allSatisfy({ ("0"..."9").contains($0) }) else { return .other }
                switch words[2] {
                case "EXISTS": return .mailboxChanged(newMail: true)
                case "EXPUNGE", "FETCH": return .mailboxChanged(newMail: false)
                default: return .other
                }
            }
        }
        switch words[1] {
        case "OK": return .tagged(String(text.prefix { $0 != " " }), .ok)
        case "NO": return .tagged(String(text.prefix { $0 != " " }), .no)
        case "BAD": return .tagged(String(text.prefix { $0 != " " }), .bad)
        default: return .other
        }
    }
}

/// Commands out, responses in, over `SMTPTransport`.
struct IMAPConnection {
    let transport: SMTPTransport
    private var reader = IMAPResponseReader()
    private var queued: [IMAPResponse] = []

    init(transport: SMTPTransport) { self.transport = transport }

    func send(_ line: String) async throws {
        try await transport.send(Data((line + "\r\n").utf8), timeout: IMAPIdle.commandTimeout)
    }

    /// The next response, whole before `deadline`.
    mutating func next(until deadline: ContinuousClock.Instant) async throws -> IMAPResponse {
        while queued.isEmpty {
            let left = deadline - ContinuousClock.now
            guard left > .zero else { throw URLError(.timedOut) }
            let chunk = try await transport.receive(maxLength: 4096, timeout: left)
            guard !chunk.isEmpty else { throw IMAPIdleError.closed }
            queued += try reader.feed(chunk)
        }
        return queued.removeFirst()
    }

    /// The status of the tagged reply to `tag`; untagged data before it is
    /// skipped.
    mutating func tagged(_ tag: String, answeringChallenge: Bool = false) async throws -> IMAPResponse.Status {
        let deadline = ContinuousClock.now + IMAPIdle.commandTimeout
        while true {
            switch try await next(until: deadline) {
            case .tagged(tag, let status): return status
            case .tagged: throw IMAPIdleError.protocolError
            case .bye: throw IMAPIdleError.closed
            case .continuation:
                guard answeringChallenge else { throw IMAPIdleError.protocolError }
                try await send("")
            case .ok, .mailboxChanged, .other: continue
            }
        }
    }
}

// MARK: - Per-account connections

/// Keeps one IDLE connection for each account `update` names, reconnects
/// after failures with a capped backoff, and turns the server's nudges
/// into syncs: new mail about a second later, flag changes and removals
/// (often the user's own, made in DreaMail) once they have been quiet for
/// `quietDebounce`. The poll stays as the backstop.
@MainActor @Observable
final class IMAPIdleCenter {
    struct Environment {
        var accessToken: @MainActor (String) async throws -> String
        var connect: @MainActor () async throws -> SMTPTransport
        var sync: @MainActor (String) async -> Void
        /// Backoff and debounce waits.
        var pause: @MainActor (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
        var reidleAfter: Duration = IMAPIdle.reidleInterval
        var debounce: Duration = .seconds(1)
        var quietDebounce: Duration = .seconds(10)
        /// IDLE held this long counts as a working connection: the backoff
        /// starts again from its first step.
        var stableAfter: Duration = .seconds(60)
    }

    /// Gmail refused the sign-in twice, with fresh tokens: no connection
    /// until the switch is turned off and on again, or the app restarts.
    private(set) var refused: Set<String> = []
    /// The token was gone at a reconnect (withdrawn by Google, or deleted).
    private(set) var revoked: Set<String> = []

    @ObservationIgnored private let environment: Environment
    private struct Running {
        let id: Int
        let task: Task<Void, Never>
    }

    @ObservationIgnored private var sessions: [String: Running] = [:]
    @ObservationIgnored private var syncs: [String: Running] = [:]
    /// When each account's next sync is due, and whether new mail set it.
    @ObservationIgnored private var due: [String: ContinuousClock.Instant] = [:]
    @ObservationIgnored private var urgent: Set<String> = []
    @ObservationIgnored private var nextId = 0

    init(environment: Environment) { self.environment = environment }

    /// Accounts with a connection now.
    var running: Set<String> { Set(sessions.keys) }

    /// Connects the accounts in `accounts` not yet connected and stops the
    /// others.
    func update(accounts: Set<String>) {
        for account in Set(sessions.keys).subtracting(accounts) { stop(account) }
        refused.formIntersection(accounts)
        for account in accounts where sessions[account] == nil && !refused.contains(account) {
            start(account)
        }
    }

    /// Forgets that the account's connection gave up; `update` decides.
    func retry(_ account: String) {
        refused.remove(account)
        revoked.remove(account)
    }

    /// After a network change or system wake: every connection is made
    /// again now, backoff reset.
    func reconnectAll() {
        for account in Array(sessions.keys) {
            sessions.removeValue(forKey: account)?.task.cancel()
            start(account)
        }
    }

    /// Quit: every connection closes and no sync starts. Returns the syncs
    /// still running, cancelled, for the caller to await before the
    /// database closes.
    func stopAll() -> [Task<Void, Never>] {
        for account in Array(sessions.keys) { sessions.removeValue(forKey: account)?.task.cancel() }
        due.removeAll()
        urgent.removeAll()
        let running = syncs.values.map(\.task)
        running.forEach { $0.cancel() }
        syncs.removeAll()
        return running
    }

    /// A sync already running finishes and stays tracked (its task clears
    /// its own entry); none is due any more.
    private func stop(_ account: String) {
        sessions.removeValue(forKey: account)?.task.cancel()
        due[account] = nil
        urgent.remove(account)
    }

    private func newId() -> Int {
        nextId += 1
        return nextId
    }

    private func start(_ account: String) {
        let id = newId()
        let task = Task { [weak self] in
            guard let self else { return }
            await self.run(account, id: id)
        }
        sessions[account] = Running(id: id, task: task)
    }

    private func isCurrent(_ account: String, _ id: Int) -> Bool {
        sessions[account]?.id == id && !Task.isCancelled
    }

    private func run(_ account: String, id: Int) async {
        var failures = 0
        var authRetried = false
        var idlingSince: ContinuousClock.Instant?
        while isCurrent(account, id) {
            do {
                let token = try await environment.accessToken(account)
                guard isCurrent(account, id) else { return }
                let transport = try await environment.connect()
                defer { transport.close() }
                guard isCurrent(account, id) else { return }
                try await withTaskCancellationHandler {
                    try await IMAPIdle.run(
                        over: transport, user: account, accessToken: token,
                        reidleAfter: environment.reidleAfter,
                        onIdling: {
                            authRetried = false
                            idlingSince = .now
                            // Mail may have come while the connection was down.
                            changed(account, id, newMail: true)
                        },
                        onChange: { changed(account, id, newMail: $0) })
                } onCancel: {
                    // Ends the pending read.
                    transport.close()
                }
            } catch SMTPSendPermissionError.notGranted {
                // No token any more (`FullMailGrant.withdrawn` on
                // `invalid_grant`, or deleted on this Mac): the poll goes on.
                if isCurrent(account, id) {
                    sessions[account] = nil
                    revoked.insert(account)
                }
                return
            } catch IMAPIdleError.authenticationFailed where !authRetried {
                // Once more with a fresh token, at once.
                authRetried = true
                continue
            } catch IMAPIdleError.authenticationFailed {
                if isCurrent(account, id) {
                    sessions[account] = nil
                    refused.insert(account)
                }
                return
            } catch {
                // A server that accepts IDLE and drops it at once must not
                // reset the backoff.
                if let since = idlingSince, ContinuousClock.now - since >= environment.stableAfter { failures = 0 }
                idlingSince = nil
                failures += 1
            }
            guard isCurrent(account, id) else { return }
            do { try await environment.pause(IMAPIdle.backoff(failures: failures)) } catch { return }
        }
    }

    /// New mail syncs `debounce` after the first nudge; flag changes and
    /// removals `quietDebounce` after the last one, unless new mail is
    /// already due sooner. Nudges during a sync add one sync after it.
    private func changed(_ account: String, _ id: Int, newMail: Bool) {
        guard sessions[account]?.id == id else { return }
        let now = ContinuousClock.now
        if newMail {
            let at = now + environment.debounce
            due[account] = min(due[account] ?? at, at)
            urgent.insert(account)
        } else if !urgent.contains(account) {
            due[account] = now + environment.quietDebounce
        }
        guard syncs[account] == nil else { return }
        let syncId = newId()
        let task = Task { [weak self] in
            while true {
                guard let self, !Task.isCancelled, let at = self.due[account] else { break }
                let left = at - ContinuousClock.now
                if left > .zero {
                    // `due` may move earlier meanwhile (new mail during a
                    // flag change's wait): looked at again at least every `debounce`.
                    do { try await self.environment.pause(min(left, self.environment.debounce)) } catch { break }
                    continue
                }
                self.due[account] = nil
                self.urgent.remove(account)
                await self.environment.sync(account)
            }
            if self?.syncs[account]?.id == syncId { self?.syncs[account] = nil }
        }
        syncs[account] = Running(id: syncId, task: task)
    }
}

import Foundation
import Network
import Security

/// Sends one message over SMTP: a signed or encrypted one through Gmail's
/// SMTP server (DEC-104), or any message from an address of another
/// provider through that provider's own server (DEC-270).
///
/// Gmail's API rebuilds the MIME of a message before delivering it, which
/// breaks RFC 3156 signatures and encrypted messages; SMTP delivers the
/// bytes as they are. Every other message still goes through
/// `GmailClient.send(raw:)`.
///
/// One message per connection: TLS (implicit, or STARTTLS before any
/// sign-in), EHLO, AUTH (XOAUTH2 for Gmail, PLAIN or LOGIN with a
/// password), MAIL FROM, one RCPT TO per recipient, DATA, QUIT. The
/// protocol runs over `SMTPTransport`, so the tests drive it with a fake
/// server. Nothing here logs: not the token or password, not the message,
/// not the replies.
enum GmailSMTP {
    static let host = "smtp.gmail.com"
    static let port: UInt16 = 465

    /// Sent as the EHLO domain: an address literal, so the Mac's name
    /// does not go into the Received header.
    static let ehloDomain = "[127.0.0.1]"

    /// Bounds on what the server may send back.
    static let maxReplyLineBytes = 2048
    static let maxReplyLines = 64

    /// The envelope of a message: the address in its From header and the
    /// addresses in its To and Cc headers. A Bcc header is refused, since
    /// SMTP would deliver the header itself to every recipient, unless
    /// `bccInEnvelope`: then its addresses are recipients too, and the
    /// caller sends the message without the header (`removingBccHeader`).
    static func envelope(of raw: Data, bccInEnvelope: Bool = false) throws -> SMTPEnvelope {
        let headers = topHeaders(of: raw)
        if headers["bcc"] != nil && !bccInEnvelope { throw SMTPError.bccHeader }
        guard let fromHeader = headers["from"] else { throw SMTPError.badAddress }
        let from = MessageParser.emailAddress(fromHeader).trimmingCharacters(in: .whitespaces)
        guard isPlainAddress(from) else { throw SMTPError.badAddress }
        var seen: Set<String> = []
        var recipients: [String] = []
        // The parser that wrote the header reads it back (`AddressHeader`):
        // a looser split could cut a quoted name with `\"` and a comma into
        // extra recipients that no header shows.
        for field in ["to", "cc", "bcc"] {
            for entry in AddressHeader.entries(headers[field] ?? "") {
                guard let address = entry.mailbox?.address, isPlainAddress(address) else {
                    throw SMTPError.badAddress
                }
                if seen.insert(address.lowercased()).inserted { recipients.append(address) }
            }
        }
        guard !recipients.isEmpty else { throw SMTPError.noRecipients }
        return SMTPEnvelope(from: from, recipients: recipients)
    }

    /// An address that can go between `<` and `>` in a command as it is:
    /// printable ASCII, one `@` with text on both sides, no space or
    /// bracket. Anything else (a group, a non-ASCII address) is refused
    /// rather than sent half-understood.
    static func isPlainAddress(_ address: String) -> Bool {
        let bytes = Array(address.utf8)
        guard !bytes.isEmpty, bytes.count <= 254,
              bytes.allSatisfy({ $0 > 0x20 && $0 < 0x7F && $0 != UInt8(ascii: "<")
                                   && $0 != UInt8(ascii: ">") && $0 != UInt8(ascii: ",") }) else {
            return false
        }
        let parts = address.split(separator: "@", omittingEmptySubsequences: false)
        return parts.count == 2 && !parts[0].isEmpty && !parts[1].isEmpty
    }

    /// The SASL XOAUTH2 initial response, base64: `user=<addr>^Aauth=Bearer
    /// <token>^A^A`.
    static func xoauth2(user: String, accessToken: String) -> String {
        Data("user=\(user)\u{01}auth=Bearer \(accessToken)\u{01}\u{01}".utf8).base64EncodedString()
    }

    /// The SASL PLAIN initial response, base64: `^@<user>^@<password>`.
    static func plain(user: String, password: String) -> String {
        Data("\u{00}\(user)\u{00}\(password)".utf8).base64EncodedString()
    }

    /// `raw` with a Date field first when it has none. RFC 5322 requires
    /// one; Gmail adds it to what it sends, another server may not.
    static func addingDateHeader(_ raw: Data, now: Date = Date()) -> Data {
        guard topHeaders(of: raw)["date"] == nil else { return raw }
        let format = DateFormatter()
        format.locale = Locale(identifier: "en_US_POSIX")
        format.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        return Data("Date: \(format.string(from: now))\r\n".utf8) + raw
    }

    /// `raw` without its top-level Bcc field (folded lines included); every
    /// other byte as it was.
    static func removingBccHeader(_ raw: Data) -> Data {
        var out = Data()
        out.reserveCapacity(raw.count)
        var start = raw.startIndex
        var dropping = false
        while start < raw.endIndex {
            let end = raw[start...].firstIndex(of: 0x0A).map { raw.index(after: $0) } ?? raw.endIndex
            let line = raw[start..<end]
            // The empty line: the body follows, untouched.
            if line.first == 0x0D || line.first == 0x0A {
                out.append(raw[start...])
                return out
            }
            if line.first != 0x20 && line.first != 0x09 {
                let name = line.prefix { $0 != UInt8(ascii: ":") }
                dropping = String(decoding: name, as: UTF8.self)
                    .trimmingCharacters(in: .whitespaces).lowercased() == "bcc"
            }
            if !dropping { out.append(line) }
            start = end
        }
        return out
    }

    /// The DATA payload: every line break CRLF (a lone LF or CR becomes
    /// CRLF), a line starting with "." gets one more (RFC 5321 §4.5.2),
    /// then the final CRLF and the ".\r\n" terminator. The receiver undoes
    /// the dot-stuffing, so it gets the message's own bytes.
    static func dataPayload(_ raw: Data) -> Data {
        var out: [UInt8] = []
        out.reserveCapacity(raw.count + raw.count / 64 + 8)
        var atLineStart = true
        var previousWasCR = false
        for byte in raw {
            if previousWasCR {
                previousWasCR = false
                // CRLF already written for the CR; drop this LF.
                if byte == 0x0A { continue }
            }
            switch byte {
            case 0x0D:
                out.append(contentsOf: [0x0D, 0x0A])
                atLineStart = true
                previousWasCR = true
            case 0x0A:
                out.append(contentsOf: [0x0D, 0x0A])
                atLineStart = true
            default:
                if atLineStart && byte == UInt8(ascii: ".") { out.append(UInt8(ascii: ".")) }
                out.append(byte)
                atLineStart = false
            }
        }
        if !atLineStart { out.append(contentsOf: [0x0D, 0x0A]) }
        out.append(contentsOf: Array(".\r\n".utf8))
        return Data(out)
    }

    /// Whether any byte is outside 7-bit ASCII (then `BODY=8BITMIME`).
    static func needs8Bit(_ raw: Data) -> Bool {
        raw.contains { $0 >= 0x80 }
    }

    /// The top-level header fields, up to the first empty line: names
    /// lowercased, folded lines joined, the first field of each name kept.
    static func topHeaders(of raw: Data) -> [String: String] {
        var fields: [(name: String, value: String)] = []
        // Split on the bytes: as a String, CRLF is one Character and would
        // never match "\n".
        let crlf = raw.range(of: Data("\r\n\r\n".utf8))?.upperBound
        let lf = raw.range(of: Data("\n\n".utf8), in: raw.startIndex..<(crlf ?? raw.endIndex))?.upperBound
        let block = raw[raw.startIndex..<([crlf, lf].compactMap { $0 }.min() ?? raw.endIndex)]
        for line in block.split(separator: 0x0A, omittingEmptySubsequences: false) {
            let bytes = line.last == 0x0D ? line.dropLast() : line
            let text = String(decoding: bytes, as: UTF8.self)
            if text.isEmpty { break }
            if let first = text.first, first == " " || first == "\t" {
                if !fields.isEmpty { fields[fields.count - 1].value += " " + text.trimmingCharacters(in: .whitespaces) }
                continue
            }
            guard let colon = text.firstIndex(of: ":") else { continue }
            fields.append((text[..<colon].trimmingCharacters(in: .whitespaces).lowercased(),
                           text[text.index(after: colon)...].trimmingCharacters(in: .whitespaces)))
        }
        var headers: [String: String] = [:]
        for field in fields where headers[field.name] == nil { headers[field.name] = field.value }
        return headers
    }

    // MARK: - The conversation

    /// Sends `raw` as it is, from `user`'s Gmail mailbox (DEC-104).
    /// `accessToken` is used for AUTH only and not kept.
    static func send(raw: Data, user: String, accessToken: String,
                     over transport: SMTPTransport) async throws {
        try await send(raw: raw, login: .xoauth2(user: user, accessToken: accessToken),
                       startTLS: false, over: transport)
    }

    /// Sends `raw` with `login`, after STARTTLS when `startTLS`. Returns
    /// once the server accepted the DATA (250); QUIT failing after that
    /// does not matter. A password login (an address's own server,
    /// DEC-270) carries Bcc in the envelope only.
    static func send(raw: Data, login: SMTPLogin, startTLS: Bool,
                     over transport: SMTPTransport) async throws {
        defer { transport.close() }
        let bccInEnvelope = login.isPassword
        let mail = try Self.envelope(of: raw, bccInEnvelope: bccInEnvelope)
        let message = bccInEnvelope ? removingBccHeader(raw) : raw
        let eightBit = needs8Bit(message)
        var session = try await signIn(login, startTLS: startTLS, eightBit: eightBit, over: transport)

        try await session.command("MAIL FROM:<\(mail.from)>" + (eightBit ? " BODY=8BITMIME" : ""))
        _ = try await session.read(expecting: 250)
        for recipient in mail.recipients {
            try await session.command("RCPT TO:<\(recipient)>")
            let reply = try await session.read()
            guard reply.code == 250 || reply.code == 251 else {
                throw SMTPError.reply(reply)
            }
        }
        try await session.command("DATA")
        _ = try await session.read(expecting: 354)
        // From the first byte of the message on, only the server's reply
        // says whether it was taken: a lost connection, a timeout or a
        // garbled reply leaves it unknown, and the caller must look in Sent
        // before ever sending it again.
        do {
            try await transport.send(dataPayload(message), timeout: SMTPSession.dataTimeout(bytes: message.count))
            // The server may take a while to scan a large message.
            _ = try await session.read(expecting: 250, timeout: SMTPSession.finalReplyTimeout)
        } catch let error as SMTPError where error.isServerReply {
            throw error
        } catch {
            throw SMTPError.outcomeUnknown
        }

        // Delivered. A failed QUIT changes nothing.
        try? await session.command("QUIT")
        _ = try? await session.read(timeout: .seconds(5))
    }

    /// Settings' "Test connection": greeting, TLS and sign-in, then QUIT.
    /// No mail is sent.
    static func testSignIn(_ login: SMTPLogin, startTLS: Bool,
                           over transport: SMTPTransport) async throws {
        defer { transport.close() }
        var session = try await signIn(login, startTLS: startTLS, eightBit: false, over: transport)
        try? await session.command("QUIT")
        _ = try? await session.read(timeout: .seconds(5))
    }

    /// Greeting, EHLO, STARTTLS when asked (and EHLO again), AUTH.
    private static func signIn(_ login: SMTPLogin, startTLS: Bool, eightBit: Bool,
                               over transport: SMTPTransport) async throws -> SMTPSession {
        // The user name only travels inside base64.
        guard login.isPassword ? !login.user.isEmpty : isPlainAddress(login.user) else {
            throw SMTPError.badAddress
        }
        var session = SMTPSession(transport: transport)
        _ = try await session.read(expecting: 220)
        var capabilities = try await ehlo(&session)
        if startTLS {
            try await session.command("STARTTLS")
            // Bytes already waiting past the 220 came in the clear: a
            // man in the middle could have put them there (CVE-2011-0411).
            guard try await session.read().code == 220, session.isDrained else { throw SMTPError.tls }
            try await transport.startTLS()
            // What the server said before TLS is forgotten.
            capabilities = try await ehlo(&session)
        }
        if eightBit && !capabilities.contains(where: { $0 == "8BITMIME" }) {
            throw SMTPError.unsupportedServer
        }
        let mechanisms = Set(capabilities.flatMap { line -> [Substring] in
            let words = line.split(whereSeparator: { $0 == " " || $0 == "=" })
            return words.first == "AUTH" ? Array(words.dropFirst()) : []
        })

        var auth: SMTPReply
        switch login {
        case .xoauth2(let user, let accessToken):
            guard mechanisms.contains("XOAUTH2") else { throw SMTPError.unsupportedServer }
            try await session.command("AUTH XOAUTH2 \(xoauth2(user: user, accessToken: accessToken))")
            auth = try await session.read()
            if auth.code == 334 {
                // Google's error challenge (base64 JSON): an empty line ends
                // the exchange and the final reply follows.
                try await session.command("")
                auth = try await session.read()
            }
            switch auth.code {
            case 235: break
            // Only 535 says the token was refused; any other reply is not
            // about the permission (no new consent asked for it).
            case 535: throw SMTPError.authenticationFailed
            default: throw SMTPError.reply(auth)
            }
        case .password(let user, let password):
            if mechanisms.contains("PLAIN") {
                try await session.command("AUTH PLAIN \(plain(user: user, password: password))")
                auth = try await session.read()
            } else if mechanisms.contains("LOGIN") {
                try await session.command("AUTH LOGIN")
                _ = try await session.read(expecting: 334)
                try await session.command(Data(user.utf8).base64EncodedString())
                _ = try await session.read(expecting: 334)
                try await session.command(Data(password.utf8).base64EncodedString())
                auth = try await session.read()
            } else {
                throw SMTPError.unsupportedServer
            }
            switch auth.code {
            case 235: break
            // 535: wrong credentials; 534: this password will not do
            // (an app password is needed). Either way the user acts.
            case 534, 535: throw SMTPError.passwordRejected
            default: throw SMTPError.reply(auth)
            }
        }
        return session
    }

    /// EHLO and the capability lines it returns, uppercased.
    private static func ehlo(_ session: inout SMTPSession) async throws -> [String] {
        try await session.command("EHLO \(ehloDomain)")
        return try await session.read(expecting: 250).lines.dropFirst().map { $0.uppercased() }
    }
}

/// How the client signs in to the SMTP server.
enum SMTPLogin {
    /// Gmail, with an OAuth access token (DEC-104).
    case xoauth2(user: String, accessToken: String)
    /// An address's own server, with its password (DEC-270).
    case password(user: String, password: String)

    var user: String {
        switch self {
        case .xoauth2(let user, _), .password(let user, _): return user
        }
    }

    var isPassword: Bool {
        if case .password = self { return true }
        return false
    }
}

struct SMTPEnvelope: Equatable, Sendable {
    let from: String
    let recipients: [String]
}

/// One server reply: its code and the text of each line.
struct SMTPReply: Equatable, Sendable {
    let code: Int
    let lines: [String]

    /// The text for an error message: first line, bounded.
    var summary: String { String((lines.first ?? "").prefix(200)) }
}

enum SMTPError: LocalizedError, Equatable {
    /// The server refused the access token: the grant no longer covers
    /// SMTP (scope removed, token revoked). Only a new consent fixes it.
    case authenticationFailed
    /// 4xx: try again later.
    case temporary(Int, String)
    /// 5xx (or an unexpected code): this message will not go as it is.
    case rejected(Int, String)
    /// The server did not speak SMTP as expected (garbled or oversized
    /// reply, early close). Whether the message went is unknown.
    case protocolError
    /// The message was being handed over when the exchange broke: Gmail
    /// may or may not have it. Never resent before Sent is checked.
    case outcomeUnknown
    /// The server does not offer what is needed (XOAUTH2, 8BITMIME).
    case unsupportedServer
    /// The secure connection could not be set up.
    case tls
    case badAddress
    case noRecipients
    case bccHeader
    /// An address's own server refused its password (535, or 534 for "an
    /// app password is needed"). Only the user can fix it (DEC-270).
    case passwordRejected
    /// An address's own server could not be reached before the message was
    /// handed over, while Gmail may well be (DEC-270): tried again later,
    /// never "offline" for the whole app.
    case unreachable

    static func reply(_ reply: SMTPReply) -> SMTPError {
        (400..<500).contains(reply.code) ? .temporary(reply.code, reply.summary)
                                         : .rejected(reply.code, reply.summary)
    }

    /// 4xx, or an own server out of reach: the message waits in Scheduled
    /// and is tried again.
    var isTemporary: Bool {
        switch self {
        case .temporary, .unreachable: return true
        default: return false
        }
    }

    /// A definite answer from the server (4xx or 5xx).
    var isServerReply: Bool {
        switch self {
        case .temporary, .rejected: return true
        default: return false
        }
    }

    var errorDescription: String? {
        switch self {
        case .authenticationFailed:
            return "Google no longer allows DreaMail to send signed or encrypted mail for this account. Allow it again to send signed or encrypted messages."
        case .temporary(let code, let text):
            return "Gmail couldn’t take the message right now (\(code) \(text))."
        case .rejected(let code, let text):
            return "Gmail refused the message (\(code) \(text))."
        case .protocolError:
            return "Gmail’s mail server answered in an unexpected way."
        case .outcomeUnknown:
            return "The connection to Gmail broke while the message was being sent. DreaMail checks Sent before trying again."
        case .unsupportedServer:
            return "Gmail’s mail server doesn’t offer the sign-in DreaMail needs."
        case .tls:
            return "A secure connection to Gmail’s mail server couldn’t be made."
        case .badAddress:
            return "An address in this message can’t be used for sending."
        case .noRecipients:
            return "This message has no recipients."
        case .bccHeader:
            return "Bcc can’t be used with a signed or encrypted message."
        case .passwordRejected:
            return "The mail server rejected the password."
        case .unreachable:
            return "The mail server can’t be reached."
        }
    }

    /// The SMTP error in `error`, also when it is wrapped as an address's
    /// own server's (`OwnServerError`).
    static func unwrap(_ error: Error) -> SMTPError? {
        (error as? SMTPError) ?? (error as? OwnServerError)?.error
    }
}

/// An SMTP error of an address's own server (DEC-270), told with that
/// server's name rather than Gmail's.
struct OwnServerError: LocalizedError, Equatable {
    let error: SMTPError
    /// The server, e.g. "smtp.example.edu".
    let host: String
    /// The address's domain, e.g. "example.edu".
    let domain: String

    var errorDescription: String? {
        switch error {
        case .passwordRejected:
            return "\(domain) rejected the password. Enter it again in Settings ▸ Accounts."
        case .outcomeUnknown:
            // Only DreaMail's own copy could be in Sent: nothing to check.
            return "The connection to \(host) broke while the message was being sent. It will be sent again, so it may arrive twice."
        default:
            // Gmail's texts, with this server's name.
            return error.errorDescription.map { text in
                ["Gmail’s mail server", "The mail server", "Gmail"].reduce(text) {
                    $0.replacingOccurrences(of: $1, with: host)
                }
            }
        }
    }

    /// The notice when the message waits in Scheduled for another try.
    var retryNotice: String {
        error == .outcomeUnknown ? "Not sent yet — DreaMail sends it again; it may arrive twice"
                                 : "Not sent yet — DreaMail tries again"
    }

    /// What a send through `host` threw, as the send policies must read it:
    /// an SMTP error with the server's name; a network failure before the
    /// message was handed over as `unreachable` (that server only), unless
    /// the Mac has no network at all; anything else as it is.
    static func wrapping(_ error: Error, host: String, domain: String) -> Error {
        if let smtp = error as? SMTPError { return OwnServerError(error: smtp, host: host, domain: domain) }
        if TransientNetworkError.isTransient(error), (error as? URLError)?.code != .notConnectedToInternet {
            return OwnServerError(error: .unreachable, host: host, domain: domain)
        }
        return error
    }
}

extension Duration {
    /// As the seconds Dispatch and URLSession take.
    var timeInterval: TimeInterval {
        Double(components.seconds) + Double(components.attoseconds) / 1e18
    }
}

/// What the protocol needs from a connection. Each call has its own
/// deadline; the transport fails with `URLError(.timedOut)` past it.
protocol SMTPTransport: AnyObject {
    func send(_ data: Data, timeout: Duration) async throws
    /// Some bytes, at most `maxLength`; empty once the server closed.
    func receive(maxLength: Int, timeout: Duration) async throws -> Data
    /// STARTTLS: TLS from here on, over the same connection.
    func startTLS() async throws
    func close()
}

extension SMTPTransport {
    /// A connection that is TLS from its first byte cannot start it again.
    func startTLS() async throws { throw SMTPError.tls }
}

/// Commands out, replies in, with a bounded line buffer.
struct SMTPSession {
    static let commandTimeout: Duration = .seconds(30)
    static let finalReplyTimeout: Duration = .seconds(120)

    /// Writing the message: a minute plus 20 KB/s.
    static func dataTimeout(bytes: Int) -> Duration {
        .seconds(60 + bytes / 20_000)
    }

    let transport: SMTPTransport
    private var buffer = Data()

    init(transport: SMTPTransport) { self.transport = transport }

    /// No byte read past the last reply.
    var isDrained: Bool { buffer.isEmpty }

    func command(_ line: String) async throws {
        try await transport.send(Data((line + "\r\n").utf8), timeout: Self.commandTimeout)
    }

    /// A reply that must carry `code`; any other is an error.
    mutating func read(expecting code: Int,
                       timeout: Duration = SMTPSession.commandTimeout) async throws -> SMTPReply {
        let reply = try await read(timeout: timeout)
        guard reply.code == code else { throw SMTPError.reply(reply) }
        return reply
    }

    /// One reply, single- or multi-line (`250-…` lines, then `250 …`),
    /// whole within `timeout`: a server trickling bytes cannot stretch it.
    mutating func read(timeout: Duration = SMTPSession.commandTimeout) async throws -> SMTPReply {
        let deadline = ContinuousClock.now + timeout
        var code: Int?
        var lines: [String] = []
        while true {
            let line = try await readLine(until: deadline)
            guard let parsed = Self.parse(line) else { throw SMTPError.protocolError }
            if let code, code != parsed.code { throw SMTPError.protocolError }
            code = parsed.code
            lines.append(parsed.text)
            if parsed.last { return SMTPReply(code: parsed.code, lines: lines) }
            guard lines.count < GmailSMTP.maxReplyLines else { throw SMTPError.protocolError }
        }
    }

    /// `ddd text`, `ddd-text` or a bare `ddd`. Nil for anything else.
    static func parse(_ line: String) -> (code: Int, last: Bool, text: String)? {
        let chars = Array(line.utf8)
        guard chars.count >= 3, chars[0...2].allSatisfy({ $0 >= 0x30 && $0 <= 0x39 }),
              (0x32...0x35).contains(chars[0]),
              let code = Int(String(decoding: chars[0...2], as: UTF8.self)) else { return nil }
        if chars.count == 3 { return (code, true, "") }
        let text = String(decoding: chars[4...], as: UTF8.self)
        switch chars[3] {
        case UInt8(ascii: " "): return (code, true, text)
        case UInt8(ascii: "-"): return (code, false, text)
        default: return nil
        }
    }

    private mutating func readLine(until deadline: ContinuousClock.Instant) async throws -> String {
        while true {
            if let end = buffer.range(of: Data("\r\n".utf8)) {
                let line = buffer.subdata(in: buffer.startIndex..<end.lowerBound)
                buffer.removeSubrange(buffer.startIndex..<end.upperBound)
                guard line.count <= GmailSMTP.maxReplyLineBytes else { throw SMTPError.protocolError }
                return String(decoding: line, as: UTF8.self)
            }
            guard buffer.count <= GmailSMTP.maxReplyLineBytes else { throw SMTPError.protocolError }
            let left = deadline - ContinuousClock.now
            guard left > .zero else { throw URLError(.timedOut) }
            let chunk = try await transport.receive(maxLength: 4096, timeout: left)
            // Closed before the reply ended.
            guard !chunk.isEmpty else { throw SMTPError.protocolError }
            buffer.append(chunk)
        }
    }
}

// MARK: - Network.framework transport

/// TLS 1.2 or later from the first byte (port 465), the system's trust
/// evaluation for the host, no override. Every handler runs on one
/// serial queue, so each operation resumes exactly once: with its result
/// or, past its deadline, with a timeout that also cancels the connection.
final class NWSMTPTransport: SMTPTransport, @unchecked Sendable {
    private let connection: NWConnection
    private let queue = DispatchQueue(label: "DreaMail.SMTP")

    private init(connection: NWConnection) { self.connection = connection }

    /// `keepalive`: TCP probes after 4 idle minutes, for a connection that
    /// stays open (IMAP IDLE), so a dead path shows before the next command.
    static func connect(host: String = GmailSMTP.host, port: UInt16 = GmailSMTP.port,
                        timeout: Duration = .seconds(20), keepalive: Bool = false) async throws -> NWSMTPTransport {
        let tls = NWProtocolTLS.Options()
        sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
        let tcp = NWProtocolTCP.Options()
        tcp.connectionTimeout = Int(timeout.components.seconds)
        if keepalive {
            tcp.enableKeepalive = true
            tcp.keepaliveIdle = 240
            tcp.keepaliveInterval = 30
            tcp.keepaliveCount = 4
        }
        let parameters = NWParameters(tls: tls, tcp: tcp)
        let connection = NWConnection(host: NWEndpoint.Host(host),
                                      port: NWEndpoint.Port(rawValue: port)!,
                                      using: parameters)
        let transport = NWSMTPTransport(connection: connection)
        do {
            try await transport.start(timeout: timeout)
        } catch {
            // A connection left waiting for a path would stay alive.
            transport.close()
            throw error
        }
        return transport
    }

    private func start(timeout: Duration) async throws {
        let _: Void = try await once(timeout: timeout) { (finish: @escaping (Result<Void, Error>) -> Void) in
            self.connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    finish(.success(()))
                case .waiting(let error), .failed(let error):
                    // No path to the server: offline, as far as sending is
                    // concerned. Failing now lets the Outbox take over.
                    finish(.failure(Self.map(error)))
                case .cancelled:
                    finish(.failure(URLError(.cancelled)))
                default:
                    break
                }
            }
            self.connection.start(queue: self.queue)
        }
    }

    func send(_ data: Data, timeout: Duration) async throws {
        let _: Void = try await once(timeout: timeout) { (finish: @escaping (Result<Void, Error>) -> Void) in
            self.connection.send(content: data, completion: .contentProcessed { error in
                if let error { finish(.failure(Self.map(error))) } else { finish(.success(())) }
            })
        }
    }

    func receive(maxLength: Int, timeout: Duration) async throws -> Data {
        try await once(timeout: timeout) { (finish: @escaping (Result<Data, Error>) -> Void) in
            self.connection.receive(minimumIncompleteLength: 1, maximumLength: maxLength) {
                data, _, _, error in
                if let data, !data.isEmpty { return finish(.success(data)) }
                if let error { return finish(.failure(Self.map(error))) }
                // Nothing and no error: the server closed its side.
                finish(.success(Data()))
            }
        }
    }

    func close() {
        queue.async {
            self.connection.stateUpdateHandler = nil
            self.connection.cancel()
        }
    }

    /// Runs `body` on the queue and waits for its first `finish`, or for
    /// the deadline, which cancels the connection.
    private func once<T>(timeout: Duration,
                         _ body: @escaping (@escaping (Result<T, Error>) -> Void) -> Void) async throws -> T {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<T, Error>) in
            queue.async {
                var done = false
                let finish: (Result<T, Error>) -> Void = { result in
                    // Always called on `queue`.
                    guard !done else { return }
                    done = true
                    continuation.resume(with: result)
                }
                self.queue.asyncAfter(deadline: .now() + timeout.timeInterval) {
                    guard !done else { return }
                    self.connection.cancel()
                    finish(.failure(URLError(.timedOut)))
                }
                body { result in
                    self.queue.async { finish(result) }
                }
            }
        }
    }

    /// Network failures as the URL errors the rest of the app already
    /// treats as "offline, keep it for later"; TLS failures as their own.
    static func map(_ error: NWError) -> Error {
        switch error {
        case .dns:
            return URLError(.cannotFindHost)
        case .tls:
            return SMTPError.tls
        case .posix(let code):
            switch code {
            case .ETIMEDOUT: return URLError(.timedOut)
            case .ECONNRESET, .EPIPE, .ENOTCONN: return URLError(.networkConnectionLost)
            case .ECONNREFUSED, .EHOSTUNREACH, .EHOSTDOWN: return URLError(.cannotConnectToHost)
            case .ENETDOWN, .ENETUNREACH: return URLError(.notConnectedToInternet)
            default: return URLError(.networkConnectionLost)
            }
        default:
            return URLError(.networkConnectionLost)
        }
    }
}

// MARK: - STARTTLS transport

/// Plain TCP until STARTTLS, then TLS 1.2 or later over the same
/// connection, with the system's trust evaluation for the host and no
/// override (no session delegate). Network.framework cannot start TLS on a
/// connection that is already open, so this one is a URLSession stream
/// task. Used only for an address's own server on port 587 (DEC-270);
/// `GmailSMTP` sends nothing but EHLO and STARTTLS before TLS.
final class StreamSMTPTransport: SMTPTransport, @unchecked Sendable {
    private let session: URLSession
    private let task: URLSessionStreamTask
    /// From STARTTLS to the first reply over TLS: any failure is the
    /// handshake's, whatever its error domain, never "offline".
    private var handshaking = false

    init(host: String, port: UInt16) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.tlsMinimumSupportedProtocolVersion = .TLSv12
        // Above every wait of `SMTPSession` (2 minutes for the final reply,
        // `dataTimeout` for a large message): its own deadlines decide.
        configuration.timeoutIntervalForRequest = 300
        configuration.timeoutIntervalForResource = 7_200
        session = URLSession(configuration: configuration)
        task = session.streamTask(withHostName: host, port: Int(port))
        task.resume()
    }

    func send(_ data: Data, timeout: Duration) async throws {
        do {
            try await task.write(data, timeout: timeout.timeInterval)
        } catch {
            throw handshaking ? SMTPError.tls : Self.map(error)
        }
    }

    func receive(maxLength: Int, timeout: Duration) async throws -> Data {
        do {
            let (data, _) = try await task.readData(ofMinLength: 1, maxLength: maxLength,
                                                    timeout: timeout.timeInterval)
            // Nothing: the server closed its side.
            guard let data, !data.isEmpty else { return Data() }
            handshaking = false
            return data
        } catch {
            throw handshaking ? SMTPError.tls : Self.map(error)
        }
    }

    /// The handshake runs before the next read or write, which fails with
    /// `SMTPError.tls` when it does not succeed.
    func startTLS() async throws {
        handshaking = true
        task.startSecureConnection()
    }

    func close() {
        task.cancel()
        session.invalidateAndCancel()
    }

    /// TLS and certificate failures as `SMTPError.tls`; the rest as the URL
    /// errors the app already treats as "offline, keep it for later".
    static func map(_ error: Error) -> Error {
        let ns = error as NSError
        if ns.domain == NSURLErrorDomain {
            switch URLError.Code(rawValue: ns.code) {
            case .secureConnectionFailed, .serverCertificateHasBadDate, .serverCertificateUntrusted,
                 .serverCertificateHasUnknownRoot, .serverCertificateNotYetValid,
                 .clientCertificateRejected, .clientCertificateRequired:
                return SMTPError.tls
            default:
                return error
            }
        }
        if ns.domain == NSOSStatusErrorDomain { return SMTPError.tls }
        return URLError(.networkConnectionLost)
    }
}

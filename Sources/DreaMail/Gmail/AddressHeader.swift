import Foundation

/// The address headers DreaMail writes (From, To, Cc, Bcc), built so Gmail
/// takes them: one RFC 5322 mailbox per entry, a display name quoted or
/// RFC 2047-encoded as it needs, an IDN domain in its ASCII form, no empty
/// entry or stray separator, and long lists folded.
///
/// Gmail's `drafts.create` and `messages.send` refuse the whole message with
/// 400 "Invalid To header" for one bad mailbox. Compose chips are free text
/// (a half-typed `name@` becomes a chip on close), so the list is parsed
/// here and an entry that is not a mailbox is left out of the header
/// (`line`). Callers that must not lose it (send) check `invalid` first.
enum AddressHeader {
    struct Mailbox: Equatable {
        /// Display name as the user sees it (unquoted, decoded); may be empty.
        var name: String
        /// `local@domain`, as typed (the domain may be Unicode).
        var address: String
    }

    /// One entry of an address list: the text as given and, when it is a
    /// valid mailbox, the mailbox.
    struct Entry: Equatable {
        var text: String
        var mailbox: Mailbox?
    }

    // MARK: - Parsing

    /// The entries of an address list. Separators are `,` `;` and line
    /// breaks outside quoted strings, angle addresses and comments; empty
    /// entries (a trailing comma, `a@x.com,,b@x.com`, an empty group's
    /// `;`) are dropped.
    static func entries(_ list: String) -> [Entry] {
        split(list).map { Entry(text: $0, mailbox: mailbox($0)) }
    }

    /// The entries of `lists` that are not valid mailboxes, as given.
    static func invalid(_ lists: String...) -> [String] {
        invalid(lists)
    }

    static func invalid(_ lists: [String]) -> [String] {
        lists.flatMap(entries).filter { $0.mailbox == nil }.map(\.text)
    }

    /// True when `token` (one compose chip) is exactly one valid mailbox.
    static func isValidMailbox(_ token: String) -> Bool {
        let all = entries(token)
        return all.count == 1 && all[0].mailbox != nil
    }

    /// `text` as one mailbox (`Name <a@x.com>`, `"Last, First" <a@x.com>`,
    /// `a@x.com`, `a@x.com (Name)`); nil when its address is not valid, or
    /// when a quote or comment does not close: joined with other chips, an
    /// open one would read the next recipient into itself (Gmail refuses
    /// such an entry too). Commas are not separators here: a From line is
    /// one mailbox.
    static func mailbox(_ text: String) -> Mailbox? {
        let trimmed = bounded(text).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let chars = Array(trimmed)
        let syntax = syntax(chars)
        guard syntax.balanced else { return nil }
        let lts = syntax.top.indices.filter { syntax.top[$0] && chars[$0] == "<" }
        let gts = syntax.top.indices.filter { syntax.top[$0] && chars[$0] == ">" }
        if !lts.isEmpty || !gts.isEmpty {
            // One angle address, nothing but a comment after it.
            guard lts.count == 1, gts.count == 1, let lt = lts.first, let gt = gts.first, lt < gt,
                  let rest = comment(after: gt + 1, chars, syntax) else { return nil }
            let address = String(chars[(lt + 1)..<gt]).trimmingCharacters(in: .whitespaces)
            guard isValidAddress(address) else { return nil }
            var name = unquote(String(chars[..<lt]))
            if name.isEmpty, !rest.isEmpty { name = String(rest.dropFirst().dropLast()) }
            return Mailbox(name: cleanName(name), address: address)
        }
        // addr-spec, optionally followed by a `(comment)` naming it.
        let open = syntax.opens.first ?? chars.count
        guard let rest = comment(after: open, chars, syntax) else { return nil }
        let address = String(chars[..<open]).trimmingCharacters(in: .whitespaces)
        guard isValidAddress(address) else { return nil }
        return Mailbox(name: cleanName(String(rest.dropFirst().dropLast())), address: address)
    }

    /// The text from `start` (white space skipped) to the end when it is
    /// empty or exactly one comment; nil otherwise.
    private static func comment(after start: Int, _ chars: [Character],
                                _ syntax: Syntax) -> String? {
        guard let first = chars.indices.dropFirst(start).first(where: { !chars[$0].isWhitespace }) else {
            return ""
        }
        // The comment's own characters are never syntax; one opening `(`.
        guard syntax.opens.filter({ $0 >= first }) == [first],
              chars.indices.dropFirst(first).allSatisfy({ !syntax.top[$0] }) else { return nil }
        return String(chars[first...])
    }

    /// The read order when a quote or comment does not close: quotes and
    /// comments, then comments only, quotes only, plain text. One stray `"`
    /// or `(` then cannot turn the rest of the text into "quoted" text.
    private static let passes = [(true, true), (false, true), (true, false), (false, false)]

    /// Which characters of `chars` are syntax (`top`): outside quoted
    /// strings and comments (RFC 5322 §3.2), `\` escaping the next
    /// character inside them, comments nesting. `opens` are the `(` that
    /// start a top-level comment. `balanced` is false when a quote or
    /// comment does not close, or a `)` closes nothing; `open` is then
    /// where the run that does not close starts. With `quotes` or
    /// `comments` false, `"` or `(` `)` are plain text; so is each index in
    /// `plain`.
    typealias Syntax = (top: [Bool], opens: [Int], balanced: Bool, open: Int?)

    static func syntax(_ chars: [Character], quotes: Bool = true, comments: Bool = true,
                       plain: Set<Int> = []) -> Syntax {
        var top = [Bool](repeating: false, count: chars.count)
        var opens: [Int] = []
        var inQuote = false, escaped = false, depth = 0, stray = false
        var runStart = 0
        for (i, ch) in chars.enumerated() {
            if escaped { escaped = false; continue }
            if plain.contains(i), !inQuote, depth == 0 { top[i] = true; continue }
            if inQuote || depth > 0 {
                if ch == "\\" { escaped = true }
                else if inQuote { if ch == "\"" { inQuote = false } }
                else if ch == "(" { depth += 1 }
                else if ch == ")" { depth -= 1 }
                continue
            }
            switch ch {
            case "\"" where quotes: inQuote = true; runStart = i
            case "(" where comments: depth = 1; opens.append(i); runStart = i
            case ")" where comments: stray = true; top[i] = true
            default: top[i] = true
            }
        }
        let open = inQuote || depth > 0 ? runStart : nil
        return (top, opens, !inQuote && !escaped && depth == 0 && !stray, open)
    }

    /// The angle address of one mailbox in a header as received, read as
    /// leniently as mail needs, but never inside a quoted string or a
    /// comment: `"Boss <boss@trusted.com>" <attacker@evil.example>` names
    /// the attacker, and `"x" (<boss@trusted.com>)` names nobody. A quote
    /// or comment that never closes is no quote or comment: its opening
    /// `"` or `(` is read as text (`Jane :-( <jane@x.com>`), at most
    /// `maxStrayOpeners` times. The pair is the one `<` that is syntax and
    /// the first `>` after it. Nil when there is no such pair, or more than
    /// one `<` is syntax. A list must be split first.
    static func angleAddress(in header: String) -> (lt: String.Index, gt: String.Index)? {
        guard header.contains("<") else { return nil }
        let chars = Array(header)
        var plain = Set<Int>()
        var syntax = syntax(chars)
        while let open = syntax.open {
            guard plain.count < maxStrayOpeners else { return nil }
            plain.insert(open)
            syntax = Self.syntax(chars, plain: plain)
        }
        // More than one angle address: no mailbox, and no way to tell the
        // decoy (`<attacker@evil.example> <boss@trusted.com>`).
        let lts = chars.indices.filter { syntax.top[$0] && chars[$0] == "<" }
        guard lts.count == 1, let lt = lts.first,
              let gt = chars.indices.dropFirst(lt + 1).first(where: { syntax.top[$0] && chars[$0] == ">" })
        else { return nil }
        return (header.index(header.startIndex, offsetBy: lt), header.index(header.startIndex, offsetBy: gt))
    }

    /// `header` with at most `maxMarks` combining marks in a row. Comparing
    /// text normalizes it, in time quadratic in such a run: one crafted
    /// From of 1 MB would hang the app. No writing system stacks that many,
    /// and no valid address holds them, so an honest one never changes.
    static func bounded(_ header: String) -> String {
        guard header.utf8.count > 1000 else { return header }
        var run = 0
        return String(String.UnicodeScalarView(header.unicodeScalars.filter {
            run = $0.properties.canonicalCombiningClass == .notReordered ? 0 : run + 1
            return run <= maxMarks
        }))
    }

    static let maxMarks = 64

    /// Bounds the rescans of a header crafted with many stray openers.
    static let maxStrayOpeners = 16

    /// Splits at separators that are syntax and outside an angle address,
    /// in the first of `passes` that balances: an entry with a stray quote
    /// or comment stays one (invalid) entry and the others after it stay.
    static func split(_ list: String) -> [String] {
        let chars = Array(bounded(list))
        for (quotes, comments) in passes {
            let syntax = syntax(chars, quotes: quotes, comments: comments)
            guard syntax.balanced else { continue }
            var pieces: [String] = []
            var current = ""
            var angle = 0
            for (i, ch) in chars.enumerated() {
                if syntax.top[i] {
                    if ch == "<" { angle += 1 }
                    else if ch == ">" { angle = max(0, angle - 1) }
                    else if angle == 0, [",", ";", "\n", "\r", "\r\n"].contains(ch) {
                        pieces.append(current)
                        current = ""
                        continue
                    }
                }
                current.append(ch)
            }
            pieces.append(current)
            return pieces.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        }
        return []
    }

    /// A display name as written: surrounding quotes removed, `\x` escapes
    /// resolved.
    private static func unquote(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        guard trimmed.count >= 2, trimmed.hasPrefix("\""), trimmed.hasSuffix("\"") else {
            return trimmed
        }
        var out = ""
        var escaped = false
        for ch in trimmed.dropFirst().dropLast() {
            if escaped { out.append(ch); escaped = false }
            else if ch == "\\" { escaped = true }
            else { out.append(ch) }
        }
        return out
    }

    /// Control characters and line breaks become spaces; runs of white space
    /// collapse to one.
    private static func cleanName(_ name: String) -> String {
        let spaced = String(name.unicodeScalars.map { scalar -> Character in
            CharacterSet.controlCharacters.contains(scalar)
                || CharacterSet.newlines.contains(scalar) ? " " : Character(scalar)
        })
        return spaced.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    // MARK: - Validation

    /// ASCII characters allowed in a dot-atom (RFC 5322 `atext`).
    private static let atext = CharacterSet(
        charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789!#$%&'*+-/=?^_`{|}~")

    /// `local@domain` that Gmail takes: a dot-atom local part (or a quoted
    /// one) of at most 64 bytes, and a domain of at least two labels, each
    /// letters, digits and inner hyphens, with a non-numeric last label.
    /// Non-ASCII letters are allowed in both parts (RFC 6531/6532; the
    /// domain goes out in its `xn--` form). No white space or control
    /// characters anywhere.
    static func isValidAddress(_ address: String) -> Bool {
        guard address.utf8.count <= 254,
              let at = address.lastIndex(of: "@") else { return false }
        let local = String(address[..<at])
        let domain = String(address[address.index(after: at)...])
        return isValidLocalPart(local) && asciiDomain(domain) != nil
    }

    private static func isValidLocalPart(_ local: String) -> Bool {
        guard !local.isEmpty, local.utf8.count <= 64 else { return false }
        let scalars = local.unicodeScalars
        if local.count >= 2, local.hasPrefix("\""), local.hasSuffix("\"") {
            // quoted-string: printable characters and spaces, `\` escapes.
            var escaped = false
            for scalar in scalars.dropFirst().dropLast() {
                if CharacterSet.controlCharacters.contains(scalar) { return false }
                if escaped { escaped = false; continue }
                if scalar == "\\" { escaped = true }
                else if scalar == "\"" { return false }
            }
            return !escaped
        }
        guard !local.hasPrefix("."), !local.hasSuffix("."), !local.contains("..") else {
            return false
        }
        return scalars.allSatisfy { scalar in
            scalar == "." || atext.contains(scalar)
                || (scalar.value > 0x7F && !CharacterSet.whitespacesAndNewlines.contains(scalar)
                    && !CharacterSet.controlCharacters.contains(scalar)
                    && !CharacterSet.illegalCharacters.contains(scalar))
        }
    }

    /// The domain in ASCII (IDNA labels as `xn--` Punycode), lower-cased
    /// where it was Unicode; nil when it is not a host name.
    static func asciiDomain(_ domain: String) -> String? {
        guard !domain.isEmpty, domain.utf8.count <= 253 else { return nil }
        let labels = domain.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard labels.count >= 2 else { return nil }
        var out: [String] = []
        for label in labels {
            guard !label.isEmpty, !label.hasPrefix("-"), !label.hasSuffix("-") else { return nil }
            let ascii: String
            if label.unicodeScalars.allSatisfy(\.isASCII) {
                ascii = label
            } else {
                let normalized = label.precomposedStringWithCanonicalMapping.lowercased()
                guard normalized.unicodeScalars.allSatisfy({ scalar in
                    scalar.isASCII ? (CharacterSet.alphanumerics.contains(scalar) || scalar == "-")
                        : CharacterSet.alphanumerics.contains(scalar)
                            || CharacterSet.nonBaseCharacters.contains(scalar)
                }), let encoded = Punycode.encode(normalized) else { return nil }
                ascii = "xn--" + encoded
            }
            guard ascii.count <= 63, ascii.unicodeScalars.allSatisfy({ scalar in
                scalar.isASCII && (CharacterSet.alphanumerics.contains(scalar) || scalar == "-")
            }) else { return nil }
            out.append(ascii)
        }
        // A top-level domain is never all digits (`a@1.2.3.4` is no host name).
        guard let tld = out.last, !tld.allSatisfy(\.isNumber) else { return nil }
        return out.joined(separator: ".")
    }

    // MARK: - Writing

    /// `field: mailbox, mailbox` for the valid entries of `list`, folded;
    /// nil when none is valid (the header is then left out: an empty `To:`
    /// is no address list).
    static func line(_ field: String, _ list: String) -> String? {
        let mailboxes = entries(list).compactMap(\.mailbox)
        guard !mailboxes.isEmpty else { return nil }
        return fold("\(field): " + mailboxes.map(render).joined(separator: ", "))
    }

    /// `list` with a display name for each mailbox that has none of its
    /// own, as Gmail writes the name its chip shows: `name(address)`, when
    /// it can be written safely (`safeName`). Entries that are not
    /// mailboxes, and mailboxes with a name, stay as they are. The name
    /// goes in as a quoted string; `line` encodes it as it needs. A list
    /// whose quotes or comments do not balance (a draft's red chip `"Anna`)
    /// stays unnamed: split with quotes as text, a quoted name added next
    /// to the stray quote would cut its own mailbox apart.
    static func naming(_ list: String, name: (String) -> String?) -> String {
        guard syntax(Array(list)).balanced else { return list }
        return split(list).map { text in
            guard let mailbox = mailbox(text), mailbox.name.isEmpty,
                  let name = name(mailbox.address).flatMap({ safeName($0, for: mailbox.address) })
            else { return text }
            return quoted(name) + " <" + mailbox.address + ">"
        }.joined(separator: ", ")
    }

    /// `name`, white space collapsed, when it can be a display name for
    /// `address`: not empty or the address itself, no control or format
    /// character (CR, LF, NUL, bidi marks), at most `maxNameBytes`, and the
    /// mailbox it makes reads back, as written and as sent, as exactly
    /// `address`. Names come from contacts and from headers of incoming
    /// mail; one that fails is left out (DEC-290).
    static func safeName(_ name: String, for address: String) -> String? {
        guard !name.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains) else { return nil }
        let name = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !name.isEmpty, name.caseInsensitiveCompare(address) != .orderedSame,
              name.utf8.count <= maxNameBytes,
              let written = mailbox(quoted(name) + " <" + address + ">"),
              written == Mailbox(name: name, address: address),
              let line = line("To", quoted(name) + " <" + address + ">"),
              entries(String(line.dropFirst(4)).replacingOccurrences(of: "\r\n", with: ""))
                .map(\.mailbox?.address) == [renderAddress(address)]
        else { return nil }
        return name
    }

    /// A quoted name is never folded: this keeps the header line well
    /// under RFC 5322's 998 bytes.
    static let maxNameBytes = 200

    private static func quoted(_ name: String) -> String {
        "\"" + name.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    /// `From: mailbox` for a sender written as one mailbox (a name with an
    /// unquoted comma stays one name); nil when its address is not valid.
    static func fromLine(_ from: String) -> String? {
        mailbox(from).map { fold("From: " + render($0)) }
    }

    /// One mailbox as it goes in a header.
    static func render(_ mailbox: Mailbox) -> String {
        let address = renderAddress(mailbox.address)
        let name = cleanName(mailbox.name)
        guard !name.isEmpty, name.caseInsensitiveCompare(mailbox.address) != .orderedSame else {
            return address
        }
        return "\(phrase(name)) <\(address)>"
    }

    /// `address` with its domain in ASCII, as headers carry it.
    static func renderAddress(_ address: String) -> String {
        guard let at = address.lastIndex(of: "@"),
              let domain = asciiDomain(String(address[address.index(after: at)...])) else {
            return address
        }
        return String(address[..<at]) + "@" + domain
    }

    /// A display name: plain words as they are, ASCII with specials as a
    /// quoted string, anything non-ASCII as RFC 2047 encoded words.
    static func phrase(_ name: String) -> String {
        if name.unicodeScalars.allSatisfy(\.isASCII) {
            // `=?` stays quoted: a reader would decode it as RFC 2047.
            let plain = name.unicodeScalars.allSatisfy { $0 == " " || atext.contains($0) }
                && !name.contains("=?")
            if plain { return name }
            let escaped = name.replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: "\"", with: "\\\"")
            return "\"\(escaped)\""
        }
        return encodedWords(name)
    }

    /// RFC 2047 B-encoded words, each at most 75 characters (45 bytes of
    /// UTF-8 per word), split between characters, separated by spaces so
    /// the header can fold between them.
    static func encodedWords(_ text: String) -> String {
        var words: [String] = []
        var chunk = ""
        for ch in text {
            if chunk.utf8.count + String(ch).utf8.count > 45, !chunk.isEmpty {
                words.append(chunk)
                chunk = ""
            }
            chunk.append(ch)
        }
        if !chunk.isEmpty { words.append(chunk) }
        return words.map { "=?UTF-8?B?\(Data($0.utf8).base64EncodedString())?=" }
            .joined(separator: " ")
    }

    /// Folds a header line at spaces outside quoted strings and angle
    /// addresses, so each line stays within 78 bytes where it can
    /// (RFC 5322 §2.2.3). The fold is CRLF before the space.
    static func fold(_ line: String, limit: Int = 78) -> String {
        var lines: [String] = []
        var current = ""
        var pending = ""      // text since the last fold point
        var inQuote = false, escaped = false, angle = 0
        func flush() {
            if !current.isEmpty, current.utf8.count + pending.utf8.count > limit {
                lines.append(current)
                current = pending
            } else {
                current += pending
            }
            pending = ""
        }
        for ch in line {
            if ch == " ", !inQuote, angle == 0, !pending.isEmpty {
                flush()
            }
            pending.append(ch)
            if inQuote {
                if escaped { escaped = false }
                else if ch == "\\" { escaped = true }
                else if ch == "\"" { inQuote = false }
                continue
            }
            switch ch {
            case "\"": inQuote = true
            case "<": angle += 1
            case ">": angle = max(0, angle - 1)
            default: break
            }
        }
        flush()
        lines.append(current)
        return lines.joined(separator: "\r\n")
    }
}

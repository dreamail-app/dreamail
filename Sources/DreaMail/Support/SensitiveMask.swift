import Foundation

/// Replaces sensitive values with placeholders such as `[code-7f3a2c-1]` in
/// what a hosted model reads, and puts the values back in what the user sees
/// (DEC-300). `LLMClient.stream` is the only place that masks and restores.
///
/// One mask holds the values of one request, or of one Ask AI chat, in memory
/// only. The middle part is random, so mail cannot guess a placeholder.
final class SensitiveMask: @unchecked Sendable {
    /// Shown for a placeholder that stands for nothing (the model changed or
    /// made it up) or that may not be restored where it is: it says that
    /// something is missing, where an empty text would hide it.
    static let fallback = "[hidden value]"

    private enum Slot: Hashable { case user(String), assistant(String), arguments(String), tool(String) }

    private let lock = NSLock()
    let nonce: String
    private var values: [String] = []
    private var tokens: [String: String] = [:]
    /// Values also replaced where nothing around them gives them away: as
    /// a whole word, or (once the app showed them) even inside one.
    private var spread: Set<String> = []
    private var anywhere: Set<String> = []
    /// What was sent for each text. A text already sent never changes, even
    /// when a later message shows that it held a value: Claude's thinking
    /// and the prompt cache are bound to it (DEC-271).
    private var sent: [Slot: String] = [:]

    private let tokenLike: NSRegularExpression
    private let ownToken: NSRegularExpression

    init(nonce: String = String(format: "%06x", UInt32.random(in: 0...0xFFFFFF))) {
        self.nonce = nonce
        let kinds = SensitiveValues.Kind.allCases.map(\.rawValue).joined(separator: "|")
        // With this mask's nonce, however the model changed the rest; then
        // the same shape with another nonce or none.
        tokenLike = SensitiveValues.regex(
            #"\\?\[[^\[\]\n]{0,24}?"# + nonce + #"[^\[\]\n]{0,12}\]"#
                + "|(?:(?:\(kinds))[-_])?" + nonce + #"(?:[-_][0-9]+)?"#
                + #"|\\?\[(?:"# + kinds + #")-(?:[0-9a-z]{1,8}-)?[0-9]{1,6}\\?\]"#)
        ownToken = SensitiveValues.regex(#"\[(?:"# + kinds + ")-" + nonce + #"-[0-9]+\]"#)
    }

    var isEmpty: Bool { lock.withLock { values.isEmpty } }

    // MARK: - Out

    /// The messages as a hosted model gets them. The system prompt stays as it is.
    func masked(_ messages: [LLMMessage]) -> [LLMMessage] {
        lock.withLock {
            // Learn first: a value named in the last message is then hidden
            // in the earlier ones of the same request too.
            let new = messages.flatMap(Self.slots).filter { sent[$0] == nil }
            if new.count > 1 { new.forEach { _ = hidden($0) } }
            return messages.map { message in
                var copy = message
                switch message.role {
                case .system: break
                case .user: copy.text = wire(.user(message.text))
                case .assistant:
                    copy.text = wire(.assistant(message.text))
                    for index in copy.toolCalls.indices {
                        copy.toolCalls[index].argumentsJSON = wire(.arguments(copy.toolCalls[index].argumentsJSON))
                    }
                case .tool:
                    for index in copy.toolResults.indices {
                        copy.toolResults[index].content = wire(.tool(copy.toolResults[index].content))
                    }
                }
                return copy
            }
        }
    }

    private static func slots(_ message: LLMMessage) -> [Slot] {
        switch message.role {
        case .system: return []
        case .user: return [.user(message.text)]
        case .assistant: return [.assistant(message.text)] + message.toolCalls.map { .arguments($0.argumentsJSON) }
        case .tool: return message.toolResults.map { .tool($0.content) }
        }
    }

    private func wire(_ slot: Slot) -> String {
        if let known = sent[slot] { return known }
        let text = hidden(slot)
        sent[slot] = text
        return text
    }

    private func hidden(_ slot: Slot) -> String {
        switch slot {
        case .assistant(let text): return hide(text) { $1 }
        case .arguments(let text): return hideJSON(text) { $1 } ?? hide(text) { $1 }
        case .user(let text): return explained(hide(text) { $1 })
        // The JSON strings one by one, then across them: a subject can name
        // the code that the snippet starts with.
        case .tool(let text): return explained(hideTool(text) { $1 })
        }
    }

    /// Tells the model what the placeholders in `text` are.
    private func explained(_ text: String) -> String {
        guard let match = ownToken.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return text }
        let token = (text as NSString).substring(with: match.range)
        return "DreaMail note: tokens like \(token) stand for real values hidden from you; the user sees the values. To use one, copy its token exactly.\n\n" + text
    }

    /// `text` without sensitive values, for a trace on screen.
    func redacted(_ text: String) -> String {
        lock.withLock {
            // A JSON object keeps its shape: only its strings change.
            if (try? AskAITools.decodeArguments(text)) != nil,
               let json = hideJSON(text, { _, _ in Self.fallback }) { return json }
            return hideTool(text) { _, _ in Self.fallback }
        }
    }

    /// Replaces every sensitive value; `replacement` gets the value and its token.
    /// `rawJSON`: `text` is JSON source whose strings were already read, so a
    /// backslash is an escape and never part of a password.
    private func hide(_ text: String, rawJSON: Bool = false, _ replacement: (String, String) -> String) -> String {
        guard !text.isEmpty else { return text }
        let ns = text as NSString
        let whole = NSRange(location: 0, length: ns.length)
        // Tokens already in the text (the second pass on a tool result).
        let own = ownToken.matches(in: text, range: whole).map(\.range).filter { value(of: ns.substring(with: $0)) != nil }
        let lookalikes = tokenLike.matches(in: text, range: whole).map {
            SensitiveValues.Match(range: $0.range, kind: .text)
        }
        // Blanked for the search: the word "code" in a token is no keyword.
        let scanned = NSMutableString(string: text)
        for range in own { scanned.replaceCharacters(in: range, with: String(repeating: "-", count: range.length)) }
        let values = SensitiveValues.find(in: own.isEmpty ? text : scanned as String).filter {
            !rawJSON || $0.kind != .password || !ns.substring(with: $0.range).contains("\\")
        }
        let found = Self.merged(values + lookalikes, avoiding: own)
        for match in found { _ = token(for: ns.substring(with: match.range), kind: match.kind) }
        var all = Self.merged(found + knownValues(in: text, ns), avoiding: own)
        guard !all.isEmpty else { return text }
        // Inside an address no value comes back (`restored`), so there the
        // whole address is the value.
        let addresses = SensitiveValues.addresses(in: text)
        var walked = NSRange(location: 0, length: 0)
        all = Self.merged(all + all.compactMap { wholeAddress(around: $0.range, ns, addresses, &walked) }, avoiding: own)
        var out = "", last = 0
        for match in all {
            let value = ns.substring(with: match.range)
            out += ns.substring(with: NSRange(location: last, length: match.range.location - last))
            out += replacement(value, token(for: value, kind: match.kind))
            last = NSMaxRange(match.range)
        }
        return out + ns.substring(from: last)
    }

    private static let edges = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"“”«»<>()[]{}"))

    /// The address `range` is part of, nil when it is not inside one.
    /// `walked` is the last word read here: for its other values only what
    /// follows is read, as reading it all for each would be quadratic.
    private func wholeAddress(around range: NSRange, _ ns: NSString, _ addresses: [NSRange],
                              _ walked: inout NSRange) -> SensitiveValues.Match? {
        // Sorted: the first address that ends after the start of `range`.
        var low = 0, high = addresses.count
        while low < high {
            let middle = (low + high) / 2
            if NSMaxRange(addresses[middle]) > range.location { high = middle } else { low = middle + 1 }
        }
        if low < addresses.count, addresses[low].location < NSMaxRange(range) {
            return .init(range: addresses[low], kind: .link)
        }
        func isEdge(_ index: Int) -> Bool {
            Unicode.Scalar(ns.character(at: index)).map(Self.edges.contains) ?? false
        }
        // An address without "https://". Bounded: a longer one is no address.
        let isFirst = range.location >= NSMaxRange(walked)
        if isFirst {
            var start = range.location, end = NSMaxRange(range)
            while start > 0, range.location - start < 2_000, !isEdge(start - 1) { start -= 1 }
            while end < ns.length, end - NSMaxRange(range) < 2_000, !isEdge(end) { end += 1 }
            walked = NSRange(location: start, length: end - start)
        }
        let rest = max(0, NSMaxRange(walked) - NSMaxRange(range))
        let after = ns.substring(with: NSRange(location: NSMaxRange(range), length: isFirst ? rest : min(rest, 256)))
        let before = isFirst
            ? ns.substring(with: NSRange(location: walked.location, length: range.location - walked.location)) : ""
        guard (isFirst && Self.isWebAddress(before + " " + after)) || Self.continuesAddress(after) else { return nil }
        let whole = SensitiveValues.trimmedEnd(walked, ns)
        return .init(range: NSUnionRange(whole, range), kind: .link)
    }

    private static let chunk = SensitiveValues.regex(#"\S+"#)
    private static let alphanumeric = SensitiveValues.regex(#"[\p{L}\p{N}]+"#)
    private static let wrappers = CharacterSet(charactersIn: "\"'“”‘’«»()[]{}<>*_`,.;:")

    /// Where a value already hidden stands again. Dictionary lookups, so the
    /// cost does not grow with the number of values.
    private func knownValues(in text: String, _ ns: NSString) -> [SensitiveValues.Match] {
        guard !spread.isEmpty || !anywhere.isEmpty else { return [] }
        let whole = NSRange(location: 0, length: ns.length)
        var found: [SensitiveValues.Match] = []
        for value in anywhere {
            var rest = whole
            while case let range = ns.range(of: value, options: .literal, range: rest), range.location != NSNotFound {
                found.append(.init(range: range, kind: .text))
                rest = NSRange(location: NSMaxRange(range), length: ns.length - NSMaxRange(range))
            }
        }
        for match in Self.chunk.matches(in: text, range: whole) {
            let word = ns.substring(with: match.range)
            for candidate in [word, word.trimmingCharacters(in: Self.wrappers)] where spread.contains(candidate) {
                found.append(.init(range: ns.range(of: candidate, options: .literal, range: match.range), kind: .text))
                break
            }
        }
        return found + Self.alphanumeric.matches(in: text, range: whole).filter {
            // A password can also be the name in someone's address
            // ("anna80@example.com"): the address is not the secret.
            spread.contains(ns.substring(with: $0.range)) && !Self.isMailboxName($0.range, ns)
        }.map { .init(range: $0.range, kind: .text) }
    }

    private static let mailboxRest = SensitiveValues.regex(#"^[\w.+-]{0,64}@[\w-]+\."#)
    private static func isMailboxName(_ range: NSRange, _ ns: NSString) -> Bool {
        let end = NSMaxRange(range)
        let after = ns.substring(with: NSRange(location: end, length: min(130, ns.length - end)))
        return mailboxRest.firstMatch(in: after, range: NSRange(location: 0, length: (after as NSString).length)) != nil
    }

    /// In order, overlapping ones joined, those that touch `avoided` dropped.
    private static func merged(_ matches: [SensitiveValues.Match], avoiding avoided: [NSRange]) -> [SensitiveValues.Match] {
        let avoided = avoided.sorted { $0.location < $1.location }
        var next = 0
        var out: [SensitiveValues.Match] = []
        for match in matches.sorted(by: { $0.range.location < $1.range.location }) {
            while next < avoided.count, NSMaxRange(avoided[next]) <= match.range.location { next += 1 }
            if next < avoided.count, avoided[next].location < NSMaxRange(match.range) { continue }
            if let last = out.last, NSIntersectionRange(last.range, match.range).length > 0 {
                if match.range.length > last.range.length { out[out.count - 1].kind = match.kind }
                out[out.count - 1].range = NSUnionRange(last.range, match.range)
            } else {
                out.append(match)
            }
        }
        return out
    }

    private func token(for value: String, kind: SensitiveValues.Kind) -> String {
        if let known = tokens[value] { return known }
        values.append(value)
        let token = "[\(kind.rawValue)-\(nonce)-\(values.count)]"
        tokens[value] = token
        // A password that is a plain word ("welcome") stays hidden only where
        // it is stated: elsewhere it is the word. So does a short number
        // ("PIN 1500"): elsewhere it is a sum or a year.
        let shortNumber = value.count < 6 && value.allSatisfy(\.isNumber)
        if kind != .text, !shortNumber, kind != .password || SensitiveValues.isDistinct(value) { spread.insert(value) }
        return token
    }

    /// The app put values back in `text`, and it can return to the model with
    /// nothing around them that gives them away: a tool's answer that quotes
    /// its arguments, or the part of a stopped answer. From here on they are
    /// hidden everywhere, short numbers and plain words too, and inside a
    /// word: the model can glue one to letters.
    func showed(_ text: String) {
        lock.withLock { anywhere.formUnion(values.filter { text.range(of: $0, options: .literal) != nil }) }
    }

    private static let bareCode = SensitiveValues.regex(
        #"(?<![\p{L}\p{N}#€$£+/.,_-])(?<![0-9] )(?!(?:19|20)[0-9]{2}(?:0[1-9]|1[0-2])(?:[0-2][0-9]|3[01])(?![0-9]))[0-9]{6,8}(?![\p{L}\p{N}€$£/_-]|[.,][0-9]| [0-9])"#)

    /// Answers of a reopened chat. The mail that named a code is not stored,
    /// so a number that could be one is hidden with no word near it.
    func learn(answers: [String]) {
        lock.withLock {
            for text in answers {
                let ns = text as NSString
                for match in Self.bareCode.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                    let number = ns.substring(with: match.range)
                    if !VerificationCode.isLabelled(number, match.range, in: ns) { _ = token(for: number, kind: .code) }
                }
            }
        }
    }

    // MARK: - JSON

    /// `hide` on each string of the JSON in `text` (all of it, or the payload
    /// of a wrapped tool result), so an escaped line break or quote is not
    /// read as part of a value. Nil when `text` holds no JSON.
    private func hideJSON(_ text: String, _ replacement: (String, String) -> String) -> String? {
        guard let start = text.range(of: #"(?m)^[\[{]"#, options: .regularExpression)?.lowerBound,
              let end = text.lastIndex(where: { $0 == "]" || $0 == "}" }), start < end,
              let json = Self.mapStrings(String(text[start...end]), { hide($1, replacement) }) else { return nil }
        return text[..<start] + json + text[text.index(after: end)...]
    }

    private func hideTool(_ text: String, _ replacement: (String, String) -> String) -> String {
        let json = hideJSON(text, replacement)
        return hide(json ?? text, rawJSON: json != nil, replacement)
    }

    /// The JSON with each string value changed by `change` (its key first),
    /// nil when it is not JSON. As it was when nothing changed.
    private static func mapStrings(_ json: String, _ change: (String, String) -> String) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: Data(json.utf8)) else { return nil }
        var changed = false
        func walk(_ value: Any, key: String) -> Any {
            switch value {
            case let text as String:
                let new = change(key, text)
                if new != text { changed = true }
                return new
            case let list as [Any]: return list.map { walk($0, key: key) }
            case let object as [String: Any]:
                return Dictionary(uniqueKeysWithValues: object.map { ($0, walk($1, key: $0)) })
            default: return value
            }
        }
        let mapped = walk(root, key: "")
        guard changed else { return json }
        guard let data = try? JSONSerialization.data(
            withJSONObject: mapped, options: [.sortedKeys, .withoutEscapingSlashes]) else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: - Back

    /// The value a placeholder stands for, found by nonce and number, so a
    /// change of case, brackets or name does no harm.
    private func value(of token: String) -> String? {
        guard let range = token.range(of: nonce, options: .caseInsensitive) else { return nil }
        let digits = token[range.upperBound...].drop { !$0.isNumber }.prefix { $0.isNumber }
        guard let number = Int(digits), values.indices.contains(number - 1) else { return nil }
        return values[number - 1]
    }

    /// Puts the values back. `lead` and `next` are the text of the same word
    /// around `text`. Inside a web address a value is never put back: a mail
    /// could have the model build a link that carries it to a site. A hidden
    /// link comes back as the whole target of a Markdown link: it carries
    /// nothing that was not in it.
    func restored(_ text: String, lead: String = "", next: String = "", allowed: Bool = true) -> String {
        lock.withLock {
            let ns = text as NSString
            var out = "", last = 0, word = lead
            for match in tokenLike.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                let before = ns.substring(with: NSRange(location: last, length: match.range.location - last))
                word = Self.lead(Self.lastWord(before, after: word))
                let end = NSMaxRange(match.range)
                let after = ns.substring(with: NSRange(location: end, length: min(256, ns.length - end)))
                    + (ns.length - end < 256 ? next : "")
                let real = value(of: ns.substring(with: match.range))
                let isTarget = word == "](" && after.hasPrefix(")")
                    && real.flatMap { tokens[$0] }?.hasPrefix("[link-") == true
                let allowed = allowed && (isTarget
                    || (!Self.isWebAddress(word) && !Self.continuesAddress(withoutTokens(after))))
                let shown = (allowed ? real : nil) ?? Self.fallback
                out += before + shown
                word = Self.lastWord(shown, after: word)
                last = NSMaxRange(match.range)
            }
            return out + ns.substring(from: last)
        }
    }

    /// `index`, or the start of the placeholder it falls in.
    func tokenStart(in text: String, around index: String.Index) -> String.Index {
        tokenLike.matches(in: text, range: NSRange(text.startIndex..., in: text))
            .compactMap { Range($0.range, in: text) }
            .first { $0.lowerBound < index && index < $0.upperBound }?.lowerBound ?? index
    }

    /// The word `text` ends in, with `lead` when `text` has no space. In the
    /// target of a Markdown link, which can hold spaces, all of the target.
    static func lastWord(_ text: String, after lead: String) -> String {
        let all = lead + text
        if let open = all.range(of: "](", options: .backwards) {
            var depth = 0
            let target = all[open.upperBound...]
            let closed = target.contains("\n\n") || target.contains {
                depth += $0 == "(" ? 1 : $0 == ")" ? -1 : 0
                return depth < 0
            }
            if !closed { return String(all[open.lowerBound...]) }
        }
        guard let space = text.lastIndex(where: \.isWhitespace) else { return all }
        return String(text[text.index(after: space)...])
    }

    /// Whether text added to `word` would be part of a web or mail address,
    /// as `ComposeLinks.normalizeURL` makes them, or of a link's target. A
    /// query needs no dot: "16909060?c=" is an address too.
    static func isWebAddress(_ word: String) -> Bool {
        let word = dotted(word.lowercased())
        return ["](", "://", "www.", "http:", "https:", "mailto:"].contains { word.contains($0) }
            || (word.contains(".") && word.contains { "/?#&=".contains($0) })
            || (word.contains("?") && word.contains("="))
    }

    /// The short form of an address, with what still says where a link's
    /// target ends, and an "x" when that target has begun. Any other word
    /// stays as it is.
    static func lead(_ word: String) -> String {
        guard isWebAddress(word), word != "](" else { return word }
        return word.hasPrefix("](") ? "](x" + word.dropFirst(2).filter { "()\n".contains($0) } : "https://"
    }

    /// Browsers read these three as a dot in a site name.
    private static func dotted(_ text: String) -> String {
        text.replacingOccurrences(of: "[。．｡](?=[A-Za-z0-9])", with: ".", options: .regularExpression)
    }

    private static let addressRest = SensitiveValues.regex(#"^(?:[\w-]*(?:\.\p{L}{2,}|\.[\p{L}\p{N}-]+\.)|[\w.+-]*@)"#)

    /// Whether `after` makes the word before it the start of an address
    /// (".example.com", "@example.com").
    static func continuesAddress(_ after: String) -> Bool {
        let after = dotted(after)
        return addressRest.firstMatch(in: after, range: NSRange(after.startIndex..., in: after)) != nil
    }

    private func withoutTokens(_ text: String) -> String {
        tokenLike.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: "x")
    }

    /// Tool arguments as they run and as the confirm card shows them.
    func restoredArguments(_ json: String) -> String {
        guard !isEmpty else { return json }
        return Self.mapStrings(json) { key, text in
            let full = restored(text)
            guard full != text else { return text }
            guard AskAITools.restoresHiddenValue(key: key, text: full) else { return restored(text, allowed: false) }
            showed(full)
            return full
        } ?? json
    }

    /// Notes what the model wrote for the texts the app keeps, so the next
    /// request sends back exactly that.
    func remember(text: String, wire: String) { remember(.assistant(text), wire) }
    func remember(arguments: String, wire: String) { remember(.arguments(arguments), wire) }
    private func remember(_ slot: Slot, _ wire: String) {
        lock.withLock { if sent[slot] == nil { sent[slot] = wire } }
    }

    /// A provider's error can quote the request, cut anywhere.
    func withoutTokens(_ error: Error) -> Error {
        guard case LLMClientError.http(let status, let detail?) = error, !isEmpty else { return error }
        return LLMClientError.http(status, Self.withoutHalfToken(restored(detail, allowed: false)))
    }

    private static let halfToken: NSRegularExpression = {
        let kinds = SensitiveValues.Kind.allCases.map(\.rawValue)
        let starts = kinds.flatMap { kind in (1..<kind.count).map { String(kind.prefix($0)) } }
        return SensitiveValues.regex(
            #"\\?\[(?:(?:"# + kinds.joined(separator: "|") + #")(?:-[0-9a-z]{0,8}(?:-[0-9]*)?)?|"#
                + starts.joined(separator: "|") + ")(…?)$")
    }()

    /// `text` with a placeholder cut off at its end replaced.
    static func withoutHalfToken(_ text: String) -> String {
        halfToken.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text),
                                           withTemplate: fallback + "$1")
    }
}

/// Puts the values back in one streamed answer. Used by one stream at a time.
final class MaskRestorer: @unchecked Sendable {
    /// One channel of text. Holds back the last word, or an open bracket:
    /// either can be the start of a placeholder.
    private struct Channel {
        var held = ""
        var lead = ""

        mutating func push(_ piece: String, _ mask: SensitiveMask) -> String {
            held += piece
            // Longest text held: a placeholder, and once there is one also
            // the site name that could follow it.
            let window = held.range(of: mask.nonce, options: .caseInsensitive) == nil ? 64 : 256
            let tail = held.index(held.endIndex, offsetBy: -window, limitedBy: held.startIndex) ?? held.startIndex
            // After the last space, or the one before an open bracket: a
            // whole word shows whether a placeholder in it is in an address.
            let open = held.lastIndex(of: "[").flatMap { held[$0...].contains("]") ? nil : $0 } ?? held.endIndex
            let cut = held[..<open].lastIndex(where: \.isWhitespace).map { held.index(after: $0) } ?? held.startIndex
            // A long word with no space (an address, Chinese text): give out
            // what is before the window. Never half of a placeholder.
            return emit(upTo: mask.tokenStart(in: held, around: max(cut, tail)), mask)
        }

        mutating func finish(_ mask: SensitiveMask) -> String {
            defer { lead = "" }
            return SensitiveMask.withoutHalfToken(emit(upTo: held.endIndex, mask))
        }

        private mutating func emit(upTo cut: String.Index, _ mask: SensitiveMask) -> String {
            let ready = String(held[..<cut])
            held = String(held[cut...])
            guard !ready.isEmpty else { return "" }
            let shown = mask.restored(ready, lead: lead, next: String(held.prefix(256)))
            let word = SensitiveMask.lead(SensitiveMask.lastWord(shown, after: lead))
            lead = SensitiveMask.isWebAddress(word) ? word : String(word.suffix(24))
            return shown
        }
    }

    private let mask: SensitiveMask
    /// With nothing hidden, every piece passes as it comes.
    private let passes: Bool
    private var text = Channel()
    private var reasoning = Channel()
    private var wire = ""
    private var shown = ""

    init(_ mask: SensitiveMask) {
        self.mask = mask
        passes = mask.isEmpty
    }

    func events(for event: LLMEvent) -> [LLMEvent] {
        switch event {
        case .token(let piece):
            wire += piece
            if passes { shown += piece; return [event] }
            return flush(&reasoning, LLMEvent.reasoning) + token(text.push(piece, mask))
        case .reasoning(let piece):
            if passes { return [event] }
            let ready = reasoning.push(piece, mask)
            return ready.isEmpty ? [] : [.reasoning(ready)]
        case .toolCall(var call):
            let sent = call.argumentsJSON
            call.argumentsJSON = mask.restoredArguments(sent)
            mask.remember(arguments: call.argumentsJSON, wire: sent)
            return flushAll() + [.toolCall(call)]
        case .thinkingBlock, .error:
            // A thinking block goes back to the provider as it came.
            return flushAll() + [event]
        case .done:
            let rest = flushAll()
            mask.remember(text: shown, wire: wire)
            return rest + [event]
        }
    }

    private func token(_ ready: String) -> [LLMEvent] {
        shown += ready
        return ready.isEmpty ? [] : [.token(ready)]
    }

    private func flush(_ channel: inout Channel, _ event: (String) -> LLMEvent) -> [LLMEvent] {
        let rest = channel.finish(mask)
        return rest.isEmpty ? [] : [event(rest)]
    }

    private func flushAll() -> [LLMEvent] {
        flush(&reasoning, LLMEvent.reasoning) + token(text.finish(mask))
    }
}

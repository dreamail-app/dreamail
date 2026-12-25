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
    private let nonce: String
    private var values: [String] = []
    private var tokens: [String: String] = [:]
    /// Values also replaced where nothing around them gives them away.
    private var spread: Set<String> = []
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
            for slot in messages.flatMap(Self.slots) where sent[slot] == nil { _ = hidden(slot) }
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
        case .arguments(let text): return hideArguments(text) { $1 }
        case .user(let text): return explained(hide(text) { $1 })
        // The JSON strings one by one, then across them: a subject can name
        // the code that the snippet starts with.
        case .tool(let text): return explained(hide(hideJSON(text) { $1 }) { $1 })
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
        lock.withLock { hideArguments(text) { _, _ in Self.fallback } }
    }

    /// Replaces every sensitive value; `replacement` gets the value and its token.
    private func hide(_ text: String, _ replacement: (String, String) -> String) -> String {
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
        let found = Self.merged(SensitiveValues.find(in: own.isEmpty ? text : scanned as String) + lookalikes, avoiding: own)
        let foundTokens = found.map { token(for: ns.substring(with: $0.range), kind: $0.kind) }
        var all = Array(zip(found, foundTokens).map { ($0.range, $1) })
        if !spread.isEmpty {
            let known = Self.merged(knownValues(in: text, ns), avoiding: own + found.map(\.range))
            all += known.compactMap { match in tokens[ns.substring(with: match.range)].map { (match.range, $0) } }
            all.sort { $0.0.location < $1.0.location }
        }
        guard !all.isEmpty else { return text }
        var out = "", last = 0
        for (range, token) in all {
            out += ns.substring(with: NSRange(location: last, length: range.location - last))
            out += replacement(ns.substring(with: range), token)
            last = NSMaxRange(range)
        }
        return out + ns.substring(from: last)
    }

    private static let chunk = SensitiveValues.regex(#"\S+"#)
    private static let alphanumeric = SensitiveValues.regex(#"[\p{L}\p{N}]+"#)
    private static let wrappers = CharacterSet(charactersIn: "\"'“”‘’«»()[]{}<>*_`,.;:")

    /// Where a value already hidden stands again. Dictionary lookups, so the
    /// cost does not grow with the number of values.
    private func knownValues(in text: String, _ ns: NSString) -> [SensitiveValues.Match] {
        let whole = NSRange(location: 0, length: ns.length)
        var found: [SensitiveValues.Match] = []
        for match in Self.chunk.matches(in: text, range: whole) {
            let word = ns.substring(with: match.range)
            for candidate in [word, word.trimmingCharacters(in: Self.wrappers)] where spread.contains(candidate) {
                found.append(.init(range: ns.range(of: candidate, options: .literal, range: match.range), kind: .text))
                break
            }
        }
        return found + Self.alphanumeric.matches(in: text, range: whole).filter {
            spread.contains(ns.substring(with: $0.range))
        }.map { .init(range: $0.range, kind: .text) }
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
        // it is stated: elsewhere it is the word.
        if kind != .text, kind != .password || SensitiveValues.isDistinct(value) { spread.insert(value) }
        return token
    }

    // MARK: - JSON

    /// `hide` on each string of the JSON in `text` (all of it, or the payload
    /// of a wrapped tool result), so an escaped line break or quote is not
    /// read as part of a value. Text with no JSON comes back unchanged.
    private func hideJSON(_ text: String, _ replacement: (String, String) -> String) -> String {
        guard let start = text.range(of: #"(?m)^[\[{]"#, options: .regularExpression)?.lowerBound,
              let end = text.lastIndex(where: { $0 == "]" || $0 == "}" }), start < end,
              let json = Self.mapStrings(String(text[start...end]), { hide($1, replacement) }) else { return text }
        return text[..<start] + json + text[text.index(after: end)...]
    }

    /// A JSON object keeps its shape: only its strings change. Anything else
    /// is read as text too.
    private func hideArguments(_ text: String, _ replacement: (String, String) -> String) -> String {
        let strings = hideJSON(text, replacement)
        return (try? AskAITools.decodeArguments(text)) != nil ? strings : hide(strings, replacement)
    }

    /// The JSON with each string value changed by `change` (its key first),
    /// nil when it is not JSON or nothing changed.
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
        guard changed, let data = try? JSONSerialization.data(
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

    /// Puts the values back. `lead` is the text of the same word that came
    /// before `text`. Inside a web address a value is never put back: a mail
    /// could have the model build a link that carries it to a site.
    func restored(_ text: String, lead: String = "", allowed: Bool = true) -> String {
        lock.withLock {
            let ns = text as NSString
            var out = "", last = 0, word = lead
            for match in tokenLike.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                let before = ns.substring(with: NSRange(location: last, length: match.range.location - last))
                word = Self.lastWord(before, after: word)
                let value = allowed && !Self.isWebAddress(word) ? value(of: ns.substring(with: match.range)) : nil
                let shown = value ?? Self.fallback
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

    /// The word `text` ends in, with `lead` when `text` has no space.
    static func lastWord(_ text: String, after lead: String) -> String {
        guard let space = text.lastIndex(where: \.isWhitespace) else { return lead + text }
        return String(text[text.index(after: space)...])
    }

    static func isWebAddress(_ word: String) -> Bool {
        let bare = word.replacingOccurrences(of: "dreamail://", with: "", options: .caseInsensitive)
        return bare.contains("://") || bare.lowercased().contains("www.")
            || (bare == word && word.contains(".") && word.contains("/"))
    }

    /// Tool arguments as they run and as the confirm card shows them.
    func restoredArguments(_ json: String) -> String {
        guard !isEmpty else { return json }
        return Self.mapStrings(json) { key, text in
            let full = restored(text)
            return AskAITools.restoresHiddenValue(key: key, text: full) ? full : restored(text, allowed: false)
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
        /// Longest text held: longer than any placeholder.
        static let window = 64

        mutating func push(_ piece: String, _ mask: SensitiveMask) -> String {
            held += piece
            let tail = held.index(held.endIndex, offsetBy: -Self.window, limitedBy: held.startIndex) ?? held.startIndex
            var cut = held.lastIndex(where: \.isWhitespace).map { held.index(after: $0) } ?? held.startIndex
            if let open = held.lastIndex(of: "["), !held[open...].contains("]") { cut = min(cut, open) }
            // A long word with no space (an address, Chinese text): give out
            // what is before the window. Never half of a placeholder.
            cut = mask.tokenStart(in: held, around: max(cut, tail))
            if cut > held.startIndex, held[held.index(before: cut)] == "\\" { cut = held.index(before: cut) }
            return emit(upTo: cut, mask)
        }

        mutating func finish(_ mask: SensitiveMask) -> String {
            defer { lead = "" }
            return SensitiveMask.withoutHalfToken(emit(upTo: held.endIndex, mask))
        }

        private mutating func emit(upTo cut: String.Index, _ mask: SensitiveMask) -> String {
            let ready = String(held[..<cut])
            held = String(held[cut...])
            guard !ready.isEmpty else { return "" }
            let shown = mask.restored(ready, lead: lead)
            let word = SensitiveMask.lastWord(shown, after: lead)
            lead = SensitiveMask.isWebAddress(word) ? "https://" : String(word.suffix(24))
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

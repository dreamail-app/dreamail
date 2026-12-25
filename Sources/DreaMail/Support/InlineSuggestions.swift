import Foundation

/// What compose knows about the message being written, read when a
/// suggestion request is about to be sent (never on each keystroke).
struct InlineSuggestionContext: Equatable, Sendable {
    var subject = ""
    /// Recipient tokens as typed (`Name <address>` or an address): names
    /// let the model pick the right greeting gender and number.
    var recipients: [String] = []
    /// In a reply: the sender and authored text of the message replied to.
    var quotedFrom = ""
    var quotedBody = ""
    /// The user's own earlier messages to these recipients (authored text
    /// only), for language and register.
    var ownerSamples: [String] = []
}

/// What the body editor needs from compose for writing suggestions.
struct InlineSuggestionSource {
    /// Setting on, AI available, no encryption, no `/` picker. Read on
    /// every edit and again after the pause.
    var isAvailable: () -> Bool
    var context: @MainActor () async -> InlineSuggestionContext
}

/// Gmail Smart Compose-style writing suggestions (PR A3): after a pause at
/// the end of a word, one short continuation drawn as ghost text.
enum InlineSuggestions {
    /// Settings → AI → "Writing suggestions". Off by default (DEC-149): each
    /// pause sends the text before the caret to the model provider.
    static let settingKey = "ai.writingSuggestions"
    static let debounce: Duration = .milliseconds(400)
    /// Most characters of the draft sent, counted back from the caret.
    static let prefixLimit = 2_000
    static let quotedLimit = 3_000
    static let sampleCount = 3
    static let maxSuggestionLength = 120
    /// Output cap for local models (`num_predict`); hosted ones are asked
    /// for one short sentence in the prompt.
    static let maxOutputTokens = 48

    /// Never with Encrypt on (or decrypted mail in the draft), never with the
    /// setting off, never with the AI switch off.
    static func available(settingOn: Bool, encrypting: Bool,
                          aiEnabled: Bool = AIFeatures.isEnabled) -> Bool {
        aiEnabled && settingOn && !encrypting
    }

    /// The text sent for a suggestion, or nil when the caret is not at the
    /// end of a word at the end of a line (the ghost is drawn after the
    /// caret, so text after it on the line would sit under the ghost).
    static func requestPrefix(text: String, caretUTF16: Int) -> String? {
        let ns = text as NSString
        guard caretUTF16 > 0, caretUTF16 <= ns.length else { return nil }
        if caretUTF16 < ns.length {
            let next = ns.character(at: caretUTF16)
            guard next == 0x0A || next == 0x0D else { return nil }
        }
        let head = ns.substring(to: caretUTF16)
        guard let last = head.last, last.isLetter || last.isNumber else { return nil }
        // Not inside quoted text, and not on a word or two of nothing.
        let lineStart = ns.lineRange(for: NSRange(location: caretUTF16, length: 0)).location
        let line = ns.substring(with: NSRange(location: lineStart, length: caretUTF16 - lineStart))
        guard !line.trimmingCharacters(in: .whitespaces).hasPrefix(">") else { return nil }
        guard head.trimmingCharacters(in: .whitespacesAndNewlines).count >= 3 else { return nil }
        // A signed-off mail has nothing to continue (as in Gmail).
        guard ComposeSignature.lastDelimiter(in: head) == nil, !endsWithSignOff(head) else { return nil }
        guard !endsInData(head) else { return nil }
        // Mid-draft the model sees only the text above and starts a new
        // paragraph: stay quiet, as Gmail does.
        guard !hasMailBelow(ns.substring(from: caretUTF16)) else { return nil }
        return String(head.suffix(prefixLimit))
    }

    /// What is left of `suggestion` once `typed` is typed, nil when `typed`
    /// is not its start. Compared by whole characters: "e" does not start "é".
    static func rest(of suggestion: String, after typed: String) -> String? {
        guard !typed.isEmpty, suggestion.hasPrefix(typed) else { return nil }
        return String(suggestion.dropFirst(typed.count))
    }

    /// True when the text after the caret holds more of the mail: more
    /// than blank lines, a sign-off ("Grazie,\nFabio", "- F"), the
    /// signature block and the quoted original.
    static func hasMailBelow(_ tail: String) -> Bool {
        var tail = tail
        if let quote = ComposeQuote.quoteStart(in: tail) { tail = String(tail[..<quote]) }
        if let signature = ComposeSignature.lastDelimiter(in: tail) {
            tail = String(tail[..<signature.blockStart])
        }
        let lines = tail.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !$0.hasPrefix(">") }
        guard let first = lines.first else { return false }
        // The sign-off must start right below: "." stands for the text above it.
        let signOff = lines.count <= 4 && (lines.count == 1 || opensWithClosing(first))
            && endsWithSignOff(".\n" + lines.joined(separator: "\n"))
        return !signOff
    }

    /// True when the caret's line is data, not prose: a guess there is
    /// noise. "importo: 1000€ lordi", "CF RSSMRA80A01H501U", or a short line
    /// under a "…:" line ("Dati:\nMario Rossi").
    static func endsInData(_ head: String) -> Bool {
        let lines = head.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        let line = lines.last ?? ""
        let words = line.split(separator: " ")
        // A short "label: value" line with a number in the value; "Nota: domani
        // non ci sono" and a colon after a sentence ("Ok. Ecco i dati: il") are prose.
        if words.count <= 6, let colon = line.range(of: ": "),
           line.distance(from: line.startIndex, to: colon.lowerBound) <= 25,
           !line[..<colon.lowerBound].contains(where: { ".!?".contains($0) }),
           line[colon.upperBound...].contains(where: \.isNumber) { return true }
        // Mostly numbers and codes.
        if words.filter({ $0.contains(where: \.isNumber) }).count * 2 >= words.count { return true }
        // Short lines right under a "…:" line, unless the sentence goes on in
        // lowercase ("Ti spiego il motivo:\nil fornitore").
        guard words.count <= 4 else { return false }
        var below = line
        for above in lines.dropLast().reversed() {
            if above.hasSuffix(":") { return below.first?.isLowercase != true }
            if above.isEmpty || above.split(separator: " ").count > 4 { return false }
            below = above
        }
        return false
    }

    /// Closings, compared lowercased with the start of a line.
    static let closings: Set<String> = [
        "ciao", "grazie", "grazie mille", "grazie ancora", "saluti", "cari saluti",
        "un saluto", "un caro saluto", "cordiali saluti", "distinti saluti", "cordialmente",
        "grazie in anticipo", "a presto", "a dopo", "un abbraccio", "baci", "buona giornata",
        "buona serata", "best", "best regards", "kind regards", "regards", "warm regards",
        "best wishes", "thanks", "thank you", "many thanks", "thanks again", "thanks in advance",
        "cheers", "sincerely",
        "yours sincerely", "yours", "all the best", "talk soon", "take care", "love",
    ]

    /// True when the text ends with a dash and a name ("- F", "-- Fabio",
    /// "— F."), or with a closing and at most three short lines after it
    /// ("Ciao,\n- F", "Best,\nThe Acme team"). A closing that opens a
    /// sentence ("Grazie, resto a tua disposizione.") needs a name on the
    /// next line. A closing on the first line is a greeting
    /// ("Ciao,\nvolevo…"), not a sign-off.
    static func endsWithSignOff(_ head: String) -> Bool {
        let lines = head.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard let last = lines.last else { return false }
        func dashed(_ line: String?) -> Bool { line?.first.map { "-–—".contains($0) } == true }
        // Dash lines in a row are a list ("- Contratto\n- Fattura"), not a sign-off.
        if dashed(last), isName(last), !dashed(lines.dropLast().last) { return true }
        for back in 1...3 where back < lines.count {
            let closing = lines.count - back - 1
            guard lines[(closing + 1)...].allSatisfy({ $0.split(separator: " ").count <= 3 })
            else { return false }
            guard opensWithClosing(lines[closing]) else { continue }
            let exact = closings.contains(lines[closing].lowercased()
                .trimmingCharacters(in: CharacterSet(charactersIn: ",.!;: ")))
            return closing > 0 && (exact || isName(lines[closing + 1]))
        }
        return false
    }

    /// A closing alone ("Grazie,") or as the first clause of its line
    /// ("Grazie, resto a tua disposizione.", "Grazie mille e a presto.").
    /// "Grazie per il file" is not one.
    static func opensWithClosing(_ line: String) -> Bool {
        let line = line.lowercased()
        return closings.contains { closing in
            guard line.hasPrefix(closing) else { return false }
            let rest = line.dropFirst(closing.count)
            return rest.first.map { ",.!;:".contains($0) } ?? true
                || rest.hasPrefix(" e ") || rest.hasPrefix(" and ")
        }
    }

    /// One to three capitalised words or initials ("Fabio", "F.", "D'Angelo"),
    /// maybe after a dash: "Per quanto riguarda" and "L'allegato" are text.
    static func isName(_ line: String) -> Bool {
        let word = #"\p{Lu}(?:[\p{L}.-]|['’]\p{Lu})*"#
        return line.range(of: #"^(?:--?|[–—])?\s*"# + word + #"(?:\s+"# + word + "){0,2}$",
                          options: .regularExpression) != nil
    }

    /// Greeting completion keeps priority over a writing suggestion.
    static func ghost(greeting: String, suggestion: String) -> String {
        greeting.isEmpty ? suggestion : greeting
    }

    /// One line of model output made safe to draw and insert (no controls,
    /// zero-width or bidi characters), at most `maxSuggestionLength`
    /// characters cut at a word. A leading space is kept: it separates the
    /// suggestion from the word before the caret.
    static func cleaned(_ raw: String, prefix: String = "") -> String {
        var raw = raw
        // A reasoning model's inline thoughts; cut short (no end tag): nothing.
        if raw.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("<think") {
            guard let end = raw.range(of: "</think>") else { return "" }
            raw = String(raw[end.upperBound...])
        }
        let lines = raw.replacingOccurrences(of: "\r", with: "")
            .drop(while: { $0 == "\n" })
            .split(separator: "\n", maxSplits: 1, omittingEmptySubsequences: false)
        // The editor types straight apostrophes: a curly one could never be typed along.
        let first = dropUnseen(String(lines.first ?? "")).replacingOccurrences(of: "’", with: "'")
        // The limit only bounds the work; the cut at a word follows.
        var text = ChatText.line(first, limit: maxSuggestionLength * 4)
        guard !text.isEmpty, !isCommentary(text, prefix: prefix) else { return "" }
        // With no space, the text must finish the word before the caret
        // ("contrat" → "to"); a capital starts a new one, glued ("F" → "Nel caso").
        let partialWord = prefix.last.map { $0.isLetter || $0.isNumber } == true
        if partialWord, first.first?.isWhitespace != true, text.first?.isUppercase == true { return "" }
        if text.count > maxSuggestionLength {
            let cut = text.prefix(maxSuggestionLength)
            text = cut.lastIndex(of: " ").map { String(cut[..<$0]) } ?? String(cut)
        }
        return (first.first?.isWhitespace == true ? " " : "") + text
    }

    /// Drops what `ChatText.line` keeps but nobody would see in a ghost
    /// (soft hyphen, fillers, deprecated format marks, variation selectors
    /// for ideographs): Tab must never insert unseen text. The emoji joiner
    /// and U+FE0F stay.
    private static func dropUnseen(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter {
            switch $0.value {
            case 0x00AD, 0x034F, 0x180E, 0x2800, 0x206A...0x206F, 0xFFF9...0xFFFB, 0xE0100...0xE01EF: false
            default: true
            }
        }))
    }

    /// Text about the task rather than more of the email: it names the
    /// caret or the user, opens like an answer to a request, or quotes the
    /// draft back. The prompt allows an empty answer, so this stays short.
    static func isCommentary(_ text: String, prefix: String) -> Bool {
        // Openers stay case-sensitive: " sure" continues "I'm".
        let meta = #"(?i)\b(caret|cursor|cursore|the user|l'utente|smart compose)\b"#
            + #"|^(?-i:Sure|Certainly|Okay|Here is|Here's|Certo|Ecco)\b"#
        if text.trimmingCharacters(in: .whitespaces).range(of: meta, options: .regularExpression) != nil {
            return true
        }
        return quotedSpan.matches(in: text, range: NSRange(text.startIndex..., in: text)).contains {
            Range($0.range(at: 1), in: text).map { prefix.contains(text[$0]) } ?? false
        }
    }

    private static let quotedSpan = try! NSRegularExpression(pattern: #"["“«]([^"”»]{2,80})["”»]"#)

    static func context(subject: String, recipients: [String], original: Message?,
                        ownerSamples: [String]) -> InlineSuggestionContext {
        InlineSuggestionContext(
            subject: subject, recipients: recipients,
            quotedFrom: original?.fromHeader ?? "",
            quotedBody: original.map {
                String(LLMPrompts.authoredText($0).trimmingCharacters(in: .whitespacesAndNewlines)
                    .prefix(quotedLimit))
            } ?? "",
            // `styleContext` trims and caps each one.
            ownerSamples: Array(ownerSamples.prefix(sampleCount)))
    }

    static let liveFetch: InlineSuggestionController.Fetch = { prompt in
        var text = ""
        // No notice handler: a length cut is expected here and not worth a log line.
        for try await piece in LLMTaskRunner.stream(task: .suggest, prompt: prompt,
                                                    maxOutputTokens: maxOutputTokens,
                                                    onNotice: { _ in }) {
            text += piece
        }
        return text
    }
}

/// Debounce, single flight, cache and back-off for writing suggestions.
/// Never logs text.
@MainActor
final class InlineSuggestionController {
    /// Prompt in, the model's raw text out.
    typealias Fetch = @MainActor (String) async throws -> String

    static let cacheLifetime: TimeInterval = 120
    static let cacheLimit = 32
    /// After a failure (a 429 the client gave up on, a missing key, no
    /// Ollama), stop asking for this long.
    static let backoff: TimeInterval = 60
    /// Each ignored suggestion lengthens the pause by one step, up to
    /// 400 + 6 × 100 = 1,000 ms (DEC-299).
    static let ignoredStep: Duration = .milliseconds(100)
    static let maxIgnored = 6
    /// Characters typed past a hidden suggestion that make it an ignored one.
    static let ignoredAfter = 5
    /// This long without writing brings back the short pause.
    static let idleReset: TimeInterval = 600

    private struct Input: Equatable {
        var text: String
        var caret: Int

        /// The text added at `old`'s caret, nil when anything else changed.
        func insertion(since old: Input) -> String? {
            let ns = text as NSString
            guard caret > old.caret, caret <= ns.length else { return nil }
            let added = NSRange(location: old.caret, length: caret - old.caret)
            guard ns.replacingCharacters(in: added, with: "") == old.text else { return nil }
            return ns.substring(with: added)
        }
    }

    private let fetch: Fetch
    private let debounce: Duration
    private let now: () -> Date
    private var task: Task<Void, Never>?
    private var lastInput: Input?
    /// The same input may ask again after `cancel`.
    private var cancelled = false
    private var ignored = 0
    /// Characters typed since the last shown suggestion was hidden; nil once
    /// it is counted, accepted or replaced, so each one counts once. A new
    /// one counts the old one if anything was typed past it.
    private var typedPast: Int?
    private var lastWritten = Date.distantPast
    // shortcut: keyed by the prefix only, so a changed subject or recipient
    // can reuse an answer for up to `cacheLifetime`; key on the context too
    // if that shows.
    private var cache: [String: (text: String, at: Date)] = [:]
    private var pausedUntil: Date?

    var onSuggestion: ((String) -> Void)?
    private(set) var suggestion = "" {
        didSet {
            guard oldValue != suggestion else { return }
            if oldValue.isEmpty {
                if let past = typedPast, past > 0 { countIgnored() }
                typedPast = nil
            }
            onSuggestion?(suggestion)
        }
    }
    /// The wait before a request: longer after ignored suggestions.
    var pause: Duration { debounce + Self.ignoredStep * ignored }

    init(debounce: Duration = InlineSuggestions.debounce,
         now: @escaping () -> Date = Date.init,
         fetch: @escaping Fetch) {
        self.debounce = debounce
        self.now = now
        self.fetch = fetch
    }

    /// Every edit and caret move lands here. Typing the start of the ghost
    /// keeps the rest of it. Otherwise the previous request is cancelled and
    /// the ghost hidden; a new one is scheduled when the caret ends a word.
    /// `prompt` is asked after the pause, and nil means "not now" (setting
    /// off, encryption, greeting ghost showing, no focus).
    func inputChanged(text: String, caretUTF16: Int,
                      prompt: @escaping @MainActor (String) async -> String?) {
        let input = Input(text: text, caret: caretUTF16)
        guard cancelled || input != lastInput else { return }
        let date = now()
        if date.timeIntervalSince(lastWritten) >= Self.idleReset { ignored = 0 }
        if input.text != lastInput?.text { lastWritten = date }
        // Compares the whole body: only when something is there to follow.
        let follows = !suggestion.isEmpty || typedPast != nil
        let typed = follows ? lastInput.flatMap { input.insertion(since: $0) } ?? "" : ""
        if let rest = InlineSuggestions.rest(of: suggestion, after: typed) {
            suggestion = rest
            if !rest.isEmpty {
                lastInput = input
                return
            }
        }
        stop()
        lastInput = input
        cancelled = false
        if let past = typedPast {
            typedPast = past + typed.count
            if past + typed.count >= Self.ignoredAfter { countIgnored() }
        }
        guard let prefix = InlineSuggestions.requestPrefix(text: text, caretUTF16: caretUTF16)
        else { return }
        let previous = task
        let pause = pause
        task = Task { [weak self] in
            // Single flight: the cancelled request ends before a new one starts.
            await previous?.value
            do { try await Task.sleep(for: pause) } catch { return }
            guard let self, !Task.isCancelled else { return }
            if let hit = self.cached(prefix) {
                self.suggestion = hit
                return
            }
            if let until = self.pausedUntil, self.now() < until { return }
            guard let request = await prompt(prefix), !Task.isCancelled else { return }
            do {
                let text = InlineSuggestions.cleaned(try await self.fetch(request), prefix: prefix)
                guard !Task.isCancelled else { return }
                self.remember(prefix, text)
                self.suggestion = text
            } catch {
                guard !Task.isCancelled, !(error is CancellationError) else { return }
                self.pausedUntil = self.now().addingTimeInterval(Self.backoff)
            }
        }
    }

    /// Hides the ghost and cancels the request (a key, a click, lost focus).
    /// `clearingCache` when suggestions became unavailable (setting off,
    /// Encrypt on): no earlier answer may come back.
    func cancel(clearingCache: Bool = false) {
        stop()
        cancelled = true
        if clearingCache {
            cache = [:]
            lastInput = nil
            typedPast = nil
        }
    }

    /// Esc on a shown suggestion: ignored at once.
    func dismiss() {
        guard !suggestion.isEmpty else { return }
        cancel()
        countIgnored()
    }

    /// Tab or → : the text to insert, or nil when there is none.
    func accept() -> String? {
        guard !suggestion.isEmpty else { return nil }
        let text = suggestion
        suggestion = ""
        cancel()
        ignored = 0
        return text
    }

    private func countIgnored() {
        typedPast = nil
        ignored = min(ignored + 1, Self.maxIgnored)
    }

    private func stop() {
        task?.cancel()
        if !suggestion.isEmpty { typedPast = 0 }
        suggestion = ""
    }

    private func cached(_ prefix: String) -> String? {
        guard let entry = cache[prefix],
              now().timeIntervalSince(entry.at) < Self.cacheLifetime else { return nil }
        // An empty answer is cached too: the same prefix is not asked again.
        return entry.text
    }

    private func remember(_ prefix: String, _ text: String) {
        let date = now()
        cache = cache.filter { date.timeIntervalSince($0.value.at) < Self.cacheLifetime }
        if cache.count >= Self.cacheLimit,
           let oldest = cache.min(by: { $0.value.at < $1.value.at })?.key {
            cache[oldest] = nil
        }
        cache[prefix] = (text, date)
    }
}

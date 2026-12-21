import Foundation
import NaturalLanguage

/// Gmail-style greeting ghost-text for the start of a compose body.
///
/// When the authored head is empty or a case-insensitive prefix of
/// `Hi/Hey/Hello {firstName},` (or the Italian `Ciao/Buongiorno/Gentile`
/// openers for an Italian conversation), offer the remainder as grey ghost text and
/// complete the full greeting on Tab. Pure so unit tests can drive matching
/// without AppKit.
enum GreetingAutocomplete {
    /// One live suggestion: the canonical full greeting and the grey suffix
    /// drawn after the caret.
    struct Suggestion: Equatable {
        /// Canonical text after Tab (`"Hi Alice, "`).
        var full: String
        /// Suffix drawn in tertiary label color (empty body → whole `full`).
        var ghost: String
    }

    /// Warmth of the message being replied to — steers the empty-body default
    /// opener (and the order used when the typed prefix is ambiguous).
    enum Tone: Equatable {
        /// Casual prior mail → prefer `Hey`.
        case casual
        /// Default / mixed signals → `Hi`.
        case neutral
        /// Formal prior mail → prefer `Hello`.
        case formal
    }

    /// Language of the greeting. Unknown conversation languages use English.
    enum Language: Equatable {
        case english
        case italian
    }

    /// Settings > Compose > Greeting suggestions. On by default: the ghost is
    /// local (no AI), unlike Gmail's Smart Compose-bound one.
    static let settingKey = "compose.greetingSuggestions"

    /// Further opener words completed with the name once typed. The user
    /// picks the gender ("Cara"/"Caro"); the code never guesses it.
    static func typedOpeners(for language: Language) -> [String] {
        switch language {
        case .english: return ["Dear", "Good morning", "Good afternoon"]
        case .italian:
            return ["Cara", "Caro", "Care", "Cari", "Carissima", "Carissimo",
                    "Gentilissima", "Gentilissimo", "Gent.mo", "Gent.ma", "Gent.mi", "Gent.me",
                    "Egregio", "Egregia", "Buonasera", "Salve"]
        }
    }

    /// Openers that take the full name, as "Gentile" does.
    private static let formalOpeners = ["Gentil", "Gent.", "Egreg"]

    /// The greeting the user's last sent mail to this person opened with,
    /// as written ("Cara Giovanna", "Gentile Giovanna Castellano"): any opener
    /// word of either language followed by the full or the first name. nil
    /// when it opens otherwise.
    static func habitGreeting(ofSentMail text: String?, firstName: String,
                              fullName: String = "") -> String? {
        let head = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let words = [Language.english, .italian].flatMap {
            openers(for: .neutral, language: $0) + typedOpeners(for: $0)
        }
        let lower = head.lowercased()
        for name in [fullName, firstName].map({ $0.trimmingCharacters(in: .whitespacesAndNewlines) })
        where !name.isEmpty {
            for word in words {
                let greeting = word + " " + name
                guard lower.hasPrefix(greeting.lowercased()) else { continue }
                if head.dropFirst(greeting.count).first?.isLetter ?? false { continue }
                return greeting
            }
        }
        return nil
    }

    /// Openers ordered for a tone and language: empty body + ambiguous
    /// `"H"`/`"He"`/`"C"` pick the first match in this list. Every opener of
    /// the language stays in every tone so a typed prefix always completes.
    static func openers(for tone: Tone, language: Language = .english) -> [String] {
        switch (language, tone) {
        case (.english, .casual): return ["Hey", "Hi", "Hello"]
        case (.english, .neutral): return ["Hi", "Hey", "Hello"]
        case (.english, .formal): return ["Hello", "Hi", "Hey"]
        // Neutral Italian: "Ciao" (Buongiorno is wrong after noon).
        case (.italian, .casual), (.italian, .neutral): return ["Ciao", "Buongiorno", "Gentile"]
        case (.italian, .formal): return ["Gentile", "Buongiorno", "Ciao"]
        }
    }

    /// Language of the message being replied to; only Italian is told apart,
    /// everything else (and too little text) is English as before.
    static func language(ofPreviousBody body: String) -> Language {
        let sample = String(body.trimmingCharacters(in: .whitespacesAndNewlines).prefix(800))
        guard !sample.isEmpty else { return .english }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(sample)
        return recognizer.dominantLanguage == .italian ? .italian : .english
    }

    /// Language of `text` when it is long enough to tell (nil otherwise):
    /// Italian, or English for any other language, as for a reply.
    static func detectedLanguage(of text: String, minLength: Int) -> Language? {
        let sample = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(800))
        guard sample.count >= minLength else { return nil }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(sample)
        guard let dominant = recognizer.dominantLanguage else { return nil }
        return dominant == .italian ? .italian : .english
    }

    /// Greeting language of a NEW message (a reply follows the previous body).
    /// Order: the latest mail exchanged with the first recipient, then the
    /// subject, then the Mac's first preferred language; English when that is
    /// not Italian. Never guessed from the address domain.
    static func language(newMessageRecentMail recentMail: String?, subject: String,
                         preferredLanguages: [String]) -> Language {
        if let recentMail, let found = detectedLanguage(of: recentMail, minLength: 20) { return found }
        if let found = detectedLanguage(of: subject, minLength: 12) { return found }
        return preferredLanguages.first?.lowercased().hasPrefix("it") == true ? .italian : .english
    }

    /// First whitespace-delimited token of a display name, without trailing
    /// `,` `;` `:` ("Rossi," never reaches the greeting).
    static func firstName(of name: String) -> String {
        let token = name.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: { $0.isWhitespace }).first.map(String.init) ?? ""
        return token.trimmingCharacters(in: CharacterSet(charactersIn: ",;:"))
    }

    /// Suffixes and titles that follow a comma ("Mario Rossi, PhD"): dropped, not put first.
    private static let nameSuffixes: Set<String> = [
        "phd", "jr", "sr", "md", "mba", "dr", "prof", "dott", "dottssa", "ing", "avv", "arch",
        "rag", "geom", "esq", "cpa", "ii", "iii", "iv",
        "inc", "llc", "ltd", "corp", "co", "gmbh", "ag", "srl", "spa", "sas", "snc",
    ]

    /// "Rossi, Mario" becomes "Mario Rossi" (Gmail greets "Hi Mario,"); a
    /// suffix after the comma ("Mario Rossi, PhD", "Rossi, Dott.") is dropped.
    /// Two or more commas stay as they are unless the trailing parts are only
    /// suffixes ("Rossi, Mario, PhD" gives "Mario Rossi"); no comma or an `@` stays too.
    static func normalizedDisplayName(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.contains("@") else { return trimmed }
        var parts = trimmed.split(separator: ",", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        // Trailing parts that are only suffixes (or empty) go first, then the one-comma rule.
        while parts.count > 1, parts.last!.split(whereSeparator: \.isWhitespace).allSatisfy({
            nameSuffixes.contains($0.lowercased().replacingOccurrences(of: ".", with: ""))
        }) { parts.removeLast() }
        guard parts.count == 2 else { return parts.count == 1 ? parts[0] : trimmed }
        return parts[0].isEmpty ? parts[1] : "\(parts[1]) \(parts[0])"
    }

    /// Role / shared-mailbox labels that must not become "Hi Backoffice,".
    /// Matched case-insensitively against a full display name or any token of
    /// it / the email local-part (whitespace, dots, underscores, hyphens split).
    static let genericMailboxLabels: Set<String> = [
        "backoffice", "back-office", "back_office",
        "noreply", "no-reply", "no_reply", "donotreply", "do-not-reply", "do_not_reply",
        "support", "help", "helpdesk", "help-desk",
        "info", "admin", "sales", "billing", "hello", "contact", "contacts",
        "team", "mail", "office", "ops", "hr", "finance", "accounting",
        "notifications", "notification", "alerts", "newsletter", "news",
        "mailer-daemon", "mailerdaemon", "postmaster", "daemon",
        "accounts", "account", "service", "services", "customerservice",
        "customer-service", "customersuccess", "success",
        "robot", "bot", "system", "automated", "auto",
        "reply", "segreteria", "ufficio", "assistenza", "amministrazione", "direzione",
        "supporto", "ordini", "fatturazione", "contabilita", "contabilità",
        "privacy", "careers", "orders", "webmaster",
        "reception", "marketing", "updates", "clienti", "personale",
        "didattica", "acquisti", "vendite", "commerciale", "prenotazioni", "booking",
        "bookings", "reservations", "payments", "invoices", "recruiting", "hiring",
        "stampa", "events", "eventi", "feedback", "enquiries", "inquiries",
        "postmaster", "abuse", "compliance", "procurement",
    ]

    /// Role words that are also surnames or ordinary name parts ("Steve Jobs",
    /// "Anna Care"): refused in an address local part only, never in a name.
    private static let localPartRoleLabels: Set<String> = [
        "jobs", "press", "care", "staff", "legal", "security", "customer", "general",
    ]

    /// True when `name` is safe to put after Hi/Hey (not empty, not email-shaped,
    /// not a role/shared mailbox like Backoffice / Support / noreply).
    static func isUsablePersonName(_ name: String) -> Bool {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { return false }
        // Full addresses and "John@host" local+domain tokens must not become
        // "Hi John@ormoni.bio," — contacts used to store those as display names.
        if n.contains("@") { return false }
        // Undecoded RFC 2047 encoded-words (`=?UTF-8?B?...?=`) must not leak
        // into the ghost if a From header ever arrives un-decoded.
        if n.contains("=?") { return false }
        if isGenericMailboxLabel(n) { return false }
        return true
    }

    /// True for role mailboxes ("Backoffice", "Customer Support", "no-reply").
    static func isGenericMailboxLabel(_ name: String) -> Bool {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let lower = trimmed.lowercased()
        if genericMailboxLabels.contains(lower) { return true }
        // Split "Customer Support" / "no-reply" / "mailer.daemon" into tokens.
        // Any role token is enough — "Customer Support" should not become a
        // greeting first name even though "Customer" alone is fine.
        let tokens = lower
            .split(whereSeparator: { $0.isWhitespace || $0 == "." || $0 == "_" || $0 == "-" })
            .map(String.init)
        return tokens.contains(where: { genericMailboxLabels.contains($0) })
    }

    /// Name + email from a recipient token (`"Alice <a@x.com>"` or bare
    /// address). Bare local parts become a title-cased guess (`john.doe` →
    /// `John Doe`) for non-greeting callers (snippets / BCC context). Greetings
    /// must not use that guess — see `explicitDisplayName(from:)` /
    /// `recipientFirstName`.
    static func person(from token: String) -> (name: String, email: String) {
        if let lt = token.firstIndex(of: "<"), let gt = token.firstIndex(of: ">"), lt < gt {
            let name = String(token[..<lt])
                .trimmingCharacters(in: CharacterSet(charactersIn: " \""))
            let email = String(token[token.index(after: lt)..<gt])
            return (normalizedDisplayName(name), email)
        }
        let email = token.trimmingCharacters(in: .whitespaces)
        // Keep empty local parts (`@host`) — default split drops empties and
        // would title-case the domain into a fake first name ("X" from @x.com).
        let local = email
            .split(separator: "@", maxSplits: 1, omittingEmptySubsequences: false)
            .first.map(String.init) ?? ""
        guard !local.isEmpty else { return ("", email) }
        let name = local
            .split(whereSeparator: { $0 == "." || $0 == "_" || $0 == "-" })
            .map { $0.prefix(1).uppercased() + $0.dropFirst() }
            .joined(separator: " ")
        return (name, email)
    }

    /// Like `person(from:)`, but bare addresses (and angle forms with empty
    /// display names) prefer a usable entry in `nameByEmail` over the
    /// title-cased local-part guess. Keys are lowercased emails.
    ///
    /// Angle-bracket tokens keep their explicit display name even when the
    /// map disagrees. Role / email-shaped map values are rejected via
    /// `isUsablePersonName` so snippets still fall back to the local-part
    /// guess rather than "Support".
    static func person(from token: String,
                       nameByEmail: [String: String]) -> (name: String, email: String) {
        let base = person(from: token)
        // Non-empty angle-bracket display name wins over the map.
        if explicitDisplayName(from: token) != nil {
            return base
        }
        let key = base.email.lowercased()
        if let mapped = nameByEmail[key], isUsablePersonName(mapped) {
            return (normalizedDisplayName(mapped), base.email)
        }
        return base
    }

    /// email (lowercased) → display name for snippet expansion.
    ///
    /// Starts from `contactEmailToName`, then overwrites with usable names
    /// parsed from `headerTokens` so reply-header names win over mined
    /// contacts (fresher on the message being replied to).
    static func nameByEmail(headerTokens: [String],
                            contactEmailToName: [String: String] = [:]) -> [String: String] {
        var map: [String: String] = [:]
        for (email, name) in contactEmailToName {
            let key = email.lowercased()
            guard !key.isEmpty, isUsablePersonName(name) else { continue }
            map[key] = name.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        for token in headerTokens {
            let email = MessageParser.emailAddress(token).lowercased()
            guard !email.isEmpty,
                  let name = explicitDisplayName(from: token),
                  isUsablePersonName(name) else { continue }
            map[email] = name
        }
        return map
    }

    /// Surname particles: never a first name, so `de.luca@` gives nothing.
    private static let surnameParticles: Set<String> = [
        "de", "di", "da", "del", "della", "van", "von", "le", "la", "mc", "mac",
    ]

    /// Display name only when the token used angle-bracket form
    /// (`"Alice <a@x.com>"`). Bare addresses return `nil`; the greeting's only
    /// local-part guess is `nameFromLocalPart`, applied last.
    static func explicitDisplayName(from token: String) -> String? {
        guard let lt = token.firstIndex(of: "<"),
              let gt = token.firstIndex(of: ">"),
              lt < gt else { return nil }
        let name = String(token[..<lt])
            .trimmingCharacters(in: CharacterSet(charactersIn: " \""))
        return name.isEmpty ? nil : name
    }

    /// First name for the greeting ghost.
    ///
    /// Preference order:
    /// 1. `headerName` — From display of the message being replied to (last
    ///    sender). Most accurate when contacts only know the bare address.
    /// 2. `contactName` — mined contact display name.
    /// 3. Explicit token display name (`"Alice <a@x.com>"`).
    /// 4. Last, only for a token without a display name: a clear
    ///    `first.last` local part (`nameFromLocalPart`).
    ///
    /// Never returns email-shaped or role/shared mailbox labels (Backoffice,
    /// Support, noreply, …). A single-word local part, no contact, no header → `""`.
    static func recipientFirstName(token: String,
                                   contactName: String?,
                                   headerName: String? = nil,
                                   guessFromAddress: Bool = true) -> String {
        firstName(of: recipientFullName(
            token: token, contactName: contactName, headerName: headerName,
            guessFromAddress: guessFromAddress))
    }

    /// Same choice as `recipientFirstName`, whole name ("Alice Smith"): the
    /// formal Italian opener uses it.
    static func recipientFullName(token: String,
                                  contactName: String?,
                                  headerName: String? = nil,
                                  guessFromAddress: Bool = true) -> String {
        let tokenName = explicitDisplayName(from: token)
        for raw in [headerName, contactName, tokenName] {
            guard let raw else { continue }
            let candidate = normalizedDisplayName(raw)
            guard isUsablePersonName(candidate) else { continue }
            if isUsablePersonName(firstName(of: candidate)) { return candidate }
        }
        return tokenName == nil && guessFromAddress ? nameFromLocalPart(person(from: token).email) : ""
    }

    /// True for an address typed to the end: an `@`, and a letter after the
    /// last dot of the domain (`anna@un.` and `anna@un` are still being typed).
    static func isCompleteAddress(_ text: String) -> Bool {
        guard let at = text.lastIndex(of: "@"), let dot = text[at...].lastIndex(of: ".") else { return false }
        return text[text.index(after: dot)...].first?.isLetter == true
    }

    /// Name guessed from a `first.last` local part, as Gmail does: at least
    /// two tokens split on `.`/`_`/`-` (`+tag` dropped), all letters only, the
    /// first of 2+ letters, no role label. Else `""` (`tomconerly`, `j.doe`,
    /// `info.office`, `no.reply`, `mario2.rossi`, `anna.2024`). So
    /// `rossi.anna` reads "Anna Rossi" (the given name leads, see `GivenNames`) and `anna-maria.rossi` reads "Anna Maria Rossi" and greets "Anna".
    static func nameFromLocalPart(_ email: String) -> String {
        let local = String(email.split(separator: "@", maxSplits: 1,
                                       omittingEmptySubsequences: false).first ?? "")
        let untagged = String(local.split(separator: "+", maxSplits: 1,
                                          omittingEmptySubsequences: false).first ?? "")
        let tokens = untagged.split(whereSeparator: { $0 == "." || $0 == "_" || $0 == "-" })
            .map(String.init)
        guard tokens.count >= 2, !isGenericMailboxLabel(untagged),
              !tokens.contains(where: { localPartRoleLabels.contains($0.lowercased()) }),
              let first = tokens.first, first.count >= 2,
              !surnameParticles.contains(first.lowercased()),
              tokens.allSatisfy({ $0.allSatisfy(\.isLetter) }) else { return "" }
        // `rossi.anna.maria` → "Anna Maria Rossi": the listed given names lead,
        // in order, then the rest. Address order stays when the first token is
        // already a given name (`maria.de.luca`) or none is listed.
        let ordered = GivenNames.contains(first) ? tokens : tokens.filter { GivenNames.contains($0) } + tokens.filter { !GivenNames.contains($0) }
        return ordered
            .map { $0.prefix(1).uppercased() + $0.dropFirst().lowercased() }
            .joined(separator: " ")
    }

    /// Guess tone from the prior message body (reply target). Looks at the
    /// opening line and a few casual/formal body signals — cheap heuristics,
    /// not an LLM. Empty / unknown → neutral.
    static func tone(ofPreviousBody body: String) -> Tone {
        let text = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return .neutral }

        // Opening line (skip blank / quoted-history noise).
        let firstLine = text
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first(where: { !$0.isEmpty && !$0.hasPrefix(">") && !$0.hasPrefix("On ")
                && !$0.lowercased().hasPrefix("il giorno ") })
            .map { String($0) } ?? ""
        let open = firstLine.lowercased()

        // Explicit openers on the first line win.
        if open.hasPrefix("ciao") || open.hasPrefix("ehi") {
            return .casual
        }
        // Italian formal openers ("Buongiorno" is formal here, as in business mail).
        if ["gentile", "gentilissim", "egregio", "spett", "illustre", "buongiorno",
            "buonasera", "buon pomeriggio"].contains(where: { open.hasPrefix($0) }) {
            return .formal
        }
        if open.hasPrefix("hey") || open.hasPrefix("hiya") || open.hasPrefix("yo ")
            || open == "yo" || open.hasPrefix("yo,") || open.hasPrefix("yo!") {
            return .casual
        }
        if open.hasPrefix("dear ") || open.hasPrefix("dear,") || open.hasPrefix("dear:")
            || open == "hello" || open.hasPrefix("hello ") || open.hasPrefix("hello,")
            || open.hasPrefix("hello!")
            || open.hasPrefix("good morning") || open.hasPrefix("good afternoon")
            || open.hasPrefix("good evening") {
            return .formal
        }
        if open.hasPrefix("hi ") || open.hasPrefix("hi,") || open == "hi"
            || open.hasPrefix("hi!") {
            // "Hi" alone is neutral; body signals may still push casual.
        }

        let sample = String(text.prefix(800)).lowercased()
        var casual = 0
        var formal = 0

        // Casual body markers. Avoid short substrings that hit normal words
        // (e.g. "ty!" inside "party!" / "warranty!").
        for token in ["lol", "haha", "hahaha", "lmao", "omg", "gonna", "wanna",
                      "thx", "thanks!", "can't wait", "so excited",
                      "ahah", "tvb", "a dopo!"] {
            if sample.contains(token) { casual += 1 }
        }
        if sample.contains("!!") { casual += 1 }
        // Common emoji / informal punctuation clusters.
        for ch in sample.unicodeScalars {
            if ch.value >= 0x1F300 && ch.value <= 0x1FAFF { casual += 1; break }
        }

        // Formal body markers.
        for token in ["best regards", "kind regards", "sincerely", "respectfully",
                      "please find", "pursuant", "to whom it may concern",
                      "looking forward to your response",
                      "cordiali saluti", "distinti saluti", "la ringrazio",
                      "in attesa di un suo riscontro", "resto a disposizione",
                      "la prego", "si prega di"] {
            if sample.contains(token) { formal += 2 }
        }
        if sample.contains("regards,") || sample.contains("yours truly") {
            formal += 1
        }

        if casual > formal { return .casual }
        if formal > casual { return .formal }
        return .neutral
    }

    /// Greeting templates for a resolved first name, ordered by tone.
    /// "Gentile" (and a formal "Buongiorno") take the full name when known:
    /// a first name alone sounds wrong in a formal Italian greeting.
    static func templates(firstName: String, fullName: String = "", tone: Tone = .neutral,
                          language: Language = .english) -> [String] {
        let name = firstName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isUsablePersonName(name) else { return [] }
        let full = fullName.trimmingCharacters(in: .whitespacesAndNewlines)
        let formalName = isUsablePersonName(full) ? full : name
        // Trailing space so Tab leaves the caret ready to keep typing.
        let words = openers(for: tone, language: language) + typedOpeners(for: language)
        return words.map { opener in
            let wantsFull = formalOpeners.contains(where: opener.hasPrefix) || (opener.hasPrefix("Buon") && tone == .formal)
            return "\(opener) \(wantsFull ? formalName : name), "
        }
    }

    /// Live ghost suggestion for the authored head (text before any quoted
    /// original). Requires the caret at the end of that head, a non-empty
    /// first name, and a single-line head that is a strict prefix of a
    /// greeting template (or empty → default opener for `tone`).
    static func suggestion(authoredBody: String,
                           caretUTF16: Int,
                           firstName: String,
                           fullName: String = "",
                           tone: Tone = .neutral,
                           language: Language = .english,
                           habitGreeting: String? = nil) -> Suggestion? {
        let templates = templates(
            firstName: firstName, fullName: fullName, tone: tone, language: language)
        guard var preferred = templates.first else { return nil }
        // The user's own opener with this person beats the tone default.
        if let habitGreeting { preferred = habitGreeting + ", " }

        // Greetings are a single line at the top of the message.
        guard !authoredBody.contains("\n") else { return nil }

        let ns = authoredBody as NSString
        // Do not clamp: a caret past the authored head (inside an expanded
        // reply quote) must not pretend it sits at end-of-head, or ghost/Tab
        // hijack mid-quote. Callers pass the head-only string + full-body
        // caret; equality with head length is the "typing the greeting" gate.
        guard caretUTF16 == ns.length else { return nil }

        if authoredBody.isEmpty {
            return Suggestion(full: preferred, ghost: preferred)
        }

        let typedLower = authoredBody.lowercased()
        let matches = templates.filter {
            let lower = $0.lowercased()
            return lower.hasPrefix(typedLower) && lower != typedLower
        }
        // Tone openers: first in preference order. Typed-only words (Cara,
        // Dear…) complete only when unambiguous, so gender is never guessed.
        let toneCount = openers(for: tone, language: language).count
        let toneMatch = matches.first { templates.firstIndex(of: $0).map { $0 < toneCount } ?? false }
        guard let full = toneMatch ?? (matches.count == 1 ? matches[0] : nil) else { return nil }

        let typedLen = ns.length
        let fullNS = full as NSString
        guard fullNS.length > typedLen else { return nil }
        // Remainder keeps template casing; Tab replaces the whole head with
        // `full` so mixed-case typing still lands on the canonical form.
        let ghost = fullNS.substring(from: typedLen)
        return Suggestion(full: full, ghost: ghost)
    }

    /// Body after accepting a suggestion: replace the authored head with
    /// `suggestion.full`, leave any quoted tail untouched.
    static func applying(_ suggestion: Suggestion,
                         toBody body: String,
                         authoredHeadEndUTF16: Int) -> (body: String, caretUTF16: Int) {
        let ns = body as NSString
        let headEnd = max(0, min(authoredHeadEndUTF16, ns.length))
        let tail = ns.substring(from: headEnd)
        // A recipient's name never brings an image place (DEC-276).
        let full = ComposeInlineImages.withoutPlaces(suggestion.full)
        return (full + tail, (full as NSString).length)
    }
}

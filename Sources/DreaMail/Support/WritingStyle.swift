import Foundation
import GRDB
import NaturalLanguage

/// How the user writes, as a hosted model is told it (#697, DEC-330): only
/// numbers, booleans and cases of the fixed lists below. `prompt` is the only
/// text made from it, so no word of an earlier message can get there; the one
/// text added to it is the sender name of Settings (DEC-333). Never add a
/// String here.
struct WritingHabits: Equatable, Sendable {
    enum Source: Equatable, Sendable { case recipients, language }

    enum Greeting: String, CaseIterable, Sendable {
        case ciao = "Ciao", caro = "Caro/Cara", buongiorno = "Buongiorno", buonasera = "Buonasera"
        case salve = "Salve", gentile = "Gentile", egregio = "Egregio/Egregia", spettabile = "Spettabile"
        case hi = "Hi", hey = "Hey", hello = "Hello", dear = "Dear"
        case goodMorning = "Good morning", goodAfternoon = "Good afternoon", goodEvening = "Good evening"
        case nothing = ""

        /// Lowercased, as mail writes it.
        var forms: [String] {
            switch self {
            case .nothing: return []
            case .caro: return ["caro", "cara", "cari", "care", "carissimo", "carissima", "carissimi", "carissime"]
            case .buongiorno: return ["buongiorno", "buon giorno"]
            case .buonasera: return ["buonasera", "buona sera"]
            case .gentile: return ["gentile", "gentili", "gentilissimo", "gentilissima", "gentilissimi",
                                   "gentilissime", "gent.mo", "gent.ma", "gent.mi", "gent.me"]
            case .egregio: return ["egregio", "egregia", "egregi", "egregie"]
            case .spettabile: return ["spettabile", "spett.le"]
            default: return [rawValue.lowercased()]
            }
        }
    }

    /// Who the greeting names.
    enum Addressee: String, Sendable {
        case nobody = "with no name"
        case firstName = "then the first name"
        case fullName = "then the full name"
        case titleAndSurname = "then the title and the surname"
        case role = "then a title or a role, with no name"
        case severalNames = "then the names"
        case everyone = "then a word for the whole group"
    }

    enum Closing: String, CaseIterable, Sendable {
        case cordialiSaluti = "Cordiali saluti", distintiSaluti = "Distinti saluti", cordialmente = "Cordialmente"
        case cariSaluti = "Cari saluti", unSaluto = "Un saluto", saluti = "Saluti", unAbbraccio = "Un abbraccio"
        case aPresto = "A presto", aDopo = "A dopo", grazie = "Grazie", grazieMille = "Grazie mille"
        case buonaGiornata = "Buona giornata", buonaSerata = "Buona serata", ciao = "Ciao", baci = "Baci"
        case bestRegards = "Best regards", kindRegards = "Kind regards", regards = "Regards"
        case bestWishes = "Best wishes", allTheBest = "All the best", best = "Best", yours = "Yours"
        case sincerely = "Sincerely", yoursFaithfully = "Yours faithfully", thanks = "Thanks"
        case thankYou = "Thank you", cheers = "Cheers", talkSoon = "Talk soon", seeYou = "See you"
        case takeCare = "Take care", love = "Love"
        case nothing = ""

        var forms: [String] {
            let own = rawValue.lowercased()
            switch self {
            case .nothing: return []
            case .cariSaluti: return [own, "un caro saluto"]
            case .cordialiSaluti: return [own, "un cordiale saluto"]
            case .grazie: return [own, "grazie ancora", "grazie in anticipo"]
            case .grazieMille: return [own, "mille grazie"]
            case .kindRegards: return [own, "warm regards"]
            case .sincerely: return [own, "yours sincerely", "sincerely yours"]
            case .thanks: return [own, "many thanks", "thanks again", "thanks in advance"]
            case .seeYou: return [own, "see you soon"]
            default: return [own]
            }
        }
    }

    enum Address: String, Sendable { case tu, lei = "Lei" }

    enum Frequency: String, Sendable {
        case never, sometimes, often

        init(_ count: Int, of total: Int) {
            self = count == 0 ? .never : count * 2 < total ? .sometimes : .often
        }
    }

    /// One message's habits. A nil part could not be told and does not count.
    struct OfMessage: Equatable, Sendable {
        var greeting: Greeting?
        var addressee = Addressee.nobody
        var closing: Closing?
        var signs: SenderName.Form?
        var words: Int
        var sentences: Int
        var address: Address?
        var register: HelpMeWrite.Register?
        var hasList: Bool
        var hasExclamation: Bool
        var hasEmoji: Bool
    }

    var source: Source
    var greeting: Greeting?
    var addressee: Addressee?
    var closing: Closing?
    var signs: SenderName.Form?
    var words: Int
    var wordsPerSentence: Int
    var address: Address?
    var register: HelpMeWrite.Register?
    var lists: Frequency
    var exclamations: Frequency
    var emoji: Frequency

    /// What is usual in `messages`, newest first; nil without any.
    init?(_ messages: [OfMessage], source: Source) {
        guard !messages.isEmpty else { return nil }
        self.source = source
        greeting = Self.usual(messages.compactMap(\.greeting))
        let greeted = messages.filter { [greeting] in $0.greeting != nil && $0.greeting == greeting }
        addressee = Self.usual(greeted.map(\.addressee))
        closing = Self.usual(messages.compactMap(\.closing))
        // A name leaves the Mac: only what two messages and most of them say.
        // "None" needs most of all messages: a nickname is not told, not absent.
        let signed = messages.compactMap(\.signs)
        signs = Self.usual(signed).flatMap { form in
            let votes = signed.filter { $0 == form }.count
            return votes > 1 && votes * 2 > (form == .nothing ? messages.count : signed.count) ? form : nil
        }
        // Rounded: a typical length, not one message's.
        words = max(5, (Self.median(messages.map(\.words)) + 5) / 10 * 10)
        wordsPerSentence = max(1, Self.median(messages.map { $0.words / max(1, $0.sentences) }))
        address = Self.usual(messages.compactMap(\.address))
        register = Self.usual(messages.compactMap(\.register))
        lists = Frequency(messages.filter(\.hasList).count, of: messages.count)
        exclamations = Frequency(messages.filter(\.hasExclamation).count, of: messages.count)
        emoji = Frequency(messages.filter(\.hasEmoji).count, of: messages.count)
    }

    /// The most frequent value; the newest one on a tie.
    private static func usual<T: Hashable>(_ values: [T]) -> T? {
        let counts = Dictionary(values.map { ($0, 1) }, uniquingKeysWith: +)
        let most = counts.values.max()
        return values.first { counts[$0] == most }
    }

    private static func median(_ values: [Int]) -> Int { values.sorted()[values.count / 2] }

    /// The exact text a hosted model gets (`StyleContext.hosted`).
    func prompt(_ name: SenderName) -> String {
        var lines = ["How the user usually writes, worked out from their earlier messages "
            + (source == .recipients ? "to these recipients" : "in this language")
            + ". Follow these habits where the request, the draft and the conversation leave the choice open:"]
        if let greeting {
            lines.append(greeting == .nothing ? "- Greeting: none"
                         : "- Greeting: \"\(greeting.rawValue)\", \((addressee ?? .nobody).rawValue)")
        }
        if let closing { lines.append("- Closing: " + (closing == .nothing ? "none" : "\"\(closing.rawValue)\"")) }
        if signs == .nothing {
            lines.append("- Name under the closing: none")
        } else if let text = signs.flatMap({ name.texts[$0] }) {
            lines.append("- Name under the closing: \"\(text)\"")
        }
        lines.append("- Length: about \(words) words between greeting and closing, about \(wordsPerSentence) per sentence")
        if let address { lines.append("- Form of address: \(address.rawValue)") }
        if let register { lines.append("- Tone: \(register == .formal ? "formal" : "friendly, informal")") }
        lines.append("- Lists: \(lists.rawValue); exclamation marks: \(exclamations.rawValue); emoji: \(emoji.rawValue)")
        return lines.joined(separator: "\n")
    }
}

// MARK: - Reading one message

extension WritingHabits.OfMessage {
    /// `language` as `HelpMeWrite.languageName` gives it.
    /// `text` and `block`: `WritingStyle.authored`.
    init(_ text: String, language: String?, name: SenderName = .init(), block: [String] = []) {
        let lines = text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        (greeting, addressee) = Self.greeting(lines.first ?? "")
        // The text between a greeting on its own line and the closing.
        // "Ciao Anna, va bene!" already holds text.
        let greeted = lines.count > 1 && greeting != .nothing && HelpMeWrite.wordCount(lines[0]) <= 6
            && !lines[0].trimmingCharacters(in: .punctuationCharacters).contains(where: { ",!:;".contains($0) }) ? 1 : 0
        // "Hi Tom,\nThanks!\nSee attached.": with no text before it, it opens the mail.
        let closing = Self.closing(in: lines).flatMap { $0.line > greeted ? $0 : nil }
        self.closing = closing?.0 ?? (Self.endsInProse(lines) ? .nothing : nil)
        signs = Self.signs(lines, closing: closing?.line, inProse: self.closing == .nothing, name: name,
                           block: block.isEmpty ? .nothing : name.form(in: block))
        let body = lines[greeted..<max(greeted, closing?.line ?? lines.count)].joined(separator: "\n")
        words = HelpMeWrite.wordCount(body)
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = body
        sentences = tokenizer.tokens(for: body.startIndex..<body.endIndex).count
        address = language == "Italian" ? Self.address(text) : nil
        register = HelpMeWrite.register(of: text)
        hasList = lines.filter { $0.range(of: #"^(?:[-*•–]|\d{1,2}[.)])\s"#, options: .regularExpression) != nil }.count > 1
        hasExclamation = body.contains("!")
        hasEmoji = text.unicodeScalars.contains { $0.properties.isEmojiPresentation || $0 == "\u{FE0F}" }
    }

    /// The case with the longest form that starts `line` as whole words.
    private static func match<T: CaseIterable>(_ line: String, _ forms: (T) -> [String],
                                               where accepts: (_ form: String, _ rest: Substring) -> Bool) -> (T, rest: Substring)? {
        let lower = line.lowercased()
        return T.allCases.flatMap { item in forms(item).map { (item, $0) } }
            .filter { lower.hasPrefix($0.1) }
            .map { ($0.0, $0.1, line.dropFirst($0.1.count)) }
            .filter { $0.2.first?.isLetter != true && accepts($0.1, $0.2) }
            .max { $0.1.count < $1.1.count }
            .map { ($0.0, $0.2) }
    }

    /// The last closing: alone on its line, whatever is below it (a legal
    /// notice, a job title), or in another form with only a name or a
    /// signature below. The first line is a greeting, never a closing.
    private static func closing(in lines: [String]) -> (WritingHabits.Closing, line: Int)? {
        var onlySignature = true
        for index in lines.indices.dropFirst().suffix(6).reversed() {
            if let found = match(lines[index], \.forms, where: { _, rest in
                // "Grazie,\nti mando il resto domani" goes on below.
                (rest.isEmpty || rest == ",") && (onlySignature || lines[index + 1].first?.isLowercase != true)
            })?.0
                ?? (onlySignature ? closing(lines[index]) : nil) { return (found, index) }
            onlySignature = onlySignature && isSignatureLine(lines[index])
        }
        return nil
    }

    /// Up to three words, or a longer line that does not read as a sentence
    /// ("Via dei Glicini 14, Springfield").
    private static func isSignatureLine(_ line: String) -> Bool {
        let words = HelpMeWrite.wordCount(line)
        return words <= 3 || (words <= 7 && line.first?.isLowercase == false && !".?!…".contains(line.last ?? "."))
    }

    private static func closing(_ line: String) -> WritingHabits.Closing? {
        match(line, \.forms) { form, rest in
            let words = HelpMeWrite.wordCount(rest.trimmingCharacters(in: CharacterSet(charactersIn: " ,.!;:")))
            // "Grazie, a presto!" closes; "Grazie, ricevuto. Ti mando il resto" goes on.
            if !rest.contains(where: \.isLetter) { return true }
            if rest.first.map({ ",.!;:".contains($0) }) == true || rest.hasPrefix(" e ") || rest.hasPrefix(" and ") {
                return words <= 3 + (rest.hasPrefix(" ") ? 1 : 0)
            }
            // "Thanks Bob"; after one word only one name: "Best Western Hotel" is not "Best".
            return InlineSuggestions.isName(rest.trimmingCharacters(in: .whitespaces)) && (form.contains(" ") || words == 1)
        }?.0
    }

    /// How the user signs: on the closing's line, on the next one or, with no
    /// closing read, on one of the last (a P.S. or a legal notice may follow).
    /// With no name typed, as the signature `block` does (`nothing` without
    /// one). Nil when other text may be a signature.
    private static func signs(_ lines: [String], closing: Int?, inProse: Bool, name: SenderName,
                              block: SenderName.Form?) -> SenderName.Form? {
        guard !name.texts.isEmpty, let last = lines.last else { return nil }
        guard let closing else {
            let end = lines.dropFirst(lines.count > 1 ? 1 : 0).suffix(6)
            if let form = end.reversed().lazy.compactMap({ name.form(of: $0) }).first { return form }
            return inProse && !end.contains(where: isSignatureLine) ? block : nil
        }
        if let form = name.form(of: lines[closing], closes: true) { return form }
        guard closing + 1 == lines.count else { return name.form(of: lines[closing + 1]) }
        // "Grazie Marco" may name either of the two.
        let line = last.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: " ,.!;:"))
        return block != .nothing || InlineSuggestions.closings.contains(line) ? block : nil
    }

    /// The mail stops with a sentence. False when it may have a signature, a
    /// closing `closing(in:)` did not take, or a sign-off that is not in the
    /// list ("Con affetto,\nTeo").
    private static func endsInProse(_ lines: [String]) -> Bool {
        guard let last = lines.last, !isSignatureLine(last) else { return false }
        return !lines.dropFirst().contains { ($0.hasSuffix(",") && HelpMeWrite.wordCount($0) <= 3) || closing($0) != nil }
    }

    /// A short first line that ends as a greeting does but is not in the
    /// list counts as unknown (nil), not as "no greeting".
    private static func greeting(_ line: String) -> (WritingHabits.Greeting?, WritingHabits.Addressee) {
        let found = match(line, \WritingHabits.Greeting.forms) { form, rest in
            // "Care to join us on Friday?" is not "Care colleghe".
            form != "care" || HelpMeWrite.wordCount(line) <= 3 || rest.split(separator: " ").first?.first?.isUppercase == true
        }
        guard let (greeting, rest) = found else {
            let unknown = line.last.map { ",!:".contains($0) } == true && HelpMeWrite.wordCount(line) <= 5
            return (unknown ? nil : .nothing, .nobody)
        }
        return (greeting, addressee(rest))
    }

    static func isTitle(_ word: String) -> Bool {
        titles.contains(word.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")))
    }

    private static let titles: Set<String> = [
        "dott", "dottor", "dottore", "dottoressa", "dott.ssa", "dr", "dr.ssa", "prof", "prof.ssa", "professor",
        "professore", "professoressa", "ing", "avv", "avvocato", "arch", "sig", "sig.ra", "sig.na", "signor",
        "signora", "signore", "mr", "mrs", "ms", "miss", "mx", "rag", "geom", "rev",
    ]
    private static let roles: Set<String> = [
        "sir", "sirs", "madam", "sir/madam", "madam/sir", "hiring", "manager", "committee", "editor", "editors",
        "recruiter", "customer", "signori", "signore/i", "cliente", "clienti",
    ]
    private static let groups: Set<String> = [
        "tutti", "tutte", "colleghi", "colleghe", "ragazzi", "ragazze", "all", "everyone", "everybody", "team",
        "folks", "colleagues", "guys",
    ]
    private static let joiners: Set<String> = ["e", "ed", "and", "&"]

    private static func addressee(_ rest: Substring) -> WritingHabits.Addressee {
        let words = rest.prefix { !",!:;".contains($0) }.split(separator: " ")
        let bare = words.map { $0.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")) }
        guard let first = bare.first else { return .nobody }
        if roles.contains(first) { return .role }
        if titles.contains(first) { return words.count == 1 ? .role : .titleAndSurname }
        if bare.prefix(3).contains(where: groups.contains) { return .everyone }
        // "Hi I wanted to ask".
        if first == "i" || first.hasPrefix("i'") || first.hasPrefix("i’") { return .nobody }
        let names = words.prefix { $0.first?.isUppercase == true || joiners.contains(String($0)) }
        if names.dropFirst().contains(where: { joiners.contains(String($0)) }) { return .severalNames }
        return names.isEmpty ? .nobody : names.count == 1 ? .firstName : .fullName
    }

    // Italian only. "Lei" also by its courtesy capitals ("ringraziarLa", "il Suo").
    private static let lei = try! NSRegularExpression(pattern:
        #"(?i:\bla (?:ringrazio|saluto|prego|contatto|informo|disturbo|aggiorno|attendo|invito)\b)"#
        + #"|(?i:\ble (?:scrivo|invio|mando|comunico|confermo|chiedo|allego|inoltro|auguro|porgo)\b)"#
        + #"|(?i:\bun suo\b|\ba sua disposizione\b)|\p{Ll}(?:La|Le)\b|(?<=[\p{Ll},] )(?:Lei|Suo|Sua|Suoi|Sue)\b"#)
    private static let tu = try! NSRegularExpression(pattern:
        #"(?i)\b(?:tu|ti|te|tuo|tua|tuoi|tue|puoi|vuoi|hai|riesci|fammi|dimmi|mandami)\b"#)

    private static func address(_ text: String) -> WritingHabits.Address? {
        let range = NSRange(text.startIndex..., in: text)
        let formal = lei.numberOfMatches(in: text, range: range)
        let familiar = tu.numberOfMatches(in: text, range: range)
        return formal == familiar ? nil : formal > familiar ? .lei : .tu
    }
}

// MARK: - The earlier messages of one compose window

/// What compose keeps of the user's earlier messages while its window is
/// open: ids and habits, never their text.
struct WritingStyle: Equatable, Sendable {
    /// Settings → AI → "Write like me": also read messages to other people.
    static let settingKey = "ai.writeLikeMe"
    /// Fewer messages than this to the recipients are too few; also the most
    /// a model on this Mac gets.
    static let enough = 3
    /// The newest messages read beyond the recipients.
    static let othersLimit = 50
    /// Most characters read of one body.
    static let bodyLimit = 20_000

    struct Sample: Equatable, Sendable {
        var id: String
        var language: String?
        var habits: WritingHabits.OfMessage

        init(id: String, text: String, block: [String] = [], name: SenderName = .init()) {
            self.id = id
            language = HelpMeWrite.languageName(text)
            habits = .init(text, language: language, name: name, block: block)
        }
    }

    /// One message as read: the text the user wrote and its signature's lines.
    typealias Authored = (id: String, text: String, block: [String])

    var toRecipients: [Sample] = []
    /// To other people. Nil until read, and never read with the setting off.
    var toOthers: [Sample]?
    /// Language and register of the messages to the recipients.
    var past = HelpMeWrite.Past()
    /// The account's sender name; empty for mail from another address.
    var name = SenderName()

    init() {}

    init(toRecipients texts: [Authored], name: SenderName = .init()) {
        self.name = name
        toRecipients = texts.map { Sample(id: $0.id, text: $0.text, block: $0.block, name: name) }
        past = HelpMeWrite.Past(texts.map(\.text).joined(separator: "\n"))
    }

    private func own(_ hint: HelpMeWrite.StyleHint) -> [Sample] {
        toRecipients.filter { hint.language == nil || $0.language == nil || $0.language == hint.language }
    }

    /// Messages to others in the hint's language: `close` in its register too.
    private func others(_ hint: HelpMeWrite.StyleHint) -> (close: [Sample], rest: [Sample]) {
        guard let language = hint.language else { return ([], []) }
        let same = (toOthers ?? []).filter { $0.language == language }
        guard let register = hint.register else { return (same, []) }
        return (same.filter { $0.habits.register == register }, same.filter { $0.habits.register != register })
    }

    func needsOthers(for hint: HelpMeWrite.StyleHint) -> Bool {
        toOthers == nil && hint.language != nil && own(hint).count < Self.enough
    }

    /// For a hosted model. Never from messages to others in another tone.
    func habits(for hint: HelpMeWrite.StyleHint) -> WritingHabits? {
        let own = own(hint)
        guard own.count < Self.enough else { return WritingHabits(own.map(\.habits), source: .recipients) }
        var used = own + others(hint).close
        // Many messages to others never outvote the few to the recipients.
        if !own.isEmpty { used = Array(used.prefix(Self.enough)) }
        return WritingHabits(used.map(\.habits), source: used.count > own.count ? .language : .recipients)
    }

    /// The messages whose text a model on this Mac gets: those to the
    /// recipients in another language come last.
    func sampleIDs(for hint: HelpMeWrite.StyleHint) -> [String] {
        let own = own(hint).map(\.id)
        let (close, rest) = others(hint)
        return Array((own + (close + rest).map(\.id) + toRecipients.map(\.id).filter { !own.contains($0) })
            .prefix(Self.enough))
    }

    // MARK: Reading, off the main thread

    /// `cached` for the same account, recipients, exclusions and `beyond`, or
    /// a first read. Messages to others are read only with `beyond` and too
    /// few to the recipients in the hint's language. Throws when cancelled or
    /// when the database cannot be read. `named`: the mail goes out as the
    /// account's own address, so its sender name may be told; an alias may
    /// have another name.
    static func read(from db: any DatabaseReader, accountId: String, recipients: [String],
                     excluding ids: Set<String> = [], beyond: Bool, named: Bool = true, cached: WritingStyle? = nil,
                     hint: (HelpMeWrite.Past) -> HelpMeWrite.StyleHint) async throws -> WritingStyle {
        let addresses = HelpMeWrite.addresses(recipients)
        let name = named ? SenderName(try await db.read { try Account.fetchOne($0, key: accountId)?.senderName } ?? "") : SenderName()
        var style: WritingStyle
        if let cached, cached.name == name {
            style = cached
        } else {
            style = try await db.read {
                WritingStyle(toRecipients: try sent($0, accountId: accountId, to: addresses, excluding: ids, limit: enough),
                             name: name)
            }
        }
        if beyond, style.needsOthers(for: hint(style.past)) {
            let known = ids.union(style.toRecipients.map(\.id))
            style.toOthers = try await db.read {
                try sent($0, accountId: accountId, to: nil, excluding: known, limit: othersLimit)
                    .map { Sample(id: $0.id, text: $0.text, block: $0.block, name: name) }
            }
        }
        return style
    }

    /// The style lines of a hosted request for a new message to `recipient`,
    /// from the functions compose uses. `language` counts only when the
    /// earlier messages to them do not tell it, as a request's language does.
    /// Nil when there are no habits to describe.
    static func preview(from db: any DatabaseReader, accountId: String, recipient: String,
                        language: String, beyond: Bool) async throws -> String? {
        func hint(_ past: HelpMeWrite.Past) -> HelpMeWrite.StyleHint {
            HelpMeWrite.StyleHint(language: past.language ?? language, register: HelpMeWrite.register(of: "", past: past))
        }
        let style = try await read(from: db, accountId: accountId, recipients: [recipient], beyond: beyond, hint: hint)
        let final = hint(style.past)
        guard style.habits(for: final) != nil else { return nil }
        // The signature a new message starts with, as compose puts it.
        let signature = try await db.read {
            try SignatureStore.load($0).defaultSignature(use: .newMessage, accountId: accountId, email: accountId)?.body
        }
        return String(StyleContext(hint: final, style: style, signature: signature ?? "").hosted.dropFirst())
    }

    static func texts(from db: any DatabaseReader, ids: [String]) async -> [String] {
        (try? await db.read { db in
            // Checked again: one may have gone to Trash or Spam meanwhile.
            try ids.compactMap { try Message.fetchOne(db, key: $0) }
                .filter { HelpMeWrite.isStyleSample($0, to: nil) }.compactMap { try text(db, $0)?.text }
        }) ?? []
    }

    /// The authored text of the newest messages `accountId` sent, to any of
    /// `addresses` (whole To or Cc addresses) or, with nil, to anyone.
    static func sent(_ db: Database, accountId: String, to addresses: Set<String>?,
                     excluding ids: Set<String>, limit: Int) throws -> [Authored] {
        guard addresses?.isEmpty != true else { return [] }
        let sorted = addresses?.sorted() ?? []
        // A cheap substring prefilter; isStyleSample then matches whole addresses.
        let match = sorted.isEmpty ? "" : " AND ("
            + sorted.map { _ in "instr(lower(toHeader || ' ' || ccHeader), ?) > 0" }.joined(separator: " OR ") + ")"
        let candidates = try Message
            .filter(Column("accountId") == accountId)
            .filter(sql: "(' ' || labelIds || ' ') LIKE '% SENT %' AND IFNULL(isEncrypted, 0) = 0"
                    + " AND reactionEmoji IS NULL" + match,
                    arguments: StatementArguments(sorted))
            .order(Column("date").desc)
            .limit((addresses == nil ? limit * 2 : limit * 10) + ids.count)
            .fetchAll(db)
        var found: [Authored] = []
        for message in candidates where !ids.contains(message.id) && HelpMeWrite.isStyleSample(message, to: addresses) {
            if let text = try text(db, message) { found.append((message.id, text.text, text.block)) }
            if found.count == limit { break }
        }
        return found
    }

    private static func text(_ db: Database, _ message: Message) throws -> (text: String, block: [String])? {
        var message = message
        if let row = try Row.fetchOne(db, sql: """
            SELECT substr(bodyText, 1, ?) AS text,
                   CASE WHEN trim(bodyText, char(32, 9, 10, 13)) = '' THEN substr(bodyHTML, 1, ?) END AS html
            FROM message_body WHERE messageId = ?
            """, arguments: [bodyLimit, bodyLimit * 5, message.id]) {
            message.bodyText = row["text"]
            message.bodyHTML = row["html"]
        }
        let own = authored(plainBody(message))
        return own.text.isEmpty ? nil : own
    }

    // Quote headers `QuotedReply.splitText` does not know: Gmail and Apple
    // Mail in Italian, German, French and Spanish (a year or a time, and nothing after the
    // colon: "Il cliente ha scritto: …" is the user's own text), Outlook,
    // and the lines that open a forwarded or original message.
    private static let quoteHeader = #"\n(?:(?:Il|Am|Le|El) (?=.*(?:\d{4}|\d[:.]\d\d)).+(?:\n.+)?(?: ha scritto| schrieb.{0,300}(?:\n\S{1,300})?| a écrit| escribió)[ \u00a0\u202f]?:[ \t]*(?:\n|$)"#
        + #"|\*?(?:Da|From|Von|De)[ \u00a0\u202f]?:\*? .+\n\n?\*?(?:Inviato|Sent|Gesendet|Envoyé|Data|Date)[ \u00a0\u202f]?:"#
        + #"|(?:Begin forwarded message|Inizio messaggio inoltrato):"#
        + #"|-{2,} ?(?:Messaggio originale|Original Message|Messaggio inoltrato) ?-{2,})[\s\S]*$"#

    /// The body as text; empty when it holds encrypted text.
    static func plainBody(_ message: Message) -> String {
        var message = message
        if let html = message.bodyHTML, message.bodyText.allSatisfy(\.isWhitespace) {
            // By its markup first: as text, a quote may have no header line.
            let own = EmbeddedMessage.splitOuter(html).outer
            message.bodyHTML = QuotedReply.rawHTMLHead(own) ?? own
        }
        let text = ThreadExporter.bodyPlain(message)
            .replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            // Long runs of blank lines are shortened first.
            .replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
        return text.contains("-----BEGIN PGP") ? "" : text
    }

    /// What the user wrote in a `plainBody`: no quote, forwarded or attached
    /// message. `block`: the first lines of the signature that was cut, used
    /// only to look for the user's own name (`SenderName`).
    static func authored(_ plain: String) -> (text: String, block: [String]) {
        var text = plain
        if let attached = text.range(of: EmbeddedMessage.textSeparator) { text = String(text[..<attached.lowerBound]) }
        // The mark stands for a text above: `splitText` leaves a body that is
        // only a quote or a forwarded message whole.
        let mark = "·\n"
        text = mark + text
        var own = QuotedReply.splitText(text)?.head ?? text
        own = own.replacingOccurrences(of: quoteHeader, with: "", options: .regularExpression)
        let below = text.hasPrefix(own) ? signatureBelowQuote(text.dropFirst(own.count)) : []
        own = own.components(separatedBy: "\n").filter { !$0.hasPrefix(">") }.joined(separator: "\n")
        let block = ComposeSignature.lastDelimiter(in: own).map { firstLines(own[$0.signatureStart...]) } ?? []
        return (ComposeSignature.authoredText(ofHead: String(own.dropFirst())), block + below)
    }

    private static func firstLines(_ block: Substring) -> [String] {
        Array(block.split(separator: "\n").lazy.map(String.init).filter { !$0.allSatisfy(\.isWhitespace) }.prefix(3))
    }

    /// The signature right below a quote marked with ">". Without the marks,
    /// under a forwarded message or after answers between the quoted lines, a
    /// signature may be someone else's: only its divider, so it is unknown.
    private static func signatureBelowQuote(_ quote: Substring) -> [String] {
        let lines = quote.split(separator: "\n").filter { !$0.allSatisfy(\.isWhitespace) }
        // None, or "On 1 Jan 2026, Anna <…> wrote:" on one or two lines; a
        // forward's "Begin forwarded message:" has no date.
        let header = lines.prefix { !$0.hasPrefix(">") }
        let isReply = header.count <= 2 && header.last?.trimmingCharacters(in: .whitespaces).hasSuffix(":") == true
            && header.contains { $0.contains(where: \.isNumber) }
        let below = lines[header.endIndex...].drop { $0.hasPrefix(">") }
        guard header.isEmpty || isReply, below.startIndex > header.endIndex,
              let first = below.first, ComposeSignature.isDelimiter(first) else {
            return lines.filter { ComposeSignature.isDelimiter($0) }.prefix(1).map(String.init)
        }
        return below.dropFirst().prefix(3).map(String.init)
    }
}

// MARK: - The style part of a request

/// The style lines of a prompt, for a hosted model and for one on this Mac.
/// `hosted` is built from the hint, `WritingHabits` and the sender name alone.
struct StyleContext: Equatable, Sendable {
    let hosted: String
    let onThisMac: String?

    /// `texts`: the samples of `sampleIDs(for:)`, read only for a model on this
    /// Mac. `signature`: the draft's signature block, which stays below the text.
    init(hint: HelpMeWrite.StyleHint = .init(), style: WritingStyle = .init(), texts: [String] = [],
         signature: String = "") {
        var habits = style.habits(for: hint)
        let signs = style.name.form(habits?.signs, above: signature)
        habits?.signs = signs
        hosted = LLMPrompts.styleContext(hint: hint, habits: habits, name: style.name)
        let recipients = Set(style.toRecipients.map(\.id))
        onThisMac = texts.isEmpty ? nil : LLMPrompts.styleContext(
            hint: hint, pastMessages: texts,
            someToOthers: style.sampleIDs(for: hint).contains { !recipients.contains($0) })
    }

    func prompt(_ make: (String) -> String) -> LLMPrompt {
        LLMPrompt(text: make(hosted), onThisMac: onThisMac.map(make))
    }
}

/// A request's text. `onThisMac` holds text of earlier messages: only
/// `LLMClient.stream` reads it, and only for a request that stays here.
struct LLMPrompt: Equatable, Sendable {
    var text: String
    var onThisMac: String?
}

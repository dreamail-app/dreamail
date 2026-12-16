import Foundation

/// The questions asked before a message goes (DEC-255), as Gmail does:
/// no subject, and a mention of an attachment with no file (also in the
/// subject, and a document being sent, DEC-272). Never a block: every
/// question ends in "send anyway".
enum PreSendCheck: Equatable {
    case subject
    case attachment
    /// `{first_name}`-style placeholders still in the text.
    case placeholders([String])

    var title: String {
        switch self {
        case .subject: return "Send this message without a subject or text in the body?"
        case .attachment: return "Did you mean to attach files?"
        case .placeholders: return "A placeholder is still in your message"
        }
    }

    var message: String {
        switch self {
        case .subject: return ""
        case .attachment:
            return "You mentioned a file in your message, but there are no files attached. Send anyway?"
        case .placeholders(let names):
            return "\(names.joined(separator: ", ")) was not filled in. Send anyway?"
        }
    }

    var confirmTitle: String {
        switch self {
        case .subject: return "OK"
        case .attachment: return "Send"
        case .placeholders: return "Send anyway"
        }
    }

    /// The checks to ask, in order. `authoredText` is what the user wrote:
    /// no quote, no signature, no forwarded block. `hasFiles`: a file is
    /// attached (a Drive link in the text counts too). `subject` as it
    /// stands; a reply's or forward's is the original's and does not count.
    static func checks(subject: String, authoredText: String, hasFiles: Bool) -> [PreSendCheck] {
        var result: [PreSendCheck] = []
        if subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            result.append(.subject)
        }
        if !hasFiles, DriveClient.fileIds(inBody: authoredText).isEmpty,
           mentionsAttachment(authoredText) || subjectAnnouncesFile(subject) {
            result.append(.attachment)
        }
        let open = SnippetExpander.placeholders(in: authoredText).filter(\.known).map { "{\($0.name)}" }
        if !open.isEmpty { result.append(.placeholders(Array(Set(open)).sorted())) }
        return result
    }

    /// A keyword of an attachment (English, Italian) not negated within the
    /// four words before it in its clause ("no attachment", "senza allegato",
    /// "non allego"). An Italian elision ("l'allegato") counts by any part
    /// between apostrophes ("senz'allegato" is negated); negations keep the whole token. Lines starting with ">" are quoted, not written.
    /// Or a document being sent (`sendsDocument`, DEC-272).
    /// shortcut: two languages and a word window, not parsing; add a
    /// language by adding its words here.
    static func mentionsAttachment(_ text: String) -> Bool {
        for words in clauses(text) {
            for (i, word) in words.enumerated() {
                let parts = word.split(separator: "'").map(String.init)
                guard parts.contains(where: isKeyword),
                      !parts.dropLast().contains(where: { $0 == "senz" || $0 == "nessun" }) else { continue }
                if !words[max(0, i - 4)..<i].contains(where: isNegation) { return true }
            }
            if sendsDocument(words) { return true }
        }
        return false
    }

    /// The subject the user wrote ("Re:" and "Fwd:" ones are the
    /// original's): the body's rules, or a document named on its own
    /// ("Documenti da firmare", "Contract"), not negated, not in a question.
    static func subjectAnnouncesFile(_ subject: String) -> Bool {
        let start = subject.trimmingCharacters(in: .whitespaces).lowercased()
        guard !["re:", "fwd:", "fw:"].contains(where: start.hasPrefix) else { return false }
        if mentionsAttachment(subject) { return true }
        guard !subject.contains("?") else { return false }
        return clauses(subject).contains { words in
            words.indices.contains { i in
                subjectDocuments.contains { words[i...].starts(with: $0) }
                    && !words[max(0, i - 4)..<i].contains(where: isNegation)
            }
        }
    }

    /// The written clauses of `text` as words: links out, case and accents
    /// folded, lines starting with ">" (quoted) left out.
    private static func clauses(_ text: String) -> [[String]] {
        let noLinks = text.replacingOccurrences(of: #"(?i)(https?://|www\.)\S+"#, with: " ",
                                                options: .regularExpression)
        let folded = noLinks.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .replacingOccurrences(of: "’", with: "'")
        let written = folded.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix(">") }
        return written.joined(separator: "\n").split(whereSeparator: { ".!?;:,\n".contains($0) })
            .map { $0.split(whereSeparator: { !($0.isLetter || $0 == "'") }).map(String.init) }
    }

    /// A sending phrase ("ti mando", "ecco il", "here is") with a document
    /// within the next three words, before any "al", "alla"… ("in calce al
    /// modulo" is where to sign); no negation from four words before the
    /// phrase to the document, no later word in the clause ("ti mando il
    /// file domani").
    private static func sendsDocument(_ words: [String]) -> Bool {
        guard !words.contains(where: laterWords.contains) else { return false }
        for i in words.indices {
            guard let phrase = sendingPhrases.first(where: { words[i...].starts(with: $0) }) else { continue }
            let after = i + phrase.count
            for j in after..<min(after + 3, words.count) {
                if words[j].hasPrefix("all'") || placePrepositions.contains(words[j]) { break }
                if documents.contains(where: { words[j...].starts(with: $0) }) {
                    if !words[max(0, i - 4)..<j].contains(where: isNegation) { return true }
                    break
                }
            }
        }
        return false
    }

    // Documents that announce a file alone in a subject.
    private static let subjectDocuments: [[String]] = [
        "documento", "documenti", "pdf", "modulo", "moduli", "contratto", "contratti", "scansione", "scansioni",
        "document", "documents", "contract", "contracts",
    ].map { [$0] } + [["da", "firmare"]]

    // Also documents after a sending phrase; too generic alone ("file server", "sign up").
    private static let documents: [[String]] = subjectDocuments + [
        "file", "files", "form", "forms", "scan", "scans", "signed", "firmato", "firmata", "firmati", "firmate",
    ].map { [$0] } + [["to", "sign"]]

    private static let sendingPhrases: [[String]] = [
        "ti mando", "vi mando", "ti invio", "vi invio", "ecco il", "ecco lo", "ecco la", "ecco i", "ecco gli",
        "ecco le", "trovi qui", "in calce", "here is", "here are", "here's", "please find", "sending you",
    ].map { $0.split(separator: " ").map(String.init) }

    private static let placePrepositions: Set<String> = ["al", "alla", "allo", "ai", "agli", "alle"]

    private static let laterWords: Set<String> = [
        "domani", "dopodomani", "stasera", "tardi", "presto", "tomorrow", "tonight", "later", "soon",
    ]

    private static func isKeyword(_ w: String) -> Bool {
        w.hasPrefix("attach") || w == "enclosed" || w.hasPrefix("allegh") || italianKeywords.contains(w)
    }

    // Exact words: "allegation" is not one.
    private static let italianKeywords: Set<String> = [
        "allego", "allegato", "allegata", "allegati", "allegate", "allegare", "allegando",
    ]

    private static let negations: Set<String> = [
        "no", "not", "without", "never", "nothing", "none", "cannot",
        "senza", "non", "nessun", "nessuno", "nessuna", "niente", "nulla", "mai",
    ]

    private static func isNegation(_ w: String) -> Bool { negations.contains(w) || w.hasSuffix("n't") }
}

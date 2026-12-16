import Foundation

/// The questions asked before a message goes (DEC-255), as Gmail does:
/// no subject, and a mention of an attachment with no file. Never a block:
/// every question ends in "send anyway".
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
            return "You wrote “attached” in your message, but there are no files attached. Send anyway?"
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
    /// attached (a Drive link in the text counts too).
    static func checks(subject: String, authoredText: String, hasFiles: Bool) -> [PreSendCheck] {
        var result: [PreSendCheck] = []
        if subject.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            result.append(.subject)
        }
        if !hasFiles, DriveClient.fileIds(inBody: authoredText).isEmpty,
           mentionsAttachment(authoredText) {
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
    /// shortcut: two languages and a word window, not parsing; add a
    /// language by adding its words here.
    static func mentionsAttachment(_ text: String) -> Bool {
        let noLinks = text.replacingOccurrences(of: #"(?i)(https?://|www\.)\S+"#, with: " ",
                                                options: .regularExpression)
        let folded = noLinks.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .replacingOccurrences(of: "’", with: "'")
        let written = folded.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix(">") }
        for clause in written.joined(separator: "\n").split(whereSeparator: { ".!?;:,\n".contains($0) }) {
            let words = clause.split(whereSeparator: { !($0.isLetter || $0 == "'") }).map(String.init)
            for (i, word) in words.enumerated() {
                let parts = word.split(separator: "'").map(String.init)
                guard parts.contains(where: isKeyword),
                      !parts.dropLast().contains(where: { $0 == "senz" || $0 == "nessun" }) else { continue }
                if !words[max(0, i - 4)..<i].contains(where: isNegation) { return true }
            }
        }
        return false
    }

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

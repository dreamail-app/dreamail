import Foundation

/// The account's sender name in the ways a user may sign with it (DEC-333).
/// Every text here comes from Settings; an earlier message only decides
/// which one, so nothing else a user signs with can reach a hosted model.
struct SenderName: Equatable, Sendable {
    enum Form: CaseIterable, Sendable {
        // The longest first: `form(of:)` takes the first that ends the line.
        case fullName
        /// "Mario Rossi", for the sender name "Rossi Mario".
        case firstNamesThenSurname
        case firstNames, firstName
        /// Signs with no name.
        case nothing
    }

    /// Empty with no usable sender name.
    private(set) var texts: [Form: String] = [:]
    /// `texts` as `key` compares them, without the empty ones ("✨").
    private let keys: [Form: String]

    init(_ configured: String = "") {
        texts = Self.forms(configured)
        keys = texts.mapValues(Self.key).filter { !$0.value.isEmpty }
    }

    private static func forms(_ configured: String) -> [Form: String] {
        var texts: [Form: String] = [:]
        let clean = ChatText.line(configured, limit: 100).filter { !"\"<>".contains($0) }
        let turned = !clean.contains(",")
        let ordered = GreetingAutocomplete.normalizedDisplayName(clean)
        // "Rossi, Mario, Example": which part is which cannot be told.
        guard !ordered.contains(",") else { return texts }
        var names = ordered.split(whereSeparator: \.isWhitespace).map(String.init)
        while names.count > 1, WritingHabits.OfMessage.isTitle(names[0]) { names.removeFirst() }
        guard let first = names.first, !clean.contains("@"), clean.contains(where: \.isLetter) else { return texts }
        guard names.count > 1 else {
            texts[.firstName] = first
            return texts
        }
        texts[.fullName] = names.joined(separator: " ")
        // "De Luca Maria": the particle and the word after it are the surname.
        let particles = names.prefix { GreetingAutocomplete.surnameParticles.contains($0.lowercased()) }.count
        let surname = particles == 0 ? 1 : particles + 1
        // "Rossi Mario": the surname leads, unless the last word is part of
        // one ("Alex Di Marco"). Never the surname as the first name.
        // "Van Porter" may be a first name too.
        var given = [first]
        if particles == 0 { given += names.dropFirst().dropLast().prefix(while: GivenNames.contains) }
        if turned, names.count > surname, !GivenNames.contains(first), GivenNames.contains(names[names.count - 1]),
           !GreetingAutocomplete.surnameParticles.contains(names[names.count - 2].lowercased()) {
            given = names.dropFirst(surname).reversed().prefix(while: GivenNames.contains).reversed()
            texts[.firstNamesThenSurname] = (given + names.dropLast(given.count)).joined(separator: " ")
        }
        texts[.firstName] = given.first
        if given.count > 1 { texts[.firstNames] = given.joined(separator: " ") }
        return texts
    }

    /// The form `line` is, whole, or ends with after a stop or a comma
    /// ("Ci vediamo domani. Teo"); with `closes`, also after a space
    /// ("A presto Teo"). Any other text ("Teo Rossi, CEO", "Dott. Teo Rossi")
    /// is none.
    func form(of line: String, closes: Bool = false) -> Form? {
        let line = Self.key(line)
        guard let form = Form.allCases.first(where: { keys[$0].map(line.hasSuffix) == true }),
              let name = keys[form] else { return nil }
        let before = line.dropLast(name.count)
        if before.isEmpty { return form }
        let words = before.split(separator: " ")
        guard before.last == " ", let last = words.last, !WritingHabits.OfMessage.isTitle(String(last)) else { return nil }
        // One word and a stop may be a title that is not in the list.
        let stops = last.last.map { ".!?,;–—-".contains($0) } == true && !(words.count == 1 && last.hasSuffix("."))
        return closes || stops ? form : nil
    }

    /// The form on one of the lines of `block` (`WritingStyle.authored`).
    func form(in block: [String]) -> Form? {
        block.lazy.map { Self.key(Self.nameCell($0)) }.compactMap { line in Form.allCases.first { keys[$0] == line } }.first
    }

    /// `form`, or `nothing` when the draft's signature block already says it.
    /// An unknown form is `nothing` when the block has the full name.
    func form(_ form: Form?, above signature: String) -> Form? {
        guard form != .nothing else { return form }
        let full = [.fullName, .firstNamesThenSurname].compactMap { keys[$0] }
        let anyFull = form == nil || form == .fullName || form == .firstNamesThenSurname
        let repeats = signature.prefix(SignatureStore.maxBodyLength).split(whereSeparator: \.isNewline).contains { line in
            form.flatMap { keys[$0] } == Self.key(Self.nameCell(line)) || anyFull && full.contains(where: Self.key(String(line)).contains)
        }
        return repeats ? .nothing : form
    }

    /// "Teo" of the signature line "Teo | Example Srl".
    private static func nameCell<S: StringProtocol>(_ line: S) -> String {
        let line = line.trimmingCharacters(in: .whitespaces.union(.punctuationCharacters))
        let end = line.range(of: #"[|,;/•·–—]|\s-+\s"#, options: .regularExpression)?.lowerBound ?? line.endIndex
        return String(line[..<end])
    }

    /// For comparing only: one kind of space and apostrophe, no case, accents,
    /// emoji or marks around the name.
    private static func key(_ text: String) -> String {
        let visible = text.unicodeScalars.filter { $0.properties.generalCategory != .format && $0 != "\u{FE0F}" }
        return String(String.UnicodeScalarView(visible))
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .replacingOccurrences(of: "[’‘ʼ`´]", with: "'", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces.union(.punctuationCharacters).union(.symbols))
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}

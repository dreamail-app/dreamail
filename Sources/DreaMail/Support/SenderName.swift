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

    init(_ configured: String = "") {
        let clean = ChatText.line(configured, limit: 100).filter { !"\"<>".contains($0) }
        let turned = !clean.contains(",")
        let ordered = GreetingAutocomplete.normalizedDisplayName(clean)
        // "Rossi, Mario, Example": which part is which cannot be told.
        guard !ordered.contains(",") else { return }
        var names = ordered.split(whereSeparator: \.isWhitespace).map(String.init)
        while names.count > 1, WritingHabits.OfMessage.isTitle(names[0]) { names.removeFirst() }
        guard let first = names.first, !clean.contains("@"), clean.contains(where: \.isLetter) else { return }
        guard names.count > 1 else {
            texts[.firstName] = first
            return
        }
        texts[.fullName] = names.joined(separator: " ")
        // "De Luca Maria": the particle and the word after it are the surname.
        let particles = names.prefix { GreetingAutocomplete.surnameParticles.contains($0.lowercased()) }.count
        let surname = particles == 0 ? 1 : particles + 1
        // "Rossi Mario": the surname leads, unless the last word is part of
        // one ("Alex Di Marco"). Never the surname as the first name.
        var given = particles > 0 ? [] : [first] + names.dropFirst().dropLast().prefix(while: GivenNames.contains)
        if turned, names.count > surname, !GivenNames.contains(first), GivenNames.contains(names[names.count - 1]),
           !GreetingAutocomplete.surnameParticles.contains(names[names.count - 2].lowercased()) {
            given = names.dropFirst(surname).reversed().prefix(while: GivenNames.contains).reversed()
            texts[.firstNamesThenSurname] = (given + names.dropLast(given.count)).joined(separator: " ")
        }
        texts[.firstName] = given.first
        if given.count > 1 { texts[.firstNames] = given.joined(separator: " ") }
    }

    /// The form `line` is, whole, or ends with after a stop or a comma
    /// ("Ci vediamo domani. Teo"); with `closes`, also after a space
    /// ("A presto Teo"). Any other text ("Teo Rossi, CEO", "Dott. Teo Rossi")
    /// is none.
    func form(of line: String, closes: Bool = false) -> Form? {
        let line = Self.key(line)
        guard let form = Form.allCases.first(where: { texts[$0].map { line.hasSuffix(Self.key($0)) } == true }),
              let name = texts[form].map(Self.key), !name.isEmpty else { return nil }
        let before = line.dropLast(name.count)
        if before.isEmpty { return form }
        let words = before.split(separator: " ")
        guard before.last == " ", let last = words.last, !WritingHabits.OfMessage.isTitle(String(last)) else { return nil }
        // One word and a stop may be a title that is not in the list.
        let stops = last.last.map { ".!?,;–—-".contains($0) } == true && !(words.count == 1 && last.hasSuffix("."))
        return closes || stops ? form : nil
    }

    /// The form on one of the lines of `block` (`WritingStyle.signatureLines`).
    func form(in block: [String]) -> Form? {
        block.lazy.compactMap { line in Form.allCases.first { texts[$0].map(Self.key) == Self.key(Self.nameCell(line)) } }.first
    }

    /// `form`, or `nothing` when the draft's signature block already says it.
    func form(_ form: Form?, above signature: String) -> Form? {
        guard let form, form != .nothing else { return form }
        let full = [.fullName, .firstNamesThenSurname].compactMap { texts[$0].map(Self.key) }
        let repeats = signature.prefix(SignatureStore.maxBodyLength).split(whereSeparator: \.isNewline).contains { line in
            Self.key(Self.nameCell(line)) == texts[form].map(Self.key)
                || (form == .fullName || form == .firstNamesThenSurname) && full.contains(where: Self.key(String(line)).contains)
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

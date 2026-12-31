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
        var names = GreetingAutocomplete.normalizedDisplayName(clean).split(separator: " ").map(String.init)
        while names.count > 1, WritingHabits.OfMessage.isTitle(names[0]) { names.removeFirst() }
        guard let first = names.first, !clean.contains("@"), clean.contains(where: \.isLetter) else { return }
        texts[.firstName] = first
        guard names.count > 1 else { return }
        texts[.fullName] = names.joined(separator: " ")
        // "Rossi Mario": the surname leads, unless the last word is part of
        // one ("Alex Di Marco"). Never the surname as the first name.
        var given = Array(names.dropFirst().dropLast().prefix(while: GivenNames.contains))
        given.insert(first, at: 0)
        if turned, !GivenNames.contains(first), GivenNames.contains(names[names.count - 1]),
           !GreetingAutocomplete.surnameParticles.contains(names[names.count - 2].lowercased()) {
            given = names.dropFirst().reversed().prefix(while: GivenNames.contains).reversed()
            texts[.firstName] = given[0]
            texts[.firstNamesThenSurname] = (given + names.dropLast(given.count)).joined(separator: " ")
        }
        if given.count > 1 { texts[.firstNames] = given.joined(separator: " ") }
    }

    /// The form `line` is, whole, or ends with after a stop or a comma
    /// ("Ci vediamo domani. Teo"); with `closes`, also after a space
    /// ("A presto Teo"). Any other text ("Teo Rossi, CEO") is none.
    func form(of line: String, closes: Bool = false) -> Form? {
        let line = Self.key(line)
        return Form.allCases.first { form in
            guard let name = texts[form].map(Self.key), !name.isEmpty, line.hasSuffix(name) else { return false }
            let before = line.dropLast(name.count)
            return before.isEmpty || before.last?.isWhitespace == true
                && (closes || before.last { !$0.isWhitespace }.map { ".!?,;–—-".contains($0) } == true)
        }
    }

    /// `form`, or `nothing` when the draft's signature block already says it.
    func form(_ form: Form?, above signature: String) -> Form? {
        guard let form, form != .nothing else { return form }
        let full = [.fullName, .firstNamesThenSurname].compactMap { texts[$0].map(Self.key) }
        let repeats = signature.split(whereSeparator: \.isNewline).map { Self.key(String($0)) }.contains { line in
            line == texts[form].map(Self.key) || (form == .fullName || form == .firstNamesThenSurname) && full.contains(where: line.contains)
        }
        return repeats ? .nothing : form
    }

    private static func key(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespaces.union(.punctuationCharacters).union(.symbols))
            .folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}

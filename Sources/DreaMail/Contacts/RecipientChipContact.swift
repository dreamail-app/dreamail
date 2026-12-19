import AppKit

/// What a compose recipient chip shows and offers, from the cached Google
/// contacts (DEC-287). A chip may hold `Name <address>` (a pasted mailbox):
/// each function works on its address. Pure, except `copy`, which writes the
/// given board.
enum RecipientChipContact {
    /// The chip's name, as Gmail: the saved Google contact's (the field's
    /// account first), then the name mined from mail headers, then nil.
    static func name(for chip: String, accountId: String?, saved: [PeopleContact],
                     mined: String?) -> String? {
        let email = MessageParser.emailAddress(chip)
        let named = saved.filter {
            !$0.name.isEmpty && $0.email.caseInsensitiveCompare(email) == .orderedSame
        }
        let contact = named.first { $0.accountId == accountId } ?? named.first
        if let contact { return contact.name }
        return mined.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// The other addresses of the contact the chip's address belongs to, in
    /// Google's order: one contact is the same account and resource name, as
    /// the Contacts panel groups them. The field's account first, then a
    /// saved contact before an other contact.
    static func otherAddresses(of chip: String, accountId: String?, saved: [PeopleContact],
                               other: [PeopleContact]) -> [String] {
        let email = MessageParser.emailAddress(chip)
        let matches = (saved + other).filter {
            !$0.resourceName.isEmpty && $0.email.caseInsensitiveCompare(email) == .orderedSame
        }
        guard let contact = matches.first(where: { $0.accountId == accountId }) ?? matches.first
        else { return [] }
        var seen: Set<String> = [email.lowercased()]
        return (contact.source == .saved ? saved : other)
            .filter { $0.accountId == contact.accountId && $0.resourceName == contact.resourceName }
            .sorted { $0.position < $1.position }
            .map(\.email)
            .filter { seen.insert($0.lowercased()).inserted }
    }

    /// "Copy email address": the plain address, as Gmail's chip menu.
    static func copy(_ chip: String, to board: NSPasteboard = .general) {
        board.clearContents()
        board.setString(MessageParser.emailAddress(chip), forType: .string)
    }
}

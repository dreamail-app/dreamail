import AppKit

/// What a compose recipient chip shows and offers, from the cached Google
/// contacts (DEC-287). Built once with the cached lists
/// (`ContactsIntegration.reload`), so each chip is a dictionary lookup. A
/// chip may hold `Name <address>` (a pasted mailbox): each function works on
/// the address the mail goes to (`TokenAddressEditing.chipAddress`).
struct RecipientChipContact: Sendable {
    /// Lowercased address → its entries, saved contacts first.
    private var byEmail: [String: [PeopleContact]] = [:]
    /// `accountId|resourceName` → one contact's entries, in Google's order.
    private var byContact: [String: [PeopleContact]] = [:]

    init(saved: [PeopleContact] = [], other: [PeopleContact] = []) {
        for contact in saved + other {
            byEmail[contact.email.lowercased(), default: []].append(contact)
            if !contact.resourceName.isEmpty {
                byContact[Self.key(contact), default: []].append(contact)
            }
        }
        for (key, group) in byContact { byContact[key] = group.sorted { $0.position < $1.position } }
    }

    private static func key(_ contact: PeopleContact) -> String {
        contact.accountId + "|" + contact.resourceName
    }

    /// The chip's name, as Gmail: the saved Google contact's (the field's
    /// account first, else any account's), then the name mined from mail
    /// headers, then nil.
    func name(for chip: String, accountId: String?, mined: String?) -> String? {
        let address = TokenAddressEditing.chipAddress(chip).lowercased()
        let named = (byEmail[address] ?? []).filter { $0.source == .saved && !$0.name.isEmpty }
        if let contact = named.first(where: { $0.accountId == accountId }) ?? named.first { return contact.name }
        return mined.flatMap { $0.isEmpty ? nil : $0 }
    }

    /// The other addresses of the contact the chip's address belongs to, in
    /// Google's order: one contact is the same account and resource name, as
    /// the Contacts panel groups them; a saved contact before an other one.
    /// Only the field's account's contacts (any account's when it has none).
    func otherAddresses(of chip: String, accountId: String?) -> [String] {
        let address = TokenAddressEditing.chipAddress(chip).lowercased()
        guard let contact = (byEmail[address] ?? []).first(where: {
            !$0.resourceName.isEmpty && (accountId == nil || $0.accountId == accountId)
        }) else { return [] }
        var seen: Set<String> = [address]
        return (byContact[Self.key(contact)] ?? []).map(\.email).filter { seen.insert($0.lowercased()).inserted }
    }

    /// "Copy email address": the plain address, as Gmail's chip menu.
    static func copy(_ chip: String, to board: NSPasteboard = .general) {
        board.clearContents()
        board.setString(TokenAddressEditing.chipAddress(chip), forType: .string)
    }
}

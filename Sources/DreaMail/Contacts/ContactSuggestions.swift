import Foundation

/// One address of a Google contact, as completion uses it.
struct PeopleContact: Equatable, Sendable {
    var name: String
    var email: String
    var source: ContactSource
    var starred: Bool
    /// The account it was synced for (the Contacts panel scopes by it).
    var accountId: String
    /// `name` lowercased once, off the main thread (`ContactsStore.contacts`),
    /// so matching while typing does not lowercase every contact.
    var nameKey: String
    /// Name and address, folded for case and diacritics once, for the
    /// Contacts panel's search.
    var searchKey: String
    /// `people/{id}` or `otherContacts/{id}`: what the panel edits.
    var resourceName: String
    /// Index of the address in Google's order for the contact (0 = first).
    var position: Int

    init(name: String, email: String, source: ContactSource, starred: Bool, accountId: String = "",
         resourceName: String = "", position: Int = 0) {
        self.position = position
        self.name = name
        self.resourceName = resourceName
        self.email = email
        self.source = source
        self.starred = starred
        self.accountId = accountId
        nameKey = name.lowercased()
        searchKey = PeopleContact.fold(name + "\n" + email)
    }

    static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}

/// Completion over every source (DEC-145): saved contacts first (starred
/// ones, then those the user mails most), then mined mail by weight, then
/// Google's "Other contacts". Gmail does not publish its formula. Matching
/// is the substring match on name and address of `ContactMiner`. `own`, the
/// user's own addresses (the mined list leaves them out), rank among the mined
/// ones by weight, as Gmail suggests your other addresses. With an
/// `accountId`, Google contacts of other accounts are left out. Pure.
enum ContactSuggestions {
    static func suggestions(saved: [PeopleContact], mined: [ContactMiner.Contact],
                            other: [PeopleContact], matching query: String,
                            excluding ownAddresses: Set<String> = [],
                            own: [ContactMiner.Contact] = [],
                            accountId: String? = nil,
                            limit: Int = 6) -> [ContactMiner.Contact] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty, limit > 0 else { return [] }
        // `mined` is already the account's own list; Google contacts carry theirs.
        func matches(_ contact: PeopleContact) -> Bool {
            (accountId == nil || contact.accountId == accountId)
                && (contact.email.contains(q) || contact.nameKey.contains(q))
        }
        var seen = ownAddresses
        var out: [ContactMiner.Contact] = []

        // Every saved match is needed to rank them; the mined list is read
        // once, by address only, for their weight and a name they lack.
        let savedMatches = saved.filter(matches)
        if !savedMatches.isEmpty {
            let wanted = Set(savedMatches.map(\.email))
            var minedByEmail: [String: ContactMiner.Contact] = [:]
            for contact in mined where wanted.contains(contact.email) { minedByEmail[contact.email] = contact }
            let ranked = savedMatches.map { contact -> (PeopleContact, String, Int) in
                let mine = minedByEmail[contact.email]
                return (contact, contact.name.isEmpty ? mine?.name ?? "" : contact.name, mine?.weight ?? 0)
            }.sorted(by: savedOrder)
            for (contact, name, weight) in ranked where seen.insert(contact.email).inserted {
                out.append(ContactMiner.Contact(name: name, email: contact.email, weight: weight))
                if out.count == limit { return out }
            }
        }
        // Mined and other contacts are already in order: stop at the limit.
        // `own` is tiny and joins the mined list by weight.
        func matchesMined(_ contact: ContactMiner.Contact) -> Bool {
            contact.email.contains(q) || (!contact.name.isEmpty && contact.name.lowercased().contains(q))
        }
        let ownMatches = own.filter(matchesMined).sorted { $0.weight > $1.weight }
        var nextOwn = 0
        func addOwn(whileHeavierThan weight: Int) -> Bool {
            while nextOwn < ownMatches.count, ownMatches[nextOwn].weight >= weight {
                let contact = ownMatches[nextOwn]
                nextOwn += 1
                if seen.insert(contact.email).inserted { out.append(contact) }
                if out.count == limit { return true }
            }
            return false
        }
        for contact in mined where !seen.contains(contact.email) {
            guard matchesMined(contact) else { continue }
            if addOwn(whileHeavierThan: contact.weight) { return out }
            seen.insert(contact.email)
            out.append(contact)
            if out.count == limit { return out }
        }
        if addOwn(whileHeavierThan: Int.min) { return out }
        for contact in other where !seen.contains(contact.email) && matches(contact) {
            seen.insert(contact.email)
            out.append(ContactMiner.Contact(name: contact.name, email: contact.email, weight: 0))
            if out.count == limit { return out }
        }
        return out
    }

    /// Starred first, then the heavier mail weight, then by name (empty
    /// names last), then by address.
    private static func savedOrder(_ a: (PeopleContact, String, Int), _ b: (PeopleContact, String, Int)) -> Bool {
        if a.0.starred != b.0.starred { return a.0.starred }
        if a.2 != b.2 { return a.2 > b.2 }
        if a.1.isEmpty != b.1.isEmpty { return !a.1.isEmpty }
        let byName = a.1.localizedStandardCompare(b.1)
        if byName != .orderedSame { return byName == .orderedAscending }
        return a.0.email < b.0.email
    }
}

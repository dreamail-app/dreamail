import Foundation

/// Gmail's external-recipient warning for Google Workspace accounts: which
/// recipients are outside the organisation. A warning only, never a block.
enum ExternalRecipients {
    // Own copy: a source test keeps Chat code out of other files.
    private static let personalDomains: Set<String> = ["gmail.com", "googlemail.com"]

    /// The address's domain, lowercased and IDN-normalised (Unicode and
    /// punycode spellings compare equal); nil when it has no valid domain.
    static func domain(of address: String) -> String? {
        guard let at = address.lastIndex(of: "@") else { return nil }
        let raw = String(address[address.index(after: at)...])
            .trimmingCharacters(in: .whitespaces)
        // A trailing dot is the same name ("example.com.").
        let name = raw.hasSuffix(".") ? String(raw.dropLast()) : raw
        guard !name.isEmpty, let host = URL(string: "https://" + name)?.host else { return nil }
        return host.lowercased()
    }

    /// The account's internal domains, or nil for a personal Gmail account
    /// (no warning). Workspace = any other domain. Own domain plus the
    /// domains of its "Send mail as" aliases (Gmail lists only verified
    /// ones). A subdomain is not internal: Gmail only counts the domains and
    /// domain aliases the organisation owns.
    static func internalDomains(account: String, aliases: [String]) -> Set<String>? {
        guard let own = domain(of: account), !personalDomains.contains(own) else { return nil }
        return Set(([own] + aliases.compactMap(domain(of:))))
    }

    /// The chips (as in `tokens`) whose address is outside `internalDomains`.
    /// A malformed address is left to the invalid-chip mark.
    static func external(_ tokens: [String], internalDomains: Set<String>) -> Set<String> {
        Set(tokens.filter { token in
            guard AddressHeader.isValidMailbox(token),
                  let mailbox = AddressHeader.mailbox(token),
                  let domain = domain(of: mailbox.address) else { return false }
            return !internalDomains.contains(domain)
        })
    }

    /// Gmail's banner for the distinct external addresses; nil when none.
    static func banner(_ tokens: [String]) -> String? {
        var seen = Set<String>()
        let addresses = tokens.compactMap { AddressHeader.mailbox($0)?.address }
            .filter { seen.insert($0.lowercased()).inserted }
        switch addresses.count {
        case 0: return nil
        case 1: return "\(addresses[0]) is outside your organization"
        default: return "\(addresses.count) recipients are outside your organization"
        }
    }
}

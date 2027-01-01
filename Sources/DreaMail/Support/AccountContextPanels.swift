import Foundation

/// What each account context has open (DEC-288): the compose card, the
/// Contacts panel and the Chat panel belong to the context they were opened
/// in, as each Gmail account is its own browser tab. A context is one
/// account, or "All accounts" (`.all`), which has its own.
///
/// Leaving a context parks what it shows here; coming back takes it out
/// again, as it was. The compose itself stays mounted, hidden, while parked
/// (`MailStore.mountedComposes`): its text and attachments never leave
/// memory. Pure and hostless-tested (`AccountContextPanelsTests`).
struct AccountContextPanels<Compose, Contacts> {
    typealias Scope = SidebarSystemOrder.Scope

    /// The Chat card as it was left: shown (else nil), and how.
    struct ChatCard: Equatable {
        var openedId: String?
        var minimized = false
        var fullScreen = false
    }

    /// What one context shows. `contacts`: the Contacts panel when shown,
    /// with what it holds (its search, an open "Edit contact" form).
    struct Open {
        var compose: Compose?
        var contacts: Contacts?
        var chat: ChatCard?

        var isEmpty: Bool { compose == nil && contacts == nil && chat == nil }
    }

    private(set) var parked: [Scope: Open] = [:]

    static func scope(_ account: String?) -> Scope {
        account.map(Scope.account) ?? .all
    }

    /// Records what `account`'s context shows as it is left. A switch parks
    /// first, shows what the other context had (`parked`, nothing the first
    /// time), then `remove`s it: no compose is ever out of both places.
    mutating func park(_ open: Open, in account: String?) {
        park(open, at: Self.scope(account))
    }

    mutating func park(_ open: Open, at scope: Scope) {
        parked[scope] = open.isEmpty ? nil : open
    }

    /// The composes parked in other contexts (the caller orders them).
    var composes: [Compose] { parked.values.compactMap(\.compose) }

    /// Changes or removes (`update` returns nil) the parked compose that
    /// `matches`. False when none matches.
    @discardableResult
    mutating func updateCompose(where matches: (Compose) -> Bool,
                                _ update: (Compose) -> Compose?) -> Bool {
        guard let scope = parked.first(where: { $0.value.compose.map(matches) ?? false })?.key,
              var open = parked[scope], let compose = open.compose else { return false }
        open.compose = update(compose)
        parked[scope] = open.isEmpty ? nil : open
        return true
    }

    /// Changes every parked Contacts panel (an account's contacts are gone).
    mutating func updateContacts(_ update: (inout Contacts) -> Void) {
        for (scope, open) in parked {
            guard var contacts = open.contacts else { continue }
            update(&contacts)
            parked[scope]?.contacts = contacts
        }
    }

    /// The context holding the parked compose that `matches`.
    func context(ofCompose matches: (Compose) -> Bool) -> Scope? {
        parked.first { $0.value.compose.map(matches) ?? false }?.key
    }

    /// Takes out what `scope` had parked: the context comes back, or is
    /// gone (a removed account, the unified view turned off).
    @discardableResult
    mutating func remove(_ scope: Scope) -> Open? {
        parked.removeValue(forKey: scope)
    }
}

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
struct AccountContextPanels<Compose> {
    typealias Scope = SidebarSystemOrder.Scope

    /// The Chat card as it was left: shown (else nil), and how.
    struct ChatCard: Equatable {
        var openedId: String?
        var minimized = false
        var fullScreen = false
    }

    /// What one context shows.
    struct Open {
        var compose: Compose?
        var contacts = false
        var chat: ChatCard?

        var isEmpty: Bool { compose == nil && !contacts && chat == nil }
    }

    private(set) var parked: [Scope: Open] = [:]

    static func scope(_ account: String?) -> Scope {
        account.map(Scope.account) ?? .all
    }

    /// Leaves `from`, which shows `leaving`, for `to`: parks `leaving` and
    /// returns what `to` shows (nothing the first time). The same context
    /// keeps what it shows.
    mutating func switchContext(from: String?, leaving: Open, to: String?) -> Open {
        guard Self.scope(from) != Self.scope(to) else { return leaving }
        park(leaving, in: from)
        return parked.removeValue(forKey: Self.scope(to)) ?? Open()
    }

    /// Records what `account`'s context shows as it is left.
    mutating func park(_ open: Open, in account: String?) {
        parked[Self.scope(account)] = open.isEmpty ? nil : open
    }

    /// The composes parked in other contexts, in a stable order.
    var composes: [Compose] {
        parked.sorted { Self.sortKey($0.key) < Self.sortKey($1.key) }.compactMap(\.value.compose)
    }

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

    /// The context holding the parked compose that `matches`.
    func context(ofCompose matches: (Compose) -> Bool) -> Scope? {
        parked.first { $0.value.compose.map(matches) ?? false }?.key
    }

    /// A context that is gone (a removed account, the unified view turned
    /// off): what it had parked, which leaves.
    mutating func remove(_ scope: Scope) -> Open? {
        parked.removeValue(forKey: scope)
    }

    /// "All accounts" first, then by account.
    private static func sortKey(_ scope: Scope) -> String {
        switch scope {
        case .all: return ""
        case .account(let id): return id
        }
    }
}

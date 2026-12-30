import Foundation

/// Which list is on screen: a new value means the rows must be read again.
struct ThreadListIdentity: Equatable {
    var view: MailboxView
    /// The committed search, trimmed; empty when not searching.
    var search: String
    var chips: FilterChips
    var account: String?
}

/// What the list pane says when it has no rows.
enum ThreadListEmptyState: Equatable {
    /// The local read of this list is not back yet: say nothing.
    case waiting
    case noSearchMatches, noFilterMatches, noAccounts, firstSync, loadingOlder
    case emptyView

    /// `lastRead` is the list of the last local read that ended (nil at
    /// launch). Accounts and the first sync do not depend on that read.
    static func resolve(current: ThreadListIdentity, lastRead: ThreadListIdentity?,
                        filtersActive: Bool, hasAccounts: Bool,
                        firstSyncRunning: Bool, loadingOlder: Bool) -> Self {
        let pending = lastRead != current
        if !current.search.isEmpty { return pending ? .waiting : .noSearchMatches }
        if filtersActive { return pending ? .waiting : .noFilterMatches }
        if !hasAccounts { return .noAccounts }
        if firstSyncRunning { return .firstSync }
        if pending { return .waiting }
        return loadingOlder ? .loadingOlder : .emptyView
    }
}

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

    /// Accounts and the first sync do not depend on the pending read.
    static func resolve(readPending: Bool, searching: Bool,
                        filtersActive: Bool, hasAccounts: Bool,
                        firstSyncRunning: Bool, loadingOlder: Bool) -> Self {
        if searching { return readPending ? .waiting : .noSearchMatches }
        if filtersActive { return readPending ? .waiting : .noFilterMatches }
        if !hasAccounts { return .noAccounts }
        if firstSyncRunning { return .firstSync }
        if readPending { return .waiting }
        return loadingOlder ? .loadingOlder : .emptyView
    }
}

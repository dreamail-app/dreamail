import XCTest

final class ThreadListEmptyStateTests: XCTestCase {
    private let inbox = ThreadListIdentity(view: .inbox, search: "", chips: FilterChips(), account: nil)

    private func state(_ current: ThreadListIdentity, lastRead: ThreadListIdentity?,
                       filtersActive: Bool = false, hasAccounts: Bool = true,
                       firstSyncRunning: Bool = false, loadingOlder: Bool = false) -> ThreadListEmptyState {
        .resolve(current: current, lastRead: lastRead, filtersActive: filtersActive,
                 hasAccounts: hasAccounts, firstSyncRunning: firstSyncRunning,
                 loadingOlder: loadingOlder)
    }

    func testNoTextAtLaunchBeforeTheFirstRead() {
        XCTAssertEqual(state(inbox, lastRead: nil), .waiting)
    }

    func testAnEmptyMailboxSaysSoOnceRead() {
        XCTAssertEqual(state(inbox, lastRead: inbox), .emptyView)
        XCTAssertEqual(state(inbox, lastRead: inbox, loadingOlder: true), .loadingOlder)
    }

    /// From an empty list to another one, the old read says nothing about it.
    func testNoTextWhileAnotherListIsRead() {
        var view = inbox, account = inbox, search = inbox, filtered = inbox
        view.view = .trash
        account.account = "a@example.com"
        search.search = "invoice"
        filtered.chips.read = .unread
        for next in [view, account] {
            XCTAssertEqual(state(next, lastRead: inbox), .waiting)
            XCTAssertEqual(state(next, lastRead: next), .emptyView)
        }
        XCTAssertEqual(state(search, lastRead: inbox), .waiting)
        XCTAssertEqual(state(search, lastRead: search), .noSearchMatches)
        XCTAssertEqual(state(filtered, lastRead: inbox, filtersActive: true), .waiting)
        XCTAssertEqual(state(filtered, lastRead: filtered, filtersActive: true), .noFilterMatches)
    }

    func testAccountsAndFirstSyncDoNotWaitForTheRead() {
        XCTAssertEqual(state(inbox, lastRead: nil, hasAccounts: false), .noAccounts)
        XCTAssertEqual(state(inbox, lastRead: nil, firstSyncRunning: true), .firstSync)
    }
}

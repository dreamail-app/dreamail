import XCTest

final class ThreadListEmptyStateTests: XCTestCase {
    private func state(readPending: Bool, searching: Bool = false,
                       filtersActive: Bool = false, hasAccounts: Bool = true,
                       firstSyncRunning: Bool = false, loadingOlder: Bool = false) -> ThreadListEmptyState {
        .resolve(readPending: readPending, searching: searching, filtersActive: filtersActive,
                 hasAccounts: hasAccounts, firstSyncRunning: firstSyncRunning,
                 loadingOlder: loadingOlder)
    }

    func testNoTextBeforeTheListIsRead() {
        XCTAssertEqual(state(readPending: true), .waiting)
        XCTAssertEqual(state(readPending: true, searching: true), .waiting)
        XCTAssertEqual(state(readPending: true, filtersActive: true), .waiting)
    }

    func testAnEmptyListSaysSoOnceRead() {
        XCTAssertEqual(state(readPending: false), .emptyView)
        XCTAssertEqual(state(readPending: false, loadingOlder: true), .loadingOlder)
        XCTAssertEqual(state(readPending: false, searching: true), .noSearchMatches)
        XCTAssertEqual(state(readPending: false, filtersActive: true), .noFilterMatches)
    }

    func testAccountsAndFirstSyncDoNotWaitForTheRead() {
        XCTAssertEqual(state(readPending: true, hasAccounts: false), .noAccounts)
        XCTAssertEqual(state(readPending: true, firstSyncRunning: true), .firstSync)
    }

    /// Each of these is another list: its rows must be read again, also when
    /// it changed with no window open.
    func testViewAccountSearchAndFiltersEachMakeAnotherList() {
        let inbox = ThreadListIdentity(view: .inbox, search: "", chips: FilterChips(), account: nil)
        var view = inbox, account = inbox, search = inbox, chips = inbox
        view.view = .trash
        account.account = "a@example.com"
        search.search = "invoice"
        chips.chips.read = .unread
        for other in [view, account, search, chips] { XCTAssertNotEqual(other, inbox) }
    }
}

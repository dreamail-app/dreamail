import XCTest

/// Busy store state must not reach views that re-render the whole window
/// (`MailStore` cannot be built in a unit test, so the wiring is read from
/// the source).
final class UIInvalidationSourceTests: XCTestCase {
    /// ContentView's root body reads `warmThreadDetail`: observed, these
    /// re-ran it on every open, prefetch and image resolve.
    func testReadingPaneCachesAreNotObserved() throws {
        let store = try ForkIdentityTests.repoFile("Sources/DreaMail/App/MailStore.swift")
        XCTAssertTrue(store.contains("@ObservationIgnored private var contentRevisions"))
        XCTAssertTrue(store.contains("@ObservationIgnored private var payloadMirror"))
    }

    /// `historyId` moves on most syncs: kept out of the published rows, as
    /// `lastSyncAt`.
    func testPublishedAccountsCarryNoSyncState() throws {
        let store = try ForkIdentityTests.repoFile("Sources/DreaMail/App/MailStore.swift")
        let start = try XCTUnwrap(store.range(of: "private func applyAccounts("))
        let body = store[start.lowerBound...].prefix(3000)
        XCTAssertTrue(body.contains("account.lastSyncAt = nil"))
        XCTAssertTrue(body.contains("account.historyId = nil"))
    }

    /// The app menu reads only facts that change when they flip.
    func testAppMenuReadsNoBusyState() throws {
        let app = try ForkIdentityTests.repoFile("Sources/DreaMail/App/DreaMailApp.swift")
        for busy in ["store.openedThreadId", "store.selectedThread", "store.targetsOfferMoveToInbox",
                     "store.checkedThreadIds", "store.threads"] {
            XCTAssertFalse(app.contains(busy), "\(busy) in the app scene rebuilds the menus")
        }
    }

    /// A search keystroke must not re-run ContentView's root body.
    func testRootBodyDoesNotObserveTheSearchField() throws {
        let view = try ForkIdentityTests.repoFile("Sources/DreaMail/UI/ContentView.swift")
        let start = try XCTUnwrap(view.range(of: "private var interactionLayer: some View {"))
        let end = try XCTUnwrap(view.range(of: ".onAppear {", range: start.upperBound..<view.endIndex))
        XCTAssertFalse(view[start.lowerBound..<end.lowerBound].contains(".onChange(of: store.searchText)"))
    }
}

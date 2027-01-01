import XCTest

/// Which press on a row opens the conversation at once (DEC-341). The rest
/// open at the release, as Gmail.
final class RowPressTests: XCTestCase {
    private let metrics = ThreadListMetrics(density: .compact)
    private var line: CGSize { CGSize(width: 700, height: metrics.rowHeight(wraps: false)) }

    private func opens(x: CGFloat = 200, y: CGFloat = 10, size: CGSize? = nil, plain: Bool = true,
                       besidePane: Bool = true, selected: Bool = false, checked: Bool = false,
                       draft: Bool = false, movesRows: Bool = false, metrics: ThreadListMetrics? = nil) -> Bool {
        RowPress(row: 1, isPlain: plain, point: CGPoint(x: x, y: y), size: size ?? line)
            .opens(besidePane: besidePane, isSelected: selected, isChecked: checked, isDraft: draft, movesRows: movesRows,
                   metrics: metrics ?? self.metrics)
    }

    func testOnlyAPlainPressOnAnotherRowBesideThePaneOpens() {
        XCTAssertTrue(opens())
        XCTAssertFalse(opens(plain: false), "a modifier key, or a window not in front")
        XCTAssertFalse(opens(selected: true))
        XCTAssertFalse(opens(checked: true))
        XCTAssertFalse(opens(draft: true), "its editor opens at the release")
        XCTAssertFalse(opens(movesRows: true), "the release would land on another row")
        XCTAssertFalse(opens(besidePane: false), "the conversation takes the list's place")
    }

    /// The columns of `ThreadRow.singleLineRow`: check box 0-16, star 24-40,
    /// marker 48-65, then the dot and the text; four actions at the end.
    func testAPressOnAButtonOfAWideRowWaits() {
        for x: CGFloat in [-4, 8, 32, 56, 64] { XCTAssertFalse(opens(x: x), "\(x)") }
        XCTAssertTrue(opens(x: 90))
        let actions = ThreadRowActionLayout.actionsWidth(fontScale: 1)
        XCTAssertTrue(opens(x: 700 - actions - 10))
        for x in [700 - actions - 1, 690, 699] { XCTAssertFalse(opens(x: x), "\(x)") }
        // Larger text moves them.
        let large = ThreadListMetrics(density: .compact, fontScale: 1.5)
        let row = CGSize(width: 700, height: large.rowHeight(wraps: false))
        XCTAssertFalse(opens(x: 90, size: row, metrics: large))
        XCTAssertFalse(opens(x: 700 - actions * 1.4, size: row, metrics: large))
        XCTAssertTrue(opens(x: 200, size: row, metrics: large))
    }

    /// `ThreadRow.wrappedRow`: check box 0-16 and marker 24-41 on the left;
    /// the actions end the first line, the star the other two.
    func testAPressOnAButtonOfAWrappedRowWaits() {
        for scale in [0.8, 1, 1.5] {
            for density in ListDensity.allCases {
                let metrics = ThreadListMetrics(density: density, fontScale: scale)
                let size = CGSize(width: 320, height: metrics.rowHeight(wraps: true))
                func at(_ x: CGFloat, _ y: CGFloat) -> Bool { opens(x: x, y: y, size: size, metrics: metrics) }
                let first = 4 + metrics.rowVerticalPadding + metrics.rowContentHeight / 2
                XCTAssertFalse(at(8 * scale, first))
                XCTAssertFalse(at(8 + 24 * scale, first))
                XCTAssertTrue(at(160, first))
                XCTAssertFalse(at(320 - ThreadRowActionLayout.actionsWidth(fontScale: scale) + 1, first))
                // The bottom of an action's hit area.
                XCTAssertFalse(at(310, first + metrics.rowContentHeight / 2 + metrics.hitExtraV))
                XCTAssertFalse(at(320 - 8 * scale, size.height * 0.65), "the star")
                XCTAssertTrue(at(320 - 60 * scale, size.height * 0.65), "text beside the star")
            }
        }
    }

    /// A conversation opened by a press is not marked read until the press
    /// ends as a click (`MailStore` and the pane cannot be built here: read
    /// from the source; `MarkReadOnOpenUITests` runs it).
    func testAPressHeldOrDraggedMarksNothingRead() throws {
        let store = try ForkIdentityTests.repoFile("Sources/DreaMail/App/MailStore.swift")
        XCTAssertTrue(store.contains("selectThread(id, intent: .click)\n        pressedThreadId = id"))
        let list = try ForkIdentityTests.repoFile("Sources/DreaMail/UI/ThreadListView.swift")
        XCTAssertTrue(list.contains("if let id = threadId(atTableRow: row), id == store.pressedThreadId { store.confirmPressedThread() }"))
        XCTAssertTrue(list.contains("movesRows: !store.starStateKeepIds.isEmpty,"))
        // Opened again on purpose: from elsewhere, by a click on the selected
        // row or by Return.
        XCTAssertTrue(store.contains("intent: ThreadSelectionIntent) {\n        // Selected again, from a search, a link or Ask AI. Not by an Undo.\n        if id == pressedThreadId, intent != .restoreFocus { confirmPressedThread() }"))
        XCTAssertTrue(store.contains("func requestOpenSelected() {\n        confirmPressedThread()"))
        XCTAssertTrue(try ForkIdentityTests.repoFile("Sources/DreaMail/UI/ContentView.swift")
            .contains("store.confirmPressedThread()\n        store.openDetail(thread.id)"))
        XCTAssertTrue(try ForkIdentityTests.repoFile("Sources/DreaMail/UI/ThreadDetailView.swift")
            .contains("&& store.pressedThreadId != thread.id,"))
    }
}

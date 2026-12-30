import SwiftUI
import XCTest

final class NeighborPrefetchTargetsTests: XCTestCase {
    private let order = ["a", "b", "c", "d"]

    /// The auto-highlighted top row after launch is the first thing ↩ or a
    /// click opens: it must be warmed itself, not only its neighbour.
    func testHighlightedRowThatIsNotOpenIsWarmedFirst() {
        XCTAssertEqual(
            NeighborPrefetch.targets(selected: "a", openedId: nil, in: order),
            ["a", "b"])
        XCTAssertEqual(
            NeighborPrefetch.targets(selected: "c", openedId: "b", in: order),
            ["c", "b", "d"])
    }

    /// The open conversation loads itself; prefetch only warms neighbours.
    func testOpenConversationIsNotPrefetchedAgain() {
        XCTAssertEqual(
            NeighborPrefetch.targets(selected: "b", openedId: "b", in: order),
            ["a", "c"])
    }

    func testNoSelectionOrUnknownRowWarmsOnlyWhatIsListed() {
        XCTAssertEqual(
            NeighborPrefetch.targets(selected: nil, openedId: nil, in: order), [])
        XCTAssertEqual(
            NeighborPrefetch.targets(selected: "zz", openedId: nil, in: order),
            ["zz"])
    }

    /// Quiet (auto-highlight) and browse selections warm; opening intents
    /// warm through `openDetail` instead.
    func testWarmingIntents() {
        XCTAssertTrue(NeighborPrefetch.warmsOnSelection(.quiet))
        XCTAssertTrue(NeighborPrefetch.warmsOnSelection(.browse))
        for intent: ThreadSelectionIntent in [.click, .autoAdvance, .explicitOpen, .restoreFocus] {
            XCTAssertFalse(NeighborPrefetch.warmsOnSelection(intent))
            XCTAssertTrue(intent.opensDetailImmediately)
        }
    }

    // MARK: - Mouse down on a row

    private let sections = [["a", "b"], [], ["c"]]

    func testPressedRowIsCountedPastTheSectionHeaders() {
        XCTAssertEqual((-1...7).map { NeighborPrefetch.threadId(atTableRow: $0, sections: sections) },
                       [nil, nil, "a", "b", nil, nil, "c", nil, nil])
        XCTAssertNil(NeighborPrefetch.threadId(atTableRow: 1, sections: []))
    }

    /// The count above against a real List: a header row for every section,
    /// folded ones included, and no row for a section's missing footer.
    @MainActor
    func testTheListLaysItsSectionsOutThatWay() throws {
        let sections = self.sections
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 400),
                              styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: List {
            ForEach(sections.indices, id: \.self) { index in
                Section {
                    ForEach(sections[index], id: \.self) { Text($0).frame(height: 60) }
                } header: { Text("Header") }
            }
        }.listStyle(.plain))
        func table(in view: NSView?) -> NSTableView? {
            (view as? NSTableView) ?? view?.subviews.lazy.compactMap { table(in: $0) }.first
        }
        let end = Date().addingTimeInterval(5)
        while table(in: window.contentView)?.numberOfRows ?? 0 == 0, Date() < end {
            window.contentView?.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        let list = try XCTUnwrap(table(in: window.contentView))
        XCTAssertEqual(list.numberOfRows, 6)
        for row in 0..<list.numberOfRows {
            _ = list.view(atColumn: 0, row: row, makeIfNecessary: true)
        }
        window.contentView?.layoutSubtreeIfNeeded()
        for row in 0..<list.numberOfRows {
            XCTAssertEqual(list.rect(ofRow: row).height >= 60,
                           NeighborPrefetch.threadId(atTableRow: row, sections: sections) != nil, "row \(row)")
        }
    }

    func testOnlyAPlainPressOnTheRowsTextLoads() {
        func loads(_ x: Double, _ modifiers: NSEvent.ModifierFlags = [], scale: Double = 1) -> Bool {
            NeighborPrefetch.warmsOnPress(modifiers: modifiers, x: x, width: 500, fontScale: scale)
        }
        XCTAssertTrue(loads(250))
        XCTAssertTrue(loads(250, .capsLock))
        for modifier: NSEvent.ModifierFlags in [.command, .shift, .control] {
            XCTAssertFalse(loads(250, modifier), "a click that does not open")
        }
        XCTAssertFalse(loads(16), "check box")
        XCTAssertFalse(loads(40), "star")
        XCTAssertFalse(loads(70), "importance marker")
        XCTAssertFalse(loads(420), "hover actions")
        XCTAssertFalse(loads(485), "last action, or the narrow row's star")
        XCTAssertTrue(loads(100))
        XCTAssertFalse(loads(100, scale: 1.5), "the buttons grow with the text")
    }

    /// A press loads the local payload an open loads, and does nothing else
    /// (`MailStore` cannot be built in a unit test: read from the source).
    func testAPressOnlyLoads() throws {
        let store = try ForkIdentityTests.repoFile("Sources/DreaMail/App/MailStore.swift")
        let start = try XCTUnwrap(store.range(of: "func warmPressedThread(_ id: String) {"))
        let end = try XCTUnwrap(store.range(of: "\n    }\n", range: start.upperBound..<store.endIndex))
        XCTAssertEqual(store[start.upperBound..<end.lowerBound].split(separator: "\n").map {
            $0.trimmingCharacters(in: .whitespaces)
        }, ["guard !isShuttingDown, openedThreadId != id,",
            "!opensTrashReader(threadId: id), warmThreadDetail(threadId: id) == nil else { return }",
            "Task { _ = await threadDetailPayload(threadId: id) }"])
    }
}

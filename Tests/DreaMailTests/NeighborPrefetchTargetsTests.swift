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
    /// folded ones included, and no row for a section's missing footer. Then
    /// presses on it, through the hook the app uses.
    @MainActor
    func testAPressOnARealListReportsItsConversation() throws {
        let sections = self.sections
        var pressed: [Int] = []
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 400),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: List {
            ForEach(sections.indices, id: \.self) { index in
                Section {
                    ForEach(sections[index], id: \.self) { Text($0).frame(height: 60) }
                } header: { Text("Header") }
            }
        }.listStyle(.plain).background(ListScrollToTop(token: 0) { pressed.append($0) }))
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

        func scroller(in view: NSView?) -> ListScrollToTop.ScrollerView? {
            (view as? ListScrollToTop.ScrollerView) ?? view?.subviews.lazy.compactMap { scroller(in: $0) }.first
        }
        let hook = try XCTUnwrap(scroller(in: window.contentView))
        func press(_ point: NSPoint, _ modifiers: NSEvent.ModifierFlags = []) throws -> [Int] {
            pressed = []
            hook.press(try XCTUnwrap(NSEvent.mouseEvent(
                with: .leftMouseDown, location: point, modifierFlags: modifiers, timestamp: 0,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
            return pressed
        }
        func centre(_ row: Int) -> NSPoint {
            let frame = list.rect(ofRow: row)
            return list.convert(NSPoint(x: frame.midX, y: frame.midY), to: nil)
        }
        for (row, id) in [(1, "a"), (2, "b"), (5, "c")] {
            XCTAssertEqual(try press(centre(row)), [row])
            XCTAssertEqual(NeighborPrefetch.threadId(atTableRow: row, sections: sections), id)
        }
        XCTAssertEqual(try press(centre(1), .capsLock), [1])
        for modifier: NSEvent.ModifierFlags in [.command, .shift, .control] {
            XCTAssertEqual(try press(centre(1), modifier), [], "a click that does not open")
        }
        XCTAssertEqual(try press(NSPoint(x: -20, y: 200)), [], "outside the list")
        XCTAssertEqual(try press(NSPoint(x: 200, y: 2)), [], "below the last row")
    }

    /// A press loads the local payload an open loads, and does nothing else
    /// (`MailStore` cannot be built in a unit test: read from the source).
    func testAPressOnlyLoads() throws {
        let store = try ForkIdentityTests.repoFile("Sources/DreaMail/App/MailStore.swift")
        let start = try XCTUnwrap(store.range(of: "func warmPressedThread(_ id: String) {"))
        let end = try XCTUnwrap(store.range(of: "\n    }\n", range: start.upperBound..<store.endIndex))
        let body = store[start.upperBound..<end.lowerBound]
        XCTAssertTrue(body.contains("threadDetailPayload("))
        for effect in ["selectThread", "openDetail", "setRead", "noteUsed"] {
            XCTAssertFalse(body.contains(effect), effect)
        }
        // The two ends of the hook, which the List test does not reach.
        XCTAssertTrue(try ForkIdentityTests.repoFile("Sources/DreaMail/UI/ListScrollToTop.swift")
            .contains("self?.press(event)"))
        XCTAssertTrue(try ForkIdentityTests.repoFile("Sources/DreaMail/UI/ThreadListView.swift")
            .contains("store.warmPressedThread(id)"))
    }
}

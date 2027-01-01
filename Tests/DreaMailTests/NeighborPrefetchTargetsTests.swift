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

    /// Never shown, so never key by itself.
    private final class TestWindow: NSWindow {
        var key = true
        override var isKeyWindow: Bool { key }
    }

    /// A real List of `sections` in a window never shown, and the app's hook on it.
    @MainActor
    private func realList(height: CGFloat = 400, onPress: @escaping (RowPress) -> Bool = { _ in false },
                          onRelease: @escaping (Int) -> Void = { _ in }, onRest: @escaping (Int) -> Void = { _ in })
        throws -> (window: TestWindow, list: NSTableView, hook: ListScrollToTop.ScrollerView) {
        let sections = self.sections
        let window = TestWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: height),
                              styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: List {
            ForEach(sections.indices, id: \.self) { index in
                Section {
                    ForEach(sections[index], id: \.self) { Text($0).frame(height: 60) }
                } header: { Text("Header") }
            }
        }.listStyle(.plain).background(ListScrollToTop(token: 0, onPress: onPress, onRelease: onRelease, onRest: onRest)))
        func find<V: NSView>(_ type: V.Type, in view: NSView?) -> V? {
            (view as? V) ?? view?.subviews.lazy.compactMap { find(type, in: $0) }.first
        }
        let end = Date().addingTimeInterval(5)
        while find(NSTableView.self, in: window.contentView)?.numberOfRows ?? 0 == 0, Date() < end {
            window.contentView?.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        let list = try XCTUnwrap(find(NSTableView.self, in: window.contentView))
        for row in 0..<list.numberOfRows {
            _ = list.view(atColumn: 0, row: row, makeIfNecessary: true)
        }
        window.contentView?.layoutSubtreeIfNeeded()
        return (window, list, try XCTUnwrap(find(ListScrollToTop.ScrollerView.self, in: window.contentView)))
    }

    /// The count above against a real List: a header row for every section,
    /// folded ones included, and no row for a section's missing footer. Then
    /// presses on it, through the hook the app uses.
    @MainActor
    func testAPressOnARealListReportsItsConversation() throws {
        var pressed: [Int] = []
        let (window, list, hook) = try realList(onPress: { pressed.append($0.row); return false })
        XCTAssertEqual(list.numberOfRows, 6)
        for row in 0..<list.numberOfRows {
            XCTAssertEqual(list.rect(ofRow: row).height >= 60,
                           NeighborPrefetch.threadId(atTableRow: row, sections: sections) != nil, "row \(row)")
        }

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

    /// What a press says of itself, and the row where the button went up.
    @MainActor
    func testAPressSaysWhereItIsAndOnWhichRowItEnds() throws {
        var pressed: RowPress?
        var released: [Int] = []
        var opens = true
        let (window, list, hook) = try realList(onPress: { pressed = $0; return opens }, onRelease: { released.append($0) })
        func event(_ type: NSEvent.EventType, _ point: NSPoint, _ modifiers: NSEvent.ModifierFlags = []) throws -> NSEvent {
            try XCTUnwrap(NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: modifiers, timestamp: 0,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        }
        let row = list.rect(ofRow: 1)
        let cell = try XCTUnwrap(list.view(atColumn: 0, row: 1, makeIfNecessary: false))
        let content = cell.convert(cell.bounds, to: list)
        let point = list.convert(NSPoint(x: content.minX + 30, y: content.minY + 12), to: nil)

        hook.press(try event(.leftMouseDown, point))
        XCTAssertEqual(pressed, RowPress(row: 1, isPlain: true, point: CGPoint(x: 30, y: 12), size: content.size))
        XCTAssertEqual(released, [])
        hook.release(try event(.leftMouseUp, list.convert(NSPoint(x: row.midX, y: row.maxY - 2), to: nil)))
        XCTAssertEqual(released, [1], "elsewhere on the same row")
        hook.release(try event(.leftMouseUp, point))
        XCTAssertEqual(released, [1], "no press before it")

        hook.press(try event(.leftMouseDown, point))
        hook.release(try event(.leftMouseUp, list.convert(NSPoint(x: row.midX, y: row.maxY + 20), to: nil)))
        XCTAssertEqual(released, [1, 2], "on the next row")

        hook.press(try event(.leftMouseDown, point))
        hook.release(try event(.leftMouseUp, NSPoint(x: -20, y: 200)))
        hook.release(try event(.leftMouseUp, point))
        XCTAssertEqual(released, [1, 2], "outside the list, which ends the press")

        // Then the star or check box of that same row.
        opens = false
        hook.press(try event(.leftMouseDown, point))
        hook.release(try event(.leftMouseUp, point))
        XCTAssertEqual(released, [1, 2], "a press that opened nothing")

        hook.press(try event(.leftMouseDown, point, .option))
        XCTAssertEqual(pressed?.isPlain, false)
        window.key = false
        hook.press(try event(.leftMouseDown, point))
        XCTAssertEqual(pressed?.isPlain, false, "a click that may only activate the window")
    }

    /// The pointer's rules on the same List: it must rest, on a row, with
    /// the list still. Only the last of a sweep counts.
    @MainActor
    func testOnlyARestingPointerReportsItsRow() throws {
        var rested: [Int] = []
        let (window, list, hook) = try realList(height: 160, onRest: { rested.append($0) })
        var buttons = 0
        hook.pressedButtons = { buttons }
        func move(to row: Int) throws {
            let frame = list.rect(ofRow: row)
            hook.mouseMoved(with: try XCTUnwrap(NSEvent.mouseEvent(
                with: .mouseMoved, location: list.convert(NSPoint(x: frame.midX, y: frame.midY), to: nil),
                modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                eventNumber: 0, clickCount: 0, pressure: 0)))
        }
        func wait() { RunLoop.main.run(until: Date().addingTimeInterval(ListScrollToTop.ScrollerView.restDelay + 0.2)) }

        for row in [1, 2, 5, 2] { try move(to: row) }
        XCTAssertEqual(rested, [], "not before the delay")
        wait()
        XCTAssertEqual(rested, [2], "one load for a sweep")
        wait()
        XCTAssertEqual(rested, [2], "once per rest")

        try move(to: 0)
        wait()
        XCTAssertEqual(rested, [2], "a header")

        try move(to: 1)
        hook.mouseExited(with: try XCTUnwrap(NSEvent.enterExitEvent(
            with: .mouseExited, location: .zero, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, trackingNumber: 0, userData: nil)))
        wait()
        XCTAssertEqual(rested, [2], "the pointer left")

        buttons = 1
        try move(to: 1)
        wait()
        XCTAssertEqual(rested, [2], "a button held down")
        buttons = 0

        try move(to: 1)
        let clip = try XCTUnwrap(list.enclosingScrollView?.contentView)
        clip.scroll(to: NSPoint(x: clip.bounds.minX, y: clip.bounds.minY + 10))
        let offset = clip.bounds.minY
        wait()
        XCTAssertEqual(clip.bounds.minY, offset, "the list really scrolled")
        XCTAssertEqual(rested, [2], "rows moved under a still pointer")
        try move(to: 1)
        wait()
        XCTAssertEqual(rested, [2, 1], "the next move asks again")
        XCTAssertEqual(hook.trackingAreas.count, 1, "one for the whole list")
        XCTAssertTrue(try XCTUnwrap(hook.trackingAreas.first).options
            .isSuperset(of: [.mouseMoved, .mouseEnteredAndExited, .inVisibleRect]))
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

    /// A resting pointer: the same load, one at a time, beside the others.
    func testARestingPointerOnlyLoads() throws {
        let store = try ForkIdentityTests.repoFile("Sources/DreaMail/App/MailStore.swift")
        func source(of function: String) throws -> Substring {
            let start = try XCTUnwrap(store.range(of: "    func \(function)("), function)
            let end = try XCTUnwrap(store.range(of: "\n    }\n", range: start.upperBound..<store.endIndex))
            return store[start.upperBound..<end.lowerBound]
        }
        let body = try source(of: "warmRestedThread")
        for step in ["previous?.cancel()", "await previous?.value", "needsWarming(id)",
                     "threadDetailPayload(threadId: id, passing: true)"] {
            XCTAssertTrue(body.contains(step), step)
        }
        for effect in ["selectThread", "openDetail", "setRead", "noteUsed"] {
            XCTAssertFalse(body.contains(effect), effect)
        }
        // Opening it makes it an ordinary entry, in both copies: else the
        // next rest throws the open conversation out of memory.
        let open = try source(of: "openDetail")
        for step in ["payloadMirror.keep(id)", "threadDetailRepository.keep(threadId: id)"] {
            XCTAssertTrue(open.contains(step), step)
        }
        let load = try source(of: "threadDetailPayload")
        for rule in ["passing && !load.payload.hasBody", "passing && openedThreadId != threadId"] {
            XCTAssertTrue(load.contains(rule), rule)
        }
        XCTAssertTrue(try ForkIdentityTests.repoFile("Sources/DreaMail/UI/ThreadListView.swift")
            .contains("store.warmRestedThread(id)"))
    }
}

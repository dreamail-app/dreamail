import SwiftUI
import XCTest

@MainActor
final class LiveResizeHoldTests: XCTestCase {
    /// The main window's structure: three columns or two by the width, each
    /// with its own Lists.
    private struct Mailbox: View {
        @State private var held: MailLayoutMode?

        private func rows(_ count: Int) -> some View {
            List(0..<count, id: \.self) { Text("Row \($0)") }
        }

        var body: some View {
            GeometryReader { proxy in
                let mode = held ?? MailLayout.mode(
                    width: proxy.size.width, readingPaneHidden: false, hasSelection: false)
                Group {
                    if mode == .threePane {
                        NavigationSplitView { rows(60) } content: { rows(200) } detail: { Text("Conversation") }
                    } else {
                        NavigationSplitView { rows(60) } detail: { rows(200) }
                    }
                }
                .modifier(LiveResizeHold(current: mode, held: $held))
            }
        }
    }

    /// A list that never reports the end of its resize.
    private final class StuckList: NSTableView {
        override var inLiveResize: Bool { true }
    }

    private let wide = MailLayout.threePaneMinimumWidth + 200
    private let narrow = MailLayout.threePaneMinimumWidth - 100

    private func tables(in view: NSView?) -> [NSTableView] {
        guard let view else { return [] }
        return (view as? NSTableView).map { [$0] } ?? view.subviews.flatMap { tables(in: $0) }
    }

    private func lists(_ window: NSWindow) -> [NSTableView] {
        tables(in: window.contentView).filter { !($0 is StuckList) }
    }

    private func settle(_ window: NSWindow, _ seconds: Double = 5, until done: () -> Bool = { false }) {
        let end = Date().addingTimeInterval(seconds)
        repeat {
            window.contentView?.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        } while !done() && Date() < end
    }

    /// The window's structure in a window that is never shown.
    private func makeWindow() -> NSWindow {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: wide, height: 700),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Mailbox())
        settle(window) { lists(window).count == 2 }
        XCTAssertEqual(lists(window).count, 2)
        return window
    }

    private func resize(_ window: NSWindow, to width: CGFloat) {
        window.setFrame(NSRect(x: 0, y: 0, width: width, height: 600), display: false)
        settle(window) { true }
    }

    /// What a drag of the window's edge calls; no public way to start one.
    private func startLiveResize(_ window: NSWindow) { window.perform(NSSelectorFromString("_startLiveResize")) }
    private func endLiveResize(_ window: NSWindow) { window.perform(NSSelectorFromString("_endLiveResize")) }

    private func assertLayoutChanges(_ window: NSWindow, from before: [NSTableView], _ message: String,
                                     line: UInt = #line) {
        // The 100 checks of the wait take well over 3 s on a slow CI Mac.
        settle(window, 30) { Set(lists(window)).isDisjoint(with: before) }
        XCTAssertTrue(Set(lists(window)).isDisjoint(with: before), message, line: line)
    }

    /// A List removed in the middle of a live resize took the app down
    /// (SIGABRT in AttributeGraph, `OutlineListCoordinator.destroyTableView`).
    func testListsStayUntilTheResizeEnds() {
        let window = makeWindow()
        for width in [narrow, wide] {
            let before = lists(window)
            startLiveResize(window)
            XCTAssertTrue(before.allSatisfy(\.inLiveResize))
            resize(window, to: width)
            XCTAssertEqual(lists(window), before, "the Lists stay during the resize")

            endLiveResize(window)
            assertLayoutChanges(window, from: before, "then the layout changes")
            // A List removed while it still resizes builds all of its rows.
            for list in before {
                XCTAssertLessThan(list.subviews.count, 50, "removed after its own resize ended")
            }
        }
    }

    func testAnotherWindowsResizeNeitherHoldsNorReleases() {
        let window = makeWindow(), other = makeWindow()
        // The other one is dragged: this one changes layout at once.
        var before = lists(window)
        startLiveResize(other)
        resize(window, to: narrow)
        assertLayoutChanges(window, from: before, "not held by the other window")

        // This one is dragged and the other one's drag ends.
        before = lists(window)
        startLiveResize(window)
        resize(window, to: wide)
        endLiveResize(other)
        settle(window, 0.3)
        XCTAssertEqual(lists(window), before, "not released by the other window")
        endLiveResize(window)
        assertLayoutChanges(window, from: before, "released by its own")
    }

    /// The main thread busy right after the mouse went up: the Lists still end
    /// their resize before they are removed.
    func testABlockedMainThreadDoesNotReleaseEarly() {
        let window = makeWindow()
        let before = lists(window)
        startLiveResize(window)
        resize(window, to: narrow)
        endLiveResize(window)
        Thread.sleep(forTimeInterval: 2.1)
        assertLayoutChanges(window, from: before, "then the layout changes")
        for list in before {
            XCTAssertLessThan(list.subviews.count, 50, "removed after its own resize ended")
        }
    }

    /// Lists that never report the end of their resize: the layout applies
    /// 2 to 3 s after the window's end, and a drag begun meanwhile keeps it.
    func testTheWaitForTheListsHasADeadline() throws {
        let window = makeWindow()
        try XCTUnwrap(window.contentView).addSubview(StuckList())
        let before = lists(window)
        startLiveResize(window)
        resize(window, to: narrow)
        endLiveResize(window)
        settle(window, 0.5)
        XCTAssertEqual(lists(window), before, "waits for the Lists")

        startLiveResize(window)
        settle(window, 3)
        XCTAssertEqual(lists(window), before, "the first deadline does not end the second drag")
        endLiveResize(window)
        assertLayoutChanges(window, from: before, "applied past the deadline")
    }

    /// The main window goes through it: its mode comes from the held one.
    func testTheMainWindowHoldsItsLayout() throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().appendingPathComponent("../../Sources/DreaMail/UI/ContentView.swift"),
                                encoding: .utf8)
        XCTAssertTrue(source.contains("let mode = heldLayoutMode ?? MailLayout.mode("))
        XCTAssertTrue(source.contains(".modifier(LiveResizeHold(current: mode, held: $heldLayoutMode))"))
    }
}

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

    private func tables(in view: NSView?) -> [NSTableView] {
        guard let view else { return [] }
        return (view as? NSTableView).map { [$0] } ?? view.subviews.flatMap { tables(in: $0) }
    }

    /// A List removed in the middle of a live resize took the app down
    /// (SIGABRT in AttributeGraph, `OutlineListCoordinator.destroyTableView`).
    func testListsStayUntilTheResizeEnds() throws {
        let wide = MailLayout.threePaneMinimumWidth + 200, narrow = MailLayout.threePaneMinimumWidth - 100
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: wide, height: 700),
                              styleMask: [.titled, .resizable], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Mailbox())
        func settle(until done: () -> Bool) {
            let end = Date().addingTimeInterval(5)
            repeat {
                window.contentView?.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            } while !done() && Date() < end
        }
        func resize(to width: CGFloat) {
            window.setFrame(NSRect(x: 0, y: 0, width: width, height: 600), display: false)
            settle { true }
        }
        settle { tables(in: window.contentView).count == 2 }

        for width in [narrow, wide] {
            let before = tables(in: window.contentView)
            XCTAssertEqual(before.count, 2)
            // What a drag of the window's edge calls; no public way to start one.
            window.perform(NSSelectorFromString("_startLiveResize"))
            XCTAssertTrue(before.allSatisfy(\.inLiveResize))
            resize(to: width)
            XCTAssertEqual(tables(in: window.contentView), before, "the Lists stay during the resize")

            window.perform(NSSelectorFromString("_endLiveResize"))
            settle { Set(tables(in: window.contentView)).isDisjoint(with: before) }
            XCTAssertTrue(Set(tables(in: window.contentView)).isDisjoint(with: before), "then the layout changes")
            // A List removed while it still resizes builds all of its rows.
            for list in before {
                XCTAssertLessThan(list.subviews.count, 50, "removed after its own resize ended")
            }
        }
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

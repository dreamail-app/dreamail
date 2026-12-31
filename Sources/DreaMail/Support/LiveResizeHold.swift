import AppKit
import SwiftUI

/// Keeps the layout on screen while a window is being resized: a width that
/// calls for another one applies when the resize ends (DEC-340).
///
/// Swapping the layout removes its Lists. In the middle of a live resize,
/// AppKit then ends the resize on each outline as it leaves the window: it
/// builds every row of the List, and SwiftUI aborts reading the view graph it
/// is taking down.
struct LiveResizeHold<Layout>: ViewModifier {
    /// The layout on screen.
    let current: Layout
    /// The layout to keep, nil when no resize is running.
    @Binding var held: Layout?

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(
                for: NSWindow.willStartLiveResizeNotification)) { _ in held = current }
            .onReceive(NotificationCenter.default.publisher(
                for: NSWindow.didEndLiveResizeNotification)) { release(after: $0.object as? NSWindow) }
    }

    /// The notification comes before the window's views end their own resize,
    /// and a split view that animates its columns ends later still.
    private func release(after window: NSWindow?) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) {
            if let view = window?.contentView, Self.hasResizingList(view) {
                release(after: window)
            } else {
                held = nil
            }
        }
    }

    private static func hasResizingList(_ view: NSView) -> Bool {
        (view as? NSTableView)?.inLiveResize ?? view.subviews.contains(where: hasResizingList)
    }
}

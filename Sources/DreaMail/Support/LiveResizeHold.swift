import AppKit
import SwiftUI

/// Keeps the layout on screen while a window is being resized: a width that
/// calls for another one applies when the resize ends (DEC-340).
///
/// Swapping the layout removes its Lists. In the middle of a live resize,
/// AppKit then ends the resize on each outline as it leaves the window: it
/// builds every row of the List, and SwiftUI aborts reading the view graph it
/// is taking down.
struct LiveResizeHold: ViewModifier {
    /// The layout on screen.
    let current: MailLayoutMode
    /// The layout to keep, nil when no resize is running.
    @Binding var held: MailLayoutMode?
    @State private var host = Host()

    func body(content: Content) -> some View {
        content
            .background(HostView(host: host).frame(width: 0, height: 0))
            .onReceive(NotificationCenter.default.publisher(
                for: NSWindow.willStartLiveResizeNotification)) {
                // Another window's resize does not hold this one.
                if $0.object as? NSWindow === host.view?.window { held = current }
            }
            .onReceive(NotificationCenter.default.publisher(
                for: NSWindow.didEndLiveResizeNotification)) { _ in release(checks: 100) }
    }

    /// The notification comes before the window's views end their own resize,
    /// and a split view that animates its columns ends later still. After
    /// the last check, 2 to 3 s, the layout applies whatever the Lists report.
    /// Checks, not a time: a main thread blocked past a deadline would release
    /// before the Lists had their turn to end.
    private func release(checks: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) {
            let window = host.view?.window
            // This window is dragged, again or still (the end was another
            // window's): the end of that resize releases.
            if window?.inLiveResize == true { return }
            if checks > 0, let view = window?.contentView, Self.hasResizingList(view) {
                release(checks: checks - 1)
            } else {
                held = nil
            }
        }
    }

    private static func hasResizingList(_ view: NSView) -> Bool {
        (view as? NSTableView)?.inLiveResize ?? view.subviews.contains(where: hasResizingList)
    }

    /// Where the window is read from.
    private final class Host { weak var view: NSView? }

    private struct HostView: NSViewRepresentable {
        let host: Host

        func makeNSView(context: Context) -> NSView {
            let view = NSView()
            host.view = view
            return view
        }

        func updateNSView(_ view: NSView, context: Context) {}
    }
}

import AppKit
import SwiftUI

/// Brings the thread list back to its first row when `token` changes (a
/// click on the current folder, as Gmail web). Scrolls the list's own
/// NSScrollView: `ScrollViewProxy.scrollTo` on a long list lands short, at
/// the estimated height of rows not laid out yet (CI: 65% down). The view
/// draws nothing and takes no clicks; it finds the table whose scroll view's
/// centre lies inside it, as `SidebarSelectionBand` does.
/// Also reports the mouse going down on a row: a monitor that only looks and
/// passes the event on, because a gesture on the rows takes their clicks from
/// the List (`ThreadRow`).
struct ListScrollToTop: NSViewRepresentable {
    let token: Int
    /// The table row, the point's x in it, its width and the modifier keys.
    let onPress: (Int, Double, Double, NSEvent.ModifierFlags) -> Void

    func makeNSView(context: Context) -> ScrollerView {
        let view = ScrollerView()
        view.token = token
        view.onPress = onPress
        return view
    }

    func updateNSView(_ view: ScrollerView, context: Context) {
        view.onPress = onPress
        guard view.token != token else { return }
        view.token = token
        // After this update's layout, so the reloaded rows are in.
        DispatchQueue.main.async { [weak view] in view?.scrollToTop() }
    }

    final class ScrollerView: NSView {
        var token = 0
        var onPress: (Int, Double, Double, NSEvent.ModifierFlags) -> Void = { _, _, _, _ in }
        private var pressMonitor: Any?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let pressMonitor { NSEvent.removeMonitor(pressMonitor) }
            pressMonitor = window == nil ? nil : NSEvent.addLocalMonitorForEvents(matching: .leftMouseDown) {
                [weak self] event in
                MainActor.assumeIsolated { self?.press(event) }
                return event
            }
        }

        deinit { if let pressMonitor { NSEvent.removeMonitor(pressMonitor) } }

        private func press(_ event: NSEvent) {
            // Not through a pinned header, a sheet or a panel over the list.
            guard let window, event.window === window,
                  let table = configured?.window === window ? configured : findTable(),
                  let hit = window.contentView?.superview?.hitTest(event.locationInWindow),
                  hit.isDescendant(of: table) else { return }
            let point = table.convert(event.locationInWindow, from: nil)
            let row = table.row(at: point)
            guard row >= 0 else { return }
            let frame = table.rect(ofRow: row)
            onPress(row, point.x - frame.minX, frame.width, event.modifierFlags)
        }

        /// The table configured last: layout runs on every frame of a resize,
        /// so the tree is walked again only when it left the window.
        private weak var configured: NSTableView?

        /// Gmail has no type-to-select: a letter the shortcuts do not use
        /// does nothing, and never jumps to the sender starting with it.
        override func layout() {
            super.layout()
            if let configured, configured.window != nil, configured.window === window { return }
            guard let table = findTable() else { return }
            table.allowsTypeSelect = false
            configured = table
            // Rows not measured yet keep the estimate the table had when they
            // came in: take the new one when the rows change shape.
            rowHeight = table.observe(\.rowHeight, options: [.old, .new]) { [weak self] _, change in
                guard change.oldValue != change.newValue else { return }
                DispatchQueue.main.async { self?.applyRowHeight() }
            }
        }

        private var rowHeight: NSKeyValueObservation?

        private func applyRowHeight() {
            guard let configured else { return }
            NSAnimationContext.runAnimationGroup {
                $0.duration = 0
                configured.noteHeightOfRows(withIndexesChanged: IndexSet(0..<configured.numberOfRows))
            }
        }

        private func findTable() -> NSTableView? {
            guard let root = window?.contentView else { return nil }
            let mine = convert(bounds, to: nil)
            var found: NSTableView?
            func walk(_ view: NSView) {
                guard found == nil else { return }
                if let table = view as? NSTableView, let scroll = table.enclosingScrollView {
                    let frame = scroll.convert(scroll.bounds, to: nil)
                    if mine.contains(CGPoint(x: frame.midX, y: frame.midY)) { found = table }
                    return
                }
                view.subviews.forEach(walk)
            }
            walk(root)
            return found
        }

        func scrollToTop() {
            guard let scroll = findTable()?.enclosingScrollView else { return }
            let clip = scroll.contentView
            // The topmost origin the clip view allows, content insets included.
            let top = clip.constrainBoundsRect(NSRect(
                origin: NSPoint(x: clip.bounds.origin.x, y: -1_000_000),
                size: clip.bounds.size)).origin
            UITestBreadcrumbs.record("list scroll to top from y \(clip.bounds.origin.y) to \(top.y)")
            clip.scroll(to: top)
            scroll.reflectScrolledClipView(clip)
        }
    }
}

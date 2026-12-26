import AppKit
import SwiftUI

/// Brings the thread list back to its first row when `token` changes (a
/// click on the current folder, as Gmail web). Scrolls the list's own
/// NSScrollView: `ScrollViewProxy.scrollTo` on a long list lands short, at
/// the estimated height of rows not laid out yet (CI: 65% down). The view
/// draws nothing and takes no clicks; it finds the table whose scroll view's
/// centre lies inside it, as `SidebarSelectionBand` does.
struct ListScrollToTop: NSViewRepresentable {
    let token: Int

    func makeNSView(context: Context) -> ScrollerView {
        let view = ScrollerView()
        view.token = token
        return view
    }

    func updateNSView(_ view: ScrollerView, context: Context) {
        guard view.token != token else { return }
        view.token = token
        // After this update's layout, so the reloaded rows are in.
        DispatchQueue.main.async { [weak view] in view?.scrollToTop() }
    }

    final class ScrollerView: NSView {
        var token = 0

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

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

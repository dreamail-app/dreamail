import AppKit
import SwiftUI

/// Brings the thread list back to its first row when `token` changes (a
/// click on the current folder, as Gmail web). Scrolls the list's own
/// NSScrollView: `ScrollViewProxy.scrollTo` on a long list lands short, at
/// the estimated height of rows not laid out yet (CI: 65% down). The view
/// draws nothing and takes no clicks; it finds the table whose scroll view's
/// centre lies inside it, as `SidebarSelectionBand` does.
/// Also reports the mouse going down on a row, and up again: a monitor that
/// only looks and passes the event on, because a gesture on the rows takes
/// their clicks from the List (`ThreadRow`). And the pointer resting on a row:
/// one tracking area for the whole list, not one per row.
struct ListScrollToTop: NSViewRepresentable {
    let token: Int
    /// The table row under a press that can become a plain click. Returns
    /// whether the press opened it.
    let onPress: (RowPress) -> Bool
    /// The table row where the button went up, after a press that opened one.
    let onRelease: (Int) -> Void
    /// The table row the pointer has rested on, list and buttons still.
    let onRest: (Int) -> Void

    func makeNSView(context: Context) -> ScrollerView {
        let view = ScrollerView()
        view.token = token
        view.onPress = onPress
        view.onRelease = onRelease
        view.onRest = onRest
        return view
    }

    func updateNSView(_ view: ScrollerView, context: Context) {
        view.onPress = onPress
        view.onRelease = onRelease
        view.onRest = onRest
        guard view.token != token else { return }
        view.token = token
        // After this update's layout, so the reloaded rows are in.
        DispatchQueue.main.async { [weak view] in view?.scrollToTop() }
    }

    final class ScrollerView: NSView {
        var token = 0
        var onPress: (RowPress) -> Bool = { _ in false }
        var onRelease: (Int) -> Void = { _ in }
        var onRest: (Int) -> Void = { _ in }
        private var pressMonitor: Any?
        private var isPressed = false

        // MARK: Pointer at rest

        static let restDelay: TimeInterval = 0.08
        /// Replaced only by the test: a real click would change its result.
        var pressedButtons: () -> Int = { NSEvent.pressedMouseButtons }
        /// Where the pointer last moved, and the list's scroll offset then.
        private var lastMove: (point: NSPoint, offset: CGFloat?)?

        /// Runs on every move: only restarts the wait. Default run-loop mode,
        /// so nothing fires while a drag or a menu tracks the mouse.
        override func mouseMoved(with event: NSEvent) {
            cancelRest()
            lastMove = (event.locationInWindow, scrollOffset)
            perform(#selector(rested), with: nil, afterDelay: Self.restDelay)
        }

        override func mouseExited(with event: NSEvent) { cancelRest() }

        private func cancelRest() {
            NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(rested), object: nil)
        }

        private var scrollOffset: CGFloat? { table?.enclosingScrollView?.contentView.bounds.minY }

        /// Not for a button held down, nor for rows that moved under a still
        /// pointer: only the pointer's next move asks again.
        @objc private func rested() {
            guard let lastMove, lastMove.offset == scrollOffset, pressedButtons() == 0,
                  let row = row(at: lastMove.point) else { return }
            onRest(row)
        }

        // MARK: Press

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let pressMonitor { NSEvent.removeMonitor(pressMonitor) }
            if window == nil { cancelRest() }
            if trackingAreas.isEmpty {
                addTrackingArea(NSTrackingArea(
                    rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                    owner: self))
            }
            pressMonitor = window == nil ? nil : NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp]) {
                [weak self] event in
                MainActor.assumeIsolated {
                    if event.type == .leftMouseDown { self?.press(event) } else { self?.release(event) }
                }
                return event
            }
        }

        deinit { if let pressMonitor { NSEvent.removeMonitor(pressMonitor) } }

        /// Nothing for a click that selects several rows or opens a menu.
        func press(_ event: NSEvent) {
            isPressed = false
            guard event.modifierFlags.isDisjoint(with: [.command, .shift, .control]),
                  let window, event.window === window, let table, let row = row(at: event.locationInWindow),
                  let cell = table.view(atColumn: 0, row: row, makeIfNecessary: false) else { return }
            let point = table.convert(event.locationInWindow, from: nil)
            let content = cell.convert(cell.bounds, to: table)
            isPressed = onPress(RowPress(
                row: row,
                isPlain: !event.modifierFlags.contains(.option) && window.isKeyWindow && !table.rowActionsVisible,
                point: CGPoint(x: point.x - content.minX, y: point.y - content.minY), size: content.size))
        }

        /// Not called when a drag session takes the mouse: that press never
        /// counts as a click.
        func release(_ event: NSEvent) {
            guard isPressed else { return }
            isPressed = false
            guard event.window === window, let row = row(at: event.locationInWindow) else { return }
            onRelease(row)
        }

        private func row(at location: NSPoint) -> Int? {
            guard let window, let table else { return nil }
            let point = table.convert(location, from: nil)
            // Not through a pinned header or a panel over the list.
            guard table.visibleRect.contains(point),
                  let hit = window.contentView?.superview?.hitTest(location),
                  hit.isDescendant(of: table) else { return nil }
            let row = table.row(at: point)
            return row >= 0 ? row : nil
        }

        /// The table configured last: layout runs on every frame of a resize,
        /// so the tree is walked again only when it left the window.
        private weak var configured: NSTableView?
        private var table: NSTableView? {
            if let configured, configured.window === window { return configured }
            return findTable()
        }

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

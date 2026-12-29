import SwiftUI
import AppKit

/// Pasteboard type that marks a drag as a DreaMail recipient chip; its data
/// is the label of the field the chip comes from. Other apps only see the
/// plain-text address.
let recipientChipPasteboardType = NSPasteboard.PasteboardType("app.dreamail.recipient-chip")

/// True while one of our chips is being dragged. The drop target only takes
/// the mouse then (SwiftUI decides hits before the NSView does); the drag
/// source clears it when the session ends, however it ends.
@MainActor @Observable
final class ChipDragState {
    static let shared = ChipDragState()
    var active = false
}

/// Sits over a chip's address: a click (or a right click) opens the chip's
/// menu, a double click edits it, a drag of a few points starts a drag
/// session carrying the address (SwiftUI's `onDrag` never starts under a
/// mouse that a Button or the scroll view tracks).
struct ChipDragSource: NSViewRepresentable {
    let token: String
    let label: String
    let menu: () -> NSMenu
    let onDoubleClick: () -> Void

    func makeNSView(context: Context) -> SourceView { SourceView() }

    func updateNSView(_ view: SourceView, context: Context) {
        view.token = token
        view.label = label
        view.chipMenu = menu
        view.onDoubleClick = onDoubleClick
    }

    final class SourceView: NSView, NSDraggingSource {
        var token = ""
        var label = ""
        var chipMenu: () -> NSMenu = { NSMenu() }
        var onDoubleClick: () -> Void = {}
        private var downEvent: NSEvent?
        private var dragging = false
        /// The menu waits out the double-click interval: a second click edits.
        private var pendingMenu: DispatchWorkItem?
        /// While the menu waits, any key or click (elsewhere too) cancels it:
        /// a late menu must not take keys typed meanwhile.
        private var pendingMonitor: Any?

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseDown(with event: NSEvent) {
            cancelPendingMenu()
            downEvent = event
            dragging = false
        }

        override func rightMouseDown(with event: NSEvent) {
            cancelPendingMenu()
            showMenu()
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if window == nil { cancelPendingMenu() }
        }

        /// The chip whose menu waits, for monitors that may swallow an event
        /// before this one sees it (the field's chip-selection keys).
        private static weak var waiting: SourceView?

        static func cancelWaitingMenu() { waiting?.cancelPendingMenu() }

        private func cancelPendingMenu() {
            if Self.waiting === self { Self.waiting = nil }
            pendingMenu?.cancel()
            pendingMenu = nil
            if let pendingMonitor { NSEvent.removeMonitor(pendingMonitor) }
            pendingMonitor = nil
        }

        private func showMenu() {
            guard window != nil else { return }
            // Just under the chip.
            chipMenu().popUp(positioning: nil, at: NSPoint(x: 0, y: isFlipped ? bounds.maxY + 4 : -4), in: self)
        }

        override func mouseDragged(with event: NSEvent) {
            guard !dragging, let down = downEvent,
                  hypot(event.locationInWindow.x - down.locationInWindow.x,
                        event.locationInWindow.y - down.locationInWindow.y) > 4
            else { return }
            dragging = true
            let item = NSPasteboardItem()
            item.setString(token, forType: .string)
            item.setData(Data(label.utf8), forType: recipientChipPasteboardType)
            let dragItem = NSDraggingItem(pasteboardWriter: item)
            let text = NSAttributedString(string: LinkHoverLabel.displayAddress(token), attributes: [
                .font: NSFont.systemFont(ofSize: 12), .foregroundColor: NSColor.labelColor])
            let image = NSImage(size: text.size(), flipped: false) { _ in text.draw(at: .zero); return true }
            let origin = convert(down.locationInWindow, from: nil)
            dragItem.setDraggingFrame(NSRect(origin: origin, size: image.size), contents: image)
            MainActor.assumeIsolated { ChipDragState.shared.active = true }
            beginDraggingSession(with: [dragItem], event: down, source: self)
        }

        override func mouseUp(with event: NSEvent) {
            defer { downEvent = nil }
            guard !dragging, downEvent != nil else { return }
            if event.clickCount >= 2 { onDoubleClick(); return }
            cancelPendingMenu()
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.cancelPendingMenu()
                self.showMenu()
            }
            pendingMenu = work
            Self.waiting = self
            pendingMonitor = NSEvent.addLocalMonitorForEvents(
                matching: [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]
            ) { [weak self] event in
                self?.cancelPendingMenu()
                return event
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + NSEvent.doubleClickInterval, execute: work)
        }

        func draggingSession(_ session: NSDraggingSession,
                             sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
            .copy
        }

        func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint,
                             operation: NSDragOperation) {
            MainActor.assumeIsolated { ChipDragState.shared.active = false }
        }
    }
}

/// Covers a recipient field and takes only DreaMail chip drags (the caller
/// lets it hit only during one): a drop on the text field would arrive as
/// plain text, with no way to tell where the chip came from.
struct ChipDropTarget: NSViewRepresentable {
    @Binding var targeted: Bool
    /// (address, label of the field it came from)
    let onDrop: (String, String) -> Void

    func makeNSView(context: Context) -> TargetView {
        let view = TargetView()
        view.registerForDraggedTypes([recipientChipPasteboardType])
        return view
    }

    func updateNSView(_ view: TargetView, context: Context) {
        view.onTargeted = { targeted = $0 }
        view.onDrop = onDrop
    }

    final class TargetView: NSView {
        var onTargeted: (Bool) -> Void = { _ in }

        override func isAccessibilityElement() -> Bool { false }
        var onDrop: (String, String) -> Void = { _, _ in }

        override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
            onTargeted(true)
            return .copy
        }

        override func draggingExited(_ sender: NSDraggingInfo?) { onTargeted(false) }

        override func draggingEnded(_ sender: NSDraggingInfo) { onTargeted(false) }

        override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
            onTargeted(false)
            let board = sender.draggingPasteboard
            guard let item = board.pasteboardItems?.first,
                  let token = item.string(forType: .string),
                  let data = item.data(forType: recipientChipPasteboardType),
                  let from = String(data: data, encoding: .utf8)
            else { return false }
            onDrop(token, from)
            return true
        }
    }
}

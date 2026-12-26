import AppKit
import SwiftUI

/// Keeps the header of the message just clicked where it is on screen while
/// the conversation around it changes height.
///
/// The scroll view keeps its raw offset when content above the viewport
/// shrinks: opening a message closes the long one above it, and that offset
/// lands deep inside the message just opened. The hold corrects the clip view
/// in the same layout pass, so no frame in between is drawn. It ends on the
/// next click, key or scroll, which may move the pane on purpose, or after
/// `duration`. Adapted from MishMail's `ThreadScrollHold` (cd97e64, MIT).
@MainActor
final class MessageScrollHold {
    /// Long enough for a freshly mounted HTML body to report its height.
    private static let duration: TimeInterval = 1.5
    /// Two holds would undo each other's corrections without end.
    private static weak var active: MessageScrollHold?

    /// Invisible view behind the card, set by `Marker`.
    fileprivate(set) weak var marker: NSView?
    private var heldY: CGFloat?
    private var observers: [NSObjectProtocol] = []
    private var eventMonitor: Any?
    private var expiry: DispatchWorkItem?

    init(marker: NSView? = nil) { self.marker = marker }

    /// Call before the state change that moves the card.
    func hold() {
        Self.active?.release()
        guard let marker, let scroll = marker.enclosingScrollView,
              let document = scroll.documentView, let y = markerY else { return }
        Self.active = self
        // A header partly under the toolbar comes out just below it.
        heldY = max(y, scroll.contentInsets.top)

        // Any container between the card and the document can be the one that moves.
        var view: NSView? = marker
        while let current = view {
            current.postsFrameChangedNotifications = true
            observe(NSView.frameDidChangeNotification, of: current) { $0.correct() }
            view = current === document ? nil : current.superview
        }
        // SwiftUI can write its older offset back after it resizes the document.
        scroll.contentView.postsBoundsChangedNotifications = true
        observe(NSView.boundsDidChangeNotification, of: scroll.contentView) { $0.correct() }
        observe(NSScrollView.willStartLiveScrollNotification, of: scroll) { $0.release() }
        eventMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.scrollWheel, .keyDown, .leftMouseDown]) { [weak self] event in
                MainActor.assumeIsolated { self?.release() }
                return event
            }
        // Strong on purpose: a card removed meanwhile still gets its monitor removed.
        let expiry = DispatchWorkItem { MainActor.assumeIsolated { self.release() } }
        self.expiry = expiry
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.duration, execute: expiry)
    }

    func release() {
        heldY = nil
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        if let eventMonitor { NSEvent.removeMonitor(eventMonitor) }
        eventMonitor = nil
        expiry?.cancel()
        expiry = nil
    }

    private func observe(_ name: Notification.Name, of object: NSView,
                         _ action: @escaping @MainActor (MessageScrollHold) -> Void) {
        observers.append(NotificationCenter.default.addObserver(
            forName: name, object: object, queue: nil) { [weak self] _ in
                MainActor.assumeIsolated { if let self { action(self) } }
            })
    }

    /// The card's top edge, from the top of the viewport.
    private var markerY: CGFloat? {
        guard let marker, let scroll = marker.enclosingScrollView else { return nil }
        return marker.convert(marker.bounds, to: scroll.documentView).minY - scroll.contentView.bounds.minY
    }

    private func correct() {
        guard let heldY, let y = markerY, abs(y - heldY) > 0.5,
              let scroll = marker?.enclosingScrollView else { return }
        let clip = scroll.contentView
        var bounds = clip.bounds
        bounds.origin.y += y - heldY
        // As near as the content allows.
        let target = clip.constrainBoundsRect(bounds).origin
        guard abs(target.y - clip.bounds.origin.y) > 0.5 else { return }
        clip.scroll(to: target)
        scroll.reflectScrolledClipView(clip)
    }

    struct Marker: NSViewRepresentable {
        let hold: MessageScrollHold

        final class MarkerView: NSView {
            override var isFlipped: Bool { true }
            override func hitTest(_ point: NSPoint) -> NSView? { nil }
            override func isAccessibilityElement() -> Bool { false }
        }

        func makeNSView(context: Context) -> MarkerView {
            let view = MarkerView()
            hold.marker = view
            return view
        }

        func updateNSView(_ view: MarkerView, context: Context) { hold.marker = view }
    }
}

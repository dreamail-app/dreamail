import AppKit

/// NSScrollView that never yields to legacy scrollers.
///
/// AppKit resets `scrollerStyle` when `NSScroller.preferredScrollerStyle`
/// changes (mouse connect, System Settings). Legacy style steals ~15pt of
/// clip width the moment the body overflows — the Enter-key reflow jump.
/// Forcing overlay here (not just in makeNSView) closes the one-frame window
/// where a style flip could still reflow before the next updateNSView.
///
/// The scroller is on only from a scroll to the next edit. A new line makes
/// the text taller than the editor until SwiftUI resizes it, and an editor at
/// its height limit scrolls to the caret: AppKit showed the scroller for both,
/// on every Return. Adapted from MishMail (ddfb13b, MIT).
final class OverlayComposeScrollView: NSScrollView {
    override var scrollerStyle: NSScroller.Style {
        get { .overlay }
        set { super.scrollerStyle = .overlay }
    }

    /// Overriding `scrollWheel` turns responsive scrolling off; this override
    /// only turns the scroller on and forwards the event, so it is safe to keep.
    override class var isCompatibleWithResponsiveScrolling: Bool { true }

    override func scrollWheel(with event: NSEvent) {
        if !hasVerticalScroller { hasVerticalScroller = true }
        super.scrollWheel(with: event)
    }

    /// Call on every edit.
    func hideScrollerForTyping() {
        if hasVerticalScroller { hasVerticalScroller = false }
    }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        super.scrollerStyle = .overlay
        // Creates the scroller now and keeps it hidden: one created during a
        // mouse-wheel scroll was not shown for that scroll.
        hasVerticalScroller = true
        hasVerticalScroller = false
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        super.scrollerStyle = .overlay
    }
}

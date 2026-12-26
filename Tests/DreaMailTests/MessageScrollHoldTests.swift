import AppKit
import XCTest

@MainActor
final class MessageScrollHoldTests: XCTestCase {
    private final class Flipped: NSView { override var isFlipped: Bool { true } }

    /// A 2,000 pt message above the card, which sits 300 pt down the viewport.
    private func pane() -> (scroll: NSScrollView, card: NSView, hold: MessageScrollHold) {
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 300, height: 400))
        let document = Flipped(frame: NSRect(x: 0, y: 0, width: 300, height: 5_000))
        scroll.documentView = document
        let card = Flipped(frame: NSRect(x: 0, y: 2_000, width: 300, height: 70))
        document.addSubview(card)
        scroll.contentView.scroll(to: NSPoint(x: 0, y: 1_700))
        return (scroll, card, MessageScrollHold(marker: card))
    }

    private func y(_ card: NSView, in scroll: NSScrollView) -> CGFloat {
        card.frame.minY - scroll.contentView.bounds.minY
    }

    func testClickedCardStaysWhenTheLongMessageAboveCloses() {
        let (scroll, card, hold) = pane()
        hold.hold()
        card.setFrameOrigin(NSPoint(x: 0, y: 500))
        XCTAssertEqual(y(card, in: scroll), 300)
        // SwiftUI writes its older offset back.
        scroll.contentView.scroll(to: NSPoint(x: 0, y: 1_700))
        XCTAssertEqual(y(card, in: scroll), 300)

        hold.release()
        scroll.contentView.scroll(to: NSPoint(x: 0, y: 1_700))
        XCTAssertEqual(y(card, in: scroll), -1_200)
    }

    func testCardStopsAtTheStartOfTheConversation() {
        let (scroll, card, hold) = pane()
        hold.hold()
        card.setFrameOrigin(NSPoint(x: 0, y: 100))
        XCTAssertEqual(scroll.contentView.bounds.minY, 0)
    }

    func testANewHoldEndsTheOneBefore() {
        let (scroll, card, first) = pane()
        first.hold()
        let other = Flipped(frame: NSRect(x: 0, y: 2_100, width: 300, height: 70))
        scroll.documentView?.addSubview(other)
        let second = MessageScrollHold(marker: other)
        second.hold()
        card.setFrameOrigin(NSPoint(x: 0, y: 500))
        XCTAssertEqual(scroll.contentView.bounds.minY, 1_700)
        second.release()
    }
}

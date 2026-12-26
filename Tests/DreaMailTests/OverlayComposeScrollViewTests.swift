import AppKit
import XCTest

/// Adapted from MishMail (ddfb13b, MIT).
@MainActor
final class OverlayComposeScrollViewTests: XCTestCase {
    func testScrollerIsOnOnlyFromAScrollToTheNextEdit() throws {
        let scroll = OverlayComposeScrollView(frame: NSRect(x: 0, y: 0, width: 300, height: 100))
        let text = NSTextView(frame: NSRect(x: 0, y: 0, width: 300, height: 100))
        scroll.documentView = text
        text.string = String(repeating: "line\n", count: 40)
        XCTAssertFalse(scroll.hasVerticalScroller)
        XCTAssertNotNil(scroll.verticalScroller, "created during a wheel scroll, it is not shown for it")

        let width = scroll.contentView.bounds.width
        let wheel = try XCTUnwrap(CGEvent(scrollWheelEvent2Source: nil, units: .pixel,
                                          wheelCount: 1, wheel1: -20, wheel2: 0, wheel3: 0))
        scroll.scrollWheel(with: try XCTUnwrap(NSEvent(cgEvent: wheel)))
        XCTAssertTrue(scroll.hasVerticalScroller)
        // Overlay style: showing it never rewraps the text.
        XCTAssertEqual(scroll.contentView.bounds.width, width)

        scroll.hideScrollerForTyping()
        XCTAssertFalse(scroll.hasVerticalScroller)
    }
}

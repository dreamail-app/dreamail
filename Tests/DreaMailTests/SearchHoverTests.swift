import AppKit
import XCTest

final class SearchHoverTests: XCTestCase {
    func testOnlyPointerEventsMoveTheHighlight() {
        XCTAssertTrue(SearchHover.movesHighlight(.mouseMoved))
        XCTAssertTrue(SearchHover.movesHighlight(.mouseEntered))
        // Typing makes rows appear under a resting pointer: no highlight.
        XCTAssertFalse(SearchHover.movesHighlight(.keyDown))
        XCTAssertFalse(SearchHover.movesHighlight(nil))
    }
}

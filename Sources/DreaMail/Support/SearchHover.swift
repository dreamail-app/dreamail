import AppKit

/// Whether a hover may move the search panel's highlight. SwiftUI also
/// reports a hover when rows appear or move under a pointer that rests:
/// typing then put the highlight on a thread row and Return opened it
/// instead of searching. Gmail: only the arrow keys or a moving mouse
/// change the highlight, Enter otherwise searches what was typed.
enum SearchHover {
    static func movesHighlight(_ event: NSEvent.EventType?) -> Bool {
        switch event {
        case .mouseMoved, .mouseEntered, .leftMouseDragged, .scrollWheel: return true
        default: return false
        }
    }
}

import Foundation

/// The mouse going down on a conversation's row, and whether that already
/// opens it (DEC-341) or, as Gmail, the release does.
struct RowPress: Equatable {
    /// The table row under the pointer.
    let row: Int
    /// No modifier key, the window already in front (else the click may only
    /// activate it) and no swipe action showing.
    let isPlain: Bool
    /// The pointer from the top left of the row's content, and its size.
    let point: CGPoint
    let size: CGSize

    /// `besidePane`: the conversation shows beside the list. Where it takes
    /// the list's place, the row would leave from under the pointer.
    /// `movesRows`: selecting may take another row out of the list, and the
    /// release would open the one that comes under the pointer.
    func opens(besidePane: Bool, isSelected: Bool, isChecked: Bool, isDraft: Bool, movesRows: Bool,
               metrics: ThreadListMetrics) -> Bool {
        besidePane && isPlain && !isSelected && !isChecked && !isDraft && !movesRows && isOffButtons(metrics)
    }

    /// Clear of the columns where `ThreadRow` has its buttons, shown or not:
    /// SwiftUI does not say which one is under a point. The importance
    /// marker's column counts even when it is off. In doubt the release opens.
    private func isOffButtons(_ metrics: ThreadListMetrics) -> Bool {
        let wraps = size.height >= metrics.rowHeight(wraps: true)
        let gap = 8.0, circle = 16 * metrics.fontScale + gap, marker = 17 * metrics.fontScale + gap
        // Check box, star (on the right in a wrapped row) and marker.
        let leading = circle + (wraps ? 0 : circle) + marker
        // The hover actions, on the first line of a wrapped row; under them the star.
        let trailing = wraps && point.y > size.height / 2
            ? circle : ThreadRowActionLayout.actionsWidth(fontScale: metrics.fontScale) + gap
        return point.x > leading && point.x < size.width - trailing
    }
}

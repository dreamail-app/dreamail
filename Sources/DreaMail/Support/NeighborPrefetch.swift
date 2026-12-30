import AppKit

/// Pure helper for Phase 2 neighbor-thread prefetch.
enum NeighborPrefetch {
    /// Previous and next thread ids in `displayOrder` around `selected`.
    /// Either side may be nil at list ends or when selection is missing.
    static func neighbors(selected: String?, in order: [String]) -> (prev: String?, next: String?) {
        guard let selected, let idx = order.firstIndex(of: selected) else {
            return (nil, nil)
        }
        let prev = idx > 0 ? order[idx - 1] : nil
        let next = idx + 1 < order.count ? order[idx + 1] : nil
        return (prev, next)
    }

    /// Payloads to warm around `selected`, nearest first.
    ///
    /// The selected row itself leads when it is not the open conversation:
    /// a highlighted row (the auto-highlighted top row after launch, or a
    /// browse focus the reading pane has not opened yet) is the next thing
    /// ↩ or a click opens. Without it the first open after launch always
    /// missed and paid the repository round trip on a busy main actor.
    static func targets(selected: String?, openedId: String?,
                        in order: [String]) -> [String] {
        guard let selected else { return [] }
        let (prev, next) = neighbors(selected: selected, in: order)
        let own: String? = selected == openedId ? nil : selected
        return [own, prev, next].compactMap { $0 }
    }

    /// Selection intents that warm payloads without opening the detail
    /// (opening intents warm through `openDetail`).
    static func warmsOnSelection(_ intent: ThreadSelectionIntent) -> Bool {
        intent == .browse || intent == .quiet
    }

    /// The conversation under a table row: each section is a header row, then
    /// its rows (none when folded). Nil on a header or the list's footer.
    static func threadId(atTableRow row: Int, sections: [[String]]) -> String? {
        var row = row
        for ids in sections {
            row -= 1
            guard row >= 0 else { return nil }
            if row < ids.count { return ids[row] }
            row -= ids.count
        }
        return nil
    }

    /// Whether a press at `x` in a row `width` wide can become a plain click
    /// that opens it. Not with ⌘, ⇧ or ⌃, nor on the strips of the row's own
    /// buttons (check, star and marker; hover actions, or the narrow row's star).
    /// shortcut: the strips are the wide row's in every layout, so a press on
    /// the narrow row's first letters loads at release as before.
    static func warmsOnPress(modifiers: NSEvent.ModifierFlags, x: Double, width: Double,
                             fontScale: Double) -> Bool {
        guard modifiers.isDisjoint(with: [.command, .shift, .control]) else { return false }
        // The list's own margins are 8 and 9 pt; three buttons, 8 pt apart.
        let leading = 8 + (16 + 16 + 17) * fontScale + 3 * 8
        let trailing = 9 + ThreadRowActionLayout.actionsWidth(fontScale: fontScale)
        return x > leading && x < width - trailing
    }
}

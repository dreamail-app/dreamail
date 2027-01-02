import CoreGraphics
import Foundation

/// Pure layout contract for the compose footer (documented + unit-tested).
///
/// The footer is Gmail's: Send (with Send + archive in a reply) at the far
/// left, the tools and "⋮" More options in the middle, Discard at the far
/// right. The live SwiftUI structure in `ComposeView` enforces it with two
/// fixed ends (`.fixedSize()`, layoutPriority 1) around the tools
/// (`.frame(minWidth: 0).clipped()`, layoutPriority 0), whose last buttons
/// move into "⋮" when they do not fit (`toolsShown`, which the view calls).
/// The helpers about the two ends encode the contract for regression tests.
///
/// Contract: both ends always get their ideal width; the tools receive
/// only the remainder. Without that split the HStack's ideal width
/// overflowed and the card's clip cut Send (the screenshot bug).
/// The order itself is checked on the real footer (`ComposeFooterUITests`).
enum ComposeFooterLayout {
    /// The cell of each tool but Snippets.
    static let toolWidth: CGFloat = 24
    static let toolHeight: CGFloat = 22
    static let toolSpacing: CGFloat = 2
    /// A vertical `Divider`.
    static let hairlineWidth: CGFloat = 1

    /// What no frame of ours sets: Snippets, with its text, and "⋮".
    struct MeasuredWidths {
        let snippets: CGFloat
        let more: CGFloat
    }

    /// A hairline where character styles meet block markers.
    static func hasHairline(before index: Int, in items: [ComposeToolbarItem]) -> Bool {
        index > 0 && items[index].isFormat && items[index - 1].isFormat
            && items[index].isStructure != items[index - 1].isStructure
    }

    /// How many of `items`, from the first, fit in `width` with "⋮" after them.
    static func toolsShown(_ items: [ComposeToolbarItem], in width: CGFloat,
                           widths: MeasuredWidths) -> Int {
        var used = widths.more
        for (index, item) in items.enumerated() {
            used += (item == .snippets ? widths.snippets : toolWidth) + toolSpacing
            if hasHairline(before: index, in: items) { used += hairlineWidth + toolSpacing }
            if used > width { return index }
        }
        return items.count
    }

    /// Width left for the tools and "⋮" after the two ends (Send, Discard)
    /// claim their ideal size (`rightClusterWidth`: both ends). Never negative.
    static func leftToolsMaxWidth(cardInnerWidth: CGFloat,
                                  rightClusterWidth: CGFloat) -> CGFloat {
        max(0, cardInnerWidth - max(0, rightClusterWidth))
    }

    /// The ends stay fully on-screen whenever the card can fit them.
    static func rightClusterFits(cardInnerWidth: CGFloat,
                                 rightClusterWidth: CGFloat) -> Bool {
        guard rightClusterWidth > 0 else { return true }
        return cardInnerWidth + 0.5 >= rightClusterWidth
    }
}

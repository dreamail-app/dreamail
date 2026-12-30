import AppKit

/// Menu icons in the colour of their text, highlighted or not, as the
/// standard macOS menu (and DEC-021) has them.
///
/// The window root's `.tint` reaches the content of every SwiftUI menu, and
/// SwiftUI then hands AppKit each SF Symbol already painted in the tint: the
/// icon stayed blue on the blue highlight. No modifier at the root stops it
/// without also untinting the menu buttons, so every item is corrected as it
/// enters its menu, submenus included.
enum MenuIconTint {
    private static let boxWidth: CGFloat = 16
    private static var observers: [NSObjectProtocol] = []

    static func install() {
        guard observers.isEmpty else { return }
        observers = [NSMenu.didAddItemNotification, NSMenu.didChangeItemNotification].map {
            NotificationCenter.default.addObserver(forName: $0, object: nil, queue: nil) { note in
                guard let menu = note.object as? NSMenu,
                      let index = note.userInfo?["NSMenuItemIndex"] as? Int,
                      let item = menu.item(at: index),
                      let icon = item.image.flatMap(untinted) else { return }
                item.image = icon
            }
        }
    }

    /// The symbol's shape as a template, or nil for an image to leave alone:
    /// already a template, or not a symbol (label and account dots, app
    /// icons). Redrawn, as the tint is inside the symbol: `isTemplate` alone
    /// leaves it blue. AppKit has no public test for a symbol; if the class
    /// is ever renamed, icons keep the tint and `MenuIconTintTests` fails.
    static func untinted(_ image: NSImage) -> NSImage? {
        guard !image.isTemplate,
              image.representations.contains(where: { $0.className == "NSSymbolImageRep" }) else { return nil }
        // The size AppKit gives a menu's own symbols, in a box as wide for
        // every icon: the titles start in one column. A wider symbol shrinks.
        let symbol = image.withSymbolConfiguration(.init(scale: .small)) ?? image
        let size = symbol.size
        let scale = min(1, boxWidth / size.width)
        let shape = NSImage(size: NSSize(width: boxWidth, height: size.height), flipped: false) { rect in
            symbol.draw(in: rect.insetBy(dx: (rect.width - size.width * scale) / 2,
                                         dy: (rect.height - size.height * scale) / 2))
            NSColor.black.setFill()
            rect.fill(using: .sourceIn)
            return true
        }
        shape.isTemplate = true
        shape.accessibilityDescription = image.accessibilityDescription
        return shape
    }
}

import AppKit
import SwiftUI
import XCTest

/// A tinted window root must not paint the icons of its menus: a painted
/// icon stays blue on the blue highlight (`MenuIconTint`).
@MainActor
final class MenuIconTintTests: XCTestCase {

    func testTintedMenuKeepsUntintedSymbolsAndColouredDots() throws {
        MenuIconTint.install()
        let dot = AccountLabelColor.dotImage(hex: "#00ff00", accountId: "a")
        let root = Text("row").frame(width: 100, height: 40).contextMenu {
            Button {} label: { Label("Forward", systemImage: "paperclip").labelStyle(.titleAndIcon) }
            Menu {
                Button {} label: { Label("Inner", systemImage: "tag").labelStyle(.titleAndIcon) }
            } label: { Label("Move", systemImage: "folder").labelStyle(.titleAndIcon) }
            Button {} label: { Label { Text("Account") } icon: { Image(nsImage: dot) }.labelStyle(.titleAndIcon) }
        }
        .tint(.blue)

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 100, height: 40),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let host = NSHostingView(rootView: root)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let point = NSPoint(x: 50, y: 20)
        let click = try XCTUnwrap(NSEvent.mouseEvent(
            with: .rightMouseDown, location: point, modifierFlags: [], timestamp: 0,
            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        let menu = try XCTUnwrap(host.hitTest(point)?.menu(for: click))
        let submenu = try XCTUnwrap(menu.item(withTitle: "Move")?.submenu)

        for (title, menu) in [("Forward", menu), ("Move", menu), ("Inner", submenu)] {
            let image = try icon(title, in: menu)
            XCTAssertTrue(image.isTemplate, title)
            XCTAssertEqual(image.size.width, 16, "titles in one column: \(title)")
            // The tint can survive inside a template symbol: look at the ink.
            XCTAssertEqual(try ink(image).blueComponent, 0, accuracy: 0.02, title)
        }
        let account = try icon("Account", in: menu)
        XCTAssertFalse(account.isTemplate)
        XCTAssertGreaterThan(try ink(account).greenComponent, 0.9)
    }

    private func icon(_ title: String, in menu: NSMenu) throws -> NSImage {
        try XCTUnwrap(menu.item(withTitle: title)?.image, title)
    }

    /// The colour of the most opaque pixel.
    private func ink(_ image: NSImage) throws -> NSColor {
        let rep = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 32, pixelsHigh: 32, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: 32, height: 32))
        NSGraphicsContext.restoreGraphicsState()
        let pixels = (0..<32).flatMap { x in (0..<32).compactMap { rep.colorAt(x: x, y: $0) } }
        return try XCTUnwrap(pixels.max { $0.alphaComponent < $1.alphaComponent })
    }
}

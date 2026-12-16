import AppKit
import XCTest

/// ⌘V in the compose body, as Gmail: an image on the pasteboard (a
/// screenshot) becomes an attachment, and text still pastes as text.
/// Owner's bug of 2026-12-16: ⌘V of an image did nothing (the plain-text
/// body turned Paste off and beeped). Demo data.
final class ComposePasteUITests: XCTestCase {
    func testPasteAnImageThenText() {
        let app = XCUIApplication()
        app.launchEnvironment["DREAMAIL_DEMO"] = "1"
        app.launchEnvironment["DREAMAIL_UI_TEST"] = "1"
        app.launchEnvironment["DREAMAIL_DEMO_LABELS"] = "small"
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES",
                                "-accentColor", "",
                                "-NSQuitAlwaysKeepsWindows", "NO",
                                "-readingPaneHidden", "NO"]
        app.terminate()
        app.launch()
        addTeardownBlock { app.terminate() }
        XCTAssertTrue(app.windows.firstMatch.appears(timeout: 10))
        app.activate()

        XCTAssertTrue(app.descendants(matching: .any)
            .matching(identifier: "threadRow.you@example.com:t1").firstMatch.appears(timeout: 10))
        app.typeKey("c", modifierFlags: [])
        let byId = app.textViews.matching(identifier: "compose.body").firstMatch
        let body = byId.exists ? byId : app.textViews.firstMatch
        XCTAssertTrue(body.appears(timeout: 5))
        body.click()
        // ⌘V goes to the first responder: the body must be it before the
        // pasteboard is written, so nothing in between can replace it.
        XCTAssertTrue(UITestWait.until(5) {
            (body.value(forKey: "hasKeyboardFocus") as? Bool) ?? false
        }, "the body has the keyboard focus before the paste")

        let before = body.value as? String ?? ""
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setData(Self.png(), forType: .png)
        app.typeKey("v", modifierFlags: .command)
        XCTAssertTrue(app.buttons["Remove image.png"].appears(timeout: 5),
                      "the pasted image is an attachment")
        XCTAssertEqual(body.value as? String ?? "", before, "nothing pasted as text")

        pasteboard.clearContents()
        pasteboard.setString("Pasted line", forType: .string)
        app.typeKey("v", modifierFlags: .command)
        XCTAssertTrue(UITestWait.until(5) { (body.value as? String ?? "").contains("Pasted line") },
                      "text still pastes as text")
    }

    /// A small two-colour PNG, drawn here.
    private static func png() -> Data {
        let image = NSImage(size: NSSize(width: 64, height: 48), flipped: false) { rect in
            NSColor.systemTeal.setFill()
            rect.fill()
            NSColor.systemOrange.setFill()
            NSRect(x: 0, y: 0, width: rect.width, height: rect.height / 3).fill()
            return true
        }
        let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
        return rep.representation(using: .png, properties: [:])!
    }
}

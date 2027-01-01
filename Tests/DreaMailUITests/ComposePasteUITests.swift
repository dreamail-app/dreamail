import AppKit
import XCTest

/// ⌘V in the compose body, as Gmail: an image on the pasteboard (a
/// screenshot) goes in the body at the caret (DEC-276), not in the
/// attachment list; Delete takes it out and ⌘Z brings it back; text still
/// pastes as text. Owner's bug of 2026-12-16: ⌘V of an image did nothing
/// (the plain-text body turned Paste off and beeped). Demo data.
final class ComposePasteUITests: XCTestCase {
    func testPasteAnImageInlineThenText() {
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
        // The image is the body's attachment character, where the caret was.
        let image = "\u{FFFC}"
        XCTAssertTrue(UITestWait.until(5) {
            let value = body.value as? String ?? ""
            return value.contains(image) && value.replacingOccurrences(of: image, with: "") == before
        }, "the pasted image is in the body: \(String(describing: body.value))")
        XCTAssertFalse(app.buttons["Remove image.png"].exists, "the pasted image is not an attachment")
        XCTAssertFalse(app.descendants(matching: .any)["compose.attachments"].exists,
                       "the attachment list stays empty")

        app.typeKey(XCUIKeyboardKey.delete, modifierFlags: [])
        XCTAssertTrue(UITestWait.until(5) { (body.value as? String ?? "") == before },
                      "Delete takes the image out")
        app.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(UITestWait.until(5) { (body.value as? String ?? "").contains(image) },
                      "⌘Z brings it back: \(String(describing: body.value))")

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

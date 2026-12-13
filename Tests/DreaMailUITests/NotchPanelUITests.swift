import AppKit
import XCTest

/// DEC-218: with the notch style, new mail shows as a pill at the top of the
/// notched display. The CI screen has no notch, so the test simulates one
/// (`DREAMAIL_UI_TEST_NOTCH_SCREEN=1`) and the demo inbox shows t1's pill
/// (`DREAMAIL_DEMO_NOTCH=t1`). The demo account has generic notifications
/// unless `:detailed` turns its "Show sender and subject" on.
final class NotchPanelUITests: XCTestCase {
    private func launch(notch: String, code: String? = nil,
                        arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        if let code { app.launchEnvironment["DREAMAIL_DEMO_NOTCH_CODE"] = code }
        app.launchArguments += arguments
        app.launchEnvironment["DREAMAIL_DEMO"] = "1"
        app.launchEnvironment["DREAMAIL_UI_TEST"] = "1"
        app.launchEnvironment["DREAMAIL_DEMO_LABELS"] = "small"
        app.launchEnvironment["DREAMAIL_UI_TEST_NOTCH_SCREEN"] = "1"
        app.launchEnvironment["DREAMAIL_DEMO_NOTCH"] = notch
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES",
                                "-NSQuitAlwaysKeepsWindows", "NO",
                                "-notificationStyle", "notch"]
        app.terminate()
        app.launch()
        addTeardownBlock { app.terminate() }
        XCTAssertTrue(app.windows.firstMatch.appears(timeout: 10))
        return app
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    func testPillShowsGenericTextAndArchivesThroughTheStore() {
        let app = launch(notch: "t1")
        let t1 = app.descendants(matching: .any)
            .matching(identifier: "threadRow.you@example.com:t1").firstMatch
        XCTAssertTrue(t1.appears(timeout: 10), "demo inbox should load")

        let open = app.descendants(matching: .any).matching(identifier: "notch.pill.open").firstMatch
        XCTAssertTrue(open.appears(timeout: 10), "the pill shows")
        XCTAssertTrue(open.label.hasPrefix("New mail"), "generic text: \(open.label)")
        XCTAssertFalse(open.label.contains("Dana"), "no sender for a generic account")
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "notch.reply")
            .firstMatch.exists, "no Reply for a generic account")

        let archive = app.descendants(matching: .any).matching(identifier: "notch.archive").firstMatch
        XCTAssertTrue(archive.exists)
        archive.click()
        XCTAssertTrue(UITestWait.until(10) { !t1.exists }, "Archive leaves the Inbox")
        XCTAssertTrue(UITestWait.until(5) { !open.exists }, "the pill closes")
    }

    /// With sender and subject on, the pill names the sender and has a reply
    /// field; Esc in the field closes the pill.
    func testDetailedPillHasReplyAndEscClosesIt() {
        let app = launch(notch: "t1:detailed")
        let open = element(app, "notch.pill.open")
        XCTAssertTrue(open.appears(timeout: 10), "the pill shows")
        XCTAssertTrue(open.label.hasPrefix("Dana Okafor"), "sender shown: \(open.label)")
        let reply = element(app, "notch.reply")
        XCTAssertTrue(reply.exists, "Reply for an account that shows sender and subject")
        reply.click()
        reply.typeText("Thanks")
        XCTAssertTrue(UITestWait.until(3) { (reply.value as? String) == "Thanks" },
                      "typing reaches the field: \(String(describing: reply.value))")
        reply.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(UITestWait.until(5) { !open.exists }, "Esc closes the pill")
    }

    /// DEC-222 (#455): with "Copy sign-in codes as they arrive" on, a new
    /// mail's code is on the clipboard, marked concealed and transient, and
    /// the pill says "Code copied"; off (the default), nothing is copied.
    func testCopySignInCodesAsTheyArrive() {
        let board = NSPasteboard.general
        let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
        let transient = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
        board.clearContents()
        board.setString("before", forType: .string)

        var app = launch(notch: "t1", code: "Your sign-in code is 482193",
                         arguments: ["-autoCopyCodes", "NO"])
        var copy = element(app, "notch.copyCode")
        XCTAssertTrue(copy.appears(timeout: 10), "the pill offers the code")
        XCTAssertTrue(copy.label.hasPrefix("Copy code"), "off: \(copy.label)")
        XCTAssertEqual(board.string(forType: .string), "before", "off: nothing is copied")
        app.terminate()

        app = launch(notch: "t1", code: "Your sign-in code is 482193",
                     arguments: ["-autoCopyCodes", "YES"])
        copy = element(app, "notch.copyCode")
        XCTAssertTrue(copy.appears(timeout: 10), "the pill shows")
        XCTAssertTrue(copy.label.hasPrefix("Code copied"), "the pill says so: \(copy.label)")
        XCTAssertTrue(UITestWait.until(5) { board.string(forType: .string) == "482193" },
                      "exactly the code: \(String(describing: board.string(forType: .string)))")
        let types = board.types ?? []
        XCTAssertTrue(types.contains(concealed) && types.contains(transient),
                      "marked for clipboard managers: \(types)")
    }
}

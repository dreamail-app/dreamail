import XCTest

/// DEC-218: with the notch style, new mail shows as a pill at the top of the
/// notched display. The CI screen has no notch, so the test simulates one
/// (`DREAMAIL_UI_TEST_NOTCH_SCREEN=1`) and the demo inbox shows t1's pill
/// (`DREAMAIL_DEMO_NOTCH=t1`). The demo account has generic notifications
/// unless `:detailed` turns its "Show sender and subject" on.
final class NotchPanelUITests: XCTestCase {
    private func launch(notch: String) -> XCUIApplication {
        let app = XCUIApplication()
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
}

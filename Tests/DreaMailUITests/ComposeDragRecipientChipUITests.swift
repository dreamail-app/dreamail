import XCTest

/// Gmail: a recipient chip dragged from one field to another moves there.
/// Demo data.
final class ComposeDragRecipientChipUITests: XCTestCase {
    private func openComposeWithChip() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["DREAMAIL_DEMO"] = "1"
        app.launchEnvironment["DREAMAIL_UI_TEST"] = "1"
        app.launchEnvironment["DREAMAIL_DEMO_LABELS"] = "small"
        app.launchEnvironment["DREAMAIL_UI_TEST_WINDOW_WIDTH"] = "1024"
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
        let to = app.textFields.matching(identifier: "addressField.To").firstMatch
        XCTAssertTrue(to.appears(timeout: 5))
        to.click()
        to.typeText("ada@example.com,")
        XCTAssertTrue(element(app, "addressChip.To.ada@example.com").appears(timeout: 5))
        return app
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    func testClickingAChipStillEditsIt() {
        let app = openComposeWithChip()
        element(app, "addressChip.To.ada@example.com").click()
        XCTAssertTrue(UITestWait.until {
            !self.element(app, "addressChip.To.ada@example.com").exists
        }, "the chip opens for editing")
        let to = app.textFields.matching(identifier: "addressField.To").firstMatch
        XCTAssertEqual(to.value as? String, "ada@example.com")
    }

    func testDragChipFromToToCcMovesIt() {
        let app = openComposeWithChip()
        let chip = element(app, "addressChip.To.ada@example.com")
        XCTAssertTrue(chip.appears(timeout: 5))
        app.buttons["Cc"].firstMatch.click()
        let ccField = app.textFields.matching(identifier: "addressField.Cc").firstMatch
        XCTAssertTrue(ccField.appears(timeout: 5))

        chip.click(forDuration: 0.5, thenDragTo: ccField, withVelocity: .slow, thenHoldForDuration: 0.5)

        XCTAssertTrue(element(app, "addressChip.Cc.ada@example.com").appears(timeout: 5),
                      "the chip lands in Cc")
        XCTAssertTrue(UITestWait.until { !self.element(app, "addressChip.To.ada@example.com").exists },
                      "and leaves To")
    }
}

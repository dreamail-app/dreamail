import XCTest

/// Gmail: a recipient chip dragged from one field to another moves there.
/// Demo data.
final class ComposeDragRecipientChipUITests: XCTestCase {
    func testDragChipFromToToCcMovesIt() {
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
        func element(_ id: String) -> XCUIElement {
            app.descendants(matching: .any).matching(identifier: id).firstMatch
        }
        let chip = element("addressChip.To.ada@example.com")
        XCTAssertTrue(chip.appears(timeout: 5))
        app.buttons["Cc"].firstMatch.click()
        let ccField = app.textFields.matching(identifier: "addressField.Cc").firstMatch
        XCTAssertTrue(ccField.appears(timeout: 5))

        chip.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5))
            .press(forDuration: 1, thenDragTo: ccField.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)), withVelocity: .slow, thenHoldForDuration: 1)

        XCTAssertTrue(element("addressChip.Cc.ada@example.com").appears(timeout: 5),
                      "the chip lands in Cc")
        XCTAssertFalse(element("addressChip.To.ada@example.com").exists,
                       "and leaves To")
    }
}

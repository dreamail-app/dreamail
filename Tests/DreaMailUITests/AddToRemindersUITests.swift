import XCTest

/// Add to Reminders (DEC-224): the toolbar button and ⇧T show the toast, and
/// its Undo takes it away. The demo inbox keeps reminders in memory, so the
/// test never asks for access to Reminders nor touches real ones.
final class AddToRemindersUITests: XCTestCase {
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["DREAMAIL_DEMO"] = "1"
        app.launchEnvironment["DREAMAIL_UI_TEST"] = "1"
        app.launchEnvironment["DREAMAIL_DEMO_LABELS"] = "small"
        app.launchEnvironment["DREAMAIL_UI_TEST_WINDOW_WIDTH"] = "1024"
        // XCUITest takes seconds between steps; this test is about Undo.
        app.launchEnvironment["DREAMAIL_UNDO_TOAST_SECONDS"] = "30"
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES",
                                "-NSQuitAlwaysKeepsWindows", "NO",
                                "-threadOpenStyle", "readingPane"]
        app.terminate()
        app.launch()
        addTeardownBlock { app.terminate() }
        XCTAssertTrue(app.windows.firstMatch.appears(timeout: 10))
        app.activate()
        return app
    }

    private func toast(_ app: XCUIApplication) -> XCUIElement {
        app.staticTexts["Added to Reminders"]
    }

    private func undo(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "undoToast.undo").firstMatch
    }

    func testToolbarButtonAndShiftTAddWithUndo() {
        let app = launch()
        let row = app.descendants(matching: .any)
            .matching(identifier: "threadRow.you@example.com:t1").firstMatch
        XCTAssertTrue(row.appears(timeout: 10), "demo inbox should load")
        row.click()

        XCTContext.runActivity(named: "Toolbar button, then Undo") { _ in
            let button = app.toolbars.buttons.matching(identifier: "toolbar.addToReminders").firstMatch
            XCTAssertTrue(button.appears(timeout: 10), "the toolbar's Add to Reminders button")
            XCTAssertEqual(button.label, "Add to Reminders")
            button.click()
            XCTAssertTrue(toast(app).appears(timeout: 5), "the toast says Added to Reminders")
            XCTAssertTrue(undo(app).staysInPlace(), "the toast has settled")
            undo(app).click()
            XCTAssertTrue(toast(app).waitForNonExistence(timeout: 5), "Undo takes the toast away")
        }

        XCTContext.runActivity(named: "⇧T") { _ in
            app.typeKey("t", modifierFlags: .shift)
            XCTAssertTrue(toast(app).appears(timeout: 5), "⇧T adds the conversation too")
        }
    }
}

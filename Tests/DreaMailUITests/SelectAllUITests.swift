import XCTest

/// The select-all box at the left of the list's top bar (Gmail's): a click
/// checks every loaded row, a second click clears the selection.
final class SelectAllUITests: XCTestCase {
    func testSelectAllThenNone() {
        let app = XCUIApplication()
        app.launchEnvironment["DREAMAIL_DEMO"] = "1"
        app.launchEnvironment["DREAMAIL_UI_TEST"] = "1"
        app.launchEnvironment["DREAMAIL_UI_TEST_WINDOW_WIDTH"] = "1024"
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES",
                                "-NSQuitAlwaysKeepsWindows", "NO",
                                "-threadOpenStyle", "readingPane"]
        app.terminate()
        app.launch()
        addTeardownBlock { app.terminate() }
        XCTAssertTrue(app.windows.firstMatch.appears(timeout: 10))
        app.activate()

        let box = app.descendants(matching: .button).matching(identifier: "list.selectAll").firstMatch
        XCTAssertTrue(box.appears(timeout: 10), "select-all box above the list")
        let count = app.descendants(matching: .staticText).matching(identifier: "selectionBar.count").firstMatch
        XCTAssertFalse(count.exists, "nothing selected at first")

        box.click()
        XCTAssertTrue(count.appears(timeout: 5), "select all checks the loaded rows")
        XCTAssertTrue(UITestWait.until { (box.value as? String) == "All selected" })

        box.click()
        XCTAssertTrue(UITestWait.until { !count.exists }, "a second click clears the selection")
        XCTAssertTrue(UITestWait.until { (box.value as? String) == "None selected" })
    }
}

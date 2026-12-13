import XCTest

/// #456, DEC-223: the optional menu bar icon. Off by default; on, its menu
/// lists the unread demo conversations (generic, as the demo account's
/// notifications are) and Copy code for the sign-in code that
/// `DREAMAIL_DEMO_MENU_BAR_CODE=1` delivers into t2. macOS draws status
/// items and their menus outside the app, where XCUITest cannot reach, so
/// that hook shows the same menu content (`MenuBarMenu`) in a panel.
final class MenuBarExtraUITests: XCTestCase {
    private func launch(menuBar: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["DREAMAIL_DEMO"] = "1"
        app.launchEnvironment["DREAMAIL_UI_TEST"] = "1"
        app.launchEnvironment["DREAMAIL_DEMO_LABELS"] = "small"
        app.launchEnvironment["DREAMAIL_DEMO_MENU_BAR_CODE"] = "1"
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES",
                                "-NSQuitAlwaysKeepsWindows", "NO"]
        if menuBar { app.launchArguments += ["-showMenuBarExtra", "YES"] }
        app.terminate()
        app.launch()
        addTeardownBlock { app.terminate() }
        XCTAssertTrue(app.windows.firstMatch.appears(timeout: 10))
        return app
    }

    /// The app menu offers Check for Updates… (macOS convention).
    func testAppMenuHasCheckForUpdates() {
        let app = launch(menuBar: false)
        app.menuBars.menuBarItems.element(boundBy: 1).click() // 0 is the Apple menu
        XCTAssertTrue(app.menuBars.menuItems["Check for Updates…"].waitForExistence(timeout: 5))
        app.typeKey(.escape, modifierFlags: [])
    }

    func testOffByDefault() {
        let app = launch(menuBar: false)
        XCTAssertTrue(app.descendants(matching: .any)
            .matching(identifier: "threadRow.you@example.com:t1").firstMatch.appears(timeout: 10))
        XCTAssertFalse(app.buttons["Copy code"].waitForExistence(timeout: 12),
                       "no menu bar content unless turned on")
    }

    func testMenuListsUnreadMailAndCopyCode() {
        let app = launch(menuBar: true)
        XCTAssertTrue(app.buttons["Copy code"].waitForExistence(timeout: 15),
                      "Copy code is offered for the demo code")
        let generic = app.buttons.matching(
            NSPredicate(format: "label == %@", "New mail — you@example.com"))
        XCTAssertGreaterThanOrEqual(generic.count, 2, "unread demo conversations listed")
        XCTAssertLessThanOrEqual(generic.count, 5)
        XCTAssertFalse(app.buttons["Copy code 482913"].exists,
                       "a generic account does not show the digits")
        XCTAssertFalse(app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Dana"))
            .firstMatch.exists, "no sender for a generic account")
        XCTAssertTrue(app.buttons["Check for Mail"].exists)
        XCTAssertTrue(app.buttons["Quit DreaMail"].exists)

        // Open DreaMail brings the mail window forward and adds no second one.
        let windows = app.windows.count
        app.buttons["Open DreaMail"].click()
        XCTAssertTrue(app.windows.matching(identifier: "main-AppWindow-1").firstMatch.exists)
        XCTAssertFalse(UITestWait.until(3) { app.windows.count != windows },
                       "no new window: \(app.windows.count)")
    }
}

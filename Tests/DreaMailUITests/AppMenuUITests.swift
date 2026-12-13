import XCTest

/// The DreaMail (app) menu.
final class AppMenuUITests: XCTestCase {
    /// Check for Updates… sits in the app menu, after About (macOS convention).
    func testAppMenuHasCheckForUpdates() {
        let app = XCUIApplication()
        app.launchEnvironment["DREAMAIL_DEMO"] = "1"
        app.launchEnvironment["DREAMAIL_UI_TEST"] = "1"
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES",
                                "-NSQuitAlwaysKeepsWindows", "NO"]
        app.terminate()
        app.launch()
        addTeardownBlock { app.terminate() }
        XCTAssertTrue(app.windows.firstMatch.appears(timeout: 10))
        app.menuBars.menuBarItems.element(boundBy: 1).click() // 0 is the Apple menu
        XCTAssertTrue(app.menuBars.menuItems["Check for Updates…"].waitForExistence(timeout: 5))
        app.typeKey(.escape, modifierFlags: [])
    }
}

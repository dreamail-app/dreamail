import XCTest

/// The account mark on the rows of "All accounts" (#696): the account's dot
/// and name, in VoiceOver too, only where the list mixes accounts, with no
/// change of the row's height, and following a rename at once. Demo inbox
/// with a second account that has mail (`DREAMAIL_DEMO_SECOND_ACCOUNT=mail`).
final class AccountRowMarkUITests: XCTestCase {
    private let you = "you@example.com", zoe = "zoe@example.com"

    private func launch(narrow: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["DREAMAIL_DEMO"] = "1"
        app.launchEnvironment["DREAMAIL_UI_TEST"] = "1"
        app.launchEnvironment["DREAMAIL_DEMO_SECOND_ACCOUNT"] = "mail"
        app.launchEnvironment["DREAMAIL_DEMO_LABELS"] = "small"
        // Exposes the row's parts to the accessibility tree.
        app.launchEnvironment["DREAMAIL_UI_ROW_BUTTONS"] = "1"
        if narrow { app.launchEnvironment["DREAMAIL_THREE_PANE_MIN_WIDTH"] = "900" }
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES",
                                "-NSQuitAlwaysKeepsWindows", "NO",
                                "-showUnifiedInbox", "YES",
                                "-threadOpenStyle", "readingPane",
                                "-readingPaneHidden", narrow ? "NO" : "YES",
                                "-groupBy", "date",
                                // At 1 the middle column is under the three-line threshold.
                                "-fontScale", "1"]
        app.terminate()
        app.launch()
        addTeardownBlock { app.terminate() }
        XCTAssertTrue(app.windows.firstMatch.appears(timeout: 10))
        app.activate()
        return app
    }

    private func element(_ root: XCUIElement, _ id: String) -> XCUIElement {
        root.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func assertMarkOnlyInAllAccounts(_ app: XCUIApplication,
                                             file: StaticString = #filePath, line: UInt = #line) {
        let mine = element(app, "threadRow.\(you):t3"), hers = element(app, "threadRow.\(zoe):t3")
        XCTAssertTrue(mine.appears(timeout: 10), "demo inbox should load", file: file, line: line)
        XCTAssertTrue(hers.appears(timeout: 5), "the second account's mail too", file: file, line: line)
        XCTAssertTrue(mine.label.contains("Account Personal"), mine.label, file: file, line: line)
        XCTAssertTrue(hers.label.contains("Account Zoe"), hers.label, file: file, line: line)
        XCTAssertTrue(element(mine, "rowAccount").exists, file: file, line: line)
        XCTAssertTrue(element(hers, "rowAccount").exists, file: file, line: line)
        let height = mine.frame.height

        element(app, "accountRail.account.\(you)").click()
        XCTAssertTrue(UITestWait.until { !hers.exists && mine.exists && !mine.label.contains("Account") },
                      "one account: no mark", file: file, line: line)
        XCTAssertFalse(element(mine, "rowAccount").exists, file: file, line: line)
        XCTAssertEqual(mine.frame.height, height, accuracy: 0.5, "the mark does not change the row's height",
                       file: file, line: line)
        element(app, "accountRail.all").click()
        XCTAssertTrue(UITestWait.until { hers.exists && mine.label.contains("Account Personal") },
                      "the mark is back", file: file, line: line)
    }

    func testWideListMarksRowsOnlyInAllAccounts() {
        let app = launch(narrow: false)
        assertMarkOnlyInAllAccounts(app)
        let named = element(element(app, "threadRow.\(zoe):t3"), "rowAccount")
        let dotOnly = element(element(app, "threadRow.\(zoe):t6"), "rowAccount")
        XCTAssertTrue(dotOnly.appears(timeout: 5))
        XCTAssertGreaterThan(named.frame.width, 20, "dot and name")
        XCTAssertLessThan(dotOnly.frame.width, 12, "a long sender leaves the dot alone")
    }

    func testNarrowListMarksRowsAndFollowsARename() {
        let app = launch(narrow: true)
        assertMarkOnlyInAllAccounts(app)

        element(app, "accountRail.account.\(you)").rightClick()
        let settings = app.menuItems["Account Settings…"]
        XCTAssertTrue(settings.appears(timeout: 5))
        settings.click()
        let label = element(app, "accountLabel.\(you)")
        XCTAssertTrue(label.appears(timeout: 5))
        label.click()
        XCTAssertTrue(UITestWait.until { (label.value(forKey: "hasKeyboardFocus") as? Bool) ?? false })
        label.typeKey("a", modifierFlags: .command)
        label.typeText("Studio\r")
        let mine = element(app, "threadRow.\(you):t3")
        XCTAssertTrue(UITestWait.until { mine.label.contains("Account Studio") }, "renamed at once: \(mine.label)")
    }
}

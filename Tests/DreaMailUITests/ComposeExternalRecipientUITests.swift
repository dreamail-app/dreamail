import XCTest

/// Gmail's external-recipient warning in a Workspace account: a fake one in
/// the demo inbox (`DREAMAIL_DEMO_WORKSPACE`, domain example.com). Personal
/// accounts show nothing.
final class ComposeExternalRecipientUITests: XCTestCase {
    private func openCompose(workspace: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["DREAMAIL_DEMO"] = "1"
        app.launchEnvironment["DREAMAIL_UI_TEST"] = "1"
        app.launchEnvironment["DREAMAIL_DEMO_LABELS"] = "small"
        app.launchEnvironment["DREAMAIL_UI_TEST_WINDOW_WIDTH"] = "1024"
        if workspace { app.launchEnvironment["DREAMAIL_DEMO_WORKSPACE"] = "1" }
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES",
                                "-accentColor", "",
                                "-NSQuitAlwaysKeepsWindows", "NO",
                                "-readingPaneHidden", "NO"]
        app.terminate()
        app.launch()
        addTeardownBlock { app.terminate() }
        XCTAssertTrue(app.windows.firstMatch.appears(timeout: 10))
        app.activate()
        XCTAssertTrue(element(app, "threadRow.you@example.com:t1").appears(timeout: 10))
        app.typeKey("c", modifierFlags: [])
        let to = app.textFields.matching(identifier: "addressField.To").firstMatch
        XCTAssertTrue(to.appears(timeout: 5))
        to.click()
        return app
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    func testWorkspaceWarnsAboutExternalRecipientsOnly() {
        let app = openCompose(workspace: true)
        let to = app.textFields.matching(identifier: "addressField.To").firstMatch
        to.typeText("colleague@Example.com,")
        XCTAssertTrue(element(app, "addressChip.To.colleague@Example.com").appears(timeout: 5))
        XCTAssertFalse(element(app, "externalRecipientsBanner").exists, "internal: no banner")

        to.typeText("ada@example.org,")
        XCTAssertTrue(element(app, "externalRecipientsBanner").appears(timeout: 5))
        XCTAssertEqual(element(app, "externalRecipientsBanner").label,
                       "ada@example.org is outside your organization")

        to.typeText("bo@example.net,")
        XCTAssertTrue(UITestWait.until {
            self.element(app, "externalRecipientsBanner").label
                == "2 recipients are outside your organization"
        })
    }

    func testPersonalAccountShowsNoWarning() {
        let app = openCompose(workspace: false)
        let to = app.textFields.matching(identifier: "addressField.To").firstMatch
        to.typeText("ada@example.org,")
        XCTAssertTrue(element(app, "addressChip.To.ada@example.org").appears(timeout: 5))
        XCTAssertFalse(element(app, "externalRecipientsBanner").exists)
    }
}

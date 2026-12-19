import XCTest

/// The compose card and the Contacts panel belong to the account context
/// they were opened in (DEC-288): switching account hides them, switching
/// back shows them as they were, typed text included; "All accounts" has
/// its own. Demo inbox with a second, empty account.
final class AccountContextPanelsUITests: XCTestCase {
    private let first = "accountRail.account.you@example.com"
    private let second = "accountRail.account.zoe@example.com"

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["DREAMAIL_DEMO"] = "1"
        app.launchEnvironment["DREAMAIL_UI_TEST"] = "1"
        app.launchEnvironment["DREAMAIL_DEMO_SECOND_ACCOUNT"] = "1"
        app.launchEnvironment["DREAMAIL_DEMO_LABELS"] = "small"
        // CI's window: beside an expanded compose the panel is its bar.
        app.launchEnvironment["DREAMAIL_UI_TEST_WINDOW_WIDTH"] = "1024"
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES",
                                "-NSQuitAlwaysKeepsWindows", "NO",
                                "-threadOpenStyle", "readingPane",
                                "-readingPaneHidden", "NO",
                                "-sidebarHidden", "NO",
                                "-showUnifiedInbox", "YES"]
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

    /// The Contacts panel, open as the card or as its collapsed bar (the
    /// bar when an expanded compose leaves it no room).
    private func contactsPanel(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier IN {'contactsPanel', 'contactsPanel.bar'}")).firstMatch
    }

    private func composeCard(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier IN {'composeCard', 'composeInline'}")).firstMatch
    }

    /// As ComposePasteUITests: the identifier does not always reach the text view.
    private func bodyEditor(_ app: XCUIApplication) -> XCUIElement {
        let byId = app.textViews.matching(identifier: "compose.body").firstMatch
        return byId.exists ? byId : app.textViews.firstMatch
    }

    private func attachScreenshot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Opens compose with `c` and types `text` in its body.
    private func compose(_ app: XCUIApplication, typing text: String) {
        app.typeKey("c", modifierFlags: [])
        XCTAssertTrue(composeCard(app).appears(timeout: 5), "compose opened")
        let body = bodyEditor(app)
        XCTAssertTrue(body.appears(timeout: 5))
        body.click()
        body.typeText(text)
        XCTAssertTrue(UITestWait.until(5) { (body.value as? String ?? "").contains(text) })
    }

    private func bodyShows(_ app: XCUIApplication, _ text: String) -> Bool {
        UITestWait.until(5) {
            self.composeCard(app).exists && (self.bodyEditor(app).value as? String ?? "").contains(text)
        }
    }

    func testComposeAndContactsStayWithTheirAccount() {
        let app = launch()
        let a = element(app, first), b = element(app, second), all = element(app, "accountRail.all")
        XCTAssertTrue(a.appears(timeout: 10) && b.exists && all.exists)
        a.click()
        XCTAssertTrue(UITestWait.until(5) { a.isSelected })
        XCTAssertTrue(element(app, "threadRow.you@example.com:t1").appears(timeout: 10))

        // Account A: a compose with text, and the Contacts panel.
        compose(app, typing: "Typed in account A")
        let contacts = app.buttons.matching(identifier: "accountRail.contacts").firstMatch
        XCTAssertTrue(contacts.appears(timeout: 5))
        contacts.click()
        XCTAssertTrue(contactsPanel(app).appears(timeout: 5))
        attachScreenshot(app, "account-a")

        // Account B: neither is there.
        b.click()
        XCTAssertTrue(UITestWait.until(5) { b.isSelected })
        XCTAssertTrue(UITestWait.until(5) { !self.composeCard(app).exists }, "A's compose is hidden in B")
        XCTAssertFalse(contactsPanel(app).exists, "A's Contacts panel is closed in B")
        attachScreenshot(app, "account-b")

        // B's own compose.
        compose(app, typing: "Typed in account B")

        // Back to A: its compose with the text, and its panel.
        a.click()
        XCTAssertTrue(UITestWait.until(5) { a.isSelected })
        XCTAssertTrue(bodyShows(app, "Typed in account A"), "A's compose is back with its text")
        XCTAssertFalse((bodyEditor(app).value as? String ?? "").contains("Typed in account B"))
        XCTAssertTrue(contactsPanel(app).appears(timeout: 5), "A's panel is back")
        attachScreenshot(app, "account-a-again")

        // All accounts is a context of its own: nothing opened there yet.
        all.click()
        XCTAssertTrue(UITestWait.until(5) { all.isSelected })
        XCTAssertTrue(UITestWait.until(5) { !self.composeCard(app).exists }, "nothing opened in All accounts")
        XCTAssertFalse(contactsPanel(app).exists)

        // And B still has its own.
        b.click()
        XCTAssertTrue(UITestWait.until(5) { b.isSelected })
        let shown = bodyShows(app, "Typed in account B")
        attachScreenshot(app, "account-b-again")
        XCTAssertTrue(shown, "B's compose is back with its text")
    }
}

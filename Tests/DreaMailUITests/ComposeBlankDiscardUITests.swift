import XCTest

/// A draft with only the signature in it is discarded without "Discard this
/// draft?", even after a recipient came and went (DEC-286). Typed text still
/// asks. Demo data.
final class ComposeBlankDiscardUITests: XCTestCase {
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["DREAMAIL_DEMO"] = "1"
        app.launchEnvironment["DREAMAIL_UI_TEST"] = "1"
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES",
                                "-accentColor", "",
                                "-NSQuitAlwaysKeepsWindows", "NO",
                                "-readingPaneHidden", "NO",
                                "-sidebarHidden", "NO"]
        app.terminate()
        app.launch()
        addTeardownBlock { app.terminate() }
        XCTAssertTrue(app.windows.firstMatch.appears(timeout: 10))
        app.activate()
        return app
    }

    private func composeCard(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier IN {'composeCard', 'composeInline'}")).firstMatch
    }

    private func launchAndCompose() -> (XCUIApplication, XCUIElement) {
        let app = launch()
        XCTAssertTrue(app.descendants(matching: .any)
            .matching(identifier: "threadRow.you@example.com:t1").firstMatch.appears(timeout: 10))
        app.typeKey("c", modifierFlags: [])
        let compose = composeCard(app)
        XCTAssertTrue(compose.appears(timeout: 5))
        return (app, compose)
    }

    /// The text signature "Short" in the body, so "only the signature" is tested
    /// on text DreaMail inserted.
    private func chooseShortSignature(_ app: XCUIApplication) {
        let button = app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier == 'compose.signature' OR label == 'Insert signature'")).firstMatch
        XCTAssertTrue(button.appears(timeout: 5))
        button.click()
        XCTAssertTrue(app.menuItems["Short"].appears(timeout: 5))
        app.menuItems["Short"].click()
        let body = bodyEditor(app)
        XCTAssertTrue(UITestWait.until(5) {
            (body.value as? String ?? "").contains("Alex · Example Studio")
        }, "the signature is in the body")
    }

    /// As ComposePasteUITests: the identifier does not always reach the text view.
    private func bodyEditor(_ app: XCUIApplication) -> XCUIElement {
        let byId = app.textViews.matching(identifier: "compose.body").firstMatch
        return byId.exists ? byId : app.textViews.firstMatch
    }

    private func discard(_ app: XCUIApplication, _ compose: XCUIElement) {
        let discard = compose.descendants(matching: .any)
            .matching(identifier: "compose.discard").firstMatch
        XCTAssertTrue(discard.appears(timeout: 5))
        discard.click()
    }

    func testSignatureOnlyDraftClosesWithoutAsking() {
        let (app, compose) = launchAndCompose()
        chooseShortSignature(app)

        // A recipient that comes and goes leaves nothing behind.
        let to = app.textFields.matching(identifier: "addressField.To").firstMatch
        XCTAssertTrue(to.appears(timeout: 5))
        to.click()
        to.typeText("ada@example.com,")
        let chip = app.descendants(matching: .any)
            .matching(identifier: "addressChip.To.ada@example.com").firstMatch
        XCTAssertTrue(chip.appears(timeout: 5))
        // Backspace selects the last chip, a second one removes it.
        removeLastChip(to, chip)

        discard(app, compose)
        XCTAssertTrue(UITestWait.until(5) { !compose.exists }, "compose closes")
        XCTAssertFalse(app.buttons["Discard Draft"].exists, "no confirmation for a blank draft")
    }

    /// Backspace selects the last chip, a second one removes it.
    private func removeLastChip(_ to: XCUIElement, _ chip: XCUIElement) {
        to.typeKey(XCUIKeyboardKey.delete.rawValue, modifierFlags: [])
        to.typeKey(XCUIKeyboardKey.delete.rawValue, modifierFlags: [])
        XCTAssertTrue(UITestWait.until(5) { !chip.exists }, "the chip is removed")
    }

    /// Compose from the Contacts panel starts with a To chip: removed, the
    /// draft is blank, though it differs from how compose opened.
    func testPrefilledRecipientRemovedClosesWithoutAsking() {
        let app = launch()
        let contacts = app.buttons.matching(identifier: "accountRail.contacts").firstMatch
        XCTAssertTrue(contacts.appears(timeout: 10))
        contacts.click()
        let row = app.descendants(matching: .any)
            .matching(identifier: "contactsPanel.row.sam.saved@example.com").firstMatch
        XCTAssertTrue(row.appears(timeout: 10))
        row.doubleClick()
        let chip = app.descendants(matching: .any)
            .matching(identifier: "addressChip.To.sam.saved@example.com").firstMatch
        XCTAssertTrue(chip.appears(timeout: 5), "compose opened with the address in To")
        let compose = composeCard(app)
        // A click opens the chip for editing; its text is then cleared.
        chip.click()
        XCTAssertTrue(UITestWait.until(5) { !chip.exists }, "the chip opens for editing")
        let to = app.textFields.matching(identifier: "addressField.To").firstMatch
        to.typeKey("a", modifierFlags: .command)
        to.typeKey(XCUIKeyboardKey.delete.rawValue, modifierFlags: [])
        XCTAssertTrue(UITestWait.until(5) { (to.value as? String ?? "").isEmpty }, "To is empty")

        discard(app, compose)
        XCTAssertTrue(UITestWait.until(5) { !compose.exists }, "compose closes")
        XCTAssertFalse(app.buttons["Discard Draft"].exists, "no confirmation for a blank draft")
    }

    func testTypedTextStillAsks() {
        let (app, compose) = launchAndCompose()
        let body = bodyEditor(app)
        XCTAssertTrue(body.appears(timeout: 5))
        body.click()
        body.typeText("x")

        discard(app, compose)
        let confirm = app.buttons["Discard Draft"]
        XCTAssertTrue(confirm.appears(timeout: 5), "a draft with text asks first")
        confirm.click()
        XCTAssertTrue(UITestWait.until(5) { !compose.exists }, "compose closes after Discard")
    }
}

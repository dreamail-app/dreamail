import XCTest

/// As Gmail, Send asks before it goes when the subject is empty, and when
/// the text says "attached" with no file (DEC-255). Never a block. Demo data.
final class ComposePreSendChecksUITests: XCTestCase {
    /// Demo app, a new message to ada@example.com.
    private func openCompose() -> (XCUIApplication, XCUIElement) {
        let app = XCUIApplication()
        app.launchEnvironment["DREAMAIL_DEMO"] = "1"
        app.launchEnvironment["DREAMAIL_UI_TEST"] = "1"
        app.launchEnvironment["DREAMAIL_DEMO_LABELS"] = "small"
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
        let compose = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier IN {'composeCard', 'composeInline'}")).firstMatch
        XCTAssertTrue(compose.appears(timeout: 5))
        let to = app.textFields.matching(identifier: "addressField.To").firstMatch
        XCTAssertTrue(to.appears(timeout: 5))
        to.click()
        to.typeText("ada@example.com,")
        XCTAssertTrue(app.descendants(matching: .any)
            .matching(identifier: "addressChip.To.ada@example.com").firstMatch.appears(timeout: 5))
        return (app, compose)
    }

    func testSubjectThenAttachmentQuestions() {
        let (app, compose) = openCompose()
        let byId = app.textViews.matching(identifier: "compose.body").firstMatch
        let body = byId.exists ? byId : app.textViews.firstMatch
        XCTAssertTrue(body.appears(timeout: 5))
        body.click()
        body.typeText("The report is in allegato")

        // No subject: the first question; Cancel keeps the message.
        app.typeKey(XCUIKeyboardKey.return.rawValue, modifierFlags: .command)
        let sheet = app.sheets.firstMatch
        XCTAssertTrue(sheet.staticTexts["Send this message without a subject or text in the body?"].appears(timeout: 5))
        sheet.buttons["Cancel"].click()
        XCTAssertTrue(UITestWait.until(5) { !app.sheets.firstMatch.exists })
        XCTAssertTrue(compose.exists, "Cancel keeps the message in compose")

        // With a subject: the attachment question; Send goes anyway.
        let subject = app.textFields.matching(identifier: "composeSubject").firstMatch
        subject.click()
        subject.typeText("Report")
        app.typeKey(XCUIKeyboardKey.return.rawValue, modifierFlags: .command)
        XCTAssertTrue(app.sheets.firstMatch.staticTexts["Did you mean to attach files?"].appears(timeout: 5))
        app.sheets.firstMatch.buttons["Send"].click()
        XCTAssertTrue(UITestWait.until(10) { !compose.exists }, "Send anyway sends")
    }

    /// "Pick date & time" closes its sheet as Schedule is pressed: the
    /// subject question comes once it is gone, Cancel leaves Send working.
    func testScheduleFromThePickerAsksOnceTheSheetIsGone() {
        let (app, compose) = openCompose()
        let schedule = app.descendants(matching: .any).matching(identifier: "compose.scheduleSend").firstMatch
        XCTAssertTrue(schedule.appears(timeout: 5))
        schedule.click()
        app.menuItems["Pick date & time"].click()
        let confirm = app.descendants(matching: .any).matching(identifier: "scheduleSend.confirm").firstMatch
        XCTAssertTrue(confirm.appears(timeout: 5))
        confirm.click()
        let ask = app.sheets.firstMatch.staticTexts["Send this message without a subject or text in the body?"]
        XCTAssertTrue(ask.appears(timeout: 5), "the subject question comes after the date sheet")
        app.sheets.firstMatch.buttons["Cancel"].click()
        XCTAssertTrue(UITestWait.until(5) { !app.sheets.firstMatch.exists })

        // Send is not stuck: with a subject it goes.
        let subject = app.textFields.matching(identifier: "composeSubject").firstMatch
        subject.click()
        subject.typeText("Hello")
        app.typeKey(XCUIKeyboardKey.return.rawValue, modifierFlags: .command)
        XCTAssertTrue(UITestWait.until(10) { !compose.exists }, "Send still works after Cancel")
    }
}

import XCTest

/// Suggested replies (#694) in a build with the AI switch on (`make ui-test
/// UI_CHAT=1`). The UI-test build answers with its fake model
/// (DemoLLM.quickReplies): no provider, no network.
final class SuggestedRepliesUITests: XCTestCase {
    // The first of DemoLLM.quickReplies (the app's, not linked into this target).
    private let suggestion = "Sounds good, thanks!"

    /// The demo with a reply to t1 open.
    private func openReply(automatic: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["DREAMAIL_DEMO"] = "1"
        app.launchEnvironment["DREAMAIL_UI_TEST"] = "1"
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES",
                                "-accentColor", "",
                                "-NSQuitAlwaysKeepsWindows", "NO",
                                "-readingPaneHidden", "NO",
                                "-threadOpenStyle", "readingPane",
                                "-ai.suggestRepliesAutomatically", automatic ? "YES" : "NO"]
        app.terminate()
        app.launch()
        addTeardownBlock { app.terminate() }
        XCTAssertTrue(app.windows.firstMatch.appears(timeout: 10))
        app.activate()
        let thread = element(app, "threadRow.you@example.com:t1")
        XCTAssertTrue(thread.appears(timeout: 10))
        thread.click()
        XCTAssertTrue(element(app, "threadSubject").appears(timeout: 5), "the conversation is open")
        app.typeKey("r", modifierFlags: [])
        let card = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier IN {'composeCard', 'composeInline'}")).firstMatch
        XCTAssertTrue(card.appears(timeout: 5), "a reply opens the compose view")
        return app
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func chip(_ app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label == %@", suggestion)).firstMatch
    }

    private func attachScreenshot(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testTheButtonAsksAndComesBackAfterHideAndAfterDeletingTheText() {
        let app = openReply(automatic: false)
        let button = element(app, "compose.suggestReplies")
        XCTAssertTrue(button.appears(timeout: 5), "an empty reply offers Suggest replies")
        Thread.sleep(forTimeInterval: 2)
        XCTAssertFalse(chip(app).exists, "nothing is suggested before the press")
        attachScreenshot(app, "suggest-replies-button")

        button.click()
        XCTAssertTrue(chip(app).appears(timeout: 5), "the press brings the suggestions")
        XCTAssertFalse(button.exists)
        attachScreenshot(app, "suggest-replies-shown")

        app.buttons.matching(NSPredicate(format: "label == 'Hide suggested replies'")).firstMatch.click()
        XCTAssertTrue(button.appears(timeout: 5), "after Hide the button is back")
        XCTAssertTrue(chip(app).waitForNonExistence(timeout: 5), "the suggestions fade out")

        button.click()
        XCTAssertTrue(chip(app).appears(timeout: 5))
        chip(app).click()
        XCTAssertTrue(chip(app).waitForNonExistence(timeout: 5), "the chosen reply hides the suggestions")
        XCTAssertFalse(button.exists, "with text there is no button")
        // The caret is at the end of the inserted text.
        app.typeKey(.upArrow, modifierFlags: [.command, .shift])
        app.typeKey(.delete, modifierFlags: [])
        XCTAssertTrue(button.appears(timeout: 5), "with the text deleted the button is back")
        XCTAssertFalse(chip(app).exists)
    }

    func testAutomaticShowsTheSuggestionsWithNoButton() {
        let app = openReply(automatic: true)
        XCTAssertTrue(chip(app).appears(timeout: 10), "the suggestions come by themselves")
        XCTAssertFalse(element(app, "compose.suggestReplies").exists)
        attachScreenshot(app, "suggest-replies-automatic")
    }
}

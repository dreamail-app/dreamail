import XCTest

/// Files that did not load stay in compose as a row with Retry and ×, and
/// Send refuses until one of the two (DEC-310).
/// `DREAMAIL_DEMO_ATTACHMENT_RETRY=1` makes the first load of a forward's
/// files fail and the next ones succeed.
final class ComposeMissingAttachmentUITests: XCTestCase {
    func testFailedFilesBlockSendUntilRetryBringsThemBack() throws {
        let app = XCUIApplication()
        app.launchEnvironment["DREAMAIL_DEMO"] = "1"
        app.launchEnvironment["DREAMAIL_UI_TEST"] = "1"
        app.launchEnvironment["DREAMAIL_DEMO_LABELS"] = "small"
        app.launchEnvironment["DREAMAIL_DEMO_ATTACHMENT_RETRY"] = "1"
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES",
                                "-accentColor", "",
                                "-NSQuitAlwaysKeepsWindows", "NO",
                                "-readingPaneHidden", "NO",
                                "-threadOpenStyle", "readingPane",
                                "-composePlainText", "NO", "-composeDefaultFullScreen", "NO"]
        app.terminate()
        app.launch()
        addTeardownBlock { app.terminate() }
        XCTAssertTrue(app.windows.firstMatch.appears(timeout: 10))
        app.activate()

        func element(_ id: String) -> XCUIElement {
            app.descendants(matching: .any).matching(identifier: id).firstMatch
        }
        // Demo t13 has eight files; it sits near the bottom of the Inbox.
        XCTAssertTrue(element("threadRow.you@example.com:t1").appears(timeout: 10))
        let row = element("threadRow.you@example.com:t13")
        let list = try XCTUnwrap(app.threadListPoint())
        var tries = 0
        while !(row.exists && row.isHittable), tries < 20 {
            list.scroll(byDeltaX: 0, deltaY: -300)
            tries += 1
        }
        row.click()
        XCTAssertTrue(element("attachmentsHeader").appears(timeout: 10))
        app.typeKey("f", modifierFlags: [])

        let missing = element("compose.missingAttachment")
        XCTAssertTrue(missing.appears(timeout: 10), "the files that did not load show as a row")
        XCTAssertTrue(element("composeError").exists, "and the reason is said")

        // The focus is on To: a recipient enables Send, which then refuses.
        app.typeText("jane@example.com,")
        let card = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier IN {'composeCard', 'composeInline'}")).firstMatch
        let send = card.buttons.matching(NSPredicate(format: "label == 'Send'")).firstMatch
        XCTAssertTrue(UITestWait.until(5) { send.isEnabled }, "Send is enabled")
        send.click()
        let refusal = app.staticTexts.matching(
            NSPredicate(format: "value BEGINSWITH %@", "Some attachments aren’t loaded")).firstMatch
        XCTAssertTrue(refusal.appears(timeout: 5), "Send says why it refuses")
        XCTAssertTrue(card.exists, "the message is still in compose")

        element("compose.retryAttachments").click()
        let files = app.descendants(matching: .any).matching(identifier: "compose.attachment")
        XCTAssertTrue(UITestWait.until(5) { files.count == 8 }, "Retry brings the files back once: \(files.count)")
        XCTAssertFalse(missing.exists)
        XCTAssertFalse(refusal.exists)
    }
}

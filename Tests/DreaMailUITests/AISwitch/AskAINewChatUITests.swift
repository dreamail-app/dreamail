import XCTest

/// Ask AI starts a new chat when another e-mail opens, as Gmail drops
/// its side-panel chat (DEC-274), in a build with the AI switch on (CI's
/// Chat job). The UI-test build's fake model answers "I can't do that here."
final class AskAINewChatUITests: XCTestCase {
    func testOpeningAnotherEmailStartsANewChat() {
        let app = XCUIApplication()
        app.launchEnvironment["DREAMAIL_DEMO"] = "1"
        app.launchEnvironment["DREAMAIL_UI_TEST"] = "1"
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES", "-NSQuitAlwaysKeepsWindows", "NO",
                                "-readingPaneHidden", "NO", "-threadOpenStyle", "readingPane"]
        app.terminate()
        app.launch()
        addTeardownBlock { app.terminate() }
        XCTAssertTrue(app.windows.firstMatch.appears(timeout: 10))
        app.activate()

        func row(_ id: String) -> XCUIElement {
            app.descendants(matching: .any).matching(identifier: "threadRow.you@example.com:\(id)").firstMatch
        }
        XCTAssertTrue(row("t1").appears(timeout: 10), "demo t1 is in the list")
        row("t1").click()
        app.typeKey("m", modifierFlags: [.command, .option])
        let input = app.descendants(matching: .any).matching(identifier: "askAIInput").firstMatch
        XCTAssertTrue(input.appears(timeout: 5), "Ask AI opens")
        input.click()
        input.typeText("Summarize this\r")

        let answer = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@",
                                                          "do that here", "do that here")).firstMatch
        XCTAssertTrue(answer.appears(timeout: 15), "the fake model answered")
        // A running turn keeps its chat: wait for the turn to end.
        XCTAssertTrue(UITestWait.until(10) { input.isEnabled }, "the turn ended")

        // With Ask AI open the mailbox is compact: the conversation replaces
        // the list, so go back to it first (`ConversationKeysUITests.showList`).
        let back = app.buttons.matching(identifier: "compactBackButton").firstMatch
        if back.exists { back.click() }
        XCTAssertTrue(answer.exists, "back to the list keeps the chat")
        XCTAssertTrue(row("t2").appears(timeout: 5), "demo t2 is in the list")
        row("t2").click()
        XCTAssertTrue(UITestWait.until(5) { !answer.exists }, "opening t2 starts a new, empty chat")
        XCTAssertTrue(input.exists, "Ask AI is still open")
    }
}

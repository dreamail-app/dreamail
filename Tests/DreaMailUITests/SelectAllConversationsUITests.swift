import AppKit
import XCTest

/// Gmail web's "Select all N conversations" (DEC-262) on the demo inbox,
/// made larger than the list's first page (`DREAMAIL_DEMO_AMPLIFY`, the
/// footer's auto-load off so the page stays 50 rows): the
/// select-all box checks the loaded rows, the banner offers all of them, an
/// archive asks first; Cancel leaves the Inbox as it was, OK empties it,
/// rows never loaded included.
final class SelectAllConversationsUITests: XCTestCase {
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["DREAMAIL_DEMO"] = "1"
        app.launchEnvironment["DREAMAIL_UI_TEST"] = "1"
        app.launchEnvironment["DREAMAIL_DEMO_AMPLIFY"] = "10"
        // The first page stays the page: no footer auto-load under XCUITest.
        app.launchEnvironment["DREAMAIL_UI_TEST_NO_AUTOLOAD"] = "1"
        app.launchEnvironment["DREAMAIL_UI_TEST_WINDOW_WIDTH"] = "1024"
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES",
                                "-NSQuitAlwaysKeepsWindows", "NO",
                                "-threadOpenStyle", "readingPane"]
        app.terminate()
        app.launch()
        addTeardownBlock { app.terminate() }
        XCTAssertTrue(app.windows.firstMatch.appears(timeout: 10))
        app.activate()
        return app
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func label(_ e: XCUIElement) -> String {
        (e.label.isEmpty ? e.value as? String : e.label) ?? ""
    }

    private func rows(_ app: XCUIApplication) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'threadRow.'"))
    }

    /// Select all on the page, then all N; returns the banner's text element.
    private func selectEveryConversation(_ app: XCUIApplication) -> XCUIElement {
        let box = element(app, "list.selectAll")
        XCTAssertTrue(box.appears(timeout: 10), "select-all box above the list")
        XCTAssertTrue(element(app, "threadRow.you@example.com:t3").appears(timeout: 10))
        box.click()
        let text = element(app, "allConversations.text")
        XCTAssertTrue(text.appears(timeout: 10), "the banner appears")
        XCTAssertTrue(UITestWait.until { self.label(text).hasSuffix("conversations on this page are selected.") },
                      label(text))
        let link = element(app, "allConversations.selectAll")
        XCTAssertTrue(link.appears(timeout: 5))
        XCTAssertTrue(label(link).hasPrefix("Select all "), label(link))
        XCTAssertTrue(label(link).hasSuffix(" conversations in Inbox"), label(link))
        link.click()
        XCTAssertTrue(UITestWait.until { self.label(text).hasSuffix("conversations in Inbox are selected.") },
                      label(text))
        XCTAssertTrue(element(app, "allConversations.clear").exists, "Clear selection")
        return text
    }

    private func archiveAndConfirm(_ app: XCUIApplication, _ button: String) {
        element(app, "selectionBar.archive").click()
        XCTAssertTrue(app.staticTexts["Confirm bulk action"].appears(timeout: 5), "Gmail's confirm")
        let message = app.staticTexts.matching(
            NSPredicate(format: "value BEGINSWITH 'This action will affect all ' OR label BEGINSWITH 'This action will affect all '"))
        XCTAssertTrue(message.firstMatch.appears(timeout: 2))
        app.buttons[button].firstMatch.click()
    }

    func testCancelLeavesTheConversationsThenClearSelection() {
        let app = launch()
        let text = selectEveryConversation(app)
        archiveAndConfirm(app, "Cancel")
        XCTAssertTrue(element(app, "threadRow.you@example.com:t3").exists, "Cancel changes nothing")
        XCTAssertTrue(label(text).hasSuffix("conversations in Inbox are selected."), "still all selected")

        element(app, "allConversations.clear").click()
        XCTAssertTrue(UITestWait.until { !text.exists }, "Clear selection hides the banner")
        XCTAssertFalse(element(app, "selectionBar.count").exists, "and clears the checks")
    }

    /// The conversation selected last, from the app's breadcrumbs (UI tests only).
    private func lastSelected() -> String? {
        NSPasteboard(name: NSPasteboard.Name("io.github.bateman.dreamail.uitest.breadcrumbs"))
            .string(forType: .string)?
            .components(separatedBy: "=== selectThread(").dropFirst().last
            .map { String($0.prefix { $0 != "," }) }
    }

    /// Next on the last loaded row goes on with the next page (DEC-343): the
    /// footer's auto-load is off, and at 1024 pt the open conversation takes
    /// the list's place, so nothing else can load it.
    func testNextGoesPastTheLastLoadedRow() {
        let app = launch()
        XCTAssertTrue(element(app, "threadRow.you@example.com:t3").appears(timeout: 10))
        let top = lastSelected()
        app.typeKey(.end, modifierFlags: [])
        XCTAssertTrue(element(app, "compactBackButton").appears(timeout: 10), "the last row opened over the list")
        let last = lastSelected()
        XCTAssertNotNil(last)
        XCTAssertNotEqual(last, top, "End left the first row")
        // Pressed again while the page loads: at the end it selects the same row.
        XCTAssertTrue(UITestWait.until(10) {
            app.typeKey("j", modifierFlags: [])
            return self.lastSelected() != last
        }, "Next stays on the last row of the first page, \(last ?? "none")")
    }

    func testArchiveAllEmptiesTheInbox() {
        let app = launch()
        _ = selectEveryConversation(app)
        archiveAndConfirm(app, "OK")
        // Rows past the first page would load in if only the page had gone.
        XCTAssertTrue(UITestWait.until(20) { self.rows(app).count == 0 },
                      "every conversation left the Inbox, \(rows(app).count) left")
        app.typeKey("g", modifierFlags: [])
        app.typeKey("a", modifierFlags: [])
        XCTAssertTrue(element(app, "threadRow.you@example.com:t3").appears(timeout: 10),
                      "archived, in All Mail")
    }
}

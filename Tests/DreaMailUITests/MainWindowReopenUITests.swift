import AppKit
import XCTest

/// Closing the last main window hides it; opening DreaMail again shows the
/// same window, as it was (DEC-344).
final class MainWindowReopenUITests: XCTestCase {
    private func launchDemo() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["DREAMAIL_DEMO"] = "1"
        app.launchEnvironment["DREAMAIL_UI_TEST"] = "1"
        app.launchEnvironment["DREAMAIL_DEMO_LABELS"] = "small"
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES",
                                "-NSQuitAlwaysKeepsWindows", "NO",
                                "-readingPaneHidden", "NO",
                                "-threadOpenStyle", "readingPane"]
        app.terminate()
        app.launch()
        addTeardownBlock { app.terminate() }
        XCTAssertTrue(app.windows.firstMatch.appears(timeout: 10))
        app.activate()
        return app
    }

    private func mainWindows(_ app: XCUIApplication) -> XCUIElementQuery {
        app.windows.matching(NSPredicate(format: "identifier BEGINSWITH %@", "main"))
    }

    /// The bundle of the running app under test, by path: another DreaMail on
    /// this Mac is never addressed.
    private func bundleURL() throws -> URL {
        try XCTUnwrap(NSRunningApplication
            .runningApplications(withBundleIdentifier: "io.github.bateman.DreaMail.uitest").first?.bundleURL)
    }

    private func row(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "threadRow.you@example.com:t2").firstMatch
    }

    private func openConversation(_ app: XCUIApplication) -> XCUIElement {
        XCTAssertTrue(row(app).appears(timeout: 10))
        row(app).click()
        let subject = app.staticTexts.matching(identifier: "threadSubject").firstMatch
        XCTAssertTrue(subject.appears(timeout: 5))
        return subject
    }

    /// Opens the conversation and starts a reply in it.
    private func openConversationAndReply(_ app: XCUIApplication) -> (subject: XCUIElement, card: XCUIElement) {
        let subject = openConversation(app)
        app.typeKey("r", modifierFlags: [])
        let card = app.descendants(matching: .any).matching(identifier: "composeInline").firstMatch
        XCTAssertTrue(card.appears(timeout: 5))
        return (subject, card)
    }

    /// The X, then the event the Dock icon sends; then ⌘W and ⌘N.
    func testClosedWindowComesBackAsItWas() throws {
        let app = launchDemo()
        let (subject, card) = openConversationAndReply(app)
        let title = subject.label
        let frame = mainWindows(app).firstMatch.frame

        mainWindows(app).firstMatch.buttons[XCUIIdentifierCloseWindow].click()
        XCTAssertTrue(UITestWait.until(5) { self.mainWindows(app).count == 0 }, "the X takes the window away")

        let reopened = expectation(description: "opened again")
        NSWorkspace.shared.openApplication(at: try bundleURL(), configuration: .init()) { _, error in
            XCTAssertNil(error)
            reopened.fulfill()
        }
        wait(for: [reopened], timeout: 10)
        XCTAssertTrue(mainWindows(app).firstMatch.appears(timeout: 5))
        XCTAssertEqual(mainWindows(app).count, 1)
        XCTAssertEqual(mainWindows(app).firstMatch.frame, frame)
        XCTAssertTrue(subject.exists, "the conversation is still open")
        XCTAssertEqual(subject.label, title)
        XCTAssertTrue(card.exists, "and the reply in it")

        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(UITestWait.until(5) { self.mainWindows(app).count == 0 }, "⌘W does the same")
        app.typeKey("n", modifierFlags: .command)
        XCTAssertTrue(mainWindows(app).firstMatch.appears(timeout: 5))
        XCTAssertFalse(UITestWait.until(2) { self.mainWindows(app).count != 1 }, "⌘N adds no second window")
        XCTAssertTrue(subject.exists)
        XCTAssertTrue(card.exists)
    }

    func testMailtoLinkShowsTheClosedWindow() throws {
        let app = launchDemo()
        mainWindows(app).firstMatch.buttons[XCUIIdentifierCloseWindow].click()
        XCTAssertTrue(UITestWait.until(5) { self.mainWindows(app).count == 0 })
        let opened = expectation(description: "link opened")
        NSWorkspace.shared.open([URL(string: "mailto:someone@example.com")!], withApplicationAt: try bundleURL(),
                                configuration: .init()) { _, error in
            XCTAssertNil(error)
            opened.fulfill()
        }
        wait(for: [opened], timeout: 10)
        let card = app.descendants(matching: .any).matching(identifier: "composeCard").firstMatch
        XCTAssertTrue(card.appears(timeout: 5))
        XCTAssertEqual(mainWindows(app).count, 1)
        // To is filled in: the caret is in the body, and To (which asks for
        // it a little later on an empty message) has not taken it.
        XCTAssertFalse(UITestWait.until(1) { !card.exists })
        app.typeText("Hello")
        XCTAssertTrue(UITestWait.until(5) {
            card.textViews.allElementsBoundByIndex.contains { ($0.value as? String)?.contains("Hello") == true }
        }, "the word is in the body")
    }

    /// No mailbox key and no Message command acts while nobody sees the window.
    func testKeysAndCommandsDoNothingWhileClosed() {
        let app = launchDemo()
        _ = openConversation(app)
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(UITestWait.until(5) { self.mainWindows(app).count == 0 })
        app.typeKey("e", modifierFlags: [])
        app.menuBars.menuBarItems["Message"].click()
        let archive = app.menuBars.menuItems["Archive"]
        XCTAssertTrue(archive.waitForExistence(timeout: 5))
        XCTAssertFalse(archive.isEnabled)
        app.typeKey(.escape, modifierFlags: [])
        app.typeKey("n", modifierFlags: .command)
        XCTAssertTrue(mainWindows(app).firstMatch.appears(timeout: 5))
        // In a narrow window the open conversation covers the list: its Inbox
        // label, not its row, shows that it was not archived.
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "labelChip.remove.INBOX").firstMatch
            .appears(timeout: 5), "the conversation was not archived")
    }

    /// File > New Window with the mouse: in an open window ⌘N is Compose's.
    private func chooseNewWindow(_ app: XCUIApplication) {
        app.menuBars.menuBarItems["File"].click()
        let item = app.menuBars.menuItems["New Window"]
        XCTAssertTrue(item.waitForExistence(timeout: 5))
        item.click()
    }

    /// ⌘N in an open window writes a message, as Compose's tooltip says; it
    /// opens no window.
    func testCommandNInAnOpenWindowWritesAMessage() {
        let app = launchDemo()
        app.typeKey("n", modifierFlags: .command)
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: "composeCard").firstMatch
            .appears(timeout: 5))
        XCTAssertEqual(mainWindows(app).count, 1)
    }

    /// With two windows, closing one really closes it.
    func testSecondWindowReallyCloses() {
        let app = launchDemo()
        chooseNewWindow(app)
        XCTAssertTrue(UITestWait.until(10) { self.mainWindows(app).count == 2 }, "File > New Window adds one")
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(UITestWait.until(5) { self.mainWindows(app).count == 1 }, "⌘W closes one of the two")
        chooseNewWindow(app)
        XCTAssertTrue(UITestWait.until(10) { self.mainWindows(app).count == 2 }, "a new window, not a hidden one")
    }
}

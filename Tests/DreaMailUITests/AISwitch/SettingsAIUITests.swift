import XCTest

/// Settings → AI in a build with the AI switch on: the "Use Ollama" switch,
/// no price editor (DEC-166, DEC-167), and the MCP port shown once.
final class SettingsAIUITests: XCTestCase {
    private func shot(_ app: XCUIApplication, _ window: XCUIElement, _ name: String) {
        let attachment = XCTAttachment(screenshot: window.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testOllamaSwitchHidesTheOllamaRowsAndNoPricesAreShown() {
        let app = XCUIApplication()
        app.launchEnvironment["DREAMAIL_DEMO"] = "1"
        app.launchEnvironment["DREAMAIL_UI_TEST"] = "1"
        app.launchEnvironment["DREAMAIL_DEMO_LABELS"] = "small"
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES",
                                "-NSQuitAlwaysKeepsWindows", "NO"]
        app.terminate()
        app.launch()
        addTeardownBlock { app.terminate() }
        XCTAssertTrue(app.windows.firstMatch.appears(timeout: 10))
        app.activate()

        let gear = app.descendants(matching: .any).matching(identifier: "accountRail.settings").firstMatch
        XCTAssertTrue(gear.appears(timeout: 10))
        gear.click()
        let settings = app.windows.matching(NSPredicate(format: "title CONTAINS 'Settings'")).firstMatch
        XCTAssertTrue(settings.appears(timeout: 5))
        let pane = settings.descendants(matching: .any).matching(identifier: "settings.pane.ai").firstMatch
        XCTAssertTrue(pane.appears(timeout: 5))
        pane.click()

        let toggle = settings.descendants(matching: .any).matching(identifier: "settings.aiUseOllama").firstMatch
        XCTAssertTrue(toggle.appears(timeout: 5))
        // The first check decides the start value from this Mac's Ollama:
        // bring the switch on first, then turn it off.
        // By identifier: the grouped form shows the title as its own text.
        let ollamaURL = settings.textFields.matching(identifier: "settings.ollamaURL").firstMatch
        if !ollamaURL.appears(timeout: 3) { toggle.click() }
        XCTAssertTrue(ollamaURL.appears(timeout: 5), "Ollama on: its settings show")
        XCTAssertFalse(settings.staticTexts["Model prices"].exists)
        shot(app, settings, "AI, Ollama on")

        toggle.click()
        XCTAssertTrue(settings.staticTexts["Off: DreaMail sends nothing to Ollama. Automatic summaries on this Mac need it."]
            .appears(timeout: 5))
        XCTAssertFalse(ollamaURL.exists)
        XCTAssertFalse(settings.staticTexts["Ollama (local)"].exists)
        shot(app, settings, "AI, Ollama off")

        // MCP, at the bottom: the port value once, no title beside it.
        settings.scrollViews.firstMatch.scroll(byDeltaX: 0, deltaY: -5000)
        let port = settings.staticTexts.matching(NSPredicate(format: "value == '41888' OR label == '41888'"))
        XCTAssertEqual(port.count, 0, "the port number is not also a label")
        shot(app, settings, "AI, MCP")
    }

    /// "How I write" is a field that takes typing: its example is the grey
    /// prompt, not a label that covers the field (#515).
    func testHowIWriteTakesTyping() {
        let app = XCUIApplication()
        app.launchEnvironment["DREAMAIL_DEMO"] = "1"
        app.launchEnvironment["DREAMAIL_UI_TEST"] = "1"
        app.launchEnvironment["DREAMAIL_DEMO_LABELS"] = "small"
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES",
                                "-NSQuitAlwaysKeepsWindows", "NO"]
        app.terminate()
        app.launch()
        addTeardownBlock { app.terminate() }
        XCTAssertTrue(app.windows.firstMatch.appears(timeout: 10))
        app.activate()

        app.descendants(matching: .any).matching(identifier: "accountRail.settings").firstMatch.click()
        let settings = app.windows.matching(NSPredicate(format: "title CONTAINS 'Settings'")).firstMatch
        XCTAssertTrue(settings.appears(timeout: 5))
        settings.descendants(matching: .any).matching(identifier: "settings.pane.ai").firstMatch.click()

        let field = settings.textFields.matching(identifier: "settings.aiWritingPreferences").firstMatch
        XCTAssertTrue(field.appears(timeout: 5))
        // A label beside it pushed the field to the right half of the row.
        XCTAssertLessThan(field.frame.minX - settings.frame.minX, settings.frame.width * 0.4,
                          "the field starts at the row's left edge, with no label beside it")
        field.click()
        field.typeKey("a", modifierFlags: .command)
        field.typeText("Short and warm")
        XCTAssertEqual(field.value as? String, "Short and warm")
        shot(app, settings, "AI, How I write")
        // Leave the stored preference empty for the next test.
        field.typeKey("a", modifierFlags: .command)
        field.typeKey(.delete, modifierFlags: [])
    }

    /// "Write like me" (#697) is off, and "See what is sent" shows the
    /// description for a demo recipient the user has written to.
    func testWriteLikeMeIsOffAndShowsWhatIsSent() {
        let app = XCUIApplication()
        app.launchEnvironment["DREAMAIL_DEMO"] = "1"
        app.launchEnvironment["DREAMAIL_UI_TEST"] = "1"
        app.launchEnvironment["DREAMAIL_DEMO_LABELS"] = "small"
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES",
                                "-NSQuitAlwaysKeepsWindows", "NO"]
        app.terminate()
        app.launch()
        addTeardownBlock { app.terminate() }
        XCTAssertTrue(app.windows.firstMatch.appears(timeout: 10))
        app.activate()

        app.descendants(matching: .any).matching(identifier: "accountRail.settings").firstMatch.click()
        let settings = app.windows.matching(NSPredicate(format: "title CONTAINS 'Settings'")).firstMatch
        XCTAssertTrue(settings.appears(timeout: 5))
        settings.descendants(matching: .any).matching(identifier: "settings.pane.ai").firstMatch.click()

        let toggle = settings.descendants(matching: .any).matching(identifier: "settings.aiWriteLikeMe").firstMatch
        let show = settings.descendants(matching: .any).matching(identifier: "settings.aiSeeWhatIsSent").firstMatch
        XCTAssertTrue(show.appears(timeout: 5))
        for _ in 0..<12 where !show.isHittable {
            settings.scrollViews.firstMatch.scroll(byDeltaX: 0, deltaY: -300)
        }
        XCTAssertEqual("\(toggle.value ?? "")", "0", "off by default")
        show.click()
        let to = app.descendants(matching: .any).matching(identifier: "settings.writingHabits.to").firstMatch
        XCTAssertTrue(to.appears(timeout: 5))
        to.click()
        to.typeText("priya@example.edu")
        let text = app.staticTexts.matching(NSPredicate(
            format: "value BEGINSWITH 'How the user usually writes' OR label BEGINSWITH 'How the user usually writes'")).firstMatch
        XCTAssertTrue(text.appears(timeout: 5), "the description for an address the user wrote to")
        shot(app, settings, "AI, See what is sent")
    }

    /// The Apple on-device row, with Apple Intelligence pinned off
    /// (`DREAMAIL_UI_TEST_APPLE_AI`): the reason and the System Settings button.
    func testAppleOnDeviceRowShowsWhyItCannotRun() {
        let app = XCUIApplication()
        app.launchEnvironment["DREAMAIL_DEMO"] = "1"
        app.launchEnvironment["DREAMAIL_UI_TEST"] = "1"
        app.launchEnvironment["DREAMAIL_DEMO_LABELS"] = "small"
        app.launchEnvironment["DREAMAIL_UI_TEST_APPLE_AI"] = "notEnabled"
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES",
                                "-NSQuitAlwaysKeepsWindows", "NO"]
        app.terminate()
        app.launch()
        addTeardownBlock { app.terminate() }
        XCTAssertTrue(app.windows.firstMatch.appears(timeout: 10))
        app.activate()

        let gear = app.descendants(matching: .any).matching(identifier: "accountRail.settings").firstMatch
        XCTAssertTrue(gear.appears(timeout: 10))
        gear.click()
        let settings = app.windows.matching(NSPredicate(format: "title CONTAINS 'Settings'")).firstMatch
        XCTAssertTrue(settings.appears(timeout: 5))
        let pane = settings.descendants(matching: .any).matching(identifier: "settings.pane.ai").firstMatch
        XCTAssertTrue(pane.appears(timeout: 5))
        pane.click()

        let status = settings.descendants(matching: .any).matching(identifier: "settings.appleAIStatus").firstMatch
        // Below the API keys: scroll until it is on screen.
        for _ in 0..<6 where !status.isHittable {
            settings.scrollViews.firstMatch.scroll(byDeltaX: 0, deltaY: -300)
        }
        XCTAssertTrue(status.appears(timeout: 5))
        XCTAssertTrue(settings.staticTexts["Apple (on this Mac)"].exists)
        XCTAssertTrue(settings.staticTexts["Turn on Apple Intelligence in System Settings."].exists)
        XCTAssertTrue(settings.buttons.matching(identifier: "settings.appleAIOpenSettings").firstMatch.exists)
        shot(app, settings, "AI, Apple Intelligence off")
    }

    /// Ollama off and no model for Triage: the auto-sort caption points to
    /// Apple's on-device model, and goes as soon as Triage is set to it.
    func testAutoSortCaptionPointsToAppleAndGoesWhenPicked() {
        let app = XCUIApplication()
        app.launchEnvironment["DREAMAIL_DEMO"] = "1"
        app.launchEnvironment["DREAMAIL_UI_TEST"] = "1"
        app.launchEnvironment["DREAMAIL_DEMO_LABELS"] = "small"
        app.launchEnvironment["DREAMAIL_UI_TEST_APPLE_AI"] = "available"
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES",
                                "-NSQuitAlwaysKeepsWindows", "NO"]
        app.terminate()
        app.launch()
        addTeardownBlock { app.terminate() }
        XCTAssertTrue(app.windows.firstMatch.appears(timeout: 10))
        app.activate()

        app.descendants(matching: .any).matching(identifier: "accountRail.settings").firstMatch.click()
        let settings = app.windows.matching(NSPredicate(format: "title CONTAINS 'Settings'")).firstMatch
        XCTAssertTrue(settings.appears(timeout: 5))
        settings.descendants(matching: .any).matching(identifier: "settings.pane.ai").firstMatch.click()
        let toggle = settings.descendants(matching: .any).matching(identifier: "settings.aiUseOllama").firstMatch
        XCTAssertTrue(toggle.appears(timeout: 5))
        // The start value depends on this Mac's Ollama.
        let ollamaURL = settings.textFields.matching(identifier: "settings.ollamaURL").firstMatch
        if ollamaURL.appears(timeout: 3) { toggle.click() }
        XCTAssertTrue(ollamaURL.waitForNonExistence(timeout: 5))

        let scroll = settings.scrollViews.containing(.any, identifier: "settings.aiUseOllama").firstMatch
        let caption = settings.staticTexts.matching(identifier: "settings.autoSortNeedsLocalModel").firstMatch
        let picker = settings.popUpButtons.matching(identifier: "settings.taskModel.triage").firstMatch
        for _ in 0..<12 where !(caption.isHittable && picker.isHittable) {
            scroll.scroll(byDeltaX: 0, deltaY: -150)
        }
        XCTAssertTrue(caption.appears(timeout: 5))
        XCTAssertTrue(((caption.value as? String ?? "") + caption.label).contains("set Triage to Apple"))
        shot(app, settings, "AI, auto-sort points to Apple")

        picker.click()
        let apple = app.menuItems["Apple (on this Mac)"].firstMatch
        XCTAssertTrue(apple.appears(timeout: 5))
        apple.click()
        XCTAssertTrue(caption.waitForNonExistence(timeout: 5), "the caption goes at once, with Settings still open")
        shot(app, settings, "AI, Triage on Apple")
    }

    /// An MCP agent: its key shows once, in the connect command; then it is in
    /// the list, and Revoke takes it out (#540).
    func testAnMCPAgentIsAddedWithItsKeyShownOnceAndRevoked() {
        let app = XCUIApplication()
        app.launchEnvironment["DREAMAIL_DEMO"] = "1"
        app.launchEnvironment["DREAMAIL_UI_TEST"] = "1"
        app.launchEnvironment["DREAMAIL_DEMO_LABELS"] = "small"
        // Any free port, for this launch only.
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES",
                                "-NSQuitAlwaysKeepsWindows", "NO",
                                "-mcp.enabled", "YES", "-mcp.port", "0"]
        app.terminate()
        app.launch()
        addTeardownBlock { app.terminate() }
        XCTAssertTrue(app.windows.firstMatch.appears(timeout: 10))
        app.activate()

        app.descendants(matching: .any).matching(identifier: "accountRail.settings").firstMatch.click()
        let settings = app.windows.matching(NSPredicate(format: "title CONTAINS 'Settings'")).firstMatch
        XCTAssertTrue(settings.appears(timeout: 5))
        settings.descendants(matching: .any).matching(identifier: "settings.pane.ai").firstMatch.click()
        let useOllama = settings.descendants(matching: .any).matching(identifier: "settings.aiUseOllama").firstMatch
        XCTAssertTrue(useOllama.appears(timeout: 5))

        let addAgent = settings.buttons.matching(identifier: "settings.mcp.addAgent").firstMatch
        let scroll = settings.scrollViews.containing(.any, identifier: "settings.aiUseOllama").firstMatch
        for _ in 0..<12 where !addAgent.isHittable {
            scroll.scroll(byDeltaX: 0, deltaY: -400)
        }
        addAgent.click()
        let add = settings.sheets.buttons["Add"].firstMatch
        XCTAssertTrue(add.appears(timeout: 5))
        add.click()
        let snippet = settings.sheets.staticTexts.matching(identifier: "settings.mcp.snippet").firstMatch
        XCTAssertTrue(snippet.appears(timeout: 5))
        let command = (snippet.value as? String ?? "") + snippet.label
        XCTAssertNotNil(command.range(of: "Authorization: Bearer [0-9a-f]{64}", options: .regularExpression))
        settings.sheets.buttons["Done"].firstMatch.click()
        XCTAssertTrue(snippet.waitForNonExistence(timeout: 5))

        let revoke = settings.buttons["Revoke Claude Code"].firstMatch
        XCTAssertTrue(revoke.appears(timeout: 5))
        XCTAssertFalse(settings.staticTexts.containing(NSPredicate(format: "value CONTAINS 'Bearer'")).firstMatch.exists)
        shot(app, settings, "AI, MCP agent")
        revoke.click()
        let confirm = settings.sheets.buttons["Revoke Claude Code"].firstMatch
        XCTAssertTrue(confirm.appears(timeout: 5))
        confirm.click()
        XCTAssertTrue(revoke.waitForNonExistence(timeout: 5))
        shot(app, settings, "AI, MCP agent revoked")
    }
}

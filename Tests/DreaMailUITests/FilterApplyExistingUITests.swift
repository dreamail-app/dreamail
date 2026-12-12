import XCTest

/// Gmail Web's "Also apply filter to N matching conversations": in the demo,
/// a "Skip the Inbox" filter from a row's "Filter messages like this", with
/// the box ticked, archives the matching conversation at once.
final class FilterApplyExistingUITests: XCTestCase {
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["DREAMAIL_DEMO"] = "1"
        app.launchEnvironment["DREAMAIL_UI_TEST"] = "1"
        app.launchEnvironment["DREAMAIL_DEMO_LABELS"] = "small"
        app.launchEnvironment["DREAMAIL_UI_TEST_WINDOW_WIDTH"] = "1024"
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES",
                                "-accentColor", "",
                                "-NSQuitAlwaysKeepsWindows", "NO",
                                "-threadOpenStyle", "readingPane"]
        app.terminate()
        app.launch()
        addTeardownBlock { app.terminate() }
        XCTAssertTrue(app.windows.firstMatch.appears(timeout: 10))
        app.activate()
        return app
    }

    /// The GitHub notification, the demo's only conversation from its sender.
    private func row(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(identifier: "threadRow.you@example.com:t3").firstMatch
    }

    func testAlsoApplyArchivesTheMatchingConversation() {
        let app = launch()
        let inboxRow = row(app)
        XCTAssertTrue(inboxRow.appears(timeout: 10), "the conversation is in the Inbox")
        inboxRow.rightClick()
        let byId = app.menuItems.matching(identifier: "rowMenu.filterLikeThis").firstMatch
        let filter = byId.appears(timeout: 2) ? byId : inboxRow.menuItems["Filter messages like this"]
        XCTAssertTrue(filter.appears(timeout: 5))
        filter.click()
        let create = app.buttons["Create filter"]
        XCTAssertTrue(create.appears(timeout: 5), "the filter editor opens")

        // The actions sit below the criteria and the preview, under the
        // footer until the form scrolls (the switch reads as hittable there).
        let skip = app.switches.matching(identifier: "filterSkipInbox").firstMatch
        XCTAssertTrue(skip.appears(timeout: 5))
        let alsoApply = app.checkBoxes.matching(identifier: "filterAlsoApply").firstMatch
        XCTAssertTrue(alsoApply.appears(timeout: 5))
        let form = app.sheets.firstMatch.scrollViews.firstMatch
        var delta: CGFloat = -200
        for _ in 0..<10 where skip.frame.maxY > alsoApply.frame.minY - 20 {
            let before = skip.frame.minY
            form.scroll(byDeltaX: 0, deltaY: delta)
            if skip.frame.minY > before { delta = -delta }
        }
        XCTAssertLessThan(skip.frame.maxY, alsoApply.frame.minY - 20, "Skip the Inbox is above the footer")
        skip.click()
        XCTAssertEqual(skip.value as? Int, 1)

        let counted = NSPredicate(format: "label == %@", "Also apply filter to 1 matching conversation.")
        expectation(for: counted, evaluatedWith: alsoApply)
        waitForExpectations(timeout: 10)
        XCTAssertEqual(alsoApply.value as? Int, 0, "unticked by default, as in Gmail")
        alsoApply.click()
        create.click()
        XCTAssertTrue(create.waitForNonExistence(timeout: 5), "the editor closes")
        XCTAssertTrue(inboxRow.waitForNonExistence(timeout: 10),
                      "the matching conversation leaves the Inbox")

        app.typeKey("g", modifierFlags: [])
        app.typeKey("a", modifierFlags: [])
        XCTAssertTrue(row(app).appears(timeout: 10), "it is archived, in All Mail")
    }
}

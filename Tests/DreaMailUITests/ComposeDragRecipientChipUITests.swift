import XCTest

/// Gmail: a recipient chip dragged from one field to another moves there; a
/// double click edits it; a click opens its menu (DEC-287). Demo data.
final class ComposeDragRecipientChipUITests: XCTestCase {
    private func openComposeWithChip() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["DREAMAIL_DEMO"] = "1"
        app.launchEnvironment["DREAMAIL_UI_TEST"] = "1"
        app.launchEnvironment["DREAMAIL_DEMO_LABELS"] = "small"
        app.launchEnvironment["DREAMAIL_UI_TEST_WINDOW_WIDTH"] = "1024"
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
        let to = app.textFields.matching(identifier: "addressField.To").firstMatch
        XCTAssertTrue(to.appears(timeout: 5))
        to.click()
        to.typeText("ada@example.com,")
        XCTAssertTrue(element(app, "addressChip.To.ada@example.com").appears(timeout: 5))
        return app
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    /// Gmail: a double click edits a chip.
    func testDoubleClickingAChipEditsIt() {
        let app = openComposeWithChip()
        element(app, "addressChip.To.ada@example.com").doubleClick()
        XCTAssertTrue(UITestWait.until {
            !self.element(app, "addressChip.To.ada@example.com").exists
        }, "the chip opens for editing")
        let to = app.textFields.matching(identifier: "addressField.To").firstMatch
        XCTAssertEqual(to.value as? String, "ada@example.com")
    }

    func testDragChipFromToToCcMovesIt() {
        let app = openComposeWithChip()
        let chip = element(app, "addressChip.To.ada@example.com")
        XCTAssertTrue(chip.appears(timeout: 5))
        app.buttons["Cc"].firstMatch.click()
        let ccField = app.textFields.matching(identifier: "addressField.Cc").firstMatch
        XCTAssertTrue(ccField.appears(timeout: 5))

        chip.click(forDuration: 0.5, thenDragTo: ccField, withVelocity: .slow, thenHoldForDuration: 0.5)

        XCTAssertTrue(element(app, "addressChip.Cc.ada@example.com").appears(timeout: 5),
                      "the chip lands in Cc")
        XCTAssertTrue(UITestWait.until { !self.element(app, "addressChip.To.ada@example.com").exists },
                      "and leaves To")
    }

    /// A click opens the chip's menu: the contact's other address switches
    /// the chip in its place; Copy is there (never clicked: the real clipboard).
    func testChipMenuSwitchesToTheContactsOtherAddress() {
        let app = openComposeWithChip()
        let to = app.textFields.matching(identifier: "addressField.To").firstMatch
        to.typeText("max.first@example.com,lee@example.org,")
        let first = element(app, "addressChip.To.max.first@example.com")
        XCTAssertTrue(first.appears(timeout: 5))
        XCTAssertTrue(element(app, "addressChip.To.lee@example.org").appears(timeout: 5))
        XCTAssertTrue(UITestWait.until(5) { first.label.contains("Max Twomail") },
                      "the chip shows the saved contact's name: \(first.label)")

        first.click()
        let second = app.menuItems["max.second@example.com"].firstMatch
        XCTAssertTrue(second.appears(timeout: 5), "the menu offers the contact's other address")
        let menu = app.menus.containing(NSPredicate(format: "title == %@", "max.second@example.com")).firstMatch
        for title in ["Copy email address", "Edit", "Remove"] {
            XCTAssertTrue(menu.menuItems[title].exists, title)
        }
        // An icon on every item (owner rule), as ContactsPanelUITests.
        let titles = ["max.second@example.com", "Copy email address", "Edit", "Remove"]
        let measured = titles.map { title -> (label: String, runs: [ClosedRange<CGFloat>]) in
            let item = menu.menuItems[title]
            guard let cg = item.screenshot().image.cgImage(forProposedRect: nil, context: nil, hints: nil),
                  cg.width > 0 else { return (title, []) }
            return (title, MenuInk.runs(cg, scale: CGFloat(cg.width) / max(item.frame.width, 1)))
        }
        XCTAssertEqual(MenuInk.problems(measured, minRows: titles.count), [], "an icon on every item")
        second.click()

        let switched = element(app, "addressChip.To.max.second@example.com")
        XCTAssertTrue(switched.appears(timeout: 5), "the chip is now the other address")
        XCTAssertFalse(first.exists)
        let ada = element(app, "addressChip.To.ada@example.com").frame
        let lee = element(app, "addressChip.To.lee@example.org").frame
        XCTAssertTrue(ada.maxX <= switched.frame.minX && switched.frame.maxX <= lee.minX,
                      "it keeps its place: \(ada) \(switched.frame) \(lee)")
    }

}

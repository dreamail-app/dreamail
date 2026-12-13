import XCTest

/// A command rebound to a letter (trash → `d`) runs on the selected row; the
/// list does not type-select the first sender starting with that letter
/// (Gmail has no type-to-select). Demo inbox: t1 is from "Dana Okafor", t7
/// from "Marcus Bell".
final class ReboundShortcutUITests: XCTestCase {
    private func row(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(identifier: "threadRow.you@example.com:\(id)").firstMatch
    }

    func testReboundTrashLetterDeletesAndDoesNotTypeSelect() {
        let app = XCUIApplication()
        app.launchEnvironment["DREAMAIL_DEMO"] = "1"
        app.launchEnvironment["DREAMAIL_UI_TEST"] = "1"
        app.launchEnvironment["DREAMAIL_UI_TEST_WINDOW_WIDTH"] = "1024"
        app.launchEnvironment["DREAMAIL_THREE_PANE_MIN_WIDTH"] = "900"
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES",
                                "-accentColor", "",
                                "-NSQuitAlwaysKeepsWindows", "NO",
                                "-readingPaneHidden", "NO",
                                "-threadOpenStyle", "fullWindow",
                                // The stored overrides {"trash":"d"}, as hex
                                // data: a plain string is not Data.
                                "-keyBindings", "<7b227472617368223a2264227d>",
                                "-fontScale", "1.0"]
        app.terminate()
        app.launch()
        addTeardownBlock { app.terminate() }
        XCTAssertTrue(row(app, "t1").appears(timeout: 10), "demo inbox should load")
        app.activate()

        app.typeKey("j", modifierFlags: [])
        app.typeKey("j", modifierFlags: [])
        app.typeKey("d", modifierFlags: [])
        XCTAssertTrue(row(app, "t7").waitForNonExistence(timeout: 5),
                      "d moves the selected conversation to Trash")
        XCTAssertTrue(row(app, "t1").exists, "the other conversations stay")

        // The cursor stays near t7's place: Return must not open Dana's t1.
        app.typeKey(.return, modifierFlags: [])
        let subject = app.staticTexts.matching(identifier: "threadSubject").firstMatch
        XCTAssertTrue(subject.appears(timeout: 5), "Return opens the selected conversation")
        let text = (subject.value as? String).flatMap { $0.isEmpty ? nil : $0 } ?? subject.label
        XCTAssertNotEqual(text, "Re: Design review Monday",
                          "the selection did not jump to the sender starting with d")
    }

    /// The owner's path: rebind in Settings during the session, close it,
    /// click a row, press the letter.
    func testRebindInSettingsThenPress() {
        let app = XCUIApplication()
        app.launchEnvironment["DREAMAIL_DEMO"] = "1"
        app.launchEnvironment["DREAMAIL_UI_TEST"] = "1"
        app.launchEnvironment["DREAMAIL_UI_TEST_WINDOW_WIDTH"] = "1024"
        app.launchEnvironment["DREAMAIL_THREE_PANE_MIN_WIDTH"] = "900"
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES",
                                "-accentColor", "",
                                "-NSQuitAlwaysKeepsWindows", "NO",
                                "-readingPaneHidden", "NO",
                                "-threadOpenStyle", "readingPane",
                                "-keyBindings", "",
                                "-settingsPane", "shortcuts",
                                "-fontScale", "1.0"]
        app.terminate()
        app.launch()
        addTeardownBlock { app.terminate() }
        XCTAssertTrue(row(app, "t1").appears(timeout: 10), "demo inbox should load")
        app.activate()
        app.typeKey(",", modifierFlags: .command)
        let settings = app.windows.matching(NSPredicate(format: "title CONTAINS 'Settings'")).firstMatch
        XCTAssertTrue(settings.appears(timeout: 5))
        let capsule = settings.buttons["#"].firstMatch
        XCTAssertTrue(capsule.appears(timeout: 5), "Delete's key capsule")
        capsule.click()
        app.typeKey("d", modifierFlags: [])
        XCTAssertTrue(settings.buttons["d"].firstMatch.appears(timeout: 5), "Delete is now d")
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(settings.waitForNonExistence(timeout: 5))
        row(app, "t7").click()
        app.typeKey("d", modifierFlags: [])
        XCTAssertTrue(row(app, "t7").waitForNonExistence(timeout: 5),
                      "d moves the clicked conversation to Trash")
    }
}

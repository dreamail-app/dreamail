import XCTest

/// DEC-217: Archive, Delete and Mark as read picked on a new-mail
/// notification run through the store as the window's own buttons do.
/// Demo inbox: `DREAMAIL_DEMO_NOTIFICATION_ACTIONS` hands those picks to the
/// notification handler a few seconds after launch, as macOS would.
final class NotificationActionsUITests: XCTestCase {
    func testArchiveDeleteAndMarkReadFromANotification() {
        let app = XCUIApplication()
        app.launchEnvironment["DREAMAIL_DEMO"] = "1"
        app.launchEnvironment["DREAMAIL_UI_TEST"] = "1"
        app.launchEnvironment["DREAMAIL_DEMO_LABELS"] = "small"
        app.launchEnvironment["DREAMAIL_DEMO_NOTIFICATION_ACTIONS"] = "archive:t5,trash:t7,markRead:t1"
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES",
                                "-NSQuitAlwaysKeepsWindows", "NO"]
        app.terminate()
        app.launch()
        addTeardownBlock { app.terminate() }
        XCTAssertTrue(app.windows.firstMatch.appears(timeout: 10))

        func row(_ id: String) -> XCUIElement {
            app.descendants(matching: .any)
                .matching(identifier: "threadRow.you@example.com:\(id)").firstMatch
        }
        let t1 = row("t1")
        XCTAssertTrue(t1.appears(timeout: 10), "demo inbox should load")
        XCTAssertTrue(UITestWait.until(15) { t1.label.hasPrefix("Read") },
                      "Mark as read: \(t1.label)")
        XCTAssertTrue(UITestWait.until(10) { !row("t5").exists }, "Archive leaves the Inbox")
        XCTAssertTrue(UITestWait.until(10) { !row("t7").exists }, "Delete leaves the Inbox")
        XCTAssertTrue(row("t2").exists, "other conversations stay")
    }
}

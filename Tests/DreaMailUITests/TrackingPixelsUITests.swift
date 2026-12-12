import XCTest

/// Tracking pixels (DEC-220): demo t8, a newsletter with a 1×1 open pixel.
/// With blocking on (the default) the open message says "Tracking pixels
/// blocked (1)" and the app's own image client asks for nothing; with it
/// off, the note is gone and the same open asks for the pixel, which shows
/// the counter (`demoImageRequestsProbe`, the demo transport's requests)
/// does see a fetch.
final class TrackingPixelsUITests: XCTestCase {
    private func launch(blocking: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["DREAMAIL_DEMO"] = "1"
        app.launchEnvironment["DREAMAIL_UI_TEST"] = "1"
        app.launchEnvironment["DREAMAIL_DEMO_LABELS"] = "small"
        app.launchEnvironment["DREAMAIL_UI_TEST_WINDOW_WIDTH"] = "1024"
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES",
                                "-accentColor", "",
                                "-NSQuitAlwaysKeepsWindows", "NO",
                                "-readingPaneHidden", "NO",
                                "-threadOpenStyle", "readingPane",
                                "-remoteImagePolicy", "always",
                                "-blockTrackingPixels", blocking ? "YES" : "NO",
                                "-fontScale", "1.0"]
        app.terminate()
        app.launch()
        addTeardownBlock { app.terminate() }
        XCTAssertTrue(app.windows.firstMatch.appears(timeout: 10))
        app.activate()
        return app
    }

    private func element(_ app: XCUIApplication, _ identifier: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: identifier).firstMatch
    }

    private func openNewsletter(_ app: XCUIApplication) {
        let back = app.buttons.matching(identifier: "compactBackButton").firstMatch
        if back.exists { back.click() }
        let row = element(app, "threadRow.you@example.com:t8")
        XCTAssertTrue(row.appears(timeout: 10), "demo t8")
        row.click()
        XCTAssertTrue(element(app, "threadSubject").appears(timeout: 5))
    }

    private func requests(_ app: XCUIApplication) -> Int {
        Int(element(app, "demoImageRequestsProbe").label) ?? -1
    }

    func testThePixelIsCountedAndNeverFetched() {
        let app = launch(blocking: true)
        openNewsletter(app)
        let note = element(app, "messageTrackersBlocked")
        XCTAssertTrue(note.appears(timeout: 5), "the header says a pixel was blocked")
        XCTAssertEqual(note.label, "Tracking pixels blocked (1)")
        // The background fetch runs once the body's load ended (at most
        // `HTMLBodyLayout.loadBound`, 5 s); give it that and more.
        RunLoop.current.run(until: Date().addingTimeInterval(8))
        XCTAssertEqual(requests(app), 0, "no request for the pixel")
    }

    func testWithBlockingOffThePixelIsFetched() {
        let app = launch(blocking: false)
        openNewsletter(app)
        let deadline = Date().addingTimeInterval(15)
        while requests(app) < 1, Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        }
        XCTAssertGreaterThanOrEqual(requests(app), 1, "the counter sees the pixel's request")
        XCTAssertFalse(element(app, "messageTrackersBlocked").exists, "no note with blocking off")
    }
}

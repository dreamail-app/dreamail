import XCTest

/// DEC-219, as Gmail web: demo t18 is a phish whose display name is another
/// site's address (the yellow "Be careful with this message" banner) and
/// whose link text names a site it does not go to (the "This link looks
/// suspicious" confirmation on click). "Go back" is chosen, so no browser
/// opens outside the test.
final class DeceptiveLinkWarningUITests: XCTestCase {
    private let account = "you@example.com"

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["DREAMAIL_DEMO"] = "1"
        app.launchEnvironment["DREAMAIL_UI_TEST"] = "1"
        app.launchEnvironment["DREAMAIL_DEMO_LABELS"] = "small"
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES",
                                "-accentColor", "",
                                "-NSQuitAlwaysKeepsWindows", "NO",
                                "-readingPaneHidden", "NO",
                                // The scroll to the t18 row is written for the layout this
                                // suite had before Compact and text size 0.9 became the defaults.
                                "-listDensity", "comfortable", "-fontScale", "1.0",
                                "-threadOpenStyle", "readingPane"]
        app.terminate()
        app.launch()
        addTeardownBlock { app.terminate() }
        XCTAssertTrue(app.windows.firstMatch.appears(timeout: 10))
        app.activate()
        return app
    }

    private func element(_ id: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    /// t18 is the oldest in the Inbox: the wheel goes to a fixed point over
    /// the list (where t1 sits at launch) until its row is on screen.
    private func openT18(_ app: XCUIApplication) {
        let back = app.buttons.matching(identifier: "compactBackButton").firstMatch
        if back.exists { back.click() }
        let anchor = element("threadRow.\(account):t1", in: app)
        XCTAssertTrue(anchor.appears(timeout: 10))
        XCTAssertTrue(UITestWait.until(5) { anchor.isHittable }, "the t1 row is on screen")
        let window = app.windows.firstMatch
        let frame = anchor.frame
        let overList = window.coordinate(withNormalizedOffset: .zero).withOffset(
            CGVector(dx: frame.midX - window.frame.minX, dy: frame.midY - window.frame.minY))
        let row = element("threadRow.\(account):t18", in: app)
        var tries = 0
        while !(row.exists && row.isHittable), tries < 40 {
            overList.scroll(byDeltaX: 0, deltaY: -300)
            tries += 1
        }
        XCTAssertTrue(row.exists && row.isHittable, "the t18 row is on screen")
        row.click()
    }

    func testImpersonationBannerAndSuspiciousLinkConfirmation() {
        let app = launch()
        openT18(app)

        let banner = element("impersonationBanner", in: app)
        XCTAssertTrue(banner.appears(timeout: 10), "the impersonation banner is shown")
        XCTAssertTrue(element("impersonationLooksSafe", in: app).exists, "with Looks safe")

        let link = app.webViews.links.matching(NSPredicate(
            format: "title CONTAINS %@ OR label CONTAINS %@",
            "northbank.example.com", "northbank.example.com")).firstMatch
        XCTAssertTrue(link.appears(timeout: 10), "the deceptive link is in the body")
        XCTAssertTrue(UITestWait.until(5) { link.isHittable }, "the link can be clicked")
        link.click()

        let goBack = app.buttons.matching(NSPredicate(
            format: "identifier == 'deceptiveLinkGoBack' OR title == 'Go back'")).firstMatch
        XCTAssertTrue(goBack.appears(timeout: 5), "the suspicious-link confirmation is shown")
        XCTAssertTrue(app.buttons.matching(NSPredicate(
            format: "identifier == 'deceptiveLinkOpen' OR title == 'Open anyway'")).firstMatch.exists)
        XCTAssertTrue(app.staticTexts.matching(NSPredicate(
            format: "value CONTAINS 'account-check.example.net' OR label CONTAINS 'account-check.example.net'"))
            .firstMatch.exists, "the real destination is named")
        goBack.click()
        XCTAssertTrue(UITestWait.until(5) { !goBack.exists }, "Go back closes the confirmation")

        element("impersonationLooksSafe", in: app).click()
        XCTAssertTrue(UITestWait.until(5) { !banner.exists }, "Looks safe dismisses the banner")
    }
}

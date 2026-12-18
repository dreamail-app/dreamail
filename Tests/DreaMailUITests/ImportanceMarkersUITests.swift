import XCTest

/// Gmail's importance marker (before the sender on narrow rows, after the star
/// on wide ones), and in the reading pane by the subject (no Important chip). Demo inbox: t1 is important, t2 is not; t1 is
/// sent only to the user, t7 to the user and another recipient.
final class ImportanceMarkersUITests: XCTestCase {
    private func launch(density: String = "comfortable", indicators: Bool = false,
                        markers: Bool = true, theme: String = "light",
                        wide: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["DREAMAIL_DEMO"] = "1"
        app.launchEnvironment["DREAMAIL_UI_TEST"] = "1"
        app.launchEnvironment["DREAMAIL_UI_ROW_BUTTONS"] = "1"
        // The CI screen's width on every host, with three panes (narrow rows)
        // when the reading pane shows.
        app.launchEnvironment["DREAMAIL_UI_TEST_WINDOW_WIDTH"] = "1024"
        app.launchEnvironment["DREAMAIL_THREE_PANE_MIN_WIDTH"] = "900"
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES", "-accentColor", "",
                                "-NSQuitAlwaysKeepsWindows", "NO",
                                "-threadOpenStyle", "readingPane", "-readingPaneHidden", wide ? "YES" : "NO",
                                "-listDensity", density, "-appTheme", theme,
                                // Narrow rows depend on the text size: not the default (0.9).
                                "-fontScale", "1.0",
                                "-showPersonalLevelIndicators", indicators ? "YES" : "NO",
                                "-showImportanceMarkers", markers ? "YES" : "NO"]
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

    private func row(_ app: XCUIApplication, _ t: String) -> XCUIElement {
        element(app, "threadRow.you@example.com:\(t)")
    }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    private func marker(_ r: XCUIElement) -> XCUIElement {
        r.descendants(matching: .any).matching(identifier: "rowImportant").firstMatch
    }

    func testRowMarkerShowsStateAndToggles() {
        let app = launch()
        let r1 = row(app, "t1"), r2 = row(app, "t2")
        XCTAssertTrue(r1.appears(timeout: 10))
        XCTAssertEqual(marker(r1).label, "Mark as not important")
        XCTAssertEqual(marker(r1).value as? String, "Important")
        XCTAssertEqual(marker(r2).label, "Mark as important")
        XCTAssertEqual(marker(r2).value as? String, "Not important")
        let sender = r2.descendants(matching: .any).matching(identifier: "rowSender").firstMatch
        XCTAssertLessThan(marker(r2).frame.maxX, sender.frame.minX, "narrow row: the marker leads the sender")
        XCTAssertEqual(marker(r2).frame.midY, sender.frame.midY, accuracy: 6, "on the sender line")
        shot(app, "light-narrow-markers")

        marker(r2).click()
        XCTAssertTrue(UITestWait.until { self.marker(self.row(app, "t2")).value as? String == "Important" },
                      "a click marks the conversation important")
    }

    /// Narrow rows keep sender, subject and snippet aligned, with or without a
    /// marker column, and the marker never overlaps the check or the unread dot.
    func testNarrowRowsKeepTheLeftEdgeAligned() {
        for (markers, indicators) in [(true, false), (true, true), (false, false)] {
            let app = launch(indicators: indicators, markers: markers)
            for t in ["t1", "t2"] {
                let r = row(app, t)
                XCTAssertTrue(r.appears(timeout: 10))
                let sender = r.descendants(matching: .any).matching(identifier: "rowSender").firstMatch
                let subject = r.descendants(matching: .any).matching(identifier: "rowSubject").firstMatch
                XCTAssertEqual(sender.frame.minX, subject.frame.minX, accuracy: 2, "markers=\(markers) \(t)")
                let check = r.descendants(matching: .any).matching(identifier: "rowCheck").firstMatch
                XCTAssertTrue(check.exists, "the selection circle is visible without hover")
                XCTAssertLessThanOrEqual(check.frame.maxX, sender.frame.minX)
                if markers { XCTAssertGreaterThanOrEqual(marker(r).frame.minX, check.frame.maxX - 1) }
            }
            app.terminate()
        }
    }

    func testHeaderHasMarkerAndNoImportantChip() {
        let app = launch()
        XCTAssertTrue(row(app, "t1").appears(timeout: 10))
        row(app, "t1").click()
        let m = element(app, "threadImportant")
        XCTAssertTrue(m.appears(timeout: 10))
        XCTAssertEqual(m.value as? String, "Important")
        XCTAssertFalse(element(app, "labelChip.search.IMPORTANT").exists, "no Important chip")
        m.click()
        XCTAssertTrue(UITestWait.until { self.element(app, "threadImportant").value as? String == "Not important" })
    }

    func testCompactDensityKeepsTheMarker() {
        let app = launch(density: "compact")
        XCTAssertTrue(marker(row(app, "t1")).appears(timeout: 10))
    }

    /// Markers and indicators on: one marker per row, as in Gmail web (DEC-196).
    /// Its shape follows the level and its fill the importance; a click still
    /// toggles importance.
    func testIndicatorsOnMergeIntoTheMarker() {
        let off = launch()
        XCTAssertTrue(row(off, "t1").appears(timeout: 10))
        XCTAssertEqual(marker(row(off, "t1")).value as? String, "Important", "indicators off by default")
        off.terminate()
        let app = launch(indicators: true)
        let r1 = row(app, "t1")
        XCTAssertTrue(r1.appears(timeout: 10))
        XCTAssertFalse(element(app, "rowPersonalLevel").exists, "no separate indicator column")
        XCTAssertEqual(r1.descendants(matching: .any).matching(identifier: "rowImportant").count, 1)
        XCTAssertEqual(marker(r1).value as? String, "Important. Sent only to me")
        let v7 = { self.marker(self.row(app, "t7")).value as? String ?? "" }
        XCTAssertTrue(v7().hasSuffix(". Sent to me and others"), v7())
        let before = v7()
        marker(row(app, "t7")).click()
        XCTAssertTrue(UITestWait.until { v7() != before && v7().hasSuffix(". Sent to me and others") },
                      "a click toggles importance and keeps the level")
    }

    /// Indicators without markers: the chevrons only, not clickable.
    func testIndicatorsWithoutMarkersShowChevronsOnly() {
        let app = launch(indicators: true, markers: false)
        let r1 = row(app, "t1")
        XCTAssertTrue(r1.appears(timeout: 10))
        XCTAssertFalse(element(app, "rowImportant").exists)
        let ind = r1.descendants(matching: .any).matching(identifier: "rowPersonalLevel").firstMatch
        XCTAssertEqual(ind.label, "Sent only to me")
        let g = row(app, "t7").descendants(matching: .any).matching(identifier: "rowPersonalLevel").firstMatch
        XCTAssertEqual(g.label, "Sent to me and others")
    }

    func testMarkersOffHidesThem() {
        let app = launch(markers: false)
        XCTAssertTrue(row(app, "t1").appears(timeout: 10))
        XCTAssertFalse(element(app, "rowImportant").exists)
    }

    /// Wide single-line layout: [check] [star] [marker] sender, as in Gmail web.
    func testWideListPutsTheMarkerRightAfterTheStar() {
        let app = launch(indicators: true, wide: true)
        let r = row(app, "t2")
        XCTAssertTrue(r.appears(timeout: 10))
        let star = r.descendants(matching: .any).matching(identifier: "rowStar").firstMatch
        let m = marker(r)
        let sender = r.descendants(matching: .any).matching(identifier: "rowSender").firstMatch
        XCTAssertTrue(m.exists)
        XCTAssertGreaterThan(m.frame.minX, star.frame.maxX - 1, "the marker is right of the star")
        XCTAssertLessThan(m.frame.minX - star.frame.maxX, 16, "and right after it")
        if sender.exists { XCTAssertLessThan(m.frame.maxX, sender.frame.minX) }
        let a = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        a.name = "light-wide-indicators"
        a.lifetime = .keepAlways
        add(a)
    }
}

import XCTest

/// Starring or unstarring a conversation in the inbox with Priority on moves
/// its row between the Priority section and the date groups. The row stays
/// selected, the list scrolls to it, the reading pane stays on it and `j`
/// continues from the new position (manual check C-460).
/// Demo inbox: t1 and t7 are starred (Priority); t6 is not.
final class PriorityStarSelectionUITests: XCTestCase {
    private func row(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(identifier: "threadRow.you@example.com:\(id)").firstMatch
    }

    /// The list row (an outline row or cell) that holds the thread row.
    private func isSelected(_ app: XCUIApplication, _ id: String) -> Bool {
        let key = "threadRow.you@example.com:\(id)"
        let rows = app.outlineRows.containing(.any, identifier: key).firstMatch
        let cells = app.cells.containing(.any, identifier: key).firstMatch
        return (rows.exists && rows.isSelected) || (cells.exists && cells.isSelected)
    }

    private enum Way { case key, rowStar, headerStar }

    /// `s`, the star in the (selected) row, or the open message's header star.
    private func press(_ app: XCUIApplication, _ id: String, _ way: Way) {
        switch way {
        case .key:
            app.typeKey("s", modifierFlags: [])
        case .rowStar:
            row(app, id).descendants(matching: .any).matching(identifier: "rowStar").firstMatch.click()
        case .headerStar:
            let star = app.descendants(matching: .any).matching(identifier: "messageHeaderStar").firstMatch
            XCTAssertTrue(star.appears(timeout: 5), "the message header's star")
            star.click()
        }
    }

    private func launch(rowButtons: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["DREAMAIL_DEMO"] = "1"
        app.launchEnvironment["DREAMAIL_UI_TEST"] = "1"
        if rowButtons { app.launchEnvironment["DREAMAIL_UI_ROW_BUTTONS"] = "1" }
        app.launchEnvironment["DREAMAIL_UI_TEST_WINDOW_WIDTH"] = "1024"
        app.launchEnvironment["DREAMAIL_THREE_PANE_MIN_WIDTH"] = "900"
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES",
                                "-accentColor", "",
                                "-NSQuitAlwaysKeepsWindows", "NO",
                                "-readingPaneHidden", "NO",
                                "-threadOpenStyle", "readingPane",
                                "-priorityMode", "starred",
                                "-groupBy", "date",
                                "-fontScale", "1.0"]
        app.terminate()
        app.launch()
        addTeardownBlock { app.terminate() }
        XCTAssertTrue(row(app, "t1").appears(timeout: 10), "demo inbox should load")
        app.activate()
        return app
    }

    private func subject(_ app: XCUIApplication) -> String {
        let el = app.staticTexts.matching(identifier: "threadSubject").firstMatch
        _ = el.appears(timeout: 5)
        return (el.value as? String).flatMap { $0.isEmpty ? nil : $0 } ?? el.label
    }

    /// Frames on screen: thread rows (id, frame) and section headers' bottom edges.
    private func layout(_ app: XCUIApplication) -> (rows: [(id: String, frame: CGRect)], headerBottom: CGFloat?) {
        guard let root = try? app.snapshot() else { return ([], nil) }
        var rows: [(id: String, frame: CGRect)] = []
        var headers: [CGRect] = []
        func walk(_ n: XCUIElementSnapshot) {
            if !n.frame.isEmpty {
                if n.identifier.hasPrefix("threadRow.") {
                    rows.append((String(n.identifier.split(separator: ":").last ?? ""), n.frame))
                } else if n.identifier.hasPrefix("threadSectionHeader.") {
                    headers.append(n.frame)
                }
            }
            n.children.forEach(walk)
        }
        walk(root)
        var seen = Set<String>()
        let unique = rows.sorted { $0.frame.minY < $1.frame.minY }.filter { seen.insert($0.id).inserted }
        return (unique, headers.min { $0.minY < $1.minY }?.maxY)
    }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    /// The row is selected, fully on screen and not under the topmost section
    /// header, and the reading pane shows `title`.
    private func assertSettled(_ app: XCUIApplication, _ id: String, title: String,
                               file: StaticString = #filePath, line: UInt = #line) {
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        shot(app, "after-\(id)")
        XCTAssertTrue(UITestWait.until(5) { isSelected(app, id) },
                      "\(id) stays selected after the move", file: file, line: line)
        let window = app.windows.firstMatch.frame
        let l = layout(app)
        guard let frame = l.rows.first(where: { $0.id == id })?.frame else {
            return XCTFail("\(id) is not on screen after the move", file: file, line: line)
        }
        let top = max(window.minY, l.headerBottom ?? window.minY)
        XCTAssertGreaterThanOrEqual(frame.minY, top - 1,
                                    "\(id) is under the section header: \(frame), top \(top)",
                                    file: file, line: line)
        XCTAssertLessThanOrEqual(frame.maxY, window.maxY + 1,
                                 "\(id) is below the window: \(frame) in \(window)",
                                 file: file, line: line)
        XCTAssertEqual(subject(app), title, "the reading pane stays on \(id)", file: file, line: line)
    }

    /// `j` leaves the moved row for another one, not for the row above it.
    private func assertJGoesDown(_ app: XCUIApplication, from id: String,
                                 file: StaticString = #filePath, line: UInt = #line) {
        let ids = layout(app).rows.map(\.id)
        let above = ids.firstIndex(of: id).flatMap { $0 > 0 ? ids[$0 - 1] : nil }
        app.typeKey("j", modifierFlags: [])
        XCTAssertTrue(UITestWait.until(5) { !self.isSelected(app, id) },
                      "j leaves \(id)", file: file, line: line)
        if let above {
            XCTAssertFalse(isSelected(app, above), "j went up to \(above), not down from \(id)",
                           file: file, line: line)
        }
    }

    /// Unstar t7 (Priority, second row): it drops to Yesterday, still selected.
    private func unstar(_ way: Way) {
        let app = launch(rowButtons: way == .rowStar)
        row(app, "t7").click()
        let title = "Intro: you <> Sarah at Northwind"
        XCTAssertEqual(subject(app), title)
        shot(app, "before")
        press(app, "t7", way)
        assertSettled(app, "t7", title: title)
        assertJGoesDown(app, from: "t7")
    }

    /// Wheel-scroll the list down until the Priority rows are off screen while t6
    /// is still visible, so t6's new place in Priority is above the visible area.
    private func scrollListPastPriority(_ app: XCUIApplication) {
        let window = app.windows.firstMatch.frame
        func visible(_ id: String) -> Bool {
            layout(app).rows.first { $0.id == id }.map { window.contains($0.frame) } ?? false
        }
        // One point, taken before the first scroll: the rows move under later ones.
        guard let over = app.threadListPoint() else { return XCTFail("no thread row on screen") }
        var tries = 0
        while visible("t7"), tries < 8 {
            over.scroll(byDeltaX: 0, deltaY: -60)
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
            tries += 1
        }
        XCTAssertFalse(visible("t7"), "the list scrolled past Priority")
        XCTAssertTrue(visible("t6"), "t6 is still on screen")
    }

    /// Star t6 (not in Priority, far down): it jumps up, still selected.
    private func star(_ way: Way) {
        let app = launch(rowButtons: way == .rowStar)
        var tries = 0
        while !row(app, "t6").isHittable, tries < 10 { app.typeKey("j", modifierFlags: []); tries += 1 }
        row(app, "t6").click()
        let title = "Reminder: Board sync at 2pm"
        XCTAssertEqual(subject(app), title)
        if way == .headerStar { scrollListPastPriority(app) }
        shot(app, "before")
        press(app, "t6", way)
        assertSettled(app, "t6", title: title)
        assertJGoesDown(app, from: "t6")
    }

    func testUnstarWithKeyKeepsSelectionAndJ() { unstar(.key) }
    func testUnstarWithRowStarKeepsSelection() { unstar(.rowStar) }
    func testStarWithRowStarKeepsSelection() { star(.rowStar) }
    func testStarWithHeaderStarKeepsSelection() { star(.headerStar) }
}

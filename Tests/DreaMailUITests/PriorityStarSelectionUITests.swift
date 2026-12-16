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

    /// `s`, or the star in the (selected) row.
    private func press(_ app: XCUIApplication, _ row: XCUIElement, rowButton: Bool) {
        if rowButton {
            row.descendants(matching: .any).matching(identifier: "rowStar").firstMatch.click()
        } else {
            app.typeKey("s", modifierFlags: [])
        }
    }

    private func launch(groupBy: String, rowButtons: Bool = false) -> XCUIApplication {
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
                                "-groupBy", groupBy,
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

    /// Row ids on screen, top to bottom.
    private func order(_ app: XCUIApplication) -> [String] {
        guard let root = try? app.snapshot() else { return [] }
        var found: [(String, CGFloat)] = []
        func walk(_ n: XCUIElementSnapshot) {
            if n.identifier.hasPrefix("threadRow."), !n.frame.isEmpty {
                found.append((String(n.identifier.split(separator: ":").last ?? ""), n.frame.minY))
            }
            n.children.forEach(walk)
        }
        walk(root)
        var seen = Set<String>()
        return found.sorted { $0.1 < $1.1 }.map(\.0).filter { seen.insert($0).inserted }
    }

    private func shot(_ app: XCUIApplication, _ name: String) {
        let a = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        a.name = name
        a.lifetime = .keepAlways
        add(a)
    }

    /// The row is selected, on screen and the reading pane shows `title`.
    private func assertSettled(_ app: XCUIApplication, _ id: String, title: String,
                               file: StaticString = #filePath, line: UInt = #line) {
        let r = row(app, id)
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))
        shot(app, "after-\(id)")
        XCTAssertTrue(UITestWait.until(5) { isSelected(app, id) },
                      "\(id) stays selected after the move", file: file, line: line)
        let window = app.windows.firstMatch.frame
        XCTAssertTrue(UITestWait.until(5) { window.contains(r.frame) },
                      "the list scrolled to \(id): \(r.frame) in \(window)", file: file, line: line)
        XCTAssertEqual(subject(app), title, "the reading pane stays on \(id)", file: file, line: line)
    }

    /// Unstar t7 (Priority, second row): it drops to Yesterday, still selected.
    func testUnstarKeepsSelectionAndScrolls() { unstar(groupBy: "date") }
    func testUnstarWithRowStarKeepsSelection() { unstar(groupBy: "date", rowButton: true) }
    func testStarWithRowStarKeepsSelection() { star(groupBy: "date", rowButton: true) }
    func testUnstarKeepsSelectionAndScrollsGroupedByStarred() { unstar(groupBy: "starred") }

    private func unstar(groupBy: String, rowButton: Bool = false) {
        let app = launch(groupBy: groupBy, rowButtons: rowButton)
        row(app, "t7").click()
        let title = "Intro: you <> Sarah at Northwind"
        XCTAssertEqual(subject(app), title)
        shot(app, "before")
        press(app, row(app, "t7"), rowButton: rowButton)
        assertSettled(app, "t7", title: title)
        let ids = order(app)
        XCTAssertFalse(ids.prefix(2).contains("t7"), "t7 left Priority: \(ids)")
        // j goes to the row below its new place.
        guard let i = ids.firstIndex(of: "t7"), i + 1 < ids.count else {
            return XCTFail("no row below t7: \(ids)")
        }
        app.typeKey("j", modifierFlags: [])
        XCTAssertTrue(UITestWait.until(5) { self.isSelected(app, ids[i + 1]) },
                      "j selects \(ids[i + 1]), the row below t7's new place")
    }

    /// Star t6 (not in Priority, far down): it jumps up, still selected.
    func testStarKeepsSelectionAndScrolls() { star(groupBy: "date") }
    func testStarKeepsSelectionAndScrollsGroupedByStarred() { star(groupBy: "starred") }

    private func star(groupBy: String, rowButton: Bool = false) {
        let app = launch(groupBy: groupBy, rowButtons: rowButton)
        var tries = 0
        while !row(app, "t6").isHittable, tries < 10 { app.typeKey("j", modifierFlags: []); tries += 1 }
        row(app, "t6").click()
        let title = "Reminder: Board sync at 2pm"
        XCTAssertEqual(subject(app), title)
        shot(app, "before")
        press(app, row(app, "t6"), rowButton: rowButton)
        assertSettled(app, "t6", title: title)
        let ids = order(app)
        XCTAssertTrue(ids.prefix(3).contains("t6"), "t6 joined Priority: \(ids)")
        guard let i = ids.firstIndex(of: "t6"), i + 1 < ids.count else {
            return XCTFail("no row below t6: \(ids)")
        }
        app.typeKey("j", modifierFlags: [])
        XCTAssertTrue(UITestWait.until(5) { self.isSelected(app, ids[i + 1]) },
                      "j selects \(ids[i + 1]), the row below t6's new place")
    }
}

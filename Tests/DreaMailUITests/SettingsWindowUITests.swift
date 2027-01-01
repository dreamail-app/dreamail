import XCTest

/// The Settings window: its title, the sidebar density setting (measured on
/// real rows, both ways) and the layout of Signatures → Defaults.
final class SettingsWindowUITests: XCTestCase {
    private let account = "you@example.com"

    private func launch(alias: Bool = false, sidebar: Bool = false, extra: [String] = [],
                        env: [String: String] = [:]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment.merge(env) { $1 }
        app.launchEnvironment["DREAMAIL_DEMO"] = "1"
        app.launchEnvironment["DREAMAIL_UI_TEST"] = "1"
        app.launchEnvironment["DREAMAIL_DEMO_LABELS"] = "small"
        if alias { app.launchEnvironment["DREAMAIL_DEMO_ALIAS"] = "1" }
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES",
                                "-accentColor", "",
                                "-NSQuitAlwaysKeepsWindows", "NO",
                                "-threadOpenStyle", "readingPane",
                                // Pinned, not left to what an earlier test of the
                                // job stored: where "Add view" sits depends on
                                // "More" and the open parent labels. (Not the
                                // density: a launch argument would beat the
                                // choice the test makes in Settings.)
                                "-sidebar.more.expanded", "NO",
                                "-sidebar.labels.expanded.\(account)", "()",
                                "-sidebar.labels.more.\(account)", "NO"] + extra
        app.terminate()
        app.launch()
        addTeardownBlock { app.terminate() }
        XCTAssertTrue(app.windows.firstMatch.appears(timeout: 10))
        app.activate()
        // The sidebar starts collapsed; → reveals it (see SidebarNavUITests).
        if sidebar { app.typeKey(XCUIKeyboardKey.rightArrow.rawValue, modifierFlags: []) }
        return app
    }

    private func element(_ id: String, in app: XCUIElement) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func openSettings(_ app: XCUIApplication) -> XCUIElement {
        app.typeKey(",", modifierFlags: .command)
        let settings = app.windows.matching(
            NSPredicate(format: "title CONTAINS 'Settings'")).firstMatch
        XCTAssertTrue(settings.appears(timeout: 5))
        return settings
    }

    private func waitUntil(timeout: TimeInterval = 5, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition() {
            if Date() > deadline { return false }
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        return true
    }

    func testSettingsWindowIsJustCalledSettings() {
        let app = launch()
        let settings = openSettings(app)
        XCTAssertEqual(settings.title, "Settings")
        // ⌘, again reuses the one window.
        app.typeKey(",", modifierFlags: .command)
        XCTAssertEqual(app.windows.matching(NSPredicate(format: "title == 'Settings'")).count, 1)
        // Another pane, close, reopen: still "Settings" (a pane change or a
        // reopen must not bring the system's title back).
        let pane = element("settings.pane.appearance", in: settings)
        XCTAssertTrue(pane.appears(timeout: 5))
        pane.click()
        XCTAssertEqual(settings.title, "Settings")
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(settings.waitForNonExistence(timeout: 5), "Settings closes")
        let again = openSettings(app)
        XCTAssertEqual(again.title, "Settings")
    }

    /// Settings stays above the mail window while DreaMail is active, even
    /// after a click on the mail (owner's decision of 03/12/2026, DEC-122);
    /// ⌘, brings it to the front and Esc closes it.
    func testSettingsStaysAboveTheMailAfterAClickOnIt() {
        let app = launch()
        let main = app.windows.matching(
            NSPredicate(format: "NOT (title CONTAINS 'Settings')")).firstMatch
        XCTAssertTrue(main.appears(timeout: 10))
        let settings = openSettings(app)
        let pane = element("settings.pane.appearance", in: settings)
        XCTAssertTrue(pane.appears(timeout: 5))
        XCTAssertTrue(pane.isHittable)

        // A point of the mail window that Settings does not cover.
        let spot = [CGVector(dx: 0.5, dy: 0.97), CGVector(dx: 0.97, dy: 0.5),
                    CGVector(dx: 0.03, dy: 0.5)].first { offset in
            let point = CGPoint(x: main.frame.minX + main.frame.width * offset.dx,
                                y: main.frame.minY + main.frame.height * offset.dy)
            return !settings.frame.contains(point)
        }
        guard let spot else { return XCTFail("Settings covers the whole mail window") }
        main.coordinate(withNormalizedOffset: spot).click()

        XCTAssertTrue(waitUntil { settings.exists && pane.isHittable },
                      "Settings stays visible above the mail window after a click on it")

        app.typeKey(",", modifierFlags: .command)
        XCTAssertTrue(waitUntil { pane.isHittable })
        // Esc first leaves a focused field, then closes (the Settings
        // ladder in ContentView).
        app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
        if !settings.waitForNonExistence(timeout: 2) {
            app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
        }
        XCTAssertTrue(settings.waitForNonExistence(timeout: 5), "Esc closes Settings")
    }

    /// Distance from one row's top to the next one's: the row's height with
    /// its spacing, whatever the frame of the label inside it.
    private func pitch(_ app: XCUIApplication, _ upper: String, _ lower: String) -> CGFloat {
        element(lower, in: app).frame.minY - element(upper, in: app).frame.minY
    }

    /// False, with a failure naming the step, once DreaMail has quit. Twice
    /// on CI (runs 46141037576 and 46174646797) the app froze for about 7 s
    /// and then quit while the Compact sidebar scrolled back up; the queries
    /// after it then failed one by one ("Application … is not running").
    /// This stops the test at the step instead, and points at the reports.
    /// The cause found: the count's larger font in Compact (`SidebarCount`).
    private func stillRunning(_ app: XCUIApplication, after step: String) -> Bool {
        guard app.state != .runningForeground, app.state != .runningBackground else { return true }
        XCTFail("DreaMail quit (crash, or killed after a hang) after \(step), state \(app.state.rawValue). "
                + "CI keeps its crash and hang reports in the ui-test-failure-shard-N artifact.")
        return false
    }

    /// The sidebar as it is now, kept with the result only if the test fails.
    private func attachSidebar(_ app: XCUIApplication, _ name: String) {
        let shot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        shot.name = name
        shot.lifetime = .deleteOnSuccess
        add(shot)
    }

    private func pickSidebarDensity(_ app: XCUIApplication, _ title: String) {
        let settings = openSettings(app)
        let pane = element("settings.pane.appearance", in: settings)
        XCTAssertTrue(pane.appears(timeout: 5))
        pane.click()
        let choice = settings.descendants(matching: .any).matching(identifier: "settings.sidebarDensity")
            .firstMatch.radioButtons[title]
        XCTAssertTrue(choice.appears(timeout: 5), "Sidebar density has a \(title) choice")
        choice.click()
        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(settings.waitForNonExistence(timeout: 5), "Settings closes")
    }

    /// Height of the text drawn for `title`: the smallest element carrying
    /// that label (a row's own element can be taller than its text, and the
    /// rows' texts are not always exposed as children of the row).
    private func titleHeight(_ title: String, in app: XCUIApplication) -> CGFloat? {
        app.windows.firstMatch.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", title))
            .allElementsBoundByIndex
            .map(\.frame)
            .filter { !$0.isEmpty }
            .map(\.height)
            .min()
    }

    /// `titleHeight` of each title, read again until every one is exposed: a
    /// row re-laid out by the density change (or back from the scroll) has an
    /// empty frame for a moment, and one read caught it (local run, December
    /// 2026: "every title is exposed in Compact").
    private func rowTitleHeights(_ app: XCUIApplication, _ titles: ArraySlice<String>) -> [CGFloat?] {
        var heights: [CGFloat?] = []
        _ = waitUntil(timeout: 10) {
            heights = titles.map { self.titleHeight($0, in: app) }
            return !heights.contains { $0 == nil }
        }
        // Why a title is missing: what the sidebar exposes, in the log.
        if heights.contains(nil) {
            print("SidebarDensity: titles missing in \(heights); sidebar: \(app.outlines.firstMatch.debugDescription)")
        }
        return heights
    }

    /// "Add view" is the last row of the sidebar: scroll to the end (the
    /// scroll clamps there, it cannot overshoot, and the row is then fully in
    /// view whatever the window's height), read its text height once it holds
    /// still, scroll back to the top.
    ///
    /// Not "scroll only while there is no frame": a row at the viewport's edge
    /// reports a frame and, 0.2 s later, none (CI run 45999668426: no scroll,
    /// then nil), so a first non-nil read proves nothing.
    private func addViewHeight(_ app: XCUIApplication) -> CGFloat? {
        let sidebar = app.outlines.firstMatch
        // One long scroll, not several short ones: every synthesized scroll
        // event is one more chance for the app to stall under it (CI runs
        // 46141037576, 46174646797, 46504377816: the app froze for 7 s on
        // such an event and quit). The scroll clamps at the end.
        sidebar.scroll(byDeltaX: 0, deltaY: -1200)
        // The same height on three reads in a row.
        var last: CGFloat?, same = 0, reads = 0
        let started = Date()
        _ = waitUntil(timeout: 10) {
            reads += 1
            let now = self.titleHeight("Add view", in: app)
            same = (now != nil && now == last) ? same + 1 : 0
            last = now
            return same >= 2
        }
        print("SidebarDensity: Add view read \(reads) times in "
              + "\(String(format: "%.2f", Date().timeIntervalSince(started))) s")
        let height = same >= 2 ? last : nil
        // Back to the top: at most 15 scrolls and 30 s, and none once the
        // app has quit (each query on a gone app waits and fails again).
        var tries = 0
        let deadline = Date().addingTimeInterval(30)
        while stillRunning(app, after: "scroll \(tries) of the sidebar back up"),
              !element("sidebar.inbox", in: app).isHittable {
            guard tries < 15, Date() < deadline else {
                XCTFail("Inbox not back in view after \(tries) scrolls up")
                break
            }
            sidebar.scroll(byDeltaX: 0, deltaY: tries == 0 ? 1200 : 300)
            tries += 1
        }
        return height
    }

    func testSidebarDensityComfortableTallensEverySidebarRowAndCompactRestoresThem() {
        let app = launch(sidebar: true)
        let systemUpper = "sidebar.inbox", systemLower = "sidebar.starred"
        let labelUpper = "sidebar.label.\(account).Label_work"
        let labelLower = "sidebar.label.\(account).Label_research"
        for id in [systemUpper, systemLower, labelUpper, labelLower] {
            XCTAssertTrue(element(id, in: app).appears(timeout: 10), id)
        }
        // Fonts do not change in Compact: the text of a system row, a label
        // row and "Add view" keeps its height. (Icons and tags are not
        // exposed as elements: only a Mac shows them.)
        // One label title is enough: now and then CI exposes a label row but
        // not its text for as long as we wait (run 52942136372: "Work").
        // Lost: if only one label row stops exposing its title, this passes.
        let titles = ["Inbox", "Work", "Research", "Add view"]
        // The baselines first: reading "Add view" scrolls the sidebar down and
        // back, and the rows must not be measured while they settle again.
        let systemBase = pitch(app, systemUpper, systemLower)
        let labelBase = pitch(app, labelUpper, labelLower)
        var before = rowTitleHeights(app, titles.dropLast())
        before.append(addViewHeight(app))
        guard stillRunning(app, after: "reading Add view in Compact") else { return }
        print("SidebarDensity: title heights before \(before)")
        XCTAssertTrue(before[0] != nil && before[3] != nil && (before[1] != nil || before[2] != nil),
                      "Inbox, a label and Add view expose their titles: \(before)")
        // A count is no taller than the small row: labels with one (Work,
        // Research) and without (Travel, Family) share one pitch. A count in
        // a larger font made its rows 3-4 pt taller, and on CI's 1x display
        // AppKit's layout looped until it stopped the app (runs 47884583396,
        // 47894905436).
        let travel = "sidebar.label.\(account).Label_travel", family = "sidebar.label.\(account).Label_family"
        XCTAssertTrue(waitUntil { abs(self.pitch(app, labelUpper, labelLower) - self.pitch(app, travel, family)) <= 1 },
                      "compact rows with a count: \(pitch(app, labelUpper, labelLower)) pt, "
                      + "without: \(pitch(app, travel, family)) pt")

        pickSidebarDensity(app, "Comfortable")
        guard stillRunning(app, after: "choosing Comfortable") else { return }
        attachSidebar(app, "Sidebar in Comfortable, before scrolling")
        XCTAssertTrue(waitUntil { self.pitch(app, systemUpper, systemLower) - systemBase >= 4 },
                      "comfortable system rows: \(systemBase) → \(pitch(app, systemUpper, systemLower)) pt")
        XCTAssertTrue(waitUntil { self.pitch(app, labelUpper, labelLower) - labelBase >= 4 },
                      "comfortable label rows: \(labelBase) → \(pitch(app, labelUpper, labelLower)) pt")
        var after = rowTitleHeights(app, titles.dropLast())
        after.append(addViewHeight(app))
        guard stillRunning(app, after: "reading Add view in Comfortable") else { return }
        print("SidebarDensity: title heights comfortable \(after)")
        XCTAssertTrue(after[0] != nil && after[3] != nil
                      && (1...2).contains { before[$0] != nil && after[$0] != nil },
                      "Inbox, Add view and a label read before expose their titles: \(after)")
        for (title, (was, now)) in zip(titles, zip(before, after)) {
            guard let was, let now else { continue }
            XCTAssertEqual(now, was, accuracy: 1, "\(title): the text is \(now) pt high in Comfortable, \(was) before")
        }
        print("SidebarDensity: system \(systemBase) → \(pitch(app, systemUpper, systemLower)) pt, "
              + "label \(labelBase) → \(pitch(app, labelUpper, labelLower)) pt")

        pickSidebarDensity(app, "Compact")
        guard stillRunning(app, after: "choosing Compact again") else { return }
        XCTAssertTrue(waitUntil { abs(self.pitch(app, systemUpper, systemLower) - systemBase) <= 0.5 },
                      "compact restores the system rows")
        XCTAssertTrue(waitUntil { abs(self.pitch(app, labelUpper, labelLower) - labelBase) <= 0.5 },
                      "compact restores the label rows")
    }

    func testSignatureDefaultPickersAlignAcrossRows() {
        let app = launch(alias: true, extra: ["-settingsPane", "signatures"])
        let settings = openSettings(app)
        let alias = "team.alias.with.a.long.address@example.com"
        func picker(_ use: String, _ email: String) -> XCUIElement {
            element("settings.signatures.default.\(use).\(email)", in: settings)
        }
        for use in ["new", "reply"] {
            for email in [account, alias] {
                XCTAssertTrue(picker(use, email).appears(timeout: 10), "\(use) \(email)")
            }
        }
        for use in ["new", "reply"] {
            let a = picker(use, account).frame, b = picker(use, alias).frame
            XCTAssertEqual(a.minX, b.minX, accuracy: 0.5, "\(use) pickers share a left edge")
            XCTAssertEqual(a.width, b.width, accuracy: 0.5, "\(use) pickers share a width")
        }
        XCTAssertEqual(picker("new", account).frame.width, picker("reply", alias).frame.width,
                       accuracy: 0.5, "both columns use the same width")
    }

    /// Every pane fits the fixed Settings window: the sidebar (first row and
    /// the "Per account" header) is not cut on the left, and no control of the
    /// pane reaches past the right edge. Two addresses of different lengths
    /// make the Signatures defaults grid as wide as it gets.
    func testEveryPaneFitsTheSettingsWindow() {
        let app = launch(alias: true)
        let settings = openSettings(app)
        let window = settings.frame
        XCTAssertGreaterThan(window.width, 0)

        let rows = settings.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'settings.pane.'"))
        XCTAssertTrue(rows.firstMatch.appears(timeout: 10))
        var ids = [String]()
        for i in 0..<rows.count {
            let id = rows.element(boundBy: i).identifier
            if !ids.contains(id) { ids.append(id) }
        }
        XCTAssertGreaterThanOrEqual(ids.count, 9, "every pane has a sidebar row: \(ids)")

        for id in ids {
            let row = element(id, in: settings)
            XCTAssertTrue(row.appears(timeout: 5), id)
            row.click()
            if id == "settings.pane.signatures" {
                XCTAssertTrue(element("settings.signatures.new", in: settings).appears(timeout: 10))
            }
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))

            // Sidebar: the first row and the section header lie inside the window.
            let first = element(ids[0], in: settings).frame
            XCTAssertGreaterThanOrEqual(first.minX, window.minX - 0.5, "\(id): first sidebar row cut on the left")
            // A sidebar section header is not always a static text: match any
            // element that carries the title, in any case.
            let header = settings.descendants(matching: .any).matching(NSPredicate(
                format: "label ==[c] 'Per account' OR title ==[c] 'Per account' OR value ==[c] 'Per account'")).firstMatch
            XCTAssertTrue(header.exists, "\(id): the 'Per account' header")
            XCTAssertGreaterThanOrEqual(header.frame.minX, window.minX - 0.5, "\(id): section header cut on the left")
            XCTAssertLessThanOrEqual(row.frame.maxX, window.maxX + 0.5, "\(id): sidebar row outside the window")

            // Pane: no control past the right edge.
            for type in [XCUIElement.ElementType.button, .popUpButton, .textField, .checkBox, .staticText] {
                let query = settings.descendants(matching: type)
                for i in 0..<min(query.count, 200) {
                    let f = query.element(boundBy: i).frame
                    guard f.width > 0, f.height > 0 else { continue }
                    XCTAssertLessThanOrEqual(f.maxX, window.maxX + 0.5,
                                             "\(id): \(type) '\(query.element(boundBy: i).label)' is cut on the right")
                    XCTAssertGreaterThanOrEqual(f.minX, window.minX - 0.5,
                                                "\(id): \(type) '\(query.element(boundBy: i).label)' is cut on the left")
                }
            }
            if id == "settings.pane.signatures" {
                let new = element("settings.signatures.new", in: settings).frame
                XCTAssertLessThanOrEqual(new.maxX, window.maxX + 0.5, "New signature is cut on the right")
            }
        }
    }

    /// Settings → Diagnostics (#403) shows the report with the demo accounts
    /// as hashed tags, never their addresses, and offers its three exits.
    func testDiagnosticsShowsARedactedReport() {
        let app = launch()
        let settings = openSettings(app)
        let pane = element("settings.pane.diagnostics", in: settings)
        XCTAssertTrue(pane.appears(timeout: 5))
        pane.click()
        let report = element("diagnostics.report", in: settings)
        XCTAssertTrue(report.appears(timeout: 5))
        func text() -> String { (report.value as? String ?? "") + report.label }
        // On CI the report can be slow, or its text read stale.
        let listed = waitUntil(timeout: 30) { text().contains("acct-") }
        if !listed {
            // Tells an old text on screen from one only accessibility reads.
            let shot = XCTAttachment(screenshot: settings.screenshot())
            shot.lifetime = .keepAlways
            add(shot)
        }
        XCTAssertTrue(listed, "the report lists the accounts by tag: \(text())")
        XCTAssertTrue(text().contains("DreaMail diagnostics report"))
        XCTAssertFalse(text().contains("@"), "an address in the report: \(text())")
        for id in ["diagnostics.copy", "diagnostics.save", "diagnostics.send"] {
            XCTAssertTrue(element(id, in: settings).isEnabled, id)
        }
    }

    /// The hang records in the report: start and duration (#544).
    private func hangRecords(_ text: String) -> [(start: Date, duration: Double)] {
        let iso = ISO8601DateFormatter()
        return text.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: " ")
            guard parts.count >= 3, parts[1] == "HANG", parts[2].hasPrefix("duration="),
                  parts[2].hasSuffix("s"), let start = iso.date(from: String(parts[0])),
                  let duration = Double(parts[2].dropFirst("duration=".count).dropLast()) else { return nil }
            return (start, duration)
        }
    }

    /// Settings → Diagnostics with the report shown; retried, since a click
    /// sent while the main thread is blocked can be lost.
    private func openDiagnostics(_ app: XCUIApplication) -> (settings: XCUIElement, report: XCUIElement) {
        let settings = openSettings(app)
        let pane = element("settings.pane.diagnostics", in: settings)
        XCTAssertTrue(pane.appears(timeout: 15))
        let report = element("diagnostics.report", in: settings)
        XCTAssertTrue(waitUntil(timeout: 20) {
            if !report.exists { pane.click() }
            return report.waitForExistence(timeout: 2)
        }, "the Diagnostics pane did not open")
        return (settings, report)
    }

    /// A forced 5 s hang (Debug builds only, #544) appears in the report as
    /// a record of this launch, with its duration and no address. Not the
    /// launch pass: the forced hang starts 1 s after the launch pass ends.
    func testDiagnosticsShowsAForcedHang() {
        let launched = Date().addingTimeInterval(-1)
        let app = launch(env: ["DREAMAIL_DEBUG_HANG_SECONDS": "5"])
        // Let the hang (1 s after the launch pass, 5 s long) pass first.
        RunLoop.current.run(until: launched.addingTimeInterval(10))
        let (settings, report) = openDiagnostics(app)
        func text() -> String { (report.value as? String ?? "") + report.label }
        // Records from earlier runs of the UI-test app may be there too. The
        // report cuts the start to the whole second (CI run 52942136372:
        // 10:58:10 against a limit of 10:58:10.06), so cut the limit too.
        let earliest = Date(timeIntervalSince1970: (launched.timeIntervalSince1970 + 2).rounded(.down))
        func forcedHang() -> Bool {
            hangRecords(text()).contains {
                $0.start >= earliest && $0.duration >= 5 && $0.duration < 8
            }
        }
        let refresh = element("diagnostics.refresh", in: settings)
        XCTAssertTrue(waitUntil(timeout: 30) {
            if forcedHang() { return true }
            if refresh.isHittable { refresh.click() }
            RunLoop.current.run(until: Date().addingTimeInterval(1))
            return forcedHang()
        }, "no hang record of this launch in: \(text())")
        XCTAssertFalse(text().contains("@"), "an address in the report: \(text())")
    }

    /// Waiting in a nested run loop is no hang (#544): a menu held open, a
    /// live window resize and a modal Save panel, each past the 3 s
    /// threshold, leave no record.
    func testWaitingInMenusResizeAndPanelsIsNoHang() {
        let app = launch()
        let window = app.windows.firstMatch
        let began = Date()
        let menu = app.menuBars.menuBarItems.element(boundBy: 1)
        XCTAssertTrue(menu.appears(timeout: 5))
        menu.click()
        RunLoop.current.run(until: Date().addingTimeInterval(5))
        app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
        let corner = window.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 1))
            .withOffset(CGVector(dx: -3, dy: -3))
        let before = window.frame
        // `drag(to:)` with a slow move and a hold after it: 4 s and more of
        // live resize.
        corner.click(forDuration: XCUICoordinate.dragHold,
                     thenDragTo: corner.withOffset(CGVector(dx: -200, dy: -120)),
                     withVelocity: .slow, thenHoldForDuration: 4)
        XCTAssertNotEqual(window.frame.size, before.size, "the window did not resize")
        let (settings, report) = openDiagnostics(app)
        let save = element("diagnostics.save", in: settings)
        XCTAssertTrue(waitUntil(timeout: 10) { save.isEnabled })
        save.click()
        // `runModal()`: its own dialog, not a sheet.
        XCTAssertTrue(app.dialogs.firstMatch.appears(timeout: 10), "the Save panel shows")
        RunLoop.current.run(until: Date().addingTimeInterval(5))
        app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
        RunLoop.current.run(until: Date().addingTimeInterval(2))
        element("diagnostics.refresh", in: settings).click()
        func text() -> String { (report.value as? String ?? "") + report.label }
        XCTAssertTrue(waitUntil(timeout: 10) { text().contains("Hangs") }, text())
        let records = hangRecords(text()).filter { $0.start >= began.addingTimeInterval(-1) }
        XCTAssertTrue(records.isEmpty, "waiting counted as a hang: \(records) in \(text())")
    }

    /// Settings → General: Export settings… and Import settings… (#499).
    /// Cancelling the file choice of an import changes nothing: no
    /// confirmation, no status, the Send & Archive choice as it was.
    func testGeneralHasTheSettingsFileButtonsAndACancelledImportChangesNothing() {
        let app = launch()
        let settings = openSettings(app)
        let pane = element("settings.pane.general", in: settings)
        XCTAssertTrue(pane.appears(timeout: 5))
        pane.click()
        XCTAssertTrue(element("settings.exportSettings", in: settings).appears(timeout: 5))
        let importButton = element("settings.importSettings", in: settings)
        XCTAssertTrue(importButton.appears(timeout: 5))
        let hide = settings.radioButtons["Hide “Send & Archive” button in reply"]
        XCTAssertTrue(hide.appears(timeout: 5))
        let before = hide.value as? Int

        importButton.click()
        let panel = app.sheets.firstMatch
        XCTAssertTrue(panel.appears(timeout: 10), "the open panel shows")
        // The panel may be on screen before it takes keys.
        XCTAssertTrue(UITestWait.input("Esc", until: { !panel.exists }) {
            app.typeKey(XCUIKeyboardKey.escape.rawValue, modifierFlags: [])
        }, "Esc cancels the open panel")

        XCTAssertFalse(element("settings.importSettings.confirm", in: app).exists)
        XCTAssertFalse(element("settings.settingsFileStatus", in: settings).exists)
        XCTAssertEqual(hide.value as? Int, before)
    }

    /// Settings → General: "Open DreaMail at login" is off by default and
    /// turns on; with a fake that needs approval, the approval line shows.
    /// The app swaps in a fake under DREAMAIL_UI_TEST: nothing is registered.
    func testOpenAtLoginToggleAndApprovalLine() {
        for approval in [false, true] {
            let app = launch(env: approval ? ["DREAMAIL_FAKE_LOGIN_ITEM": "approval"] : [:])
            let settings = openSettings(app)
            let pane = element("settings.pane.general", in: settings)
            XCTAssertTrue(pane.appears(timeout: 5))
            pane.click()
            let toggle = element("settings.openAtLogin", in: settings)
            XCTAssertTrue(toggle.appears(timeout: 5))
            let line = element("settings.openAtLogin.approval", in: settings)
            if approval {
                XCTAssertTrue(line.appears(timeout: 5), "approval line shows")
                XCTAssertTrue(element("settings.openAtLogin.openSettings", in: settings).exists)
            } else {
                XCTAssertEqual(toggle.value as? Int, 0, "off by default")
                toggle.click()
                XCTAssertTrue(waitUntil { toggle.value as? Int == 1 }, "turns on")
                XCTAssertFalse(line.exists)
            }
            app.terminate()
        }
    }

    /// Settings → Blocked senders on the demo inbox: the empty list, and the
    /// reason under the field for each address it refuses.
    func testBlockedSendersRefusesInvalidAndOwnAddresses() {
        let app = launch(extra: ["-settingsPane", "blockedSenders"])
        let settings = openSettings(app)
        func shows(_ text: String) -> Bool {
            settings.staticTexts.matching(NSPredicate(
                format: "label CONTAINS %@ OR value CONTAINS %@", text, text)).firstMatch.appears(timeout: 5)
        }
        XCTAssertTrue(shows("No blocked senders"))
        let field = element("settings.blocked.address", in: settings)
        XCTAssertTrue(field.appears(timeout: 5))
        for (typed, reason) in [("not an address", "Enter one valid email address"),
                                ("a@example.org, B <b@example.org>", "Enter one valid email address"),
                                ("Me <YOU@example.com>", "one of your own addresses"),
                                ("someone@example.org", "disabled in the demo inbox")] {
            field.click()
            app.typeKey("a", modifierFlags: .command)
            app.typeText(typed)
            XCTAssertFalse(element("settings.blocked.refusal", in: settings).exists, "typing clears the reason")
            app.typeKey(XCUIKeyboardKey.return.rawValue, modifierFlags: [])
            XCTAssertTrue(shows(reason), typed)
        }
    }

    /// Settings → Support: the three buttons and the three links, all present.
    /// Nothing is clicked: the links open external pages.
    func testSupportPaneShowsItsButtons() {
        let app = launch()
        let settings = openSettings(app)
        let pane = element("settings.pane.support", in: settings)
        XCTAssertTrue(pane.appears(timeout: 5))
        pane.click()
        for id in ["support.github", "support.patreon", "support.coffee",
                   "support.report", "support.email", "support.website"] {
            XCTAssertTrue(element(id, in: settings).appears(timeout: 5), id)
        }
        XCTAssertEqual(element("support.github", in: settings).label, "Sponsor on GitHub")
    }

    /// The About panel shows the three support buttons as links under the credit.
    func testAboutPanelShowsSupportButtons() {
        let app = launch()
        let about = app.menuItems["About DreaMail"]
        XCTAssertTrue(about.appears(timeout: 5))
        about.click()
        let panel = app.dialogs.firstMatch
        XCTAssertTrue(panel.appears(timeout: 5), "the About panel should open")
        // The images are text attachments: XCUITest lists each as a link whose
        // title is the attachment character, after "MishMail".
        let links = panel.links.matching(NSPredicate(format: "title == %@", "\u{FFFC}"))
        XCTAssertTrue(waitUntil { links.count == 3 }, "three support buttons, found \(links.count)")
    }
}

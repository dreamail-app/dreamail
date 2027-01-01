import XCTest

/// The event editor in the Calendar panel (DEC-129), on the demo's
/// calendars (the fake transport keeps writes in memory for the app's run,
/// never the network). Needs `DREAMAIL_CALENDAR=YES`: CI's Calendar UI job
/// only.
///
/// - "+" opens the editor in the panel, in place of the day, with close and
///   expand; expand moves it to the large editor with what was typed.
/// - Close, Esc and Cancel ask "Discard unsaved changes?" only after a
///   change.
/// - The panel is at least as wide as the editor.
/// - On the demo's daily series: its rule in words, the "Event time zone"
///   dialog, another calendar for the whole series ("All events" only).
final class CalendarPanelInlineEditorUITests: XCTestCase {
    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["DREAMAIL_DEMO"] = "1"
        app.launchEnvironment["DREAMAIL_UI_TEST"] = "1"
        app.launchEnvironment["DREAMAIL_DEMO_SECOND_ACCOUNT"] = "1"
        app.launchEnvironment["DREAMAIL_DEMO_LABELS"] = "small"
        app.launchEnvironment["DREAMAIL_THREE_PANE_MIN_WIDTH"] = "900"
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES",
                                "-NSQuitAlwaysKeepsWindows", "NO",
                                "-threadOpenStyle", "readingPane",
                                "-showUnifiedInbox", "YES"]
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

    private func events(_ app: XCUIApplication, titled title: String) -> XCUIElementQuery {
        app.descendants(matching: .any).matching(identifier: "calendarEvent")
            .matching(NSPredicate(format: "label BEGINSWITH %@", title + ","))
    }

    private func waitFor(_ app: XCUIApplication, _ title: String, count: Int) -> Bool {
        UITestWait.until(10) { self.events(app, titled: title).count == count }
    }

    private func text(_ element: XCUIElement) -> String {
        element.value as? String ?? element.label
    }

    private func openPanel(_ app: XCUIApplication) {
        app.buttons.matching(identifier: "calendarPanelButton").firstMatch.click()
        XCTAssertTrue(element(app, "calendarPanel").appears(timeout: 5), "the panel opened")
        XCTAssertTrue(waitFor(app, "Design review", count: 1), "the demo day is in")
        XCTAssertTrue(waitFor(app, "Team sync", count: 1), "the team calendar is in")
    }

    /// "+": the editor in the panel, the day view gone.
    private func create(_ app: XCUIApplication) {
        element(app, "calendarPanelCreate").click()
        XCTAssertTrue(element(app, "calendarPanelEditor").appears(timeout: 5), "the editor in the panel")
        XCTAssertTrue(element(app, "calendarEventEditor").exists)
        XCTAssertFalse(element(app, "calendarPanelGrid").exists, "in place of the day")
    }

    private func type(_ app: XCUIApplication, into id: String, _ value: String) {
        let field = element(app, id)
        XCTAssertTrue(field.appears(timeout: 5), id)
        field.click()
        field.typeText(value)
    }

    private func dayIsBack(_ app: XCUIApplication) -> Bool {
        UITestWait.until(5) {
            !self.element(app, "calendarEventEditor").exists && self.element(app, "calendarPanelGrid").exists
        }
    }

    func testTheEditorOpensInThePanelAndExpandsAsTyped() {
        let app = launch()
        openPanel(app)
        create(app)
        let panel = element(app, "calendarPanel").frame
        let editor = element(app, "calendarEventEditor").frame
        XCTAssertGreaterThanOrEqual(editor.minX, panel.minX - 1, "inside the panel, not a sheet")
        XCTAssertLessThanOrEqual(editor.maxX, panel.maxX + 1)
        XCTAssertTrue(element(app, "calendarEditorClose").exists, "close")
        XCTAssertTrue(element(app, "calendarEditorExpand").exists, "expand")
        type(app, into: "calendarEditorTitle", "Inline planning")
        type(app, into: "calendarEditorLocation", "Room 4")

        element(app, "calendarEditorExpand").click()
        let sheet = app.sheets.firstMatch
        XCTAssertTrue(sheet.appears(timeout: 5), "the large editor")
        // The sheet's node is in the tree a moment before its content (on
        // CI, 70 ms after it the sheet still had no children): wait for the
        // field inside it, never a single look.
        XCTAssertTrue(sheet.descendants(matching: .any).matching(identifier: "calendarEditorTitle").firstMatch
            .appears(timeout: 5), "the editor in the sheet")
        XCTAssertTrue(element(app, "calendarEventEditor").exists)
        XCTAssertTrue(UITestWait.until(5) { !self.element(app, "calendarPanelEditor").exists },
                      "no longer in the panel")
        XCTAssertEqual(text(element(app, "calendarEditorTitle")), "Inline planning", "what was typed goes along")
        XCTAssertEqual(text(element(app, "calendarEditorLocation")), "Room 4")
        XCTAssertFalse(element(app, "calendarEditorExpand").exists, "already expanded")

        let save = element(app, "calendarEditorSave")
        XCTAssertTrue(UITestWait.until(5) { save.isEnabled })
        save.click()
        XCTAssertTrue(waitFor(app, "Inline planning", count: 1), "saved from the large editor")
    }

    func testClosingAsksOnlyAfterAChange() {
        let app = launch()
        openPanel(app)
        // Nothing typed: close goes back to the day at once.
        create(app)
        element(app, "calendarEditorClose").click()
        XCTAssertFalse(element(app, "calendarDiscardConfirm").exists, "no question without a change")
        XCTAssertTrue(dayIsBack(app), "the day again")

        // Typed, then Esc: Gmail's question; Cancel keeps editing.
        create(app)
        type(app, into: "calendarEditorTitle", "Draft only")
        app.typeKey(.escape, modifierFlags: [])
        let discard = element(app, "calendarDiscardConfirm")
        XCTAssertTrue(discard.appears(timeout: 5), "Discard unsaved changes?")
        element(app, "calendarDiscardKeep").click()
        XCTAssertTrue(UITestWait.until(5) { !discard.exists })
        XCTAssertEqual(text(element(app, "calendarEditorTitle")), "Draft only", "still editing, nothing lost")

        // Close, then Discard: the day, nothing written.
        element(app, "calendarEditorClose").click()
        XCTAssertTrue(discard.appears(timeout: 5))
        discard.click()
        XCTAssertTrue(dayIsBack(app))
        XCTAssertEqual(events(app, titled: "Draft only").count, 0, "nothing saved")

        // Cancel asks too.
        create(app)
        type(app, into: "calendarEditorTitle", "Another draft")
        element(app, "calendarEditorCancel").click()
        XCTAssertTrue(discard.appears(timeout: 5), "Cancel asks as well")
        discard.click()
        XCTAssertTrue(dayIsBack(app))
    }

    /// Closing the panel or the window over an editor with changes asks
    /// the same question: the panel's button, ⌥⌘K and ⌘W.
    func testClosingThePanelOrTheWindowAsksAfterAChange() {
        let app = launch()
        openPanel(app)
        create(app)
        type(app, into: "calendarEditorTitle", "Unsaved plan")
        let toggle = app.buttons.matching(identifier: "calendarPanelButton").firstMatch
        let discard = element(app, "calendarDiscardConfirm")
        let keep = element(app, "calendarDiscardKeep")

        toggle.click()
        XCTAssertTrue(discard.appears(timeout: 5), "the panel's button asks first")
        keep.click()
        XCTAssertTrue(UITestWait.until(5) { !discard.exists })
        XCTAssertTrue(element(app, "calendarPanel").exists, "kept: the panel stays")
        XCTAssertEqual(text(element(app, "calendarEditorTitle")), "Unsaved plan", "nothing lost")

        app.typeKey("k", modifierFlags: [.command, .option])
        XCTAssertTrue(discard.appears(timeout: 5), "⌥⌘K asks first")
        keep.click()
        XCTAssertTrue(UITestWait.until(5) { !discard.exists })

        app.typeKey("w", modifierFlags: .command)
        XCTAssertTrue(discard.appears(timeout: 5), "⌘W asks first")
        keep.click()
        XCTAssertTrue(UITestWait.until(5) { !discard.exists })
        XCTAssertTrue(app.windows.firstMatch.exists, "kept: the window stays")
        XCTAssertTrue(element(app, "calendarPanel").exists)

        toggle.click()
        XCTAssertTrue(discard.appears(timeout: 5))
        discard.click()
        XCTAssertTrue(UITestWait.until(5) { !self.element(app, "calendarPanel").exists }, "discarded: closed")
        XCTAssertEqual(events(app, titled: "Unsaved plan").count, 0, "nothing saved")
    }

    /// What else the accessibility tree has at the middle of `frame`, outside
    /// the Calendar panel: type, identifier and frame, outermost first.
    private func elementsOverThePanel(_ app: XCUIApplication, at frame: CGRect) -> String {
        guard let root = try? app.snapshot() else { return "no snapshot" }
        var found: [String] = []
        func walk(_ node: XCUIElementSnapshot) {
            if node.identifier == "calendarPanel" { return }
            if node.frame.contains(CGPoint(x: frame.midX, y: frame.midY)) {
                found.append("type \(node.elementType.rawValue) '\(node.identifier)' \(node.frame)")
            }
            node.children.forEach(walk)
        }
        walk(root)
        return found.joined(separator: "; ")
    }

    /// Another layout rebuilds the panel in another column: what was typed
    /// stays, a guest not yet a chip included, and nothing is asked. The
    /// keyboard stays where it was: the mail's after a click on a mail, the
    /// field's that had the cursor, on a new event and on an existing one. The red button still asks.
    func testALayoutChangeKeepsTheEventBeingWritten() {
        let app = launch()
        // The pane's state is kept between runs: start with it shown.
        let show = app.buttons.matching(NSPredicate(format: "label == 'Show Reading Pane'")).firstMatch
        let hide = app.buttons.matching(NSPredicate(format: "label == 'Hide Reading Pane'")).firstMatch
        XCTAssertTrue(UITestWait.until { show.exists || hide.exists }, "the pane's button is there")
        if show.exists { show.click() }
        XCTAssertTrue(hide.appears(timeout: 5), "starts with the pane shown")
        openPanel(app)
        create(app)
        type(app, into: "calendarEditorGuests", "kim@exam")
        type(app, into: "calendarEditorTitle", "Kept plan")
        // The description's placeholder has the same identifier: its text view.
        func field(_ id: String) -> XCUIElement {
            id == "calendarEditorDescription" ? app.textViews.matching(identifier: id).firstMatch : element(app, id)
        }
        func hasKeyboard(_ id: String) -> Bool {
            field(id).value(forKey: "hasKeyboardFocus") as? Bool ?? false
        }
        // A real click at the field's place: `click()` asks the accessibility
        // tree first, and refused fields of the panel beside an open
        // conversation. Whether the click lands is the cursor's check.
        func clickInto(_ id: String) {
            XCTAssertTrue(field(id).appears(timeout: 5), id)
            let middle = CGVector(dx: 0.5, dy: 0.5)
            let save = element(app, "calendarEditorSave").frame, header = element(app, "calendarPanelEditor").frame
            let below = field(id).frame.maxY - save.minY + 16, above = header.maxY + 8 - field(id).frame.minY
            if below > 0 || above > 0 {
                element(app, "calendarPanel").coordinate(withNormalizedOffset: middle)
                    .scroll(byDeltaX: 0, deltaY: below > 0 ? -below : above)
            }
            field(id).coordinate(withNormalizedOffset: middle).click()
            XCTAssertTrue(UITestWait.until(5) { hasKeyboard(id) },
                          "\(id): the cursor (field \(field(id).frame), hittable \(field(id).isHittable), "
                              + "panel \(element(app, "calendarPanel").frame), pages \(app.webViews.allElementsBoundByIndex.map(\.frame)))")
        }
        func titleHasKeyboard() -> Bool { hasKeyboard("calendarEditorTitle") }
        XCTAssertTrue(UITestWait.until(5) { titleHasKeyboard() }, "typing in the title")
        element(app, "threadRow.you@example.com:t1").click()
        XCTAssertTrue(UITestWait.until(5) { !titleHasKeyboard() }, "the mail has the keyboard")
        func dividers() -> Int {
            app.windows.firstMatch.splitters.allElementsBoundByIndex
                .filter { $0.exists && $0.frame.width < 20 }.count
        }
        let before = dividers()
        // The reading pane hidden, then shown again.
        for (step, hidden) in [("hidden", true), ("shown", false)] {
            app.typeKey("0", modifierFlags: [.command, .option])
            XCTAssertTrue(UITestWait.until(5) { (dividers() < before) == hidden }, "reading pane \(step)")
            // The panel leaves its old column and comes back 0.15 s later.
            RunLoop.current.run(until: Date().addingTimeInterval(1))
            XCTAssertTrue(element(app, "calendarPanelEditor").appears(timeout: 5), "\(step): still editing")
            XCTAssertEqual(text(element(app, "calendarEditorTitle")), "Kept plan", "\(step): the title")
            // Leaving the field may have made a chip of it.
            let chip = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'kim@exam'"))
            XCTAssertTrue(text(element(app, "calendarEditorGuests")) == "kim@exam" || chip.count > 0,
                          "\(step): the guest being typed")
            XCTAssertFalse(element(app, "calendarDiscardConfirm").exists, "\(step): nothing asked")
            XCTAssertEqual(titleHasKeyboard(), !hidden, "\(step): the keyboard stays where it was")
            if hidden { clickInto("calendarEditorTitle") }
        }
        // One click on the window's red button asks, on a rebuilt panel too.
        let discard = element(app, "calendarDiscardConfirm")
        app.windows.firstMatch.buttons[XCUIIdentifierCloseWindow].click()
        XCTAssertTrue(discard.appears(timeout: 5), "the red button asks")
        element(app, "calendarDiscardKeep").click()
        XCTAssertTrue(UITestWait.until(5) { !discard.exists })
        XCTAssertEqual(text(element(app, "calendarEditorTitle")), "Kept plan", "kept: the window stays")
        // Closing the panel asks too, and Discard leaves nothing behind.
        app.buttons.matching(identifier: "calendarPanelButton").firstMatch.click()
        XCTAssertTrue(discard.appears(timeout: 5), "closing asks")
        discard.click()
        XCTAssertTrue(UITestWait.until(5) { !self.element(app, "calendarPanel").exists }, "closed")
        openPanel(app)
        XCTAssertFalse(element(app, "calendarPanelEditor").exists, "opened again on the day")

        // An existing event: its fields wait for the calendars' permissions,
        // and still get the cursor back, whichever had it.
        // A real double click at its place, as in `clickInto`: beside an open
        // conversation the accessibility tree gave no hit point for the day.
        let standUp = events(app, titled: "Daily stand-up").firstMatch
        XCTAssertTrue(standUp.appears(timeout: 5))
        let grid = app.scrollViews.containing(.any, identifier: "calendarPanelGrid").firstMatch.frame
        if standUp.frame.minY < grid.minY || standUp.frame.maxY > grid.maxY {
            element(app, "calendarPanel").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
                .scroll(byDeltaX: 0, deltaY: grid.midY - standUp.frame.midY)
        }
        let over = standUp.isHittable ? "nothing" : elementsOverThePanel(app, at: standUp.frame)
        print("over the Calendar panel: \(over)")
        standUp.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).doubleClick()
        XCTAssertTrue(element(app, "calendarEventPopover").appears(timeout: 5),
                      "the stand-up's details (event \(standUp.frame), day \(grid), over it: \(over))")
        element(app, "calendarPopoverEdit").click()
        XCTAssertTrue(element(app, "calendarPanelEditor").appears(timeout: 5), "edited in the panel")
        for (id, hidden) in [("calendarEditorTitle", true), ("calendarEditorLocation", false),
                             ("calendarEditorGuests", true), ("calendarEditorDescription", false)] {
            clickInto(id)
            app.typeKey("0", modifierFlags: [.command, .option])
            XCTAssertTrue(UITestWait.until(5) { (dividers() < before) == hidden }, "\(id): another layout")
            RunLoop.current.run(until: Date().addingTimeInterval(1))
            XCTAssertTrue(field(id).appears(timeout: 5), id)
            XCTAssertTrue(UITestWait.until(5) { hasKeyboard(id) }, "\(id): the cursor is back")
        }
    }

    /// The last window with an event being written: the red button asks, and
    /// Discard hides the window (DEC-344), which comes back on the same day
    /// without the event.
    func testDiscardingAtTheLastWindowsCloseHidesIt() {
        let app = launch()
        openPanel(app)
        let today = element(app, "calendarPanelDate").label
        element(app, "calendarPanelNext").click()
        XCTAssertTrue(UITestWait.until(5) { self.element(app, "calendarPanelDate").label != today })
        let day = element(app, "calendarPanelDate").label
        create(app)
        type(app, into: "calendarEditorTitle", "Dropped plan")
        let windows = app.windows.matching(NSPredicate(format: "identifier BEGINSWITH 'main'"))
        windows.firstMatch.buttons[XCUIIdentifierCloseWindow].click()
        XCTAssertTrue(element(app, "calendarDiscardConfirm").appears(timeout: 5), "the red button asks")
        element(app, "calendarDiscardConfirm").click()
        XCTAssertTrue(UITestWait.until(5) { windows.count == 0 }, "the window goes")
        app.typeKey("n", modifierFlags: .command)
        XCTAssertTrue(windows.firstMatch.appears(timeout: 5))
        XCTAssertTrue(dayIsBack(app), "without the event")
        XCTAssertEqual(element(app, "calendarPanelDate").label, day, "the same window, not a new one on today")
    }

    /// The panel's narrowest width holds the editor: every field inside it.
    func testThePanelIsWideEnoughForTheEditor() {
        let app = launch()
        openPanel(app)
        let panel = element(app, "calendarPanel").frame
        XCTAssertGreaterThanOrEqual(panel.width, 339, "340 pt at least")
        create(app)
        for id in ["calendarEditorTitle", "calendarEditorDate", "calendarEditorStart", "calendarEditorEnd",
                   "calendarEditorZone", "calendarEditorRepeat", "calendarEditorGuests", "calendarEditorMeet",
                   "calendarEditorLocation", "calendarEditorDescription", "calendarEditorCalendar",
                   "calendarEditorCancel", "calendarEditorSave"] {
            let field = element(app, id)
            XCTAssertTrue(field.appears(timeout: 5), id)
            XCTAssertGreaterThanOrEqual(field.frame.minX, panel.minX - 1, "\(id) starts in the panel")
            XCTAssertLessThanOrEqual(field.frame.maxX, panel.maxX + 1, "\(id) is not cut")
        }
        element(app, "calendarEditorClose").click()
        XCTAssertTrue(dayIsBack(app))
    }

    func testASeriesSaysItsRuleAndChangesZoneAndCalendarAsAWhole() {
        let app = launch()
        openPanel(app)
        let standUp = events(app, titled: "Daily stand-up").firstMatch
        XCTAssertTrue(standUp.appears(timeout: 10))
        standUp.doubleClick()
        XCTAssertTrue(element(app, "calendarEventPopover").appears(timeout: 5), "the stand-up's details")
        element(app, "calendarPopoverEdit").click()
        XCTAssertTrue(element(app, "calendarPanelEditor").appears(timeout: 5), "edited in the panel")

        // The rule in words, once the series is read; the menu can change it.
        let repeatMenu = element(app, "calendarEditorRepeat")
        XCTAssertTrue(UITestWait.until(10) { self.text(repeatMenu) == "Daily" },
                      "the series' rule: \(text(repeatMenu))")
        XCTAssertTrue(repeatMenu.isEnabled, "the organizer can change how it repeats")

        // Its zone: Google Calendar's "Event time zone" dialog.
        let zone = element(app, "calendarEditorZone")
        XCTAssertTrue(zone.isEnabled, "a series' zone can be changed")
        zone.click()
        XCTAssertTrue(element(app, "calendarZoneDialog").appears(timeout: 5), "Event time zone")
        XCTAssertEqual(text(element(app, "calendarZoneDialogNote")),
                       "A repeated event has to start and end in the same time zone")
        XCTAssertTrue(element(app, "calendarZoneDialogCurrent").exists, "Use current time zone")
        let field = element(app, "calendarZoneDialogField")
        field.click()
        field.typeKey("a", modifierFlags: .command)
        field.typeText("Asia/Tokyo")
        element(app, "calendarZoneDialogOK").click()
        XCTAssertTrue(UITestWait.until(5) { !self.element(app, "calendarZoneDialog").exists })
        XCTAssertTrue(zone.label.contains("Asia/Tokyo"), "the new zone: \(zone.label)")

        // Another calendar of the account: the whole series goes.
        let calendarMenu = element(app, "calendarEditorCalendar")
        XCTAssertTrue(calendarMenu.isEnabled, "the organizer moves the series")
        calendarMenu.click()
        let side = app.menuItems["Side project"]
        XCTAssertTrue(side.appears(timeout: 5), "a writable calendar of the same account")
        XCTAssertFalse(app.menuItems["Team"].exists, "never a read-only one")
        side.click()

        let saveButton = element(app, "calendarEditorSave")
        XCTAssertTrue(UITestWait.until(5) { saveButton.isEnabled })
        saveButton.click()
        let all = element(app, "calendarScopeAll")
        XCTAssertTrue(all.appears(timeout: 10), "the series question")
        XCTAssertFalse(element(app, "calendarScopeThis").exists, "a calendar is the whole series'")
        XCTAssertFalse(element(app, "calendarScopeFollowing").exists)
        all.click()
        XCTAssertTrue(UITestWait.until(15) { self.events(app, titled: "Daily stand-up").count == 0 },
                      "moved to a calendar this panel does not show")
        XCTAssertFalse(element(app, "calendarPanelWriteMessage").exists, "no error")
    }
}

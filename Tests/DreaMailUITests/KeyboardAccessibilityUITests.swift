import XCTest

/// Keyboard-only use of the main window (issue #385), on the demo inbox:
/// Gmail's single keys (support.google.com/mail/answer/6594), which DreaMail
/// has on by default (no "keyboard shortcuts on" setting to turn on first),
/// and the Tab loop. No click after launch.
///
/// Demo inbox, newest first: t1 "Re: Design review Monday" (starred), t2
/// "Draft ready for your review", t7 "Intro: you <> Sarah at Northwind"
/// (Marcus, Sarah in Cc, starred), t3, t4 … t10 "Dinner Saturday?".
final class KeyboardAccessibilityUITests: XCTestCase {
    private func launch(openStyle: String, extra: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["DREAMAIL_DEMO"] = "1"
        app.launchEnvironment["DREAMAIL_UI_TEST"] = "1"
        app.launchEnvironment["DREAMAIL_DEMO_LABELS"] = "small"
        // Three panes at the CI screen's width, whatever the host's.
        app.launchEnvironment["DREAMAIL_UI_TEST_WINDOW_WIDTH"] = "1024"
        app.launchEnvironment["DREAMAIL_THREE_PANE_MIN_WIDTH"] = "900"
        // Long enough for the queries below to find the toast.
        app.launchEnvironment["DREAMAIL_UNDO_TOAST_SECONDS"] = "30"
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES",
                                "-accentColor", "",
                                "-NSQuitAlwaysKeepsWindows", "NO",
                                "-readingPaneHidden", "NO",
                                "-threadOpenStyle", openStyle,
                                // Stored overrides must not move the keys.
                                "-keyBindings", "",
                                "-fontScale", "1.0"] + extra
        app.terminate()
        app.launch()
        addTeardownBlock { app.terminate() }
        XCTAssertTrue(app.windows.firstMatch.appears(timeout: 10))
        app.activate()
        XCTAssertTrue(row(app, "t1").appears(timeout: 10), "demo inbox should load")
        return app
    }

    private func row(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(identifier: "threadRow.you@example.com:\(id)").firstMatch
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func key(_ app: XCUIApplication, _ keys: String, _ flags: XCUIElement.KeyModifierFlags = []) {
        for k in keys { app.typeKey(String(k), modifierFlags: flags) }
    }

    /// The open conversation's subject ("" when none). A selectable Text
    /// reports its words as the value, not the label.
    private func openSubject(_ app: XCUIApplication) -> String {
        let subject = app.staticTexts.matching(identifier: "threadSubject").firstMatch
        guard subject.exists else { return "" }
        if let value = subject.value as? String, !value.isEmpty { return value }
        return subject.label
    }

    private func waitForSubject(_ app: XCUIApplication, _ expected: String, _ what: String,
                                file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(UITestWait.until(8) { openSubject(app) == expected },
                      "\(what): expected \"\(expected)\", open is \"\(openSubject(app))\"",
                      file: file, line: line)
    }

    private func composeCard(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier IN {'composeCard', 'composeInline'}")).firstMatch
    }

    private func chips(_ app: XCUIApplication, _ field: String) -> [String] {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "addressChip.\(field)."))
            .allElementsBoundByIndex.map(\.identifier)
    }

    private func hasKeyboardFocus(_ element: XCUIElement) -> Bool {
        (element.value(forKey: "hasKeyboardFocus") as? Bool) ?? false
    }

    private func messageBody(_ app: XCUIApplication) -> XCUIElement {
        app.textViews.matching(NSPredicate(format: "label == 'Message body'")).firstMatch
    }

    private func closeCompose(_ app: XCUIApplication, _ what: String,
                              file: StaticString = #filePath, line: UInt = #line) {
        // A first Esc may only close the contact suggestions.
        for _ in 0..<3 where composeCard(app).exists {
            app.typeKey(.escape, modifierFlags: [])
            _ = composeCard(app).waitForNonExistence(timeout: 2)
        }
        XCTAssertFalse(composeCard(app).exists, "Esc closes the \(what)", file: file, line: line)
    }

    // MARK: - Reading pane: move, reply, reply all, forward, archive, trash, compose and send

    /// Three panes: `j` / `k` open the next / previous conversation in the
    /// reading pane, as Gmail's reading pane does.
    func testConversationKeysInTheReadingPane() {
        let app = launch(openStyle: "readingPane")

        XCTContext.runActivity(named: "j and k move through the list") { _ in
            key(app, "j")
            waitForSubject(app, "Draft ready for your review", "j opens the next conversation")
            key(app, "j")
            waitForSubject(app, "Intro: you <> Sarah at Northwind", "j again")
            key(app, "k")
            waitForSubject(app, "Draft ready for your review", "k goes back")
            key(app, "j")
            waitForSubject(app, "Intro: you <> Sarah at Northwind", "j to t7")
        }

        XCTContext.runActivity(named: "r replies to the sender only") { _ in
            key(app, "r")
            XCTAssertTrue(composeCard(app).appears(timeout: 5), "r opens a reply")
            XCTAssertTrue(UITestWait.until(5) { chips(app, "To").contains { $0.contains("marcus@brightloop.io") } },
                          "the reply goes to the sender: \(chips(app, "To"))")
            XCTAssertFalse(chips(app, "Cc").contains { $0.contains("sarah@northwind.example") },
                           "r leaves the Cc out: \(chips(app, "Cc"))")
            closeCompose(app, "reply")
        }

        XCTContext.runActivity(named: "a replies to all") { _ in
            key(app, "a")
            XCTAssertTrue(composeCard(app).appears(timeout: 5), "a opens a reply all")
            XCTAssertTrue(UITestWait.until(5) {
                (chips(app, "To") + chips(app, "Cc")).contains { $0.contains("sarah@northwind.example") }
            }, "reply all keeps Sarah: To \(chips(app, "To")), Cc \(chips(app, "Cc"))")
            closeCompose(app, "reply all")
        }

        XCTContext.runActivity(named: "f forwards with no recipient") { _ in
            key(app, "f")
            XCTAssertTrue(composeCard(app).appears(timeout: 5), "f opens a forward")
            let to = app.textFields.matching(identifier: "addressField.To").firstMatch
            XCTAssertTrue(to.appears(timeout: 5))
            XCTAssertTrue(UITestWait.until(5) { hasKeyboardFocus(to) }, "a forward starts in To")
            XCTAssertTrue(chips(app, "To").isEmpty, "a forward has no recipient yet: \(chips(app, "To"))")
            closeCompose(app, "forward")
        }

        XCTContext.runActivity(named: "e archives, # deletes") { _ in
            waitForSubject(app, "Intro: you <> Sarah at Northwind", "t7 is still open")
            key(app, "e")
            XCTAssertTrue(row(app, "t7").waitForNonExistence(timeout: 5), "e archives t7")
            XCTAssertTrue(element(app, "undoToast.undo").appears(timeout: 5), "the archive offers Undo")
            XCTAssertTrue(UITestWait.until(8) { !openSubject(app).isEmpty && openSubject(app) != "Intro: you <> Sarah at Northwind" },
                          "the next conversation opens: \(openSubject(app))")
            let next = openSubject(app)
            app.typeText("#")
            XCTAssertTrue(UITestWait.until(8) { openSubject(app) != next },
                          "# deletes \"\(next)\" and opens another")
            XCTAssertFalse(app.descendants(matching: .any).matching(NSPredicate(
                format: "identifier BEGINSWITH 'threadRow.' AND label CONTAINS %@", next)).firstMatch.exists,
                           "the deleted conversation leaves the list")
        }

        XCTContext.runActivity(named: "c, Tab through the fields, ⌘↩ sends") { _ in
            key(app, "c")
            XCTAssertTrue(composeCard(app).appears(timeout: 5), "c opens a new message")
            let to = app.textFields.matching(identifier: "addressField.To").firstMatch
            XCTAssertTrue(UITestWait.until(5) { hasKeyboardFocus(to) }, "a new message starts in To")
            app.typeText("ada@example.com,")
            XCTAssertTrue(UITestWait.until(5) { chips(app, "To").contains { $0.contains("ada@example.com") } })
            app.typeKey("\t", modifierFlags: [])
            let subject = app.textFields.matching(identifier: "composeSubject").firstMatch
            XCTAssertTrue(UITestWait.until(5) { hasKeyboardFocus(subject) }, "Tab goes to Subject")
            app.typeText("Keyboard only")
            // VoiceOver's name for it once the placeholder is gone.
            XCTAssertEqual(subject.label, "Subject")
            app.typeKey("\t", modifierFlags: [])
            let body = messageBody(app)
            XCTAssertTrue(UITestWait.until(5) { hasKeyboardFocus(body) }, "Tab goes to the body (named \"Message body\")")
            app.typeText("Sent without the mouse.")
            // Gmail: ⇧Tab goes back from the body to Subject.
            app.typeKey("\t", modifierFlags: .shift)
            XCTAssertTrue(UITestWait.until(5) { hasKeyboardFocus(subject) }, "⇧Tab goes back to Subject")
            XCTAssertEqual(subject.value as? String, "Keyboard only")
            app.typeKey(.return, modifierFlags: .command)
            XCTAssertTrue(UITestWait.until(10) { !composeCard(app).exists }, "⌘↩ sends and closes the message")
        }
    }

    // MARK: - List: cursor, open, back, search, go to

    /// Full-window style: the list is all there is, so `j` / `k` move the
    /// cursor without opening, and `o` / Return open (Gmail's list).
    func testListKeysSearchAndGoTo() {
        let app = launch(openStyle: "fullWindow")
        let exitFocus = element(app, "exitFocusButton")

        XCTContext.runActivity(named: "j, k move the cursor; Return and o open; u goes back") { _ in
            key(app, "jj")
            XCTAssertFalse(exitFocus.exists, "j only moves the cursor")
            app.typeKey(.return, modifierFlags: [])
            XCTAssertTrue(exitFocus.appears(timeout: 5), "Return opens the conversation")
            waitForSubject(app, "Intro: you <> Sarah at Northwind", "two j from the top, then Return")
            key(app, "u")
            XCTAssertTrue(exitFocus.waitForNonExistence(timeout: 5), "u goes back to the list")
            key(app, "k")
            key(app, "o")
            XCTAssertTrue(exitFocus.appears(timeout: 5), "o opens the conversation")
            waitForSubject(app, "Draft ready for your review", "k, then o")
            key(app, "u")
            XCTAssertTrue(exitFocus.waitForNonExistence(timeout: 5), "u goes back to the list")
        }

        XCTContext.runActivity(named: "/ searches, g i goes back to the Inbox") { _ in
            key(app, "/")
            let field = app.textFields.matching(NSPredicate(format: "placeholderValue == 'Search'")).firstMatch
            XCTAssertTrue(field.appears(timeout: 5))
            XCTAssertTrue(UITestWait.until(5) { hasKeyboardFocus(field) }, "/ focuses the search field")
            app.typeText("Dinner")
            app.typeKey(.return, modifierFlags: [])
            XCTAssertTrue(row(app, "t10").appears(timeout: 10), "the search finds t10")
            XCTAssertTrue(row(app, "t1").waitForNonExistence(timeout: 10), "and only what matches")
            // Out of the field first: there g and i are text.
            app.typeKey(.escape, modifierFlags: [])
            XCTAssertTrue(UITestWait.until(5) { !hasKeyboardFocus(field) }, "Esc leaves the search field")
            key(app, "gi")
            XCTAssertTrue(row(app, "t1").appears(timeout: 10), "g i shows the whole Inbox again")
        }

        XCTContext.runActivity(named: "g s opens Starred, g i the Inbox") { _ in
            key(app, "gs")
            XCTAssertTrue(row(app, "t2").waitForNonExistence(timeout: 10), "Starred leaves out t2")
            XCTAssertTrue(row(app, "t1").exists, "Starred shows t1")
            key(app, "gi")
            XCTAssertTrue(row(app, "t2").appears(timeout: 10), "g i is back on the Inbox")
        }
    }

    // MARK: - Visible focus

    /// The window's pixels inside `rect` (screen points), RGBA. From a
    /// window screenshot, so before and after cover the same spot even when
    /// the element itself grows on focus (the search box does).
    private func pixels(_ app: XCUIApplication, in rect: CGRect) -> [UInt8] {
        let window = app.windows.firstMatch
        let image = window.screenshot().image
        var proposed = CGRect(origin: .zero, size: image.size)
        guard let cg = image.cgImage(forProposedRect: &proposed, context: nil, hints: nil) else { return [] }
        let scale = CGFloat(cg.width) / window.frame.width
        let crop = CGRect(x: (rect.minX - window.frame.minX) * scale, y: (rect.minY - window.frame.minY) * scale,
                          width: rect.width * scale, height: rect.height * scale).integral
        guard let part = cg.cropping(to: crop) else { return [] }
        var bytes = [UInt8](repeating: 0, count: part.width * part.height * 4)
        guard let context = CGContext(data: &bytes, width: part.width, height: part.height, bitsPerComponent: 8,
                                      bytesPerRow: part.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return [] }
        context.draw(part, in: CGRect(x: 0, y: 0, width: part.width, height: part.height))
        return bytes
    }

    /// Pixels that differ clearly (not by antialiasing noise).
    private func changed(_ a: [UInt8], _ b: [UInt8]) -> Int {
        // A failed capture compares nothing: never a pass.
        guard a.count == b.count, !a.isEmpty else { return 0 }
        var count = 0
        for i in stride(from: 0, to: a.count, by: 4)
        where abs(Int(a[i]) - Int(b[i])) + abs(Int(a[i + 1]) - Int(b[i + 1])) + abs(Int(a[i + 2]) - Int(b[i + 2])) > 48 {
            count += 1
        }
        return count
    }

    /// A text caret, the thinnest indicator here, is about 1 x 16 pt.
    private let visibleChange = 12

    private func region(_ element: XCUIElement, inset: CGFloat = 4) -> CGRect {
        element.frame.insetBy(dx: -inset, dy: -inset)
    }

    /// Polls: a blinking caret may be off on the first shot.
    private func assertFocusVisible(_ app: XCUIApplication, _ rect: CGRect, unfocused: [UInt8], _ what: String,
                                    file: StaticString = #filePath, line: UInt = #line) {
        var last = 0
        let shown = UITestWait.until(3) {
            last = changed(pixels(app, in: rect), unfocused)
            return last >= visibleChange
        }
        if !shown {
            let shot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
            shot.name = "focus not visible: \(what)"
            shot.lifetime = .keepAlways
            add(shot)
        }
        XCTAssertTrue(shown, "\(what): focus changes \(last) pixels of \(rect), want \(visibleChange)",
                      file: file, line: line)
    }

    /// Tab (⇧Tab with `back`) until `element` has the keyboard focus.
    private func tab(to element: XCUIElement, _ app: XCUIApplication, back: Bool = false, limit: Int = 4) -> Bool {
        for _ in 0..<limit {
            if hasKeyboardFocus(element) { return true }
            app.typeKey("\t", modifierFlags: back ? .shift : [])
            _ = UITestWait.until(1) { hasKeyboardFocus(element) }
        }
        return hasKeyboardFocus(element)
    }

    /// XCUITest cannot see a focus ring, so this compares pixels: the
    /// window's pixels around a control with the focus elsewhere, then with
    /// the focus on it (`hasKeyboardFocus`), must clearly differ: the search
    /// box's border, From's border, a caret. The caret is held steady (no
    /// blink) for a stable picture. Only what Tab reaches without the
    /// system's "Keyboard navigation" setting, which a test cannot turn on.
    /// The list and the sidebar are reached but not compared: their selected
    /// row keeps the same colour with or without the focus, by decision
    /// (DEC-077, DEC-082; ACCESSIBILITY.md, "Known gaps").
    func testFocusIsVisibleOnTheMainControls() {
        let app = launch(openStyle: "readingPane", extra: [
            "-NSTextInsertionPointBlinkPeriodOn", "100000000",
            "-NSTextInsertionPointBlinkPeriodOff", "1"])
        // The sidebar starts collapsed at this width; → shows it.
        app.typeKey(.rightArrow, modifierFlags: [])
        XCTAssertTrue(element(app, "sidebar.inbox").appears(timeout: 5), "→ shows the sidebar")
        let list = app.outlines.containing(.any, identifier: "threadRow.you@example.com:t2").firstMatch
        let sidebar = app.outlines.matching(NSPredicate(format: "label == 'Sidebar'")).firstMatch
        let search = app.textFields.matching(NSPredicate(format: "placeholderValue == 'Search'")).firstMatch
        XCTAssertTrue(list.exists && sidebar.exists && search.exists)

        XCTContext.runActivity(named: "Tab reaches list and sidebar; the search field shows the focus") { _ in
            let box = element(app, "listSearchBox")
            XCTAssertTrue(box.staysInPlace())
            // At launch no control has the focus: the baseline.
            let searchRect = region(box, inset: 6)
            let searchU = pixels(app, in: searchRect)
            XCTAssertTrue(tab(to: list, app), "Tab reaches the conversation list")
            XCTAssertTrue(tab(to: sidebar, app), "Tab reaches the sidebar")
            XCTAssertTrue(tab(to: search, app), "Tab reaches the search field")
            assertFocusVisible(app, searchRect, unfocused: searchU, "search field")
            app.typeKey(.escape, modifierFlags: [])
            XCTAssertTrue(UITestWait.until(5) { !hasKeyboardFocus(search) }, "Esc leaves the search field")
        }

        XCTContext.runActivity(named: "compose fields show the focus") { _ in
            key(app, "c")
            let to = app.textFields.matching(identifier: "addressField.To").firstMatch
            let subject = app.textFields.matching(identifier: "composeSubject").firstMatch
            let from = element(app, "compose.from")
            XCTAssertTrue(UITestWait.until(5) { hasKeyboardFocus(to) }, "a new message starts in To")
            XCTAssertTrue(composeCard(app).staysInPlace())
            let body = messageBody(app)
            XCTAssertTrue(body.exists && from.exists, "body and From are in the tree")
            let toRect = region(to), subjectRect = region(subject), fromRect = region(from)
            let bodyRect = region(body, inset: 0)

            XCTAssertTrue(tab(to: subject, app))
            let toU = pixels(app, in: toRect), fromU = pixels(app, in: fromRect)
            let bodyU = pixels(app, in: bodyRect)
            XCTAssertTrue(tab(to: to, app, back: true))
            assertFocusVisible(app, toRect, unfocused: toU, "To")
            let subjectU = pixels(app, in: subjectRect)
            XCTAssertTrue(tab(to: from, app, back: true), "⇧Tab from To reaches From")
            assertFocusVisible(app, fromRect, unfocused: fromU, "From")
            XCTAssertTrue(tab(to: subject, app))
            assertFocusVisible(app, subjectRect, unfocused: subjectU, "Subject")
            XCTAssertTrue(tab(to: body, app))
            assertFocusVisible(app, bodyRect, unfocused: bodyU, "message body")
            closeCompose(app, "new message")
        }
    }
}

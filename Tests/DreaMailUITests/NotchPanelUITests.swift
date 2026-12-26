import AppKit
import XCTest

/// DEC-218: with the notch style, new mail shows as a pill at the top of the
/// notched display. The CI screen has no notch, so the test simulates one
/// (`DREAMAIL_UI_TEST_NOTCH_SCREEN=1`) and the demo inbox shows t1's pill
/// (`DREAMAIL_DEMO_NOTCH=t1`). The demo account has generic notifications
/// unless `:detailed` turns its "Show sender and subject" on.
final class NotchPanelUITests: XCTestCase {
    private func launch(notch: String, code: String? = nil, displays: String? = nil,
                        arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        if let code { app.launchEnvironment["DREAMAIL_DEMO_NOTCH_CODE"] = code }
        app.launchArguments += arguments
        app.launchEnvironment["DREAMAIL_DEMO"] = "1"
        app.launchEnvironment["DREAMAIL_UI_TEST"] = "1"
        app.launchEnvironment["DREAMAIL_DEMO_SECOND_ACCOUNT"] = "1"
        app.launchEnvironment["DREAMAIL_UI_TEST_WINDOW_WIDTH"] = "1024"
        app.launchEnvironment["DREAMAIL_DEMO_LABELS"] = "small"
        app.launchEnvironment["DREAMAIL_UI_TEST_NOTCH_SCREEN"] = "1"
        app.launchEnvironment["DREAMAIL_DEMO_NOTCH"] = notch
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES",
                                "-NSQuitAlwaysKeepsWindows", "NO",
                                "-notificationStyle", "notch"]
        if let displays {
            // A second, notchless display in the lower left of the screen.
            app.launchEnvironment["DREAMAIL_UI_TEST_EXTRA_DISPLAY"] = "1"
            app.launchArguments += ["-notchDisplays", displays]
        }
        app.terminate()
        app.launch()
        addTeardownBlock { app.terminate() }
        XCTAssertTrue(app.windows.firstMatch.appears(timeout: 10))
        return app
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    /// Owner's report on 0.12.2: with another account in view, a click on
    /// the pill brought DreaMail forward on that account and opened nothing.
    /// It must show the mail's own account and open the conversation.
    func testPillOpensTheMailInItsOwnAccount() {
        let app = launch(notch: "t1")
        // Evidence for a CI failure: the test's own window, kept either way.
        addTeardownBlock {
            let shot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
            shot.lifetime = .keepAlways
            self.add(shot)
        }
        let t1 = element(app, "threadRow.you@example.com:t1")
        XCTAssertTrue(t1.appears(timeout: 10), "demo inbox should load")
        let zoe = element(app, "accountRail.account.zoe@example.com")
        XCTAssertTrue(zoe.appears(timeout: 5), "the rail lists the second account")
        zoe.click()
        XCTAssertTrue(UITestWait.until(5) { !t1.exists }, "the other account is in view")

        let open = element(app, "notch.pill.open")
        XCTAssertTrue(open.appears(timeout: 10), "the pill shows")
        open.click()
        // At 1024 pt the open conversation covers the list and the rail, so
        // the proof is the conversation itself: zoe has no mail.
        let subject = element(app, "threadSubject")
        XCTAssertTrue(subject.appears(timeout: 15), "a conversation is open")
        XCTAssertTrue(UITestWait.until(5) {
            ((subject.value as? String) ?? subject.label).contains("Design review")
        }, "it is the mail from the pill: \(subject.label)")
        // Back to the list: it is the mail's own account's Inbox, not zoe's
        // with the mail pinned in (what the bug showed).
        app.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(UITestWait.until(10) {
            self.element(app, "accountRail.account.you@example.com").isSelected
                && self.element(app, "threadRow.you@example.com:t3").exists
        }, "the list is the mail's own account's Inbox")
    }

    func testPillShowsGenericTextAndArchivesThroughTheStore() {
        let app = launch(notch: "t1")
        let t1 = app.descendants(matching: .any)
            .matching(identifier: "threadRow.you@example.com:t1").firstMatch
        XCTAssertTrue(t1.appears(timeout: 10), "demo inbox should load")

        let open = app.descendants(matching: .any).matching(identifier: "notch.pill.open").firstMatch
        XCTAssertTrue(open.appears(timeout: 10), "the pill shows")
        XCTAssertTrue(open.label.hasPrefix("New mail"), "generic text: \(open.label)")
        XCTAssertFalse(open.label.contains("Dana"), "no sender for a generic account")
        XCTAssertFalse(app.descendants(matching: .any).matching(identifier: "notch.reply")
            .firstMatch.exists, "no Reply for a generic account")

        let archive = app.descendants(matching: .any).matching(identifier: "notch.archive").firstMatch
        XCTAssertTrue(archive.exists)
        archive.click()
        XCTAssertTrue(UITestWait.until(10) { !t1.exists }, "Archive leaves the Inbox")
        XCTAssertTrue(UITestWait.until(5) { !open.exists }, "the pill closes")
    }

    /// Owner's report on 0.12.0: copying the code from the pill moved mail
    /// to Trash. Reproduced on 0.12.0: with another pill waiting, Copy code
    /// closed the pill, the next one took its place at once, and a second
    /// click on the code row 0.4 s later landed on that pill's Delete. Now
    /// Copy keeps the pill ("Code copied") and the same second click does
    /// nothing: the code is on the clipboard, both mails stay in the Inbox.
    func testCopyCodeThenASecondClickTrashesNothing() {
        NSPasteboard.general.clearContents()
        let app = launch(notch: "t1,t2", code: "Your sign-in code is 482193",
                         arguments: ["-autoCopyCodes", "NO"])
        let t1 = element(app, "threadRow.you@example.com:t1")
        let t2 = element(app, "threadRow.you@example.com:t2")
        XCTAssertTrue(t1.appears(timeout: 10) && t2.exists, "demo inbox should load")
        let copy = element(app, "notch.copyCode")
        XCTAssertTrue(copy.appears(timeout: 10), "the pill offers the code")
        let pill = element(app, "notch.pill")
        let p = pill.frame, c = copy.frame
        // On the code row, left of Copy: where the next pill's Delete was.
        let spot = pill.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: c.minX - p.minX + 90, dy: c.minY - p.minY + 10))
        copy.click()
        XCTAssertTrue(UITestWait.until(5) { NSPasteboard.general.string(forType: .string) == "482193" },
                      "the code is copied")
        XCTAssertTrue(UITestWait.until(3) { copy.label.hasPrefix("Code copied") },
                      "the pill stays and says so: \(copy.label)")
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        spot.click()
        // Longer than a trash takes to leave the list.
        RunLoop.current.run(until: Date().addingTimeInterval(3))
        XCTAssertTrue(t1.exists, "the mail with the code is still in the Inbox")
        XCTAssertTrue(t2.exists, "the next mail is still in the Inbox")
    }

    /// DEC-228: "Send test notification" shows a sample pill in the notch
    /// style, with the demo account's generic text; its actions only close
    /// it and touch no mail.
    func testTestNotificationShowsASamplePillThatTouchesNoMail() {
        let app = launch(notch: "")
        let t1 = element(app, "threadRow.you@example.com:t1")
        XCTAssertTrue(t1.appears(timeout: 10), "demo inbox should load")
        app.typeKey(",", modifierFlags: .command)
        let settings = app.windows.matching(NSPredicate(format: "title CONTAINS 'Settings'")).firstMatch
        XCTAssertTrue(settings.appears(timeout: 5))
        let pane = element(app, "settings.pane.general")
        XCTAssertTrue(pane.appears(timeout: 5))
        pane.click()
        let button = element(app, "settings.testNotification")
        XCTAssertTrue(button.appears(timeout: 5), "the button is there")
        button.click()

        let open = element(app, "notch.pill.open")
        XCTAssertTrue(open.appears(timeout: 10), "the sample pill shows")
        XCTAssertTrue(open.label.hasPrefix("New mail"), "generic account: \(open.label)")
        XCTAssertFalse(open.label.contains("Alex"), "no sender for a generic account")
        element(app, "notch.archive").click()
        XCTAssertTrue(UITestWait.until(5) { !open.exists }, "Archive closes the sample")
        XCTAssertTrue(t1.exists, "no mail was archived")
    }

    /// Owner's report on 0.12.2: "Send test notification" showed nothing.
    /// Only the first pill after launch showed: a panel shown again was
    /// sized for its empty content before SwiftUI drew the new pill, then
    /// grew upwards off the top of the screen. A second test pill, after the
    /// first one closed, must be on screen.
    func testASecondTestNotificationShowsOnScreen() {
        let app = launch(notch: "")
        XCTAssertTrue(element(app, "threadRow.you@example.com:t1").appears(timeout: 10),
                      "demo inbox should load")
        app.typeKey(",", modifierFlags: .command)
        let pane = element(app, "settings.pane.general")
        XCTAssertTrue(pane.appears(timeout: 5))
        pane.click()
        let button = element(app, "settings.testNotification")
        XCTAssertTrue(button.appears(timeout: 5), "the button is there")
        let open = element(app, "notch.pill.open")
        let pill = element(app, "notch.pill")
        for round in 1...2 {
            button.click()
            XCTAssertTrue(open.appears(timeout: 10), "round \(round): the sample pill shows")
            XCTAssertTrue(pill.staysInPlace(), "round \(round): the pill settles")
            // XCUITest frames start at the main screen's top, y downwards.
            XCTAssertGreaterThanOrEqual(pill.frame.minY, -1, "round \(round): on screen: \(pill.frame)")
            XCTAssertGreaterThan(pill.frame.height, 20, "round \(round): \(pill.frame)")
            element(app, "notch.archive").click()
            XCTAssertTrue(UITestWait.until(5) { !open.exists }, "round \(round): the pill closes")
            // Past the panel's tuck-back delay, so the next pill reuses a hidden panel.
            RunLoop.current.run(until: Date().addingTimeInterval(1))
        }
    }

    /// With sender and subject on, the pill names the sender and has a reply
    /// field; Esc in the field closes the pill.
    func testDetailedPillHasReplyAndEscClosesIt() {
        let app = launch(notch: "t1:detailed")
        let open = element(app, "notch.pill.open")
        XCTAssertTrue(open.appears(timeout: 10), "the pill shows")
        XCTAssertTrue(open.label.hasPrefix("Dana Okafor"), "sender shown: \(open.label)")
        let reply = element(app, "notch.reply")
        XCTAssertTrue(reply.exists, "Reply for an account that shows sender and subject")
        reply.click()
        reply.typeText("Thanks")
        XCTAssertTrue(UITestWait.until(3) { (reply.value as? String) == "Thanks" },
                      "typing reaches the field: \(String(describing: reply.value))")
        reply.typeKey(.escape, modifierFlags: [])
        XCTAssertTrue(UITestWait.until(5) { !open.exists }, "Esc closes the pill")
    }

    /// DEC-301: "Until I close it" outlasts the default 6 s; its X closes the
    /// waiting pill too (DEC-303).
    func testPillStaysUntilClosed() {
        let app = launch(notch: "t1,t2", arguments: ["-notchPillDuration", "untilClosed"])
        let open = element(app, "notch.pill.open")
        XCTAssertTrue(open.appears(timeout: 10), "the pill shows")
        RunLoop.current.run(until: Date().addingTimeInterval(8))
        XCTAssertTrue(open.exists, "still there after more than 6 s")
        element(app, "notch.close").click()
        XCTAssertTrue(UITestWait.until(5) { !open.exists }, "Close closes the queue")
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        XCTAssertFalse(open.exists, "the second mail does not come up")
    }

    /// DEC-306: the arrows show the other mail and change none. A reply
    /// being typed never moves to the other sender.
    func testArrowsMoveBetweenTheWaitingMails() {
        let app = launch(notch: "t1,t2:detailed", arguments: ["-notchPillDuration", "untilClosed"])
        let open = element(app, "notch.pill.open")
        XCTAssertTrue(open.appears(timeout: 10), "the pill shows")
        let first = open.label
        let previous = element(app, "notch.previous"), next = element(app, "notch.next")
        XCTAssertFalse(previous.isEnabled, "nothing before the first")
        let reply = element(app, "notch.reply")
        reply.click()
        reply.typeText("Thanks")
        XCTAssertTrue(UITestWait.until(3) { (reply.value as? String) == "Thanks" })
        next.click()
        XCTAssertTrue(UITestWait.until(5) { open.label != first }, "the second mail: \(open.label)")
        XCTAssertFalse(next.isEnabled, "nothing after the last")
        // Time for a late write from the field that went away.
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        XCTAssertNotEqual(reply.value as? String, "Thanks", "the text stayed with the first mail")
        previous.click()
        XCTAssertTrue(UITestWait.until(5) { open.label == first }, "back to the first: \(open.label)")
        XCTAssertTrue(UITestWait.until(3) { (reply.value as? String) == "Thanks" },
                      "with its text: \(String(describing: reply.value))")
        let shot = XCTAttachment(screenshot: element(app, "notch.pill").screenshot())
        shot.name = "notch-arrows"
        shot.lifetime = .keepAlways
        add(shot)
        XCTAssertTrue(element(app, "threadRow.you@example.com:t1").exists)
        XCTAssertTrue(element(app, "threadRow.you@example.com:t2").exists)
    }

    /// "All displays": a pill on the simulated notch and one on the second
    /// display, lower on the screen; handling it on either closes both.
    func testAllDisplaysShowsOnePillEachAndClosesTogether() {
        let app = launch(notch: "t1", displays: "all")
        let panels = app.descendants(matching: .any).matching(identifier: "notch.pill")
        XCTAssertTrue(UITestWait.until(10) { panels.count == 2 }, "one pill per display: \(panels.count)")
        XCTAssertNotEqual(panels.element(boundBy: 0).frame.minY, panels.element(boundBy: 1).frame.minY,
                          "the displays are in different places")
        app.descendants(matching: .any).matching(identifier: "notch.archive").element(boundBy: 1).click()
        XCTAssertTrue(UITestWait.until(10) { panels.count == 0 }, "both pills close together")
    }

    /// "Built-in display": the second display gets nothing.
    func testBuiltInDisplayOnlyShowsOnePill() {
        let app = launch(notch: "t1", displays: "builtIn")
        XCTAssertTrue(element(app, "notch.pill.open").appears(timeout: 10))
        XCTAssertEqual(app.descendants(matching: .any).matching(identifier: "notch.pill").count, 1)
    }

    /// DEC-222 (#455): with "Copy sign-in codes as they arrive" on, a new
    /// mail's code is on the clipboard, marked concealed and transient, and
    /// the pill says "Code copied" (on is the default, DEC-285); off, nothing
    /// is copied.
    func testCopySignInCodesAsTheyArrive() {
        let board = NSPasteboard.general
        let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
        let transient = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
        board.clearContents()
        board.setString("before", forType: .string)

        var app = launch(notch: "t1", code: "Your sign-in code is 482193",
                         arguments: ["-autoCopyCodes", "NO"])
        var copy = element(app, "notch.copyCode")
        XCTAssertTrue(copy.appears(timeout: 10), "the pill offers the code")
        XCTAssertTrue(copy.label.hasPrefix("Copy code"), "off: \(copy.label)")
        XCTAssertEqual(board.string(forType: .string), "before", "off: nothing is copied")
        app.terminate()

        app = launch(notch: "t1", code: "Your sign-in code is 482193")
        copy = element(app, "notch.copyCode")
        XCTAssertTrue(copy.appears(timeout: 10), "the pill shows")
        XCTAssertTrue(copy.label.hasPrefix("Code copied"), "the pill says so: \(copy.label)")
        XCTAssertTrue(UITestWait.until(5) { board.string(forType: .string) == "482193" },
                      "exactly the code: \(String(describing: board.string(forType: .string)))")
        let types = board.types ?? []
        XCTAssertTrue(types.contains(concealed) && types.contains(transient),
                      "marked for clipboard managers: \(types)")
    }
}

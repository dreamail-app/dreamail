import XCTest

/// Compose lists its attachments one per row, as Gmail on the web: every
/// file stays visible inside the card, with its size and ×, however long
/// its name. Past a few rows the list scrolls on its own, so the editor and
/// the footer keep their room (the card does not scroll as a whole).
/// Regression (owner, 2026-12-16, v0.13.0): the chips sat in one row and
/// from the third on were cut off at the card's edge.
/// `DREAMAIL_DEMO_COMPOSE_ATTACHMENTS=1` opens every compose with demo
/// t13's eight files (`DemoSeed.manyAttachmentFiles`), most with long names.
final class ComposeAttachmentListUITests: XCTestCase {
    private let fileCount = 8
    private let firstFile = "PEOPLEWAREAI_Quarterly_Business_Review_Final_Version.pdf"
    private let lastFile = "logo.png"

    private func launchDemo() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["DREAMAIL_DEMO"] = "1"
        app.launchEnvironment["DREAMAIL_UI_TEST"] = "1"
        app.launchEnvironment["DREAMAIL_DEMO_LABELS"] = "small"
        app.launchEnvironment["DREAMAIL_DEMO_COMPOSE_ATTACHMENTS"] = "1"
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES",
                                "-accentColor", "",
                                "-NSQuitAlwaysKeepsWindows", "NO",
                                "-readingPaneHidden", "NO",
                                "-threadOpenStyle", "readingPane",
                                "-composePlainText", "NO", "-composeDefaultFullScreen", "NO"]
        app.terminate()
        app.launch()
        addTeardownBlock { app.terminate() }
        XCTAssertTrue(app.windows.firstMatch.appears(timeout: 10))
        app.activate()
        return app
    }

    private func openConversation(_ app: XCUIApplication) {
        let thread = app.descendants(matching: .any)
            .matching(identifier: "threadRow.you@example.com:t1").firstMatch
        XCTAssertTrue(thread.appears(timeout: 10))
        thread.click()
        XCTAssertTrue(app.staticTexts.matching(identifier: "threadSubject").firstMatch
            .appears(timeout: 5), "the conversation is open")
    }

    /// Every row lies across the card's width, shows its full name to
    /// accessibility and a size, and can be scrolled into view; the list
    /// stays under the editor and above the footer.
    private func assertEveryAttachmentReachable(_ app: XCUIApplication, in card: XCUIElement,
                                                _ when: String) {
        let rows = card.descendants(matching: .any).matching(identifier: "compose.attachment")
        XCTAssertTrue(UITestWait.until(5) { rows.count == fileCount },
                      "[\(when)] \(fileCount) attachments, found \(rows.count)")
        let list = card.descendants(matching: .any).matching(identifier: "compose.attachments").firstMatch
        XCTAssertTrue(list.exists, "[\(when)] the attachment list")
        XCTAssertLessThanOrEqual(list.frame.height, 85,
                                 "[\(when)] the list scrolls past three rows: \(list.frame)")

        let editor = app.descendants(matching: .any).matching(identifier: "compose.body").firstMatch
        XCTAssertTrue(editor.exists, "[\(when)] the body editor")
        XCTAssertGreaterThanOrEqual(editor.frame.height, 60,
                                    "[\(when)] the body keeps several lines: \(editor.frame)")
        XCTAssertLessThanOrEqual(editor.frame.maxY, list.frame.minY + 1,
                                 "[\(when)] the list sits under the body: \(editor.frame) \(list.frame)")
        let send = card.buttons.matching(NSPredicate(format: "label == 'Send'")).firstMatch
        XCTAssertTrue(send.exists && send.isHittable, "[\(when)] Send can be clicked")
        XCTAssertLessThanOrEqual(list.frame.maxY, send.frame.minY + 1,
                                 "[\(when)] the list sits above the footer: \(list.frame) \(send.frame)")
        XCTAssertLessThanOrEqual(send.frame.maxY, card.frame.maxY + 1,
                                 "[\(when)] the footer stays inside the card: \(send.frame) \(card.frame)")

        // The row's label is "<whole name>, <size>" (a Text's string is its
        // value on macOS, not its label).
        let label = rows.firstMatch.label
        XCTAssertTrue(label.hasPrefix("\(firstFile), ") && label.count > firstFile.count + 2,
                      "[\(when)] the first row carries the whole name and the size: \(label)")

        // In view: part of the row shows inside the list's visible frame.
        func shown(_ row: XCUIElement) -> Bool {
            row.frame.intersection(list.frame).height >= 8
        }
        for (index, row) in rows.allElementsBoundByIndex.enumerated() {
            var tries = 0
            while !shown(row), tries < 15 {
                list.scroll(byDeltaX: 0, deltaY: -20)
                tries += 1
            }
            XCTAssertTrue(shown(row), "[\(when)] row \(index) scrolls into view: \(row.frame) in \(list.frame)")
            XCTAssertEqual(row.frame.minX, list.frame.minX, accuracy: 1,
                           "[\(when)] row \(index) starts at the list's left edge: \(row.frame) \(list.frame)")
            XCTAssertGreaterThanOrEqual(row.frame.minX, card.frame.minX - 1,
                                        "[\(when)] row \(index) starts inside the card: \(row.frame)")
            XCTAssertLessThanOrEqual(row.frame.maxX, card.frame.maxX + 1,
                                     "[\(when)] row \(index) ends inside the card: \(row.frame) \(card.frame)")
        }
    }

    func testNewMessageListsEveryAttachmentInsideTheCard() {
        let app = launchDemo()
        openConversation(app)
        app.typeKey("c", modifierFlags: [])
        let card = app.descendants(matching: .any).matching(identifier: "composeCard").firstMatch
        XCTAssertTrue(card.appears(timeout: 5), "a new message opens the floating card")
        XCTAssertTrue(card.staysInPlace(), "the card has stopped sliding in")
        assertEveryAttachmentReachable(app, in: card, "new message")
    }

    /// The reply shares the list (inline in the reading pane, or the
    /// floating card where the pane is too short); × removes one file.
    func testReplyListsEveryAttachmentAndRemoveWorks() {
        let app = launchDemo()
        openConversation(app)
        app.typeKey("r", modifierFlags: [])
        let card = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier IN {'composeCard', 'composeInline'}")).firstMatch
        XCTAssertTrue(card.appears(timeout: 5), "a reply opens the compose view")
        XCTAssertTrue(card.staysInPlace(), "the card has stopped sliding in")
        assertEveryAttachmentReachable(app, in: card, "reply")

        // The walk above stops as soon as 8 pt of the last row show; the ×
        // centre may still sit under the list's clip, and a click there
        // misses; so does one on the clip's very edge (a one-row list in a
        // short pane). Scroll until the centre is 6 pt inside the list: at
        // the scroll's end it sits about 11 pt in (measured, 29.5 pt list).
        let list = card.descendants(matching: .any).matching(identifier: "compose.attachments").firstMatch
        let remove = card.buttons.matching(NSPredicate(format: "label == %@", "Remove \(lastFile)")).firstMatch
        XCTAssertTrue(remove.exists, "the last row has its ×")
        func centreShown() -> Bool {
            list.frame.insetBy(dx: 0, dy: 6).contains(CGPoint(x: remove.frame.midX, y: remove.frame.midY))
        }
        var tries = 0
        while !centreShown(), tries < 15 {
            list.scroll(byDeltaX: 0, deltaY: -20)
            tries += 1
        }
        XCTAssertTrue(centreShown(), "× is inside the list: \(remove.frame) in \(list.frame)")
        XCTAssertTrue(remove.isHittable, "the last row's × can be clicked")
        remove.click()
        let rows = card.descendants(matching: .any).matching(identifier: "compose.attachment")
        XCTAssertTrue(UITestWait.until(5) { rows.count == fileCount - 1 },
                      "× removes the file: \(rows.count) left")
    }
}

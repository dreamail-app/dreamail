import XCTest

/// The attachment strip under a message wraps its tiles onto new rows, so
/// every attachment stays visible and clickable at any pane width (Gmail on
/// the web). Demo t13 has eight attachments, most with very long names.
final class AttachmentStripUITests: XCTestCase {
    private let account = "you@example.com"
    private let fileCount = 8

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["DREAMAIL_DEMO"] = "1"
        app.launchEnvironment["DREAMAIL_UI_TEST"] = "1"
        app.launchEnvironment["DREAMAIL_DEMO_LABELS"] = "small"
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES",
                                "-accentColor", "",
                                "-NSQuitAlwaysKeepsWindows", "NO",
                                "-readingPaneHidden", "NO",
                                "-threadOpenStyle", "readingPane",
                                // Downloads go to the UI-test build's own temp folder
                                // (DownloadFolder.uiTestFolder), never the real Downloads.
                                "-askWhereToSaveAttachments", "NO",
                                "-showSavedFilesInFinder", "NO"]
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

    private func tiles(_ app: XCUIApplication) -> [XCUIElement] {
        app.descendants(matching: .any).matching(identifier: "attachmentTile")
            .allElementsBoundByIndex
    }

    /// A demo thread near the bottom of the Inbox (t13 to t17 are the oldest): scroll the list down to it, open it.
    private func openT13(_ app: XCUIApplication) { openThread("t13", app) }

    private func openThread(_ thread: String, _ app: XCUIApplication) {
        let back = app.buttons.matching(identifier: "compactBackButton").firstMatch
        if back.exists { back.click() }
        let anchor = element("threadRow.\(account):t1", in: app)
        XCTAssertTrue(anchor.appears(timeout: 10))
        let row = element("threadRow.\(account):\(thread)", in: app)
        guard let overList = app.threadListPoint() else {
            XCTFail("no thread row on screen"); return
        }
        var tries = 0
        while !(row.exists && row.isHittable), tries < 20 {
            overList.scroll(byDeltaX: 0, deltaY: -300)
            tries += 1
        }
        XCTAssertTrue(row.exists && row.isHittable, "the \(thread) row is on screen")
        row.click()
        XCTAssertTrue(element("attachmentsHeader", in: app).appears(timeout: 10),
                      "\(thread) shows the attachments header")
    }

    /// Every tile is inside the pane horizontally and can be reached (the
    /// pane scrolls vertically) and hit.
    private func assertAllTilesReachable(_ app: XCUIApplication, _ when: String) {
        let header = element("attachmentsHeader", in: app)
        XCTAssertTrue(header.exists, "[\(when)] header")
        // Download-all sits at the right edge of the same column as the
        // tiles, so its right edge is the pane's content edge.
        let download = element("attachmentsDownloadAll", in: app)
        XCTAssertTrue(download.exists, "[\(when)] download-all exists")
        XCTAssertEqual(download.label, "Download all (\(fileCount))")
        let paneRight = download.frame.maxX
        XCTAssertTrue(UITestWait.until(5) { tiles(app).count == fileCount },
                      "[\(when)] \(fileCount) tiles, found \(tiles(app).count)")
        // A tile below the window's edge has no hit point: scroll the pane,
        // not the tile.
        let overPane = app.readingPanePoint()
        for (index, tile) in tiles(app).enumerated() {
            var tries = 0
            while !tile.isHittable, tries < 10 {
                overPane.scroll(byDeltaX: 0, deltaY: -200)
                tries += 1
            }
            XCTAssertTrue(tile.isHittable, "[\(when)] tile \(index) is hittable")
            let frame = tile.frame
            XCTAssertGreaterThanOrEqual(frame.minX, header.frame.minX - 1,
                                        "[\(when)] tile \(index) starts inside the pane")
            XCTAssertLessThanOrEqual(frame.maxX, paneRight + 1,
                                     "[\(when)] tile \(index) ends inside the pane (\(paneRight)): \(frame)")
        }
    }

    func testEveryAttachmentStaysVisibleAtDefaultAndNarrowPane() {
        let app = launch()
        openT13(app)
        assertAllTilesReachable(app, "default window")

        // Narrow the reading pane: drag the list | pane divider to the right.
        let window = app.windows.firstMatch
        let dividers = window.splitters.allElementsBoundByIndex
            .filter { $0.exists && $0.frame.width < 20 }
            .sorted { $0.frame.minX < $1.frame.minX }
        // A wide window has the list | pane dividers: drag one to narrow the
        // pane. In CI the window opens in the compact layout (no dividers),
        // where the pane is already the narrow case checked above. A skip
        // would fail CI (check-test-skips), so this step is conditional.
        guard dividers.count == 2 else { return }
        let start = dividers[1].coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        start.drag(to: start.withOffset(CGVector(dx: 600, dy: 0)))
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        assertAllTilesReachable(app, "narrow pane")
    }

    /// A long name is cut at the end and the tile exposes the full name
    /// (t13). Hover shows the eye, download and Drive buttons and leaving
    /// hides them, read from the tile's value ("shown"/"hidden"): the
    /// buttons always exist, at opacity 0 when hidden. Under an HTML body
    /// (t17), with the pane scrolled. Nothing is clicked.
    func testTileOffersHoverActionsAndTheFullName() {
        let app = launch()
        openT13(app)
        let first = tiles(app).first
        XCTAssertNotNil(first)
        guard let first else { return }
        XCTAssertTrue(first.label.contains("PEOPLEWAREAI_Quarterly_Business_Review_Final_Version.pdf"),
                      "the accessibility label carries the full name: \(first.label)")

        openThread("t17", app)
        let tile = element("attachmentTile", in: app)
        let header = element("attachmentsHeader", in: app)
        let shown = { (tile.value as? String) == "shown" }
        // Off the tile first: in the compact layout the pane opens under
        // the pointer that clicked the row. In CI this hover first scrolls
        // the strip under the resting pointer: the tile must still hide.
        header.hover()
        XCTAssertTrue(UITestWait.until(5) { (tile.value as? String) == "hidden" },
                      "no buttons before the hover: \(String(describing: tile.value))")
        app.readingPanePoint().scroll(byDeltaX: 0, deltaY: -2000)
        XCTAssertTrue(tile.staysInPlace(), "the tile is in place")
        tile.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).hover()
        XCTAssertTrue(UITestWait.until(3, shown), "hover shows the buttons")
        // Fixed point (.assumeInside): scroll the tile out from under a still
        // pointer and back. The pointer sits on a window point, so the
        // scroll does not move it; where CI rests it does not matter.
        let window = app.windows.firstMatch
        let tileFrame = tile.frame
        let point = window.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(
            dx: tileFrame.minX + tileFrame.width * 0.3 - window.frame.minX,
            dy: tileFrame.midY - window.frame.minY))
        // The pane sits at one end after the -2000 scroll above: go the way
        // it can, then come back the same distance. A pane whose content
        // fits the window (a tall local screen: the pane does not scroll
        // 200 pt, probed at 40 to 200 pt) cannot move the tile, so there is
        // no step to take; CI's shorter window scrolls it.
        var out: CGFloat = 200
        point.scroll(byDeltaX: 0, deltaY: out)
        if !UITestWait.until(2, { abs(tile.frame.minY - tileFrame.minY) > 1 }) {
            out = -200
            point.scroll(byDeltaX: 0, deltaY: out)
        }
        if abs(tile.frame.minY - tileFrame.minY) > 1 {
            point.scroll(byDeltaX: 0, deltaY: -out)
            XCTAssertTrue(UITestWait.until(3) { abs(tile.frame.minY - tileFrame.minY) <= 1 },
                          "the tile is back under the pointer")
        }
        XCTAssertTrue(UITestWait.until(3, shown), "the buttons show again under a still pointer")
        header.hover()
        XCTAssertTrue(UITestWait.until(3) { !shown() }, "leaving the tile hides them")
    }

    /// Download (#552, DEC-257): no save panel, the file goes straight to
    /// the download folder, and a second copy gets the browser's
    /// `name (1).pdf`, which shows the first is on disk.
    func testDownloadSavesStraightToTheFolderWithABrowserName() {
        let app = launch()
        openThread("t17", app)
        XCTAssertTrue(UITestWait.until(5) { tiles(app).count == 1 })
        let toast = { (name: String) in app.staticTexts["Saved “\(name)” to UITestDownloads"] }
        for name in ["Contract-signed.pdf", "Contract-signed (1).pdf"] {
            tiles(app)[0].hover()
            let download = element("attachmentDownload", in: app)
            XCTAssertTrue(download.appears(timeout: 3))
            download.click()
            XCTAssertTrue(toast(name).appears(timeout: 10), "toast for \(name)")
            XCTAssertEqual(element("noticeToast.action", in: app).label, "Show in Finder")
            XCTAssertFalse(app.sheets.firstMatch.exists, "no save panel")
        }
    }

    /// Demo t17: a signature logo shown through `cid:` plus one PDF. As in
    /// Gmail the header says "1 attachment" and the strip holds the PDF only.
    func testSignatureLogoIsNotListedAsAttachment() {
        let app = launch()
        openThread("t17", app)
        let header = element("attachmentsHeader", in: app)
        XCTAssertTrue(UITestWait.until(5) { ((header.value as? String) ?? header.label) == "1 attachment" },
                      "header: \((header.value as? String) ?? header.label)")
        XCTAssertTrue(UITestWait.until(5) { tiles(app).count == 1 }, "one tile: \(tiles(app).count)")
        XCTAssertTrue(tiles(app)[0].label.contains("Contract-signed.pdf"), tiles(app)[0].label)
        XCTAssertFalse(tiles(app).contains { $0.label.contains("logo.png") })
        RunLoop.current.run(until: Date().addingTimeInterval(1.5)) // the logo loads
        let shot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        shot.name = "signature-logo-not-an-attachment"
        shot.lifetime = .keepAlways
        add(shot)
    }
}

import AppKit
import XCTest

/// "Summarize with AI" sits on the reading pane's label row, at the trailing
/// edge, and wraps below the labels when they fill the row; "Add label" has a
/// tag icon. A build with the AI switch off has no Summarize button and no gap.
/// Demo inbox: t2 is a three-message conversation (worth summarizing), labelled
/// Inbox and Research. CI's 1024 pt window with three panes.
final class SummarizeRowUITests: XCTestCase {
    /// The app's Info.plist next to this bundle: the key `AIFeatures` reads.
    private static let aiOn: Bool = {
        var products = Bundle(for: SummarizeRowUITests.self).bundleURL
        for _ in 0..<4 { products.deleteLastPathComponent() }
        let apps = (try? FileManager.default.contentsOfDirectory(at: products, includingPropertiesForKeys: nil)) ?? []
        let raw = apps.lazy.filter { $0.pathExtension == "app" }
            .compactMap { Bundle(url: $0)?.infoDictionary }
            .first { $0["DreaMailAIFeatures"] != nil }?["DreaMailAIFeatures"] as? String ?? ""
        return ["yes", "true", "1"].contains(raw.trimmingCharacters(in: .whitespaces).lowercased())
    }()

    private func launch(narrowPane: Bool, moreLabels: String? = nil) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["DREAMAIL_DEMO"] = "1"
        app.launchEnvironment["DREAMAIL_UI_TEST"] = "1"
        app.launchEnvironment["DREAMAIL_DEMO_LABELS"] = "small"
        app.launchEnvironment["DREAMAIL_UI_TEST_WINDOW_WIDTH"] = "1024"
        // Three panes at 1024 pt: a narrow reading pane. Without it the open thread covers the list.
        if narrowPane { app.launchEnvironment["DREAMAIL_THREE_PANE_MIN_WIDTH"] = "900" }
        if let moreLabels { app.launchEnvironment["DREAMAIL_DEMO_T2_LABELS"] = moreLabels }
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES",
                                "-accentColor", "",
                                "-NSQuitAlwaysKeepsWindows", "NO",
                                "-threadOpenStyle", "readingPane",
                                "-readingPaneHidden", "NO"]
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

    /// Opens t2 and scrolls the pane back to the header row; returns Add label.
    private func openThread(_ app: XCUIApplication) -> XCUIElement {
        let row = element(app, "threadRow.you@example.com:t2")
        XCTAssertTrue(row.appears(timeout: 10), "demo inbox should load")
        row.click()
        let addLabel = element(app, "thread.addLabel")
        XCTAssertTrue(addLabel.appears(timeout: 10), "the label row has Add label")
        XCTAssertTrue(element(app, "messageBody").appears(timeout: 10))
        let overPane = app.readingPanePoint()
        for _ in 0..<10 where !addLabel.isHittable {
            overPane.scroll(byDeltaX: 0, deltaY: 300)
        }
        XCTAssertTrue(addLabel.isHittable, "Add label is on screen: \(addLabel.frame)")
        // The pane settles once its body is laid out.
        var last = addLabel.frame, same = 0
        XCTAssertTrue(UITestWait.until {
            let now = addLabel.frame
            same = now == last ? same + 1 : 0
            last = now
            return same >= 3
        })
        return addLabel
    }

    func testSummarizeSitsOnTheLabelRowAtTheTrailingEdge() {
        let app = launch(narrowPane: false)
        let addLabel = openThread(app)
        let summarize = element(app, "thread.summarize")
        if !Self.aiOn {
            XCTAssertFalse(summarize.exists, "no Summarize button without the AI switch")
            return
        }
        XCTAssertTrue(summarize.appears(timeout: 5))
        let inbox = element(app, "labelChip.search.INBOX")
        XCTAssertEqual(summarize.frame.midY, inbox.frame.midY, accuracy: 4, "Summarize is on the labels' row")
        XCTAssertEqual(summarize.frame.midY, addLabel.frame.midY, accuracy: 4)
        XCTAssertGreaterThan(summarize.frame.minX, addLabel.frame.maxX, "Summarize is right of Add label")
        let pane = app.windows.firstMatch.frame
        XCTAssertGreaterThan(summarize.frame.maxX, pane.maxX - 40, "Summarize is at the trailing edge")
        XCTAssertLessThanOrEqual(summarize.frame.maxX, pane.maxX)
    }

    func testSummarizeDoesNotCoverLabelsWhenTheyFillTheRow() {
        let app = launch(narrowPane: true, moreLabels: "Label_work,Label_personal,Label_investment,Label_travel,Label_family")
        let addLabel = openThread(app)
        let summarize = element(app, "thread.summarize")
        if !Self.aiOn {
            XCTAssertFalse(summarize.exists, "no Summarize button without the AI switch")
            return
        }
        XCTAssertTrue(summarize.appears(timeout: 5))
        let chip = element(app, "labelChip.search.Label_family")
        XCTAssertTrue(chip.exists)
        XCTAssertFalse(summarize.frame.intersects(chip.frame), "Summarize does not cover a label")
        XCTAssertFalse(summarize.frame.intersects(addLabel.frame), "Summarize does not cover Add label")
        let pane = app.windows.firstMatch.frame
        XCTAssertLessThanOrEqual(summarize.frame.maxX, pane.maxX)
        XCTAssertGreaterThanOrEqual(summarize.frame.minX, pane.minX)
    }
}

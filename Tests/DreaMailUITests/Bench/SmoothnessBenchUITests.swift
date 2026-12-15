import AppKit
import XCTest

/// `make bench-smooth` (DEC-260): drives the demo inbox through each
/// scenario and prints the frame intervals the app measured
/// (`FrameIntervalRecorder`) as one `BENCH-SMOOTH {json}` line, which
/// scripts/bench-smooth.py reads from the xcodebuild output. A local tool:
/// no CI shard runs this folder (.github/scripts/ui-shards.py leaves it out).
/// The scenarios assert that they happened, never how smooth they were.
final class SmoothnessBenchUITests: XCTestCase {
    private static let appInfo: [String: Any]? = {
        // …/Products/<config>/DreaMailUITests-Runner.app/Contents/PlugIns/DreaMailUITests.xctest
        var products = Bundle(for: SmoothnessBenchUITests.self).bundleURL
        for _ in 0..<4 { products.deleteLastPathComponent() }
        let apps = (try? FileManager.default.contentsOfDirectory(at: products, includingPropertiesForKeys: nil)) ?? []
        return apps.lazy.filter { $0.pathExtension == "app" }
            .compactMap { Bundle(url: $0)?.infoDictionary }
            .first { $0["DreaMailAIFeatures"] != nil }
    }()

    private func built(_ key: String) -> Bool {
        let raw = (Self.appInfo?[key] as? String ?? "").trimmingCharacters(in: .whitespaces).lowercased()
        return ["yes", "true", "1"].contains(raw)
    }

    private func launch(readingPane: Bool) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["DREAMAIL_DEMO"] = "1"
        app.launchEnvironment["DREAMAIL_UI_TEST"] = "1"
        app.launchEnvironment["DREAMAIL_BENCH_FRAMES"] = "1"
        app.launchEnvironment["DREAMAIL_UI_TEST_WINDOW_WIDTH"] = "1200"
        // Two older pages: a list long enough to scroll.
        app.launchEnvironment["DREAMAIL_DEMO_OLDER"] = "1"
        app.launchArguments += ["-ApplePersistenceIgnoreState", "YES",
                                "-NSQuitAlwaysKeepsWindows", "NO",
                                "-threadOpenStyle", "readingPane",
                                "-readingPaneHidden", readingPane ? "NO" : "YES",
                                "-sidebarHidden", "NO"]
        app.terminate()
        app.launch()
        addTeardownBlock { app.terminate() }
        XCTAssertTrue(app.windows.firstMatch.appears(timeout: 10))
        app.activate()
        XCTAssertTrue(row(app, "t1").appears(timeout: 10), "the demo inbox loaded")
        return app
    }

    private func row(_ app: XCUIApplication, _ thread: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: "threadRow.you@example.com:\(thread)").firstMatch
    }

    private func element(_ app: XCUIApplication, _ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    private func recorder(_ app: XCUIApplication) -> XCUIElement {
        let recorder = element(app, "benchFrameIntervals")
        XCTAssertTrue(recorder.appears(timeout: 5), "the frame recorder is in the window")
        return recorder
    }

    /// The recorder's value: refresh interval and every interval so far, in ms.
    /// One query: the value alone, so no earlier query's stall is read with it.
    private func intervals(_ recorder: XCUIElement) -> (refresh: Double, all: [Double]) {
        let parts = (recorder.value as? String ?? "").split(separator: ";", omittingEmptySubsequences: false)
        let refresh = parts.first.flatMap { Double($0) } ?? 0
        let all = parts.count > 1 ? parts[1].split(separator: ",").compactMap { Double($0) } : []
        return (refresh, all)
    }

    /// Runs `body` and prints the intervals the app measured during it.
    private func measure(_ name: String, _ app: XCUIApplication, _ body: () -> Void) {
        let recorder = recorder(app)
        let before = intervals(recorder).all.count
        body()
        let (refresh, all) = intervals(recorder)
        // One more: the first interval after the read spans the rest of that query.
        let during = Array(all.dropFirst(before + 1))
        XCTAssertFalse(during.isEmpty, "\(name): no frame measured")
        let record: [String: Any] = ["scenario": name, "refresh_ms": refresh, "intervals_ms": during]
        let json = (try? JSONSerialization.data(withJSONObject: record)).flatMap { String(data: $0, encoding: .utf8) }
        print("BENCH-SMOOTH \(json ?? "{}")")
    }

    /// A point over the list or the reading pane, from an element on screen.
    private func point(over element: XCUIElement, in app: XCUIApplication) -> XCUICoordinate {
        let window = app.windows.firstMatch
        let frame = element.frame
        return window.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: frame.midX - window.frame.minX, dy: frame.midY - window.frame.minY))
    }

    func testScrollMessageList() {
        let app = launch(readingPane: false)
        let list = point(over: row(app, "t1"), in: app)
        // Warm-up, not measured: load both older pages, then back to the top.
        // Two pages of `OlderMail.pageSize` (50), which this target does not compile.
        let last = row(app, "older99")
        XCTAssertTrue(UITestWait.until(60) {
            if last.exists { return true }
            list.scroll(byDeltaX: 0, deltaY: -2_000)
            return last.exists
        }, "the older pages loaded")
        for _ in 0..<10 { list.scroll(byDeltaX: 0, deltaY: 4_000) }
        XCTAssertTrue(UITestWait.until(5) { self.row(app, "t1").isHittable }, "back at the top")
        measure("list scroll", app) {
            for _ in 0..<25 { list.scroll(byDeltaX: 0, deltaY: -400) }
            for _ in 0..<25 { list.scroll(byDeltaX: 0, deltaY: 400) }
        }
    }

    func testScrollHTMLMessage() {
        let app = launch(readingPane: true)
        row(app, "t3").click()
        let web = app.webViews.firstMatch
        XCTAssertTrue(web.appears(timeout: 10), "the HTML message opened")
        XCTAssertTrue(web.staysInPlace(), "the message finished its layout")
        let pane = point(over: web, in: app)
        measure("html message scroll", app) {
            for _ in 0..<15 { pane.scroll(byDeltaX: 0, deltaY: -300) }
            for _ in 0..<15 { pane.scroll(byDeltaX: 0, deltaY: 300) }
        }
    }

    func testResizeWindow() {
        let app = launch(readingPane: true)
        let window = app.windows.firstMatch
        // The bottom-right corner, a few points inside the window.
        func corner() -> XCUICoordinate {
            window.coordinate(withNormalizedOffset: CGVector(dx: 1, dy: 1)).withOffset(CGVector(dx: -3, dy: -3))
        }
        func drag(by delta: CGFloat) {
            let start = corner()
            start.click(forDuration: 0.3, thenDragTo: start.withOffset(CGVector(dx: delta, dy: delta)),
                        withVelocity: 600, thenHoldForDuration: 0.2)
        }
        let initial = window.frame.size
        measure("window resize", app) {
            for _ in 0..<2 {
                drag(by: -1_500)  // to the minimum size
                drag(by: 3_000)  // to the screen's edge
            }
        }
        XCTAssertNotEqual(window.frame.size, initial, "the window resized")
    }

    func testOpenAndClosePanels() {
        let app = launch(readingPane: true)
        let panels = [("DreaMailCalendar", "k", "calendarPanel"), ("DreaMailChat", "j", "chatPanel")]
            .filter { built($0.0) }
        guard !panels.isEmpty else {
            print("BENCH-SMOOTH {\"scenario\": \"panels\", \"off\": true}")
            return
        }
        // Not measured: each panel opens and closes, and its first open loads it.
        for (_, key, id) in panels {
            app.typeKey(key, modifierFlags: [.command, .option])
            XCTAssertTrue(element(app, id).appears(timeout: 5), "\(id) opened")
            app.typeKey(key, modifierFlags: [.command, .option])
            XCTAssertTrue(UITestWait.until(5) { !self.element(app, id).exists }, "\(id) closed")
        }
        // Measured: shortcuts and fixed waits only. An element query walks the
        // app's accessibility tree on its main thread (over 1 s with a panel
        // open) and would be measured as the panel's frames.
        measure("panels open/close", app) {
            for _ in 0..<3 {
                for (_, key, _) in panels {
                    app.typeKey(key, modifierFlags: [.command, .option])
                    RunLoop.current.run(until: Date().addingTimeInterval(1))
                    app.typeKey(key, modifierFlags: [.command, .option])
                    RunLoop.current.run(until: Date().addingTimeInterval(1))
                }
            }
        }
    }
}

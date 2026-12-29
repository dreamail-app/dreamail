import XCTest

/// Polls a condition on the main run loop; shared by the UI tests that wait
/// for an accessibility label to change.
enum UITestWait {
    static func until(_ timeout: TimeInterval = 10, _ condition: () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if condition() { return true }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        return condition()
    }

    /// Does `input`, and once more when `done` is still false after 5 s: on
    /// a slow CI machine a synthesized click or key now and then has no effect.
    /// The repeat shows in the test's log as an activity.
    static func input(_ name: String, until done: () -> Bool, _ input: () -> Void) -> Bool {
        input()
        if until(5, done) { return true }
        XCTContext.runActivity(named: "\(name): no effect after 5 s, repeated once") { _ in input() }
        return until(5, done)
    }
}

extension XCUICoordinate {
    /// How long a drag holds the mouse down before it moves. A split view
    /// handles the mouse down only when the app gets to it: if that is after
    /// the hold and the move, the button is already up and nothing is
    /// dragged. With 0.2 s, a mouse down that reached the app 0.3 s late lost
    /// the drag 9 times in 10 (run 47333173705; 15 in 15 in run 47335145544),
    /// as in the rare divider failures on CI; it normally arrives within
    /// 40 ms. The app has no long-press action that a longer hold would start.
    static let dragHold: TimeInterval = 1.0

    /// The least time a drag spends moving. At XCTest's 500 pt/s a 30-pt drag
    /// lasts 60 ms, and a runner 50 ms late sent all its moves and the mouse
    /// up within 1 ms: AppKit merged the moves into one, which only starts a
    /// split view's drag, and the divider stayed (run 52473582935).
    static let dragMove: TimeInterval = 0.5

    /// A mouse drag from here to `end`. On macOS 27
    /// `press(forDuration:thenDragTo:)` does not drag and
    /// `click(forDuration:thenDragTo:)` does (CONTRIBUTING.md). Every drag in
    /// the suite goes through here, with `dragHold` and `dragMove`.
    func drag(to end: XCUICoordinate, holding seconds: TimeInterval = XCUICoordinate.dragHold) {
        let distance = hypot(end.screenPoint.x - screenPoint.x, end.screenPoint.y - screenPoint.y)
        let velocity = min(500, max(1, distance) / Self.dragMove)
        click(forDuration: seconds, thenDragTo: end,
              withVelocity: XCUIGestureVelocity(velocity), thenHoldForDuration: 0)
    }
}

extension XCUIApplication {
    /// The app's measure of how late the last mouse down and up reached it
    /// (UI-test build only), for a divider drag that did not move.
    var dividerInputLag: String {
        let split = descendants(matching: .splitGroup)
            .matching(NSPredicate(format: "title BEGINSWITH %@", "input lag")).firstMatch
        return split.exists ? split.title : "no input lag measured"
    }
}

extension XCUIElement {
    /// `waitForExistence(timeout:)` without its first-poll delay: XCTest
    /// checks about a second after the call even when the element is already
    /// there (686 such waits cost about 700 s of a CI run). Same result and
    /// same timeout; an element already on screen returns at once.
    /// Not for "must be gone" checks (`XCTAssertFalse`): there the delay
    /// gives a closing element its time to go, so those keep
    /// `waitForExistence`.
    @discardableResult
    func appears(timeout: TimeInterval) -> Bool {
        exists || waitForExistence(timeout: timeout)
    }

    /// True once the element's frame is the same on two reads 0.5 s apart:
    /// a block being laid out again, or a toast sliding in, has not stopped
    /// moving, and a click at its frame misses it.
    func staysInPlace(timeout: TimeInterval = 10) -> Bool {
        var last = frame
        return UITestWait.until(timeout) {
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
            defer { last = frame }
            return exists && frame == last
        }
    }
}

extension XCUIApplication {
    /// A point over the thread list, taken from a row now on screen. A wheel
    /// scroll goes to this point, never to a row: a row scrolled out of view
    /// has a zero frame and no hit point.
    func threadListPoint() -> XCUICoordinate? {
        let window = windows.firstMatch
        let rows = descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'threadRow.'"))
        guard let row = rows.allElementsBoundByIndex.first(where: {
            $0.frame.height > 0 && window.frame.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY))
        }) else { return nil }
        return window.coordinate(withNormalizedOffset: .zero).withOffset(
            CGVector(dx: row.frame.midX - window.frame.minX, dy: row.frame.midY - window.frame.minY))
    }
}

extension XCUIApplication {
    /// A point half way down the reading pane: between the rightmost
    /// divider and the window's right edge (the pane fills that span in
    /// both the three-pane and the compact layout). A wheel scroll there
    /// reaches the pane; an element scrolled out of view has a zero frame
    /// and no hit point, so it cannot place the scroll itself.
    func readingPanePoint() -> XCUICoordinate {
        let window = windows.firstMatch
        let left = window.splitters.allElementsBoundByIndex
            .filter { $0.exists && $0.frame.width < 20 }
            .map(\.frame.maxX).max() ?? window.frame.minX
        return window.coordinate(withNormalizedOffset: .zero).withOffset(
            CGVector(dx: (left + window.frame.maxX) / 2 - window.frame.minX,
                     dy: window.frame.height / 2))
    }
}

extension XCTestCase {
    /// Hovers `button` and waits for a help tag; keeps a screenshot of the
    /// window with the tag up.
    func helpTagAppears(over button: XCUIElement, in app: XCUIApplication,
                                record name: String) -> Bool {
        let tag = app.descendants(matching: .helpTag).firstMatch
        let away = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
        // Up to three passes: on the runner the tag sometimes never comes
        // (runs 47558398575, 49684445555). Each pass leaves the button, comes
        // back through a point beside its centre and then moves to the
        // centre: a real pointer move over the button restarts macOS's
        // tooltip delay, and the pointer ends where the tag belongs.
        var appeared = false
        for _ in 0..<3 where !appeared {
            away.hover()
            _ = tag.waitForNonExistence(timeout: 5)
            button.coordinate(withNormalizedOffset: CGVector(dx: 0.35, dy: 0.5)).hover()
            button.hover()
            appeared = tag.appears(timeout: 4)
        }
        let shot = XCTAttachment(screenshot: app.windows.firstMatch.screenshot())
        shot.name = "tooltip, \(name)"
        shot.lifetime = .keepAlways
        add(shot)
        return appeared
    }
}

import XCTest

final class HangWatchdogTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private let app = HangLog.App(version: "0.12.5", build: "812", macOS: "27.2.0")

    private func stamp(_ uptime: TimeInterval, wall: TimeInterval? = nil) -> HangStamp {
        .init(uptime: 1000 + uptime, wall: t0.addingTimeInterval(wall ?? uptime))
    }

    func testAShortPassIsNoHang() {
        var main = MainLoopTracker()
        var d = HangDetector()
        main.woke(at: stamp(0))
        XCTAssertEqual(d.tick(at: stamp(1), busySince: main.busySince, finished: main.takeFinished()), [])
        XCTAssertEqual(d.tick(at: stamp(2), busySince: main.busySince, finished: main.takeFinished()), [])
        main.idle(at: stamp(2.99))
        XCTAssertEqual(d.tick(at: stamp(3), busySince: main.busySince, finished: main.takeFinished()), [])
    }

    func testPastTheThresholdAHangStartsThenEndsWithItsExactDuration() {
        var main = MainLoopTracker()
        var d = HangDetector()
        main.woke(at: stamp(0.5))
        var events: [HangDetector.Event] = []
        for s in 1...6 {
            if Double(s) == 6 { main.idle(at: stamp(5.5)) }
            events += d.tick(at: stamp(Double(s)), busySince: main.busySince, finished: main.takeFinished())
        }
        let start = t0.addingTimeInterval(0.5)
        XCTAssertEqual(events, [.started(start: start), .ended(start: start, duration: 5)])
    }

    func testAHangOfExactlyTheThresholdBetweenTwoChecksIsRecorded() {
        var main = MainLoopTracker()
        var d = HangDetector()
        main.woke(at: stamp(0.5))
        XCTAssertEqual(d.tick(at: stamp(1), busySince: main.busySince, finished: main.takeFinished()), [])
        XCTAssertEqual(d.tick(at: stamp(2), busySince: main.busySince, finished: main.takeFinished()), [])
        XCTAssertEqual(d.tick(at: stamp(3), busySince: main.busySince, finished: main.takeFinished()), [])
        main.idle(at: stamp(3.5))
        main.woke(at: stamp(3.6))
        XCTAssertEqual(d.tick(at: stamp(4), busySince: main.busySince, finished: main.takeFinished()),
                       [.ended(start: t0.addingTimeInterval(0.5), duration: 3)])
    }

    func testBusyIterationsWithoutWaitingAreEachTimed() {
        // The guard: an iteration also starts at `beforeTimers`, which the
        // run loop reaches even when it does not wait (CI run 49694970735).
        XCTAssertTrue(MainLoopTracker.startActivities.contains(.beforeTimers))
        XCTAssertTrue(MainLoopTracker.startActivities.contains(.afterWaiting))
        // What the observer then does: main queue work kept the loop from
        // waiting for 4 s, one short iteration after another: no hang.
        var main = MainLoopTracker()
        var d = HangDetector()
        main.woke(at: stamp(0))
        for i in 1...8 {
            main.idle(at: stamp(Double(i) * 0.5))
            main.woke(at: stamp(Double(i) * 0.5))
        }
        main.idle(at: stamp(4.25))
        XCTAssertEqual(d.tick(at: stamp(4.5), busySince: main.busySince, finished: main.takeFinished()), [])
    }

    func testSleepAndWaitingAreNotAHang() {
        // The main thread waits; the Mac sleeps an hour (wall time jumps,
        // uptime does not); App Nap delays the wake-up. Only the pass after
        // the wake-up is measured, and it is short.
        var main = MainLoopTracker()
        var d = HangDetector()
        main.idle(at: stamp(0))
        main.woke(at: stamp(30, wall: 3630))
        main.idle(at: stamp(30.2, wall: 3630.2))
        XCTAssertEqual(d.tick(at: stamp(31, wall: 3631), busySince: main.busySince, finished: main.takeFinished()), [])
        // Asleep during a pass: uptime counts only the time awake.
        main.woke(at: stamp(40, wall: 3640))
        main.idle(at: stamp(41, wall: 7241))
        XCTAssertEqual(d.tick(at: stamp(42, wall: 7242), busySince: main.busySince, finished: main.takeFinished()), [])
    }

    func testARecordHoldsNoUserDataAndOnlyTokens() {
        let line = HangLog.line(start: t0, duration: 5.24,
                                app: .init(version: "jane.roe@example.com", build: "1 2", macOS: "27.2.0"))
        XCTAssertEqual(line, "2027-01-15T08:00:00Z HANG duration=5.2s app=? build=? macos=27.2.0")
        XCTAssertEqual(HangLog.line(start: t0, duration: nil, app: app),
                       "2027-01-15T08:00:00Z HANG duration=unfinished app=0.12.5 build=812 macos=27.2.0")
    }

    func testRecordsArePrunedToTheFiveNewestAndAnUnfinishedOneIsReplaced() {
        var lines: [String] = ["garbage line"]
        for i in 0..<7 {
            lines = HangLog.upsert(HangLog.line(start: t0.addingTimeInterval(Double(i) * 60),
                                                duration: nil, app: app), into: lines)
        }
        XCTAssertEqual(lines.count, 5)
        XCTAssertTrue(lines[0].hasPrefix("2027-01-15T08:02:00Z"), lines[0])
        let last = t0.addingTimeInterval(6 * 60)
        lines = HangLog.upsert(HangLog.line(start: last, duration: 4, app: app), into: lines)
        XCTAssertEqual(lines.count, 5)
        XCTAssertEqual(lines.last, HangLog.line(start: last, duration: 4, app: app))
        XCTAssertFalse(lines.contains { $0.contains("unfinished") && $0.hasPrefix("2027-01-15T08:06") })
    }

    func testRecordWritesAPrivateFileReadBack() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("hangs.log")
        HangLog.record(HangLog.line(start: t0, duration: nil, app: app), url: url)
        HangLog.record(HangLog.line(start: t0, duration: 6, app: app), url: url)
        XCTAssertEqual(HangLog.readLines(url: url), [HangLog.line(start: t0, duration: 6, app: app)])
        let mode = try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? Int
        XCTAssertEqual(mode, DiagnosticLog.filePermissions)
    }

    func testTheReportShowsTheRecordsAndDropsOtherLines() {
        let record = HangLog.line(start: t0, duration: 5, app: app)
        let report = DiagnosticsReport.build(.init(
            version: "0.12.5", build: "812", commit: "abc1234", macOS: "Version 27.2",
            appleSilicon: true, ai: false, aiProviderKinds: [], calendar: false, chat: false,
            pgp: false, mcp: false, offline: false, accounts: [], logLines: [],
            hangLines: [record, "2027-01-15T08:01:00Z HANG duration=1s note=jane.roe@example.com",
                        "2027-01-15T08:02:00Z SUBJECT Project Falcon"],
            now: t0, salt: "test-salt"))
        XCTAssertTrue(report.contains("Hangs (last 2, main thread blocked 3 s or more):\n\(record)\n"), report)
        XCTAssertFalse(report.contains("jane"), report)
        XCTAssertFalse(report.contains("Falcon"), report)
    }

    func testTheReportSaysWhenThereIsNoHang() {
        let report = DiagnosticsReport.build(.init(
            version: "0.12.5", build: "812", commit: "abc1234", macOS: "Version 27.2",
            appleSilicon: true, ai: false, aiProviderKinds: [], calendar: false, chat: false,
            pgp: false, mcp: false, offline: false, accounts: [], logLines: [], now: t0))
        XCTAssertTrue(report.contains("Hangs: none recorded"), report)
    }
}

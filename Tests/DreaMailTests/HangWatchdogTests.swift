import XCTest

final class HangWatchdogTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    private let app = HangLog.App(version: "0.12.5", build: "812", macOS: "27.2.0")

    private func stamp(_ uptime: TimeInterval, wall: TimeInterval? = nil) -> HangDetector.Stamp {
        .init(uptime: 1000 + uptime, wall: t0.addingTimeInterval(wall ?? uptime))
    }

    /// Ticks once a second from a ping at 0; `answer` is when main ran it.
    private func run(until end: Int, answer: TimeInterval?, threshold: TimeInterval = 3) -> [HangDetector.Event] {
        var d = HangDetector()
        d.threshold = threshold
        d.pinged(at: stamp(0))
        var events: [HangDetector.Event] = []
        for s in 1...end {
            let answered = answer.flatMap { Double(s) >= $0 ? 1000 + $0 : nil }
            if let e = d.tick(at: stamp(Double(s)), answeredAt: answered) { events.append(e) }
            if !d.awaitingReply { break }
        }
        return events
    }

    func testAShortDelayIsNoHang() {
        XCTAssertEqual(run(until: 5, answer: 2.9), [])
    }

    func testPastTheThresholdAHangStartsThenEndsWithItsDuration() {
        XCTAssertEqual(run(until: 8, answer: 5.25),
                       [.started(start: t0), .ended(start: t0, duration: 5.25)])
    }

    func testAHangBetweenTwoTicksIsStillRecorded() {
        // Answered at 3.5 s: crossing 3 s was never seen while blocked.
        XCTAssertEqual(run(until: 5, answer: 3.5, threshold: 3.2),
                       [.ended(start: t0, duration: 3.5)])
    }

    func testSleepIsNotAHang() {
        // The Mac sleeps for an hour after the ping: wall time jumps, uptime
        // (which stops in sleep) moves on by a second, and the reply comes
        // late in wall time only.
        var d = HangDetector()
        d.pinged(at: stamp(0))
        XCTAssertNil(d.tick(at: stamp(1, wall: 3601), answeredAt: nil))
        XCTAssertNil(d.tick(at: stamp(2, wall: 3602), answeredAt: nil))
        XCTAssertNil(d.tick(at: stamp(3, wall: 3603), answeredAt: nil))
        XCTAssertNil(d.tick(at: stamp(4, wall: 3604), answeredAt: 1003.5))
        // The next ping counts again.
        d.pinged(at: stamp(4, wall: 3604))
        XCTAssertNil(d.tick(at: stamp(5, wall: 3605), answeredAt: nil))
        XCTAssertNil(d.tick(at: stamp(6, wall: 3606), answeredAt: nil))
        XCTAssertEqual(d.tick(at: stamp(7, wall: 3607), answeredAt: nil),
                       .started(start: t0.addingTimeInterval(3604)))
    }

    func testASuspendedWatchdogIsNotAHang() {
        // App Nap or a debugger stop: the watchdog's own tick comes 10 s
        // late, so the late reply says nothing about the main thread.
        var d = HangDetector()
        d.pinged(at: stamp(0))
        XCTAssertNil(d.tick(at: stamp(1), answeredAt: nil))
        XCTAssertNil(d.tick(at: stamp(11), answeredAt: 1010))
        XCTAssertFalse(d.awaitingReply)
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

import Foundation
import os

/// UI hangs, recorded on this Mac only (#544, DEC-261). MetricKit delivered
/// no hang diagnostic to a locally signed build in a probe, so a watchdog
/// thread measures the main thread itself.
///
/// Once a second the watchdog posts a no-op to the main queue and checks
/// whether the previous one ran. Past `threshold` it writes a record with
/// `duration=unfinished` (a hang that ends in Force Quit still leaves one),
/// then rewrites it with the duration once the main thread answers.
/// No stack: reading the main thread's stack from another thread means
/// suspending it and walking its frames, which can deadlock on a lock the
/// suspended thread holds (malloc) and is not cheap; a record says when and
/// how long, the redacted log beside it says what was going on.
enum HangWatchdog {
    private static let started = OSAllocatedUnfairLock(initialState: false)

    /// From launch, once; later calls do nothing.
    static func start() {
        let first = started.withLock { was -> Bool in
            if was { return false }
            was = true
            return true
        }
        guard first else { return }
        let info = Bundle.main.infoDictionary
        let v = ProcessInfo.processInfo.operatingSystemVersion
        let app = HangLog.App(version: info?["CFBundleShortVersionString"] as? String ?? "?",
                              build: info?["CFBundleVersion"] as? String ?? "?",
                              macOS: "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)")
        let thread = Thread { run(app: app) }
        thread.name = "io.github.bateman.DreaMail.hang-watchdog"
        // Not background QoS: a starved watchdog only skips pings, but it
        // would miss hangs on a loaded Mac.
        thread.qualityOfService = .userInitiated
        thread.start()
    }

    private static func run(app: HangLog.App) {
        var detector = HangDetector()
        let answered = OSAllocatedUnfairLock<TimeInterval?>(initialState: nil)
        while true {
            Thread.sleep(forTimeInterval: 1)
            let now = HangDetector.Stamp.now
            switch detector.tick(at: now, answeredAt: answered.withLock { $0 }) {
            case .started(let start): HangLog.record(HangLog.line(start: start, duration: nil, app: app))
            case .ended(let start, let duration):
                HangLog.record(HangLog.line(start: start, duration: duration, app: app))
            case nil: break
            }
            if !detector.awaitingReply {
                answered.withLock { $0 = nil }
                detector.pinged(at: now)
                DispatchQueue.main.async {
                    let t = ProcessInfo.processInfo.systemUptime
                    answered.withLock { $0 = t }
                }
            }
        }
    }

    #if DEBUG
    /// Debug builds only (C-447, the UI test): `DREAMAIL_DEBUG_HANG_SECONDS=5`
    /// blocks the main thread that long, 2 s after launch work starts.
    static func forceHangIfAsked(environment: [String: String] = ProcessInfo.processInfo.environment) {
        guard let seconds = environment["DREAMAIL_DEBUG_HANG_SECONDS"].flatMap(Double.init),
              seconds > 0 else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            Thread.sleep(forTimeInterval: min(seconds, 30))
        }
    }
    #endif
}

/// The watchdog's decisions, apart from its thread so a test drives it
/// with a made-up clock.
struct HangDetector {
    /// `uptime` stops while the Mac sleeps (`systemUptime`, mach absolute
    /// time); `wall` does not.
    struct Stamp {
        var uptime: TimeInterval
        var wall: Date
        static var now: Stamp { Stamp(uptime: ProcessInfo.processInfo.systemUptime, wall: Date()) }
    }

    enum Event: Equatable {
        case started(start: Date)
        case ended(start: Date, duration: TimeInterval)
    }

    var threshold: TimeInterval = HangLog.threshold
    /// Ticks are 1 s apart. Further apart, the watchdog itself was not
    /// running (App Nap, a debugger stop): the main thread may have been
    /// fine, so that ping cannot report a hang.
    var maxTickGap: TimeInterval = 2.5
    /// Wall time running ahead of uptime by more than this: the Mac slept.
    var maxDrift: TimeInterval = 1

    private var sent: Stamp?
    private var last: Stamp?
    private var suspended = false
    private var reported = false

    var awaitingReply: Bool { sent != nil }

    mutating func pinged(at now: Stamp) {
        sent = now
        last = now
        suspended = false
        reported = false
    }

    /// One watchdog tick. `answeredAt`: the uptime at which the main thread
    /// ran the current ping, nil while it has not.
    mutating func tick(at now: Stamp, answeredAt: TimeInterval?) -> Event? {
        if let last {
            let up = now.uptime - last.uptime
            if up > maxTickGap || now.wall.timeIntervalSince(last.wall) - up > maxDrift { suspended = true }
        }
        last = now
        guard let sent else { return nil }
        if let answeredAt {
            let duration = answeredAt - sent.uptime
            let hung = reported || (!suspended && duration >= threshold)
            self.sent = nil
            return hung ? .ended(start: sent.wall, duration: duration) : nil
        }
        if !reported, !suspended, now.uptime - sent.uptime >= threshold {
            reported = true
            return .started(start: sent.wall)
        }
        return nil
    }
}

/// The hang records: `~/Library/Logs/DreaMail/hangs.log` in the app's
/// container, beside the diagnostic log, one line per hang, the newest
/// `keep` only. A line holds the start time, the duration, the app version
/// and build, and the macOS version: nothing about the user. Each field
/// still passes `DiagnosticLog.token`, and the report keeps only lines in
/// this shape and scrubs them (`DiagnosticsReport`). Nothing is sent.
enum HangLog {
    static let threshold: TimeInterval = 3
    static let keep = 5
    static let kind = "HANG"

    struct App {
        var version: String
        var build: String
        var macOS: String
    }

    static var fileURL: URL {
        DiagnosticLog.fileURL.deletingLastPathComponent().appendingPathComponent("hangs.log")
    }

    /// `2026-12-15T21:03:54Z HANG duration=5.2s app=0.12.5 build=812 macos=27.2.0`;
    /// `duration=unfinished` while the main thread has not answered.
    static func line(start: Date, duration: TimeInterval?, app: App) -> String {
        let length = duration.map { String(format: "%.1fs", $0) } ?? "unfinished"
        return "\(ISO8601DateFormatter().string(from: start)) \(kind) duration=\(length) "
            + "app=\(DiagnosticLog.token(app.version) ?? "?") build=\(DiagnosticLog.token(app.build) ?? "?") "
            + "macos=\(DiagnosticLog.token(app.macOS) ?? "?")"
    }

    /// `lines` with `line` in place of the record of the same start, the
    /// newest `keep` kept. ISO times in UTC sort as text.
    static func upsert(_ line: String, into lines: [String]) -> [String] {
        func start(_ s: String) -> Substring { s.prefix { $0 != " " } }
        let others = lines.filter {
            $0.split(separator: " ").dropFirst().first == Substring(kind) && start($0) != start(line)
        }
        return Array((others + [line]).sorted().suffix(keep))
    }

    /// Off the main thread (the watchdog's): a hang is being recorded.
    static func record(_ line: String, url: URL = fileURL) {
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: DiagnosticLog.directoryPermissions])
        // Like the diagnostic log: never through a symlinked folder.
        var st = stat()
        guard lstat(dir.path, &st) == 0, (st.st_mode & S_IFMT) == S_IFDIR else { return }
        let text = upsert(line, into: readLines(url: url)).joined(separator: "\n") + "\n"
        // Atomic: a rename replaces a symlink at the path, never follows it.
        guard (try? Data(text.utf8).write(to: url, options: .atomic)) != nil else { return }
        try? FileManager.default.setAttributes([.posixPermissions: DiagnosticLog.filePermissions],
                                               ofItemAtPath: url.path)
    }

    /// Non-blocking, regular files only, never through a symlink.
    static func readLines(url: URL = fileURL) -> [String] {
        DiagnosticLog.readLines(url: url)
    }
}

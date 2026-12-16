import Foundation
import os

/// UI hangs, recorded on this Mac only (#544, DEC-261). MetricKit delivered
/// no hang diagnostic to a locally signed build in a probe, so the app
/// measures the main thread itself.
///
/// Observers on the main run loop stamp, in uptime (which stops while the
/// Mac sleeps), where each run-loop iteration starts (a wake-up, or the
/// next iteration when work was already queued) and where the main thread
/// goes back to waiting: one iteration of `HangLog.threshold` or more is a
/// hang, measured exactly. Iterations, not wake-to-wait spans: with main
/// queue work pending the loop runs on without waiting, and a responsive
/// thread would look like one long hang. Waiting itself never counts, so
/// App Nap delaying a wake-up is not a hang. A watchdog thread checks once a second while the main
/// thread is busy, and blocks while it waits: no wake-up of its own when
/// the app is idle. Past the threshold it writes a record with
/// `duration=unfinished` (a hang that ends in Force Quit still leaves one),
/// rewritten with the duration once the main thread goes back to waiting.
/// No stack: reading the main thread's stack from another thread means
/// suspending it and walking its frames, which can deadlock on a lock the
/// suspended thread holds (malloc) and is not cheap; a record says when and
/// how long, the redacted log beside it says what was going on.
enum HangWatchdog {
    private struct Shared {
        var tracker = MainLoopTracker()
        /// The watchdog is blocked on `wake` until the main thread wakes.
        var waiting = false
    }

    private static let shared = OSAllocatedUnfairLock(initialState: Shared())
    private static let wake = DispatchSemaphore(value: 0)
    @MainActor private static var observers: [CFRunLoopObserver] = []

    /// On the main thread, at the start of launch, once; later calls do
    /// nothing. Launch work until the run loop's first iteration counts as
    /// one.
    @MainActor
    static func start() {
        guard observers.isEmpty else { return }
        shared.withLock { $0.tracker.woke(at: .now) }
        // An iteration starts (woken, or the next one): first of all
        // observers. Waiting: last of all, after Core Animation's commit,
        // where SwiftUI lays out and draws.
        let woke = CFRunLoopObserverCreateWithHandler(
            nil, MainLoopTracker.startActivities.rawValue, true, CFIndex.min) { _, _ in
            let now = HangStamp.now
            let signal = shared.withLock { s -> Bool in
                s.tracker.idle(at: now)
                s.tracker.woke(at: now)
                defer { s.waiting = false }
                return s.waiting
            }
            if signal { wake.signal() }
        }
        let waits = CFRunLoopObserverCreateWithHandler(
            nil, CFRunLoopActivity.beforeWaiting.rawValue, true, CFIndex.max) { _, _ in
            let now = HangStamp.now
            shared.withLock { $0.tracker.idle(at: now) }
        }
        observers = [woke, waits].compactMap { $0 }
        // The same modes `DispatchQueue.main` is served in.
        for observer in observers { CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes) }

        let info = Bundle.main.infoDictionary
        let v = ProcessInfo.processInfo.operatingSystemVersion
        let app = HangLog.App(version: info?["CFBundleShortVersionString"] as? String ?? "?",
                              build: info?["CFBundleVersion"] as? String ?? "?",
                              macOS: "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)")
        let thread = Thread { run(app: app) }
        thread.name = "io.github.bateman.DreaMail.hang-watchdog"
        // Not background QoS: a starved watchdog would miss the start of a
        // hang (its end is measured on the main thread anyway).
        thread.qualityOfService = .userInitiated
        thread.start()
    }

    private static func run(app: HangLog.App) {
        var detector = HangDetector()
        while true {
            let now = HangStamp.now
            let (busy, finished, idle) = shared.withLock { s in
                let finished = s.tracker.takeFinished()
                s.waiting = s.tracker.busySince == nil
                return (s.tracker.busySince, finished, s.waiting)
            }
            for event in detector.tick(at: now, busySince: busy, finished: finished) {
                switch event {
                case .started(let start): HangLog.record(HangLog.line(start: start, duration: nil, app: app))
                case .ended(let start, let duration):
                    HangLog.record(HangLog.line(start: start, duration: duration, app: app))
                }
            }
            if idle {
                wake.wait()
            } else {
                Thread.sleep(forTimeInterval: 1)
            }
        }
    }

    #if DEBUG
    /// Debug builds only (C-447, the UI test): `DREAMAIL_DEBUG_HANG_SECONDS=5`
    /// blocks the main thread that long, 1 s after the run loop's first wait
    /// following this call (made from the deferred launch work). A fixed
    /// delay could land inside a slow launch and be recorded as one longer
    /// hang (CI run 49694970735).
    @MainActor
    static func forceHangIfAsked(environment: [String: String] = ProcessInfo.processInfo.environment) {
        guard let seconds = environment["DREAMAIL_DEBUG_HANG_SECONDS"].flatMap(Double.init),
              seconds > 0 else { return }
        // One-shot, last of all observers: the end of the current pass.
        let observer = CFRunLoopObserverCreateWithHandler(
            nil, CFRunLoopActivity.beforeWaiting.rawValue, false, CFIndex.max) { _, _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                Thread.sleep(forTimeInterval: min(seconds, 30))
            }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }
    #endif
}

/// `uptime` stops while the Mac sleeps (`systemUptime`, mach absolute
/// time); `wall` does not and names the hang in its record.
struct HangStamp: Equatable {
    var uptime: TimeInterval
    var wall: Date
}

/// The main thread's side, kept by the run-loop observers: when the
/// current iteration started, and the finished ones of `HangLog.threshold`
/// or more. `idle` ends an iteration, `woke` starts one.
struct MainLoopTracker {
    struct Pass: Equatable {
        var start: HangStamp
        var end: HangStamp
    }

    /// Where the start observer begins an iteration: a wake-up, and the top
    /// of every iteration. Without `beforeTimers`, iterations that run on
    /// without waiting (main queue work pending) merge into one long span.
    static let startActivities: CFRunLoopActivity = [.afterWaiting, .beforeTimers]

    private(set) var busySince: HangStamp?
    private var finished: [Pass] = []

    mutating func woke(at now: HangStamp) { busySince = now }

    mutating func idle(at now: HangStamp) {
        // A few at most between two watchdog checks; bounded all the same.
        if let start = busySince, now.uptime - start.uptime >= HangLog.threshold, finished.count < HangLog.keep {
            finished.append(Pass(start: start, end: now))
        }
        busySince = nil
    }

    mutating func takeFinished() -> [Pass] {
        defer { finished = [] }
        return finished
    }
}

/// The watchdog's decisions, apart from its thread so a test drives it
/// with a made-up clock.
struct HangDetector {
    enum Event: Equatable {
        case started(start: Date)
        case ended(start: Date, duration: TimeInterval)
    }

    /// The busy pass already reported as started, by its start.
    private var reported: TimeInterval?

    /// One check: the passes that ended as hangs, and the pass in progress
    /// once it reaches `HangLog.threshold`. A process stopped whole (a debugger)
    /// counts, since uptime runs on; that happens only to developers.
    mutating func tick(at now: HangStamp, busySince: HangStamp?,
                       finished: [MainLoopTracker.Pass]) -> [Event] {
        var events = finished.map {
            Event.ended(start: $0.start.wall, duration: $0.end.uptime - $0.start.uptime)
        }
        if let busySince, busySince.uptime != reported, now.uptime - busySince.uptime >= HangLog.threshold {
            reported = busySince.uptime
            events.append(.started(start: busySince.wall))
        }
        return events
    }
}

extension HangStamp {
    static var now: HangStamp { HangStamp(uptime: ProcessInfo.processInfo.systemUptime, wall: Date()) }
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

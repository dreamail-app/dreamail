#if DEBUG
import AppKit
import SwiftUI

extension SwitchBench {
    /// The main thread's busy stretches (awake between two run-loop sleeps).
    @MainActor private final class BusyLog {
        var spans: [(start: CFAbsoluteTime, end: CFAbsoluteTime)] = []
        var since = CFAbsoluteTimeGetCurrent()
        init() {
            let main = CFRunLoopGetMain()
            // First to wake, last before sleep: SwiftUI and Core Animation
            // commit in `beforeWaiting` observers.
            let wake = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.afterWaiting.rawValue, true, .min) { _, _ in
                MainActor.assumeIsolated { self.since = CFAbsoluteTimeGetCurrent() }
            }
            let sleep = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity.beforeWaiting.rawValue, true, .max) { _, _ in
                MainActor.assumeIsolated { self.spans.append((self.since, CFAbsoluteTimeGetCurrent())) }
            }
            CFRunLoopAddObserver(main, wake, .commonModes)
            CFRunLoopAddObserver(main, sleep, .commonModes)
        }
    }

    @MainActor static func run(_ store: MailStore) async {
        let rounds = env["DREAMAIL_BENCH_ROUNDS"].flatMap(Int.init) ?? 12
        let rows = env["DREAMAIL_BENCH_ROWS"].flatMap(Int.init) ?? ThreadListPaging.pageSize
        let log = BusyLog()
        try? await Task.sleep(for: .seconds(6))  // launch work settles
        let label = MailboxView.label(account: DemoSeed.account, labelId: "Label_work", name: "Work")

        func measure(_ name: String, _ round: Int, _ change: () -> Void) async {
            PerfMetrics.resetSamples()
            log.spans.removeAll()
            let t0 = CFAbsoluteTimeGetCurrent()
            change()
            if rows != ThreadListPaging.pageSize { store.listWindowLimit = rows }
            let changed = CFAbsoluteTimeGetCurrent()
            try? await Task.sleep(for: .milliseconds(2_000))
            let samples = PerfMetrics.recentSamples()
            let ms = { (t: CFAbsoluteTime) in ((t - t0) * 10_000).rounded() / 10 }
            func times(_ e: PerfMetrics.Event) -> [[Double]] {
                samples.filter { $0.event == e.rawValue }
                    .map { [ms($0.at.timeIntervalSinceReferenceDate), ($0.ms * 10).rounded() / 10] }
            }
            // The switch's own stretch starts at t0, not at its wake-up.
            let spans = log.spans.filter { $0.end > t0 }.map { (start: max($0.start, t0), end: $0.end) }
            let busy = spans.map { [ms($0.start), ms($0.end)] }.filter { $0[1] - $0[0] >= 0.5 }
            let record: [String: Any] = [
                "scenario": name, "round": round, "rows": store.threads.count, "set_ms": ms(changed),
                "busy": busy, "list": times(.reloadList) + times(.pageLoadMore), "vip": times(.reloadVIP),
                "counts": times(.reloadCounts), "total": times(.reloadTotal), "layout": times(.listGroup),
            ]
            let json = (try? JSONSerialization.data(withJSONObject: record)).flatMap { String(data: $0, encoding: .utf8) }
            print("BENCH-SWITCH \(json ?? "{}")")
            fflush(stdout)
        }

        // Round 0 of each is a warm-up the script drops.
        for round in 0...rounds {
            for (name, view) in [("starred", MailboxView.starred), ("sent", .sent), ("allMail", .allMail),
                                 ("label", label), ("inbox", .inbox)] {
                await measure(name, round) { store.goTo(view) }
            }
        }
        // "Load older" in All Mail, one page further each round.
        store.goTo(.allMail)
        try? await Task.sleep(for: .seconds(2))
        for round in 0...rounds {
            await measure("load older", round) { store.loadMoreThreads() }
        }
        if store.accounts.count > 1 {
            for round in 0...rounds {
                for (i, id) in (accounts.map(Optional.some) + [nil]).enumerated() {
                    await measure(id == nil ? "account all" : "account", round * 10 + i) { store.setActiveAccount(id) }
                }
            }
            // Another view restored by the switch: selectedView changes too.
            store.setActiveAccount(accounts[0]); store.goTo(.sent)
            try? await Task.sleep(for: .seconds(1))
            for round in 0...rounds {
                await measure("account+view", round * 10) { store.setActiveAccount(accounts[1]) }
                await measure("account+view", round * 10 + 1) { store.setActiveAccount(accounts[0]) }
            }
        }
        store.setActiveAccount(nil); store.goTo(.inbox)
        try? await Task.sleep(for: .seconds(2))
        if AIFeatures.isEnabled {
            for n in 0...rounds {
                guard let id = store.threads[safe: n]?.id else { break }
                await measure("ai change", n) {
                    let old = store.aiCategories[id].flatMap(Classifier.categories.firstIndex(of:)) ?? 0
                    store.aiCategories[id] = Classifier.categories[(old + 1) % Classifier.categories.count]
                }
            }
        }
        print("BENCH-SWITCH-DONE")
        fflush(stdout)
        exit(0)
    }
}
#endif

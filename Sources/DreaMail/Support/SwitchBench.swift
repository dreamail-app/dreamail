#if DEBUG
import AppKit
import GRDB
import SwiftUI

/// `make bench-switch` only: switches mailbox and account in the app itself
/// (no XCUITest, whose accessibility queries stall the main thread) and
/// prints one `BENCH-SWITCH {json}` line per switch. On in the UI-test build
/// launched with `DREAMAIL_UI_TEST=1` and `DREAMAIL_BENCH_SWITCH=1`, on the
/// demo inbox; compiled out of Release.
enum SwitchBench {
    private static let env = ProcessInfo.processInfo.environment
    static let isOn = env["DREAMAIL_BENCH_SWITCH"] == "1"
        && UITestIdentity.allowsStateReset(environment: env, bundleIdentifier: Bundle.main.bundleIdentifier)
    static let accounts = [DemoSeed.account, DemoSeed.secondAccount, DemoSeed.benchAccount]
    /// Fictional thread rows straight into the table, `perAccount` for each
    /// account. The list never reads message rows, so none are made.
    static func seed(_ db: Database) throws {
        guard isOn, let perAccount = env["DREAMAIL_BENCH_THREADS"].flatMap(Int.init), perAccount > 0 else { return }
        let labels = DemoSeed.labels(environment: env)
        for account in accounts {
            if account != DemoSeed.account {
                if try Account.fetchOne(db, key: account) == nil {
                    try Account(id: account, displayName: account, historyId: nil, lastSyncAt: Date()).insert(db)
                }
                for label in labels {
                    try LabelRow(id: "\(account):\(label.id)", accountId: account, gmailLabelId: label.id,
                                 name: label.name, type: "user", color: nil, sortOrder: label.order,
                                 gmailBackgroundColor: label.color).insert(db)
                }
            }
            for n in 0..<perAccount {
                let id = "\(account):bench\(n)"
                let sent = n % 4 == 0, inbox = n % 5 < 2, starred = n % 12 == 0
                let unread = inbox && n % 3 == 0, important = n % 6 == 0
                var ids = [String]()
                if inbox { ids.append("INBOX") }
                if sent { ids.append("SENT") }
                if starred { ids.append("STARRED") }
                if unread { ids.append("UNREAD") }
                if important { ids.append("IMPORTANT") }
                var user = [String]()
                if n % 8 == 0 { user.append("Label_work") }
                if n % 5 == 0 { user.append(labels[n / 5 % labels.count].id) }
                user = Array(Set(user))
                let sender = "Sender \(n % 400)"
                try MailThread(
                    id: id, accountId: account, gmailThreadId: "bench\(n)",
                    subject: "Example conversation \(n) about the quarterly plan &amp; budget",
                    snippet: "Fictional text number \(n): here&#39;s the summary of what we discussed, "
                        + "with the next steps and the open questions for the team to answer.",
                    fromDisplay: sender, lastDate: Date().addingTimeInterval(-Double(n) * 1_800 - 60),
                    isUnread: unread, isStarred: starred, inInbox: inbox, inTrash: false,
                    labelIds: (ids + user).joined(separator: " "), snoozeUntil: nil,
                    participants: sent ? "me .. \(sender)" : sender, messageCount: 1 + n % 4,
                    hasAttachment: n % 7 == 0, reminderAt: nil, inSent: sent,
                    fromEmail: "sender\(n % 400)@example.com",
                    allFromEmails: "sender\(n % 400)@example.com").insert(db)
                for label in user {
                    try db.execute(sql: "INSERT INTO thread_label (threadId, labelId) VALUES (?, ?)",
                                   arguments: [id, label])
                }
            }
        }
    }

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
                "busy": busy, "list": times(.reloadList), "vip": times(.reloadVIP),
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

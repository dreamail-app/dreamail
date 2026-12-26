#if DEBUG
import Foundation
import GRDB

/// `make bench-switch` only: switches mailbox and account in the app itself
/// (no XCUITest, whose accessibility queries stall the main thread) and
/// prints one `BENCH-SWITCH {json}` line per switch. On in the UI-test build
/// launched with `DREAMAIL_UI_TEST=1` and `DREAMAIL_BENCH_SWITCH=1`, on the
/// demo inbox; compiled out of Release. The run itself is in
/// `App/SwitchBench+Run.swift`: the unit tests compile this folder.
enum SwitchBench {
    static let env = ProcessInfo.processInfo.environment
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
}
#endif

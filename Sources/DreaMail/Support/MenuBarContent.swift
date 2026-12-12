import Foundation
import GRDB

/// What the optional menu bar icon shows (#456, DEC-223): the Dock badge's
/// count, the latest unread conversations the badge counts, and the latest
/// sign-in code. Privacy as for notifications (DEC-014, DEC-056): an account
/// without "Show sender and subject in notifications" shows "New mail" and
/// the account only, and its code is offered without showing the digits.
enum MenuBarContent {
    /// UserDefaults key of Settings ▸ General ▸ "Show in menu bar"; off by default.
    static let storageKey = "showMenuBarExtra"
    /// Unread conversations listed.
    static let messageLimit = 5
    /// How long after its mail arrived a code is still offered.
    static let codeWindow: TimeInterval = 10 * 60
    /// Longest subject shown, so a long one cannot widen the menu past the screen.
    static let subjectLimit = 60

    struct Item: Equatable, Identifiable {
        var id: String  // thread id
        var title: String
    }

    struct Code: Equatable {
        var value: String
        var title: String
    }

    struct Snapshot: Equatable {
        /// The Dock badge's count; nil until its first recount.
        var count: Int?
        var items: [Item] = []
        var code: Code?
    }

    /// `unread`: what the Dock badge counts, newest first. `recent`: Inbox
    /// threads of every account, newest first.
    static func snapshot(count: Int?, unread: [MailThread], recent: [MailThread],
                         detailAccounts: Set<String>, now: Date = Date()) -> Snapshot {
        Snapshot(
            count: count,
            items: unread.prefix(messageLimit).map {
                item($0, detailed: detailAccounts.contains($0.accountId))
            },
            code: code(in: recent, detailAccounts: detailAccounts, now: now))
    }

    /// The rows `snapshot` takes. `unread`: the Dock badge's own predicate
    /// and scope (`SidebarCounts.inboxUnreadSQL`), newest first; `recent`:
    /// Inbox mail of every account that arrived within `codeWindow`.
    static func fetch(_ db: Database, badgeAccount: String?, hideCategories: Set<String>,
                      categoryRowsOff: Set<String>, now: Date = Date())
        throws -> (unread: [MailThread], recent: [MailThread], details: Set<String>) {
        let predicate = SidebarCounts.inboxUnreadSQL(hideSQL: SidebarCounts.inboxHideSQL(
            hide: hideCategories, exempt: categoryRowsOff))
        var arguments: [any DatabaseValueConvertible] = [now]
        if let badgeAccount { arguments.append(badgeAccount) }
        let unread = try MailThread.fetchAll(db, sql: """
            SELECT * FROM thread WHERE (\(predicate))\(badgeAccount == nil ? "" : " AND accountId = ?")
            ORDER BY lastDate DESC LIMIT \(messageLimit)
            """, arguments: StatementArguments(arguments))
        let recent = try MailThread.fetchAll(db, sql: """
            SELECT * FROM thread WHERE inInbox = 1 AND inTrash = 0 AND inSpam = 0
            AND lastDate >= ? ORDER BY lastDate DESC LIMIT 10
            """, arguments: [now.addingTimeInterval(-codeWindow)])
        return (unread, recent, NotificationContent.detailAccounts(db))
    }

    static func item(_ thread: MailThread, detailed: Bool) -> Item {
        guard detailed else { return Item(id: thread.id, title: "New mail — \(thread.accountId)") }
        let subject = thread.subject.isEmpty ? "(no subject)" : thread.subject
        let short = subject.count > subjectLimit ? String(subject.prefix(subjectLimit)) + "…" : subject
        return Item(id: thread.id, title: "\(thread.fromDisplay) — \(short)")
    }

    /// The newest code of mail that arrived within `codeWindow`.
    static func code(in recent: [MailThread], detailAccounts: Set<String>,
                     now: Date = Date()) -> Code? {
        for thread in recent where now.timeIntervalSince(thread.lastDate) <= codeWindow {
            guard let value = VerificationCode.find(in: thread.subject + "\n" + thread.snippet)
            else { continue }
            let shown = detailAccounts.contains(thread.accountId)
            return Code(value: value, title: shown ? "Copy code \(value)" : "Copy code")
        }
        return nil
    }
}

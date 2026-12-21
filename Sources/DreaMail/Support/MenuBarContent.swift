import Foundation
import GRDB

/// What the optional menu bar icon shows (#456, DEC-223): the Dock badge's
/// count, the latest unread conversations the badge counts grouped by
/// account (DEC-227), and the latest sign-in code. Privacy as for
/// notifications (DEC-014, DEC-056): an account without "Show sender and
/// subject in notifications" shows its header and "New mail" only, and its
/// code is offered without showing the digits.
enum MenuBarContent {
    /// UserDefaults key of Settings ▸ General ▸ "Show in menu bar"; off by default.
    static let storageKey = "showMenuBarExtra"
    /// Unread conversations listed under each account.
    static let perAccountLimit = 3
    /// How long after its mail arrived a code is still offered.
    static let codeWindow: TimeInterval = 10 * 60
    /// Longest "sender — subject" line, so long mail cannot widen the menu;
    /// the sender takes at most `senderLimit` of it.
    static let lineLimit = 60
    static let senderLimit = 25

    struct Item: Equatable, Identifiable {
        var id: String  // thread id
        var title: String
    }

    /// One account with unread mail: its header (as on the account rail)
    /// and its newest unread conversations.
    struct Section: Equatable, Identifiable {
        var id: String  // account id
        var title: String
        var colorHex: String?
        var count: Int
        var items: [Item]
    }

    struct Code: Equatable {
        var value: String
        var title: String
        /// The thread the code was found in (DEC-248).
        var threadId: String
    }

    struct Snapshot: Equatable {
        /// The Dock badge's count; nil until its first recount.
        var count: Int?
        var sections: [Section] = []
        var code: Code?
    }

    /// `unread`: what the Dock badge counts, newest first; `counts`: its
    /// count per account. `accounts`, in rail order, gives the section
    /// order, titles and colours. `recent`: Inbox threads of every account,
    /// newest first.
    static func snapshot(count: Int?, unread: [MailThread], counts: [String: Int],
                         accounts: [Account], recent: [MailThread],
                         detailAccounts: Set<String>, now: Date = Date()) -> Snapshot {
        let byAccount = Dictionary(grouping: unread, by: \.accountId)
        let sections = accounts.compactMap { account -> Section? in
            guard let threads = byAccount[account.id], let newest = threads.first,
                  let n = counts[account.id], n > 0 else { return nil }
            let items = detailAccounts.contains(account.id)
                ? threads.prefix(perAccountLimit).map { item($0, detailed: true) }
                : [item(newest, detailed: false)]
            return Section(id: account.id, title: AccountLabelColor.title(account),
                           colorHex: account.labelColor, count: n, items: items)
        }
        return Snapshot(count: count, sections: sections,
                        code: code(in: recent, detailAccounts: detailAccounts, now: now))
    }

    /// The rows `snapshot` takes. `unread`: the Dock badge's own predicate
    /// and scope (`SidebarCounts.inboxUnreadSQL`), newest first, the newest
    /// `perAccountLimit` of each account; `recent`: Inbox mail of every
    /// account that arrived within `codeWindow` (a woken snooze with no
    /// newer mail did not, `SnoozeWake.isWokenOnly`). The per-account counts are
    /// the caller's (`MailStore.accountUnread`, same predicate), not read again.
    static func fetch(_ db: Database, badgeAccount: String?, hideCategories: Set<String>,
                      categoryRowsOff: Set<String>, now: Date = Date())
        throws -> (unread: [MailThread], recent: [MailThread], details: Set<String>) {
        let predicate = SidebarCounts.inboxUnreadSQL(hideSQL: SidebarCounts.inboxHideSQL(
            hide: hideCategories, exempt: categoryRowsOff))
        var arguments: [any DatabaseValueConvertible] = [now]
        if let badgeAccount { arguments.append(badgeAccount) }
        // Ranks ids only, then reads the few whole rows it keeps: the window
        // sorts every unread Inbox thread, and whole rows made that sort wide.
        let unread = try MailThread.fetchAll(db, sql: """
            SELECT thread.* FROM thread JOIN (SELECT id, ROW_NUMBER() OVER (
                PARTITION BY accountId ORDER BY lastDate DESC) AS accountRank
                FROM thread WHERE (\(predicate))\(badgeAccount == nil ? "" : " AND accountId = ?"))
                AS ranked ON ranked.id = thread.id
            WHERE ranked.accountRank <= \(perAccountLimit) ORDER BY thread.lastDate DESC
            """, arguments: StatementArguments(arguments))
        let recent = try MailThread.fetchAll(db, sql: """
            SELECT * FROM thread WHERE inInbox = 1 AND inTrash = 0 AND inSpam = 0
            AND lastDate >= ? AND (wokeAt IS NULL OR lastInboundDate > wokeAt)
            ORDER BY lastDate DESC LIMIT 10
            """, arguments: [now.addingTimeInterval(-codeWindow)])
        return (unread, recent, NotificationContent.detailAccounts(db))
    }

    /// A generic account's row says only "New mail": its section header
    /// already names the account.
    static func item(_ thread: MailThread, detailed: Bool) -> Item {
        guard detailed else { return Item(id: thread.id, title: "New mail") }
        let subject = thread.subject.isEmpty ? "(no subject)" : thread.subject
        let sender = cut(thread.fromDisplay, senderLimit)
        return Item(id: thread.id, title: "\(sender) — \(cut(subject, lineLimit - sender.count - 3))")
    }

    private static func cut(_ text: String, _ limit: Int) -> String {
        text.count > limit ? String(text.prefix(limit)) + "…" : text
    }

    /// Mail from others that arrived within `codeWindow`: only its code is
    /// fresh. Not a woken snooze's, nor old mail restored or put back.
    static func isFreshForCode(_ t: MailThread, now: Date = Date()) -> Bool {
        guard let inbound = t.lastInboundDate else { return false }
        return now.timeIntervalSince(inbound) <= codeWindow
    }

    /// The newest code of mail that arrived within `codeWindow`.
    static func code(in recent: [MailThread], detailAccounts: Set<String>,
                     now: Date = Date()) -> Code? {
        // A woken snooze sorts at its wake, but its code is old (DEC-292).
        for thread in recent where now.timeIntervalSince(thread.lastDate) <= codeWindow
            && !SnoozeWake.isWokenOnly(thread) {
            guard let value = VerificationCode.find(in: thread.subject + "\n" + thread.snippet)
            else { continue }
            let shown = detailAccounts.contains(thread.accountId)
            return Code(value: value, title: shown ? "Copy code \(value)" : "Copy code",
                        threadId: thread.id)
        }
        return nil
    }
}

/// The Dock icon's menu (DEC-227): every account in rail order, with its
/// colour and, when the Dock badge counts it, its unread count. It shows no
/// sender or subject, so a generic account has nothing to hide.
enum DockMenuContent {
    struct Row: Equatable {
        var id: String
        var title: String
        var colorHex: String?
        /// nil when 0 or outside the Dock badge's scope.
        var count: Int?
    }

    /// `unread`: per-account counts with the Dock badge's predicate
    /// (`SidebarCounts.fetchUnreadByAccount`); `badgeAccount`: its scope,
    /// nil = every account.
    static func rows(accounts: [Account], unread: [String: Int], badgeAccount: String?) -> [Row] {
        accounts.map { account in
            let inScope = badgeAccount == nil || badgeAccount == account.id
            let n = unread[account.id] ?? 0
            return Row(id: account.id, title: AccountLabelColor.title(account),
                       colorHex: account.labelColor, count: inScope && n > 0 ? n : nil)
        }
    }
}

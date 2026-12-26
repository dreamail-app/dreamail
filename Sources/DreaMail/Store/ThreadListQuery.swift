import Foundation
import GRDB

/// Base predicates and ORDER BY for the inbox-style thread lists (Inbox,
/// Promotions, Social, per-account inbox).
///
/// Extracted from `MailStore.baseQuery` so hostless unit tests run the exact
/// SQL the v42 sort indexes were built for — same pattern as `CategoryHide`
/// and `SidebarCounts`. `ThreadListIndexTests` runs EXPLAIN QUERY PLAN over
/// these requests; if a predicate here changes shape (a new column ahead of
/// the sort key, `== false` turned into a LIKE, …) that test shows whether
/// the list still walks an index or falls back to a temp B-tree sort.
enum ThreadListQuery {
    /// Hide threads that are snoozed into the future. The OR is not
    /// indexable; it is a residual filter applied to rows the index walks.
    static func notSnoozed(_ q: QueryInterfaceRequest<MailThread>,
                           now: Date) -> QueryInterfaceRequest<MailThread> {
        q.filter(Column("snoozeUntil") == nil || Column("snoozeUntil") <= now)
    }

    /// Snoozes the wake sweep should fire. Trash and spam are skipped: waking
    /// adds INBOX on Gmail, which must never reach a discarded conversation.
    static func dueSnoozes(now: Date) -> QueryInterfaceRequest<MailThread> {
        MailThread.filter(Column("snoozeUntil") != nil && Column("snoozeUntil") <= now
                          && Column("inTrash") == false && Column("inSpam") == false)
    }

    /// When the wake timer must fire next: the earliest snooze the sweep
    /// would wake (`dueSnoozes`), past or future. Nil with none.
    static func nextSnoozeDue(_ db: Database) throws -> Date? {
        try dueSnoozes(now: .distantFuture)
            .select(min(Column("snoozeUntil")), as: Date.self).fetchOne(db)
    }

    /// Out of spam, as Gmail: `inSpam` is set by one spam message, so a
    /// conversation that also has a message outside spam and trash is shown
    /// (as DEC-081 for the trash). The message rows say so only once one of
    /// them is SPAM: "Report spam" writes the thread row alone, and its
    /// messages stay as they were until the next sync. INBOX never goes with
    /// SPAM on a message. Only `inSpam` rows reach the EXISTS; the `+` is
    /// `allMail`'s.
    static let outsideSpamSQL = """
        (+inSpam = 0 OR inInbox = 1 OR (
            EXISTS (SELECT 1 FROM message WHERE message.threadId = thread.id
                    AND (' ' || message.labelIds || ' ') LIKE '% SPAM %'
                    AND (' ' || message.labelIds || ' ') NOT LIKE '% TRASH %')
            AND EXISTS (SELECT 1 FROM message WHERE message.threadId = thread.id
                    AND (' ' || message.labelIds || ' ') NOT LIKE '% SPAM %'
                    AND (' ' || message.labelIds || ' ') NOT LIKE '% TRASH %')))
        """

    /// A conversation with spam in it: in Spam, or live in the Inbox with a
    /// spam message (`MailThread.hasSpam`). The label union keeps the EXISTS
    /// to the few that name SPAM.
    static let hasSpamSQL = """
        (inSpam = 1 OR ((' ' || thread.labelIds || ' ') LIKE '% SPAM %'
            AND EXISTS (SELECT 1 FROM message WHERE message.threadId = thread.id
                        AND (' ' || message.labelIds || ' ') LIKE '% SPAM %'
                        AND (' ' || message.labelIds || ' ') NOT LIKE '% TRASH %')))
        """

    /// Snoozed list: a future snooze set on this Mac, out of trash and spam. Gmail's
    /// own snoozes are not in the API, so they never show here.
    static func snoozed(now: Date) -> QueryInterfaceRequest<MailThread> {
        MailThread.filter(Column("snoozeUntil") != nil && Column("snoozeUntil") > now
                          && Column("inTrash") == false).filter(sql: outsideSpamSQL)
    }

    /// Local snoozes of one account to hand back to Gmail's Inbox before the
    /// account is removed: the same rows the wake sweep would wake, whatever
    /// their date.
    static func snoozesToRelease(accountId: String) -> QueryInterfaceRequest<MailThread> {
        MailThread.filter(Column("accountId") == accountId
                          && Column("snoozeUntil") != nil
                          && Column("inTrash") == false && Column("inSpam") == false)
    }

    /// Unified inbox. Category filtering is layered on by the chips.
    static func inbox(now: Date = Date()) -> QueryInterfaceRequest<MailThread> {
        notSnoozed(MailThread.filter(Column("inInbox") == true && Column("inTrash") == false),
                   now: now)
    }

    /// One account's inbox (sidebar account row).
    static func accountInbox(_ accountId: String,
                             now: Date = Date()) -> QueryInterfaceRequest<MailThread> {
        notSnoozed(MailThread.filter(Column("accountId") == accountId
                                     && Column("inInbox") == true
                                     && Column("inTrash") == false),
                   now: now)
    }

    /// All Mail: everything out of trash and spam, as Gmail. The `+` keeps SQLite off the
    /// indexes that merely contain `inTrash` (it picked the Starred one, and
    /// then sorted the whole mailbox for one page): nearly every row matches,
    /// so walking the date order and stopping after a page is always cheaper.
    static func allMail() -> QueryInterfaceRequest<MailThread> {
        MailThread.filter(sql: "+inTrash = 0 AND \(outsideSpamSQL)")
    }

    /// `keepIds`: rows just unstarred, kept until the user leaves the list.
    static func starred(keepIds: [String] = []) -> QueryInterfaceRequest<MailThread> {
        // Even an empty OR keeps SQLite from walking the Starred index.
        let shown = keepIds.isEmpty ? Column("isStarred") == true
            : Column("isStarred") == true || keepIds.contains(Column("id"))
        return MailThread.filter(shown && Column("inTrash") == false).filter(sql: outsideSpamSQL)
    }

    static func sent() -> QueryInterfaceRequest<MailThread> {
        MailThread.filter(Column("inSent") == true && Column("inTrash") == false)
            .filter(sql: outsideSpamSQL)
    }

    static func drafts() -> QueryInterfaceRequest<MailThread> {
        MailThread.filter(Column("inDrafts") == true && Column("inTrash") == false)
            .filter(sql: outsideSpamSQL)
    }

    /// Any user label via junction (Label_*); system labels never match.
    static func labels() -> QueryInterfaceRequest<MailThread> {
        MailThread.filter(sql: """
            inTrash = 0 AND \(outsideSpamSQL) AND EXISTS (
                SELECT 1 FROM thread_label WHERE thread_label.threadId = thread.id)
            """)
    }

    /// One label of one account, out of trash and spam as Gmail lists it.
    /// `labelSQL`: `SearchThreadQuery.labelCondition`.
    static func label(account: String, _ labelSQL: (String, StatementArguments))
        -> QueryInterfaceRequest<MailThread> {
        allMail().filter(Column("accountId") == account)
            .filter(sql: "(\(labelSQL.0))", arguments: labelSQL.1)
    }

    /// Inbox with "Show archived" (everything in All Mail) or only "Show
    /// sent" (inbox or sent mail).
    static func widenedInbox(archived: Bool) -> QueryInterfaceRequest<MailThread> {
        archived ? allMail() : allMail().filter(sql: "+inInbox = 1 OR +inSent = 1")
    }

    /// What a saved view starts from.
    static func savedViewBase(showArchived: Bool, now: Date = Date()) -> QueryInterfaceRequest<MailThread> {
        showArchived ? allMail() : inbox(now: now)
    }

    /// Gmail's Important view: the IMPORTANT system label, out of trash and
    /// spam. Matched as a whole `labelIds` token (as `PriorityCandidates`),
    /// so a user label whose id merely contains the word cannot match.
    static func important() -> QueryInterfaceRequest<MailThread> {
        allMail().filter(sql: "(' ' || labelIds || ' ') LIKE '% IMPORTANT %'")
    }

    /// Gmail's Spam view: what the cache holds of it (see the PR notes:
    /// the backfill does not list spam, history and "Report spam" do).
    static func spam() -> QueryInterfaceRequest<MailThread> {
        MailThread.filter(sql: hasSpamSQL)
    }

    /// Match gmail.com's Promotions tab: in-inbox category mail, never spam.
    static func promotions() -> QueryInterfaceRequest<MailThread> {
        MailThread.filter(Column("inTrash") == false
                          && Column("inSpam") == false
                          && Column("inInbox") == true
                          && Column("inPromotions") == true)
    }

    static func social() -> QueryInterfaceRequest<MailThread> {
        MailThread.filter(Column("inTrash") == false
                          && Column("inSpam") == false
                          && Column("inInbox") == true
                          && Column("inSocial") == true)
    }

    /// `ORDER BY lastDate DESC, id DESC` — the one ordering every paged
    /// list uses, so the cursor predicate (`ThreadListPaging.olderThanSQL`),
    /// the index column order and the date the row shows agree.
    static let orderSQL = "\(ThreadListPaging.sortDateSQL) DESC, id DESC"
}

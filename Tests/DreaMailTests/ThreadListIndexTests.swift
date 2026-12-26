import XCTest
import GRDB

/// The inbox-style lists (Inbox, Promotions, Social, per-account inbox) sort
/// by `lastDate DESC, id DESC`, as every list (DEC-124). Migration v86 keeps
/// indexes that end in that exact key so SQLite can walk rows in order and
/// stop after one page, instead of sorting every match in a temp B-tree
/// first.
///
/// SQLite only uses an expression index when the query's expression matches
/// the index's, and only uses the index for ORDER BY when every column ahead
/// of the sort key is pinned by an equality. Both are easy to break silently
/// (reword `sortDateSQL`, add a chip that turns an equality into an OR), so
/// these tests run EXPLAIN QUERY PLAN on the production requests
/// (`ThreadListQuery` + `CategoryHide` + `ThreadListQuery.orderSQL`) against
/// a fully migrated database.
final class ThreadListIndexTests: XCTestCase {

    private func makeDB() throws -> DatabaseQueue {
        let q = try DatabaseQueue()
        try AppDatabase.migrator.migrate(q)
        return q
    }

    /// EXPLAIN QUERY PLAN detail lines for a request, joined for messages.
    private func plan<T>(_ db: Database, _ request: QueryInterfaceRequest<T>) throws -> String {
        let prepared = try request.makePreparedRequest(db, forSingleResult: false)
        let sql = prepared.statement.sql
        let rows = try Row.fetchAll(
            db, sql: "EXPLAIN QUERY PLAN " + sql,
            arguments: prepared.statement.arguments)
        let detail = rows.map { $0["detail"] as String }.joined(separator: " | ")
        return "\(detail)\n  SQL: \(sql)"
    }

    /// An Inbox with Promotions and Social hidden by the user (starred pins
    /// through): the heaviest common category hide. The default hides
    /// nothing (`testDefaultInboxChipsHideNothingAndWalkSortIndex`).
    private func withPromoSocialHidden(
        _ q: QueryInterfaceRequest<MailThread>
    ) -> QueryInterfaceRequest<MailThread> {
        CategoryHide.apply(q, hide: ["CATEGORY_PROMOTIONS", "CATEGORY_SOCIAL"])
    }

    private func page(_ q: QueryInterfaceRequest<MailThread>) -> QueryInterfaceRequest<MailThread> {
        q.order(sql: ThreadListQuery.orderSQL)
            .limit(ThreadListPaging.probeLimit())
    }

    private func assertIndexedOrder(_ plan: String, index: String,
                                    file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertFalse(plan.contains("USE TEMP B-TREE FOR ORDER BY"),
                       "list query sorts in a temp B-tree: \(plan)", file: file, line: line)
        XCTAssertTrue(plan.contains(index),
                      "expected index \(index): \(plan)", file: file, line: line)
    }

    /// The Inbox's factory chips add no category filter, so its first page
    /// is the bare inbox query on its sort index.
    func testDefaultInboxChipsHideNothingAndWalkSortIndex() throws {
        let hide = FilterChips.defaults(for: .inbox).category.hide
        XCTAssertEqual(hide, [])
        try makeDB().read { db in
            let p = try plan(db, page(CategoryHide.apply(ThreadListQuery.inbox(), hide: hide)))
            assertIndexedOrder(p, index: "thread_inbox_sort")
        }
    }

    func testInboxFirstPageWalksSortIndex() throws {
        try makeDB().read { db in
            let p = try plan(db, page(withPromoSocialHidden(ThreadListQuery.inbox())))
            assertIndexedOrder(p, index: "thread_inbox_sort")
        }
    }

    /// The Priority candidates have no SQL limit (`PriorityCandidates.fetch`
    /// stops the cursor): they must come in date order from an index, not
    /// from a sort of every match.
    func testPriorityCandidatesWalkASortIndex() throws {
        try makeDB().read { db in
            let one = ThreadListQuery.inbox().filter(Column("accountId") == "a@example.com")
            for base in [ThreadListQuery.inbox(), one] {
                for mode in [PrioritySplit.Mode.starred, .starredImportant] {
                    let q = try XCTUnwrap(PriorityCandidates.request(base, mode: mode, newerThan: Date()))
                    assertIndexedOrder(try plan(db, q), index: "_sort")
                }
            }
        }
    }

    /// Load older adds the cursor predicate on the same sort key.
    func testInboxLoadOlderWalksSortIndex() throws {
        try makeDB().read { db in
            let q = withPromoSocialHidden(ThreadListQuery.inbox())
                .filter(sql: ThreadListPaging.olderThanSQL,
                        arguments: [Date(), "a:x"])
            let p = try plan(db, page(q))
            assertIndexedOrder(p, index: "_sort")
        }
    }

    /// Unified inbox with one account selected, and the per-account inbox.
    func testAccountScopedInboxWalksAccountSortIndex() throws {
        try makeDB().read { db in
            let scoped = withPromoSocialHidden(ThreadListQuery.inbox())
                .filter(Column("accountId") == "a@example.com")
            assertIndexedOrder(try plan(db, page(scoped)), index: "_sort")
            let account = withPromoSocialHidden(ThreadListQuery.accountInbox("a@example.com"))
            assertIndexedOrder(try plan(db, page(account)), index: "thread_account_inbox_sort")
        }
    }

    /// All Mail has no selective filter: the page must come from the date
    /// order, for every account and for one, "Load older" included. The same
    /// for the lists built on it: Important and the widened Inbox.
    func testAllMailWalksDateIndex() throws {
        let lists = [ThreadListQuery.allMail(), ThreadListQuery.important(),
                     ThreadListQuery.widenedInbox(archived: true), ThreadListQuery.widenedInbox(archived: false),
                     ThreadListQuery.savedViewBase(showArchived: true)]
        try makeDB().read { db in
            for (n, list) in lists.enumerated() {
                let one = list.filter(Column("accountId") == "a@example.com")
                for (q, index, bound) in [(list, "thread_on_lastDate", "(lastDate<?)"),
                                          (one, "thread_on_accountId_lastDate", "lastDate<?)")] {
                    assertIndexedOrder(try plan(db, page(q)), index: index)
                    let older = try plan(db, page(q.filter(sql: ThreadListPaging.olderThanSQL,
                                                           arguments: [Date(), "a:x"])))
                    assertIndexedOrder(older, index: index)
                    // Starts at the cursor, not at the newest row.
                    XCTAssertTrue(older.contains(bound), "list \(n): \(older)")
                }
            }
        }
    }

    /// The spam check must not cost these lists their index.
    func testStarredSentAndDraftsWalkTheirIndexes() throws {
        try makeDB().read { db in
            for (q, index) in [(ThreadListQuery.starred(), "thread_on_isStarred_inTrash_lastDate"),
                               (ThreadListQuery.sent(), "thread_on_inSent_inTrash_lastDate"),
                               (ThreadListQuery.drafts(), "thread_on_inDrafts_inTrash_lastDate"),
                               (ThreadListQuery.label(account: "a@example.com",
                                                      SearchThreadQuery.labelCondition("Label_1")),
                                "thread_on_accountId_lastDate")] {
                let p = try plan(db, page(q))
                assertIndexedOrder(p, index: index)
                // The spam check looks its messages up by conversation.
                XCTAssertFalse(p.contains("SCAN message"), p)
                XCTAssertTrue(p.contains("SEARCH message USING INDEX message_on_threadId"), p)
            }
        }
    }

    /// The Labels chip: the account check must not cost the sort index, and
    /// each row looks its label up by primary key.
    func testInboxWithLabelChipWalksSortIndex() throws {
        let labels = ["a@example.com", "b@example.com"].map {
            LabelRow(id: "\($0):Label_1", accountId: $0, gmailLabelId: "Label_1", name: "Work", type: "user")
        }
        try makeDB().read { db in
            for rows in [labels, Array(labels.prefix(1))] {
                let (sql, arguments) = SearchThreadQuery.labelCondition("Label_1", name: "Work", labels: rows)
                let p = try plan(db, page(ThreadListQuery.inbox().filter(sql: "(\(sql))", arguments: arguments)))
                assertIndexedOrder(p, index: "thread_inbox_sort")
                XCTAssertTrue(p.contains("(threadId=? AND labelId=?)"), p)
            }
        }
    }

    func testPromotionsAndSocialWalkSortIndexes() throws {
        try makeDB().read { db in
            assertIndexedOrder(try plan(db, page(ThreadListQuery.promotions())),
                               index: "thread_promotions_sort")
            assertIndexedOrder(try plan(db, page(ThreadListQuery.social())),
                               index: "thread_social_sort")
        }
    }

    /// Thread open / sync derive: `WHERE threadId = ? ORDER BY date`.
    func testMessagesInThreadReadInDateOrder() throws {
        try makeDB().read { db in
            let q = Message.filter(Column("threadId") == "a:t").order(Column("date"))
            let p = try plan(db, q)
            assertIndexedOrder(p, index: "message_on_threadId_date")
            let desc = Message.filter(Column("threadId") == "a:t").order(Column("date").desc)
            assertIndexedOrder(try plan(db, desc), index: "message_on_threadId_date")
        }
    }
}

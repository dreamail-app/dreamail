import XCTest

final class ThreadListPagingTests: XCTestCase {
    func testHasMore() {
        // DEC-343: a page is 50 conversations, Gmail web's default.
        XCTAssertEqual(ThreadListPaging.pageSize, 50)
        XCTAssertTrue(ThreadListPaging.hasMore(fetchedCount: 50))
        XCTAssertTrue(ThreadListPaging.hasMore(fetchedCount: 150))
        XCTAssertFalse(ThreadListPaging.hasMore(fetchedCount: 49))
        XCTAssertFalse(ThreadListPaging.hasMore(fetchedCount: 0))
        // Expanded window: full page at that depth still means "maybe more".
        XCTAssertTrue(ThreadListPaging.hasMore(fetchedCount: 200, pageSize: 200))
        XCTAssertFalse(ThreadListPaging.hasMore(fetchedCount: 150, pageSize: 200))
    }

    func testSplitPageUsesProbeRow() {
        let mk: (String) -> MailThread = { id in
            MailThread(
                id: id, accountId: "a", gmailThreadId: id,
                subject: "s", snippet: "", fromDisplay: "F",
                lastDate: Date(), isUnread: false, isStarred: false,
                inInbox: true, inTrash: false, labelIds: "INBOX",
                snoozeUntil: nil, participants: "F", messageCount: 1,
                hasAttachment: false, reminderAt: nil)
        }
        let rows = (0..<5).map { mk("t\($0)") }
        let (page, more) = ThreadListPaging.splitPage(rows, pageSize: 4)
        XCTAssertEqual(page.count, 4)
        XCTAssertTrue(more)
        let (exact, noMore) = ThreadListPaging.splitPage(Array(rows.prefix(4)), pageSize: 4)
        XCTAssertEqual(exact.count, 4)
        XCTAssertFalse(noMore, "exact pageSize without probe row → no more")
        XCTAssertEqual(ThreadListPaging.probeLimit(pageSize: 100), 101)
        XCTAssertEqual(ThreadListPaging.probeLimit(), 51)
    }

    /// A conversation to bring back, or open, past the page: the page grows
    /// to 100 rows, as with pages of 100, so new mail does not push it out.
    func testPageGrowsToShowARestoredConversation() {
        let rows = (0..<101).map { n in
            MailThread(
                id: "t\(n)", accountId: "a", gmailThreadId: "t\(n)",
                subject: "s", snippet: "", fromDisplay: "F",
                lastDate: Date(timeIntervalSince1970: Double(1_000 - n)), isUnread: false, isStarred: false,
                inInbox: true, inTrash: false, labelIds: "INBOX",
                snoozeUntil: nil, participants: "F", messageCount: 1,
                hasAttachment: false, reminderAt: nil)
        }
        func size(_ id: String?, from size: Int = 50) -> Int {
            ThreadListPaging.pageSize(size, showing: id, in: rows)
        }
        XCTAssertEqual(size(nil), 50)
        XCTAssertEqual(size("t3"), 50)
        XCTAssertEqual(size("t49"), 50)
        XCTAssertEqual(size("t50"), 100)
        XCTAssertEqual(size("t99"), 100)
        XCTAssertEqual(size("t100"), 50, "the probe row is not looked at")
        XCTAssertEqual(size("gone"), 50)
        XCTAssertEqual(size("t70", from: 200), 200, "a longer window stays")
    }

    /// The reload shows a page and looks further for both (`MailStore` cannot
    /// be built in a unit test: read from the source).
    func testReloadLooksPastThePage() throws {
        let store = try ForkIdentityTests.repoFile("Sources/DreaMail/App/MailStore.swift")
        XCTAssertTrue(store.contains("pageSize: max(windowLimit, ThreadListPaging.lookupDepth))"))
        XCTAssertTrue(store.contains("ThreadListPaging.pageSize(windowLimit, showing: restoredId, in: result)"))
        XCTAssertTrue(store.contains("in: Array(result.prefix(ThreadListPaging.lookupDepth)), mode: priorityMode"))
    }

    /// The conversations merged in for Priority do not widen the window: the
    /// next reload would read more rows, and the one after more again.
    func testPinnedRowsDoNotWidenTheWindow() throws {
        let store = try ForkIdentityTests.repoFile("Sources/DreaMail/App/MailStore.swift")
        XCTAssertTrue(store.contains("pageCount: page.count"))
        XCTAssertTrue(store.contains("max(self.listWindowLimit, payload.pageCount)"))
        XCTAssertTrue(store.contains("self.listWindowLimit += page.count"))
    }

    /// A reload that cancels the next page loads it after its own rows; a
    /// view change (`resetListWindow`) forgets it.
    func testReloadResumesTheNextPageItCancelled() throws {
        let store = try ForkIdentityTests.repoFile("Sources/DreaMail/App/MailStore.swift")
        XCTAssertTrue(store.contains("if loadMoreTask != nil { loadMoreInterrupted = true }"))
        XCTAssertTrue(store.contains("if cursor != nil { self.loadMoreThreads(automatic: true) }"))
        let reset = try XCTUnwrap(store.components(separatedBy: "private func resetListWindow() {").last)
        XCTAssertTrue(reset.prefix(400).contains("loadMoreInterrupted = false"))
    }

    func testNextCursorFromLast() {
        let t = MailThread(
            id: "a:t1", accountId: "a", gmailThreadId: "t1",
            subject: "s", snippet: "", fromDisplay: "F",
            lastDate: Date(timeIntervalSince1970: 1000),
            isUnread: false, isStarred: false, inInbox: true, inTrash: false,
            labelIds: "INBOX", snoozeUntil: nil, participants: "F",
            messageCount: 1, hasAttachment: false, reminderAt: nil,
            lastInboundDate: Date(timeIntervalSince1970: 500))
        let c = ThreadListPaging.nextCursor(after: [t])
        XCTAssertEqual(c?.id, "a:t1")
        XCTAssertEqual(c?.sortDate, t.lastDate, "cursor pages on the date the row shows")
        XCTAssertNil(ThreadListPaging.nextCursor(after: []))
    }

    /// DEC-124: the sort, the cursor and the row's date are one column.
    func testSortCursorAndDisplayUseTheSameDate() {
        XCTAssertEqual(ThreadListPaging.sortDateSQL, "lastDate")
        XCTAssertEqual(ThreadListQuery.orderSQL, "lastDate DESC, id DESC")
        XCTAssertEqual(ThreadListPaging.olderThanSQL, "(lastDate, id) < (?, ?)")
        XCTAssertFalse(ThreadListPaging.olderThanSQL.contains("lastInboundDate"))
    }

    /// Headline contract (DEC-124, as Gmail): after you reply, the
    /// conversation moves to the date of your reply. The section it sits in,
    /// its place in the list and the date on the row all follow `lastDate`.
    func testOwnReplyBumpsThreadIntoTodayAndSortsByShownDate() throws {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0)!
        // "Now" = 2026-07-11 12:00 UTC.
        let now = Date(timeIntervalSince1970: 1_783_771_200)
        let fiveDaysAgo = now.addingTimeInterval(-5 * 86_400)
        func thread(_ id: String, last: Date, inbound: Date?) -> MailThread {
            MailThread(
                id: id, accountId: "a", gmailThreadId: id,
                subject: "s", snippet: "", fromDisplay: "me",
                lastDate: last, isUnread: false, isStarred: false,
                inInbox: true, inTrash: false, labelIds: "INBOX SENT",
                snoozeUntil: nil, participants: "Sam .. me", messageCount: 2,
                hasAttachment: false, reminderAt: nil, lastInboundDate: inbound)
        }
        // Their last mail is five days old; your reply is from now.
        let justReplied = thread("a:t1", last: now, inbound: fiveDaysAgo)
        // Received two days ago, no reply.
        let received = thread("a:t2", last: now.addingTimeInterval(-2 * 86_400),
                              inbound: now.addingTimeInterval(-2 * 86_400))

        let sections = ThreadDateSections.group(
            [justReplied, received], dateKey: { $0.lastDate }, now: now, calendar: cal)
        XCTAssertEqual(sections.map(\.0), ["Today", "Last 7 days"])
        XCTAssertTrue(PriorityCandidates.isInListOrder(justReplied, received),
                      "the reply sorts the conversation above the newer received mail")
        let cursor = try XCTUnwrap(ThreadListPaging.nextCursor(after: [justReplied]))
        XCTAssertEqual(cursor.sortDate, justReplied.lastDate)
    }

    func testDateSectionsAcrossSpringForwardAndRollingCutoffs() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try XCTUnwrap(TimeZone(identifier: "America/Los_Angeles"))
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 3, day: 9, hour: 12)))
        let today = calendar.startOfDay(for: now)
        let yesterday = try XCTUnwrap(calendar.date(byAdding: .day, value: -1, to: today))
        let tomorrow = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: today))
        let dates = [yesterday, today, tomorrow, today.addingTimeInterval(-1),
                     yesterday.addingTimeInterval(-1), now.addingTimeInterval(-7 * 86_400),
                     now.addingTimeInterval(-30 * 86_400)]
        let rows = dates.enumerated().map { index, date in
            MailThread(id: String(index), accountId: "a", gmailThreadId: String(index),
                       subject: "", snippet: "", fromDisplay: "", lastDate: date, isUnread: false,
                       isStarred: false, inInbox: true, inTrash: false, labelIds: "INBOX",
                       snoozeUntil: nil, participants: "", messageCount: 1,
                       hasAttachment: false, reminderAt: nil)
        }
        let sections = ThreadDateSections.group(rows, dateKey: { $0.lastDate }, now: now, calendar: calendar)
        XCTAssertEqual(sections.map(\.0), ThreadDateSections.order)
        XCTAssertEqual(sections.map { $0.1.map(\.id) }, [["1"], ["0", "3"], ["2", "4"], ["5"], ["6"]])
    }

    /// The older-mail footer waits for the first rows, and only for those: an
    /// empty list keeps it (the list view cannot be built here: read from the
    /// source).
    func testOlderFooterComesAfterTheRows() throws {
        let list = try ForkIdentityTests.repoFile("Sources/DreaMail/UI/ThreadListView.swift")
        XCTAssertTrue(list.contains("rowsPending: grouped.isEmpty && !visibleThreads.isEmpty,"))
        XCTAssertTrue(list.contains("&& lhs.rowsPending == rhs.rowsPending"))
        let pending = try XCTUnwrap(list.range(of: "        if rowsPending {"))
        let footers = try XCTUnwrap(list.range(of: "} else if store.olderMailOffline {"))
        XCTAssertLessThan(pending.lowerBound, footers.lowerBound)
    }

    func testNeighborPrefetch() {
        let order = ["a", "b", "c"]
        let mid = NeighborPrefetch.neighbors(selected: "b", in: order)
        XCTAssertEqual(mid.prev, "a")
        XCTAssertEqual(mid.next, "c")
        let first = NeighborPrefetch.neighbors(selected: "a", in: order)
        XCTAssertNil(first.prev)
        XCTAssertEqual(first.next, "b")
        let miss = NeighborPrefetch.neighbors(selected: "z", in: order)
        XCTAssertNil(miss.prev)
        XCTAssertNil(miss.next)
    }
}

import XCTest

/// "Also apply filter to N matching conversations": the Gmail search built
/// from the criteria, the change sent to existing conversations, paging
/// and the bounded, retried apply.
final class GmailFilterApplyTests: XCTestCase {

    private func criteria(from: String? = nil, to: String? = nil, subject: String? = nil,
                          query: String? = nil, negatedQuery: String? = nil,
                          hasAttachment: Bool? = nil, size: Int? = nil,
                          sizeComparison: String? = nil) -> GFilter.Criteria {
        GFilter.Criteria(from: from, to: to, subject: subject, query: query,
                         negatedQuery: negatedQuery, hasAttachment: hasAttachment,
                         size: size, sizeComparison: sizeComparison)
    }

    // MARK: - Query

    func testQueryAsGmailWebSearchesTheCriteria() {
        let c = criteria(from: "ann@example.com", to: "team@example.com", subject: "weekly report",
                         query: "budget OR plan", negatedQuery: "draft",
                         hasAttachment: true, size: 5_242_880, sizeComparison: "larger")
        XCTAssertEqual(GmailFilterApply.query(for: c),
                       "from:(ann@example.com) to:(team@example.com) subject:(weekly report) "
                       + "budget OR plan -{draft} has:attachment larger:5242880")
    }

    func testQuerySmallerAndChats() {
        var c = criteria(size: 1_024, sizeComparison: "smaller")
        c.excludeChats = true
        XCTAssertEqual(GmailFilterApply.query(for: c), "smaller:1024 -in:chats")
    }

    func testQueryFromADraft() {
        var draft = GmailFilterDraft()
        draft.from = "  news@example.org "
        draft.sizeValue = "2"
        draft.sizeUnit = .mb
        XCTAssertEqual(GmailFilterApply.query(for: draft.criteria),
                       "from:(news@example.org) larger:2097152")
    }

    // MARK: - Change

    private func action(add: [String]? = nil, remove: [String]? = nil) -> GFilter.Action {
        GFilter.Action(addLabelIds: add, removeLabelIds: remove, forward: nil)
    }

    func testLabelsAndImportanceGoInOneModify() {
        XCTAssertEqual(GmailFilterApply.change(for: action(add: ["STARRED", "Label_1", "IMPORTANT"],
                                                           remove: ["INBOX", "UNREAD"])),
                       .modify(add: ["STARRED", "Label_1", "IMPORTANT"], remove: ["INBOX", "UNREAD"]))
        XCTAssertEqual(GmailFilterApply.change(for: action(remove: ["IMPORTANT"])),
                       .modify(add: [], remove: ["IMPORTANT"]))
    }

    func testNeverSpamDoesNotApplyToExistingMail() {
        XCTAssertNil(GmailFilterApply.change(for: action(remove: ["SPAM"])))
        XCTAssertEqual(GmailFilterApply.change(for: action(add: ["STARRED"], remove: ["SPAM"])),
                       .modify(add: ["STARRED"], remove: []))
    }

    func testDeleteMovesToTrashNeverAPermanentDelete() {
        XCTAssertEqual(GmailFilterApply.change(for: action(add: ["TRASH"])), .trash)
        XCTAssertEqual(GmailFilterApply.change(for: action(add: ["STARRED", "TRASH"])),
                       .sequence([.modify(add: ["STARRED"], remove: []), .trash]))
    }

    func testCategoryMovesOutOfTheOtherTabs() {
        XCTAssertEqual(GmailFilterApply.change(for: action(add: ["CATEGORY_SOCIAL"])),
                       .modify(add: ["CATEGORY_SOCIAL"],
                               remove: ["CATEGORY_PERSONAL", "CATEGORY_UPDATES",
                                        "CATEGORY_FORUMS", "CATEGORY_PROMOTIONS"]))
    }

    func testCheckboxTitle() {
        XCTAssertEqual(GmailFilterApply.checkboxTitle(count: nil, more: false),
                       "Also apply filter to matching conversations.")
        XCTAssertEqual(GmailFilterApply.checkboxTitle(count: 1, more: false),
                       "Also apply filter to 1 matching conversation.")
        let big = GmailFilterApply.checkboxTitle(count: 5_000, more: true)
        XCTAssertTrue(big.hasSuffix("+ matching conversations."), big)
        XCTAssertTrue(big.contains("5"), big)
    }

    func testApplyLocally() {
        var thread = MailThread(id: "a:t", accountId: "a", gmailThreadId: "t", subject: "", snippet: "",
                                fromDisplay: "", lastDate: Date(), isUnread: true, isStarred: false,
                                inInbox: true, inTrash: false, labelIds: "INBOX UNREAD",
                                snoozeUntil: nil, participants: "", messageCount: 1,
                                hasAttachment: false, reminderAt: nil)
        GmailFilterApply.applyLocally(.modify(add: ["STARRED"], remove: ["INBOX", "UNREAD"]), to: &thread)
        XCTAssertTrue(thread.isStarred)
        XCTAssertFalse(thread.inInbox)
        XCTAssertFalse(thread.isUnread)
        GmailFilterApply.applyLocally(.trash, to: &thread)
        XCTAssertTrue(thread.inTrash)
    }

    // MARK: - Paging

    private func page(_ ids: [String], next: String?) -> GThreadList {
        GThreadList(threads: ids.map { GThreadList.Ref(id: $0) }, nextPageToken: next)
    }

    func testThreadIdsFollowsEveryPage() async throws {
        var tokens: [String?] = []
        let found = try await GmailFilterApply.threadIds { token in
            tokens.append(token)
            switch token {
            case nil: return self.page(["1", "2"], next: "p2")
            case "p2": return self.page(["3"], next: "p3")
            default: return self.page([], next: nil)
            }
        }
        XCTAssertEqual(found.ids, ["1", "2", "3"])
        XCTAssertFalse(found.more)
        XCTAssertEqual(tokens, [nil, "p2", "p3"])
    }

    func testThreadIdsStopsAtTheLimit() async throws {
        var calls = 0
        let found = try await GmailFilterApply.threadIds(limit: 3) { _ in
            calls += 1
            return self.page(["\(calls)a", "\(calls)b"], next: "p\(calls)")
        }
        XCTAssertEqual(found.ids, ["1a", "1b", "2a"])
        XCTAssertTrue(found.more)
        XCTAssertEqual(calls, 2)
    }

    func testThreadIdsRefusesARepeatedToken() async {
        do {
            _ = try await GmailFilterApply.threadIds { _ in self.page(["1"], next: "same") }
            XCTFail("a repeated page token must stop the listing")
        } catch {
            guard case GmailError.repeatedPageToken = error else { return XCTFail("\(error)") }
        }
    }

    // MARK: - Apply

    func testApplySendsEveryConversation() async {
        let stub = FilterApplyStub()
        let ids = (1...10).map(String.init)
        var progress: [Int] = []
        let outcome = await GmailFilterApply.apply(.modify(add: ["STARRED"]), to: ids, via: stub,
                                                   sleep: { _ in }, progress: { progress.append($0) })
        XCTAssertEqual(outcome, GmailFilterApply.Outcome(applied: 10))
        let sent = await stub.modified
        XCTAssertEqual(Set(sent), Set(ids))
        XCTAssertEqual(progress, [4, 8, 10], "\(GmailFilterApply.maxInFlight) at a time")
        XCTAssertEqual(outcome.summary, "Filter applied to 10 conversations.")
        XCTAssertEqual(outcome.appliedIds(of: ids), ids)
    }

    func testRateLimitBacksOffThenSucceeds() async {
        let stub = FilterApplyStub(failures: ["2": [GmailError.http(429, ""), GmailError.http(503, "")]])
        let slept = SleepLog()
        let outcome = await GmailFilterApply.apply(.modify(add: ["STARRED"]), to: ["1", "2"], via: stub,
                                                   sleep: { await slept.add($0) })
        XCTAssertEqual(outcome, GmailFilterApply.Outcome(applied: 2))
        let delays = await slept.delays
        XCTAssertEqual(delays, [1, 2])
    }

    func testPartialFailureIsCountedAndReported() async {
        let stub = FilterApplyStub(failures: [
            "1": [GmailError.http(400, "")],
            "2": Array(repeating: GmailError.http(429, ""), count: GmailFilterApply.maxAttempts),
            "3": [GmailError.http(404, "")],
        ])
        let outcome = await GmailFilterApply.apply(.modify(add: ["STARRED"]), to: ["1", "2", "3", "4"],
                                                   via: stub, sleep: { _ in })
        XCTAssertEqual(outcome.applied, 2, "a conversation already gone needs nothing")
        XCTAssertEqual(outcome.failed, 2)
        XCTAssertEqual(outcome.notTried, 0)
        XCTAssertEqual(outcome.appliedIds(of: ["1", "2", "3", "4"]), ["3", "4"])
        XCTAssertTrue(outcome.summary.hasPrefix("Filter applied to 2 of 4 conversations; 2 couldn't be changed"),
                      outcome.summary)
    }

    func testCancelLeavesTheUntriedOut() async {
        let stub = FilterApplyStub()
        let ids = (1...9).map(String.init)
        let run = Task {
            await GmailFilterApply.apply(.modify(add: ["INBOX"], remove: ["SPAM"]), to: ids, via: stub,
                                         sleep: { _ in },
                                         progress: { _ in withUnsafeCurrentTask { $0?.cancel() } })
        }
        let outcome = await run.value
        XCTAssertEqual(outcome.notTried, 5)
        XCTAssertEqual(outcome.appliedIds(of: ids), ["1", "2", "3", "4"])
    }

    func testNoNetworkStopsTheRun() async {
        let stub = FilterApplyStub(failures: ["1": [URLError(.notConnectedToInternet)]])
        let ids = (1...9).map(String.init)
        let outcome = await GmailFilterApply.apply(.trash, to: ids, via: stub, sleep: { _ in })
        XCTAssertEqual(outcome.applied, 3)
        XCTAssertEqual(outcome.failed, 1)
        XCTAssertEqual(outcome.notTried, 5)
        XCTAssertEqual(outcome.appliedIds(of: ids), ["2", "3", "4"], "neither the failed nor the untried")
        let trashed = await stub.trashed
        XCTAssertEqual(Set(trashed), ["2", "3", "4"], "Delete it sends threads.trash, never a delete")
    }
}

private actor SleepLog {
    private(set) var delays: [Double] = []
    func add(_ seconds: Double) { delays.append(seconds) }
}

/// Fails each id's calls with its scripted errors, in order, then succeeds.
private actor FilterApplyStub: GmailThreadEditing {
    private var failures: [String: [Error]]
    private(set) var modified: [String] = []
    private(set) var trashed: [String] = []

    init(failures: [String: [Error]] = [:]) { self.failures = failures }

    private func next(_ id: String) throws {
        if var queue = failures[id], !queue.isEmpty {
            let error = queue.removeFirst()
            failures[id] = queue
            throw error
        }
    }

    func modifyThread(id: String, add: [String], remove: [String]) async throws {
        try next(id)
        modified.append(id)
    }

    func trashThread(id: String) async throws {
        try next(id)
        trashed.append(id)
    }

    func modifyMessages(ids: [String], add: [String], remove: [String]) async throws {}
    func modifyMessage(id: String, add: [String], remove: [String]) async throws {}
}

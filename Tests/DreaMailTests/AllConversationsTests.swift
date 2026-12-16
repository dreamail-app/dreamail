import XCTest

/// Gmail web's "Select all N conversations" (DEC-262): the banner's states,
/// its texts and the confirm, the listing of every id and the run over
/// them with a partial failure.
final class AllConversationsTests: XCTestCase {
    private typealias A = AllConversations
    private let inbox = A.Key(view: .inbox, search: "", accountId: nil)
    private let exact = A.Count(value: 1_234, estimate: false)

    // MARK: - Banner states

    func testPageThenAllThenCleared() {
        let order = ["a", "b", "c"]
        let all = Set(order)
        XCTAssertEqual(A.phase(order: order, checked: ["a"], key: inbox, total: exact, selection: nil),
                       .hidden, "only some rows checked")
        XCTAssertEqual(A.phase(order: order, checked: all, key: inbox, total: nil, selection: nil),
                       .hidden, "N not known yet")
        XCTAssertEqual(A.phase(order: order, checked: all, key: inbox, total: exact, selection: nil),
                       .page(loaded: 3, total: exact))
        let chosen = A.Selection(key: inbox, checked: all, total: exact)
        XCTAssertEqual(A.phase(order: order, checked: all, key: inbox, total: exact, selection: chosen),
                       .all(exact))
        XCTAssertEqual(A.phase(order: order, checked: [], key: inbox, total: exact, selection: chosen),
                       .hidden, "Clear selection")
    }

    func testARowUncheckedByHandEndsAll() {
        let order = ["a", "b", "c"]
        let chosen = A.Selection(key: inbox, checked: Set(order), total: exact)
        XCTAssertEqual(A.phase(order: order, checked: ["a", "b"], key: inbox, total: exact,
                               selection: chosen), .hidden)
    }

    func testAnotherViewEndsAll() {
        let order = ["a", "b"]
        let chosen = A.Selection(key: inbox, checked: Set(order), total: exact)
        let sent = A.Key(view: .sent, search: "", accountId: nil)
        XCTAssertFalse(A.phase(order: order, checked: Set(order), key: sent, total: exact,
                               selection: chosen).isAll)
        let search = A.Key(view: .inbox, search: "from:ann@example.com", accountId: nil)
        XCTAssertFalse(A.phase(order: order, checked: Set(order), key: search, total: exact,
                               selection: chosen).isAll)
    }

    func testNoBannerWhenThePageHoldsEverything() {
        let order = ["a", "b"]
        XCTAssertEqual(A.phase(order: order, checked: Set(order), key: inbox,
                               total: .init(value: 2, estimate: false), selection: nil), .hidden)
    }

    func testSpecs() {
        let none = FilterChips()
        XCTAssertEqual(A.spec(view: .inbox, search: "", chips: none)?.labelIds, ["INBOX"])
        XCTAssertNil(A.spec(view: .inbox, search: "", chips: none)?.query)
        XCTAssertEqual(A.spec(view: .starred, search: "", chips: none)?.labelIds, ["STARRED"])
        XCTAssertNil(A.spec(view: .drafts, search: "", chips: none))
        XCTAssertNil(A.spec(view: .trash, search: "", chips: none))
        XCTAssertNil(A.spec(view: .spam, search: "", chips: none))
        XCTAssertNil(A.spec(view: .snoozed, search: "", chips: none))
        XCTAssertEqual(A.spec(view: .sent, search: "from:ann@example.com", chips: none)?.query,
                       "from:ann@example.com")
        XCTAssertNil(A.spec(view: .inbox, search: "in:trash invoice", chips: none), "never all of the Trash")
    }

    /// A saved Categories pick (hide or show) gives no banner: the local
    /// filter has no exact Gmail query, so "all" could reach hidden mail.
    func testSavedCategoryPickGivesNoBanner() {
        var chips = FilterChips()
        chips.category.hide = ["CATEGORY_PROMOTIONS", "CATEGORY_SOCIAL"]
        XCTAssertNil(A.spec(view: .inbox, search: "", chips: chips))
        chips.category = CategoryFilter(exclude: false, show: ["CATEGORY_UPDATES", "CATEGORY_PROMOTIONS"])
        XCTAssertNil(A.spec(view: .inbox, search: "", chips: chips))
        XCTAssertNil(A.spec(view: .label(account: "a", labelId: "Label_1", name: "Work"),
                            search: "", chips: chips))
        chips.category = CategoryFilter(exclude: false)
        XCTAssertNotNil(A.spec(view: .inbox, search: "", chips: chips), "the popover's mode alone is no pick")
    }

    func testOtherChipsGiveNoBanner() {
        var chips = FilterChips()
        chips.senderContains = "ann@example.com"
        XCTAssertNil(A.spec(view: .inbox, search: "", chips: chips))
        XCTAssertNotNil(A.spec(view: .inbox, search: "from:ann", chips: chips), "a search ignores the chips")
    }

    // MARK: - Texts

    func testBannerAndConfirmTexts() {
        let n = exact.number
        XCTAssertEqual(A.pageText(loaded: 50), "All 50 conversations on this page are selected.")
        XCTAssertEqual(A.selectAllLink(exact, scope: "Inbox"), "Select all \(n) conversations in Inbox")
        XCTAssertEqual(A.allText(exact, scope: "Inbox"), "All \(n) conversations in Inbox are selected.")
        XCTAssertEqual(A.confirmTitle, "Confirm bulk action")
        XCTAssertEqual(A.confirmMessage(exact, scope: "Inbox"),
                       "This action will affect all \(n) conversations in Inbox. Are you sure you want to continue?")
    }

    func testEstimateReadsAbout() {
        let about = A.Count(value: 1_200, estimate: true)
        let n = about.number
        XCTAssertEqual(A.selectAllLink(about, scope: "this search"),
                       "Select all about \(n) conversations in this search")
        XCTAssertEqual(A.confirmMessage(about, scope: "this search"),
                       "This action will affect all conversations in this search (about \(n)). "
                       + "Are you sure you want to continue?")
        XCTAssertTrue((exact + about).estimate)
        XCTAssertEqual((exact + about).value, 2_434)
    }

    func testDeleteMovesToTrashNeverAPermanentDelete() {
        XCTAssertEqual(A.Action.trash.remote, .trash)
        XCTAssertEqual(A.Action.archive.remote, .modify(remove: ["INBOX"]))
        XCTAssertEqual(A.Action.markUnread.remote, .modify(add: ["UNREAD"]))
    }

    func testMarkUnreadLocally() {
        var thread = MailThread(id: "a:t", accountId: "a", gmailThreadId: "t", subject: "", snippet: "",
                                fromDisplay: "", lastDate: Date(), isUnread: false, isStarred: false,
                                inInbox: true, inTrash: false, labelIds: "INBOX",
                                snoozeUntil: nil, participants: "", messageCount: 1,
                                hasAttachment: false, reminderAt: nil)
        A.applyLocally(A.Action.markUnread.remote, to: &thread)
        XCTAssertTrue(thread.isUnread)
        A.applyLocally(A.Action.archive.remote, to: &thread)
        XCTAssertFalse(thread.inInbox)
        XCTAssertTrue(thread.isUnread, "archive keeps the read state (DEC-264)")
    }

    // MARK: - Listing and run

    func testEveryIdIsListedPastAThousandThenTheLoadedAreLeftOut() async throws {
        let all = (0..<1_234).map { "t\($0)" }
        var calls = 0
        let found = try await GmailFilterApply.threadIds { token in
            calls += 1
            let start = token.flatMap(Int.init) ?? 0
            let end = min(start + GmailClient.maxListPageSize, all.count)
            return GThreadList(threads: all[start..<end].map { GThreadList.Ref(id: $0) },
                               nextPageToken: end < all.count ? String(end) : nil)
        }
        XCTAssertEqual(found.ids, all)
        XCTAssertEqual(calls, 3, "500 a page")
        let rest = A.remaining(listed: found.ids, loaded: ["t0", "t1"])
        XCTAssertEqual(rest.count, 1_232)
        XCTAssertFalse(rest.contains("t0"))
    }

    func testPartialFailureKeepsWhatSucceeded() async {
        let stub = AllConversationsStub(failing: ["t3"])
        let ids = (0..<1_005).map { "t\($0)" }
        var outcome = await GmailFilterApply.apply(A.Action.archive.remote, to: ids, via: stub,
                                                   sleep: { _ in })
        XCTAssertEqual(outcome.applied, 1_004)
        XCTAssertEqual(outcome.failed, 1)
        let sent = await stub.modified
        XCTAssertEqual(sent.count, 1_004, "the others went through")
        outcome.applied += 50  // the loaded rows, sent by the list's own path
        let text = A.summary(.archive, outcome, stopped: false)
        XCTAssertTrue(text.hasPrefix("Archived \(A.Count(value: 1_054, estimate: false).number) of "
                                     + "\(A.Count(value: 1_055, estimate: false).number) conversations; "
                                     + "1 couldn't be changed"), text)
    }

    func testSummaries() {
        XCTAssertEqual(A.summary(.trash, .init(applied: 3), stopped: false), "Moved 3 conversations to Trash.")
        XCTAssertEqual(A.summary(.archive, .init(applied: 2, notTried: 8), stopped: true),
                       "Stopped. Archived 2 of 10 conversations.")
        XCTAssertEqual(A.progress(.archive, done: 40, of: 90), "Archiving: 40 of 90 conversations…")
    }
}

/// Refuses the listed ids with a 400, accepts the rest.
private actor AllConversationsStub: GmailThreadEditing {
    let failing: Set<String>
    private(set) var modified: [String] = []

    init(failing: Set<String>) { self.failing = failing }

    func modifyThread(id: String, add: [String], remove: [String]) async throws {
        if failing.contains(id) { throw GmailError.http(400, "") }
        modified.append(id)
    }

    func trashThread(id: String) async throws {}
    func modifyMessages(ids: [String], add: [String], remove: [String]) async throws {}
    func modifyMessage(id: String, add: [String], remove: [String]) async throws {}
}

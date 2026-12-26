import XCTest

/// The reading pane keeps the conversation on screen until the newest body of
/// the one just opened has its height (`ReadingPaneHold`).
@MainActor
final class ReadingPaneOpeningTests: XCTestCase {
    private func payload(id: String, html: String?) -> ThreadDetailPayload {
        ThreadDetailPayload(messages: [Message(
            id: id, accountId: "me@example.com", gmailId: id, threadId: "t",
            fromHeader: "Ann <ann@example.com>", toHeader: "me@example.com", ccHeader: "",
            subject: "Example", date: Date(), snippet: "", bodyText: "Text", bodyHTML: html,
            messageIdHeader: "<\(id)@example.com>", referencesHeader: "", labelIds: "INBOX",
            isUnread: false, hasAttachment: false)],
            attachmentsByMessageId: [:], bodyPrepByMessageId: [:])
    }

    private func knows(_ payload: ThreadDetailPayload) -> Bool {
        HTMLBodyNeighborPrerender.knowsOpeningHeight(payload, fontScale: 1) { _ in true }
    }

    func testABodyNeverMeasuredIsPaintedBeforeThePaneShowsIt() async {
        // A pane that has already shown a body.
        HTMLBodyHeightCacheStore.store(100, contentID: "other-\(UUID())", fontScale: 1, width: 640)
        defer { HTMLWebViewPool.discardAllPrerenders() }
        let html = payload(id: "opening-\(UUID())", html: "<p>One</p><p>Two</p>")
        XCTAssertFalse(knows(html))
        await HTMLBodyNeighborPrerender.paintOpening(html, threadId: "t", fontScale: 1) { _ in true }
        XCTAssertTrue(knows(html))
        let key = HTMLBodyLoadKey(contentID: html.messages[0].id + ":full",
                                  allowRemoteImages: false, fontScale: 1)
        XCTAssertTrue(HTMLWebViewPool.hasPrerendered(for: key))
    }

    func testAChangeDuringThePaintParksNothing() async {
        HTMLBodyHeightCacheStore.store(100, contentID: "other-\(UUID())", fontScale: 1, width: 640)
        defer { HTMLWebViewPool.discardAllPrerenders() }
        let html = payload(id: "changed-\(UUID())", html: "<p>Old</p>")
        let paint = Task {
            await HTMLBodyNeighborPrerender.paintOpening(html, threadId: "t", fontScale: 1) { _ in true }
        }
        await Task.yield()
        HTMLBodyNeighborPrerender.discard(threadIds: ["t"])
        await paint.value
        let key = HTMLBodyLoadKey(contentID: html.messages[0].id + ":full",
                                  allowRemoteImages: false, fontScale: 1)
        XCTAssertFalse(HTMLWebViewPool.hasPrerendered(for: key))
    }

    func testHoldsOnlyAListedConversationWhileTheNextIsNotReady() {
        func holds(_ opened: String?, _ shown: String?, listed: Set<String> = ["a", "b"],
                   ready: Bool = false) -> Bool {
            ReadingPaneHold.holds(opened: opened, shown: shown,
                                  isListed: listed.contains, isReady: { _ in ready })
        }
        XCTAssertTrue(holds("b", "a"))
        XCTAssertFalse(holds("b", "a", ready: true))
        XCTAssertFalse(holds("b", nil), "first open")
        XCTAssertFalse(holds("a", "a"))
        XCTAssertFalse(holds(nil, "a"), "closed")
        XCTAssertFalse(holds("b", "a", listed: ["b"]), "the shown one was archived")
        XCTAssertFalse(holds("b", "a", listed: ["a"]))
    }

    /// A burst: the first conversation gives way within one limit, to the
    /// last one opened, whatever the preparations do.
    func testABurstHoldsNoLongerThanOneOpenAndEndsOnTheLast() async throws {
        // Long steps: a slow CI runner must not reach the limit early.
        let hold = ReadingPaneHold(limit: .seconds(2))
        func open(_ id: String?, from previous: String?, ready: Bool = false,
                  prepare: @escaping @MainActor (String) async -> Void) {
            hold.opened(id, previous: previous, isListed: { _ in true }, isReady: { _ in ready }, prepare: prepare)
        }
        let never: @MainActor (String) async -> Void = { _ in try? await Task.sleep(for: .seconds(60)) }
        let start = ContinuousClock.now
        open("b", from: "a", prepare: never)
        XCTAssertEqual(hold.heldId, "a")
        try await Task.sleep(for: .seconds(1))
        open("c", from: "b", prepare: never)
        XCTAssertEqual(hold.heldId, "a", "b was never on screen")
        while hold.heldId != nil, .now - start < .seconds(10) { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertNil(hold.heldId)
        XCTAssertLessThan(.now - start, .seconds(3), "the limit started again")

        // Prepared in time; a stale preparation releases nothing.
        open("d", from: "c", prepare: { _ in })
        open("e", from: "d", prepare: never)
        await Task.yield()
        XCTAssertEqual(hold.heldId, "c")
        // Back to the one on screen, or closed: at once.
        open("c", from: "e", prepare: never)
        XCTAssertNil(hold.heldId)
        // Back on the list (no pane on screen) while one is still held.
        open("d", from: "c", prepare: never)
        open("e", from: nil, prepare: never)
        XCTAssertNil(hold.heldId, "nothing was on screen")
        open("d", from: "c", prepare: never)
        open(nil, from: "d", prepare: never)
        XCTAssertNil(hold.heldId)
    }

    func testPlainTextAndOversizedBodiesNeverHoldThePane() {
        HTMLBodyHeightCacheStore.store(100, contentID: "other-\(UUID())", fontScale: 1, width: 640)
        XCTAssertTrue(knows(payload(id: "plain-\(UUID())", html: nil)))
        let oversized = String(repeating: "x", count: HTMLBodyRenderPolicy.maximumAutomaticBytes + 1)
        XCTAssertTrue(knows(payload(id: "big-\(UUID())", html: oversized)))
    }
}

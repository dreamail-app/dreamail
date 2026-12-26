import XCTest

/// The reading pane keeps the conversation on screen until the newest body of
/// the one just opened has its height (`PreparedDetailPane`).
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

    func testPlainTextAndOversizedBodiesNeverHoldThePane() {
        HTMLBodyHeightCacheStore.store(100, contentID: "other-\(UUID())", fontScale: 1, width: 640)
        XCTAssertTrue(knows(payload(id: "plain-\(UUID())", html: nil)))
        let oversized = String(repeating: "x", count: HTMLBodyRenderPolicy.maximumAutomaticBytes + 1)
        XCTAssertTrue(knows(payload(id: "big-\(UUID())", html: oversized)))
    }
}

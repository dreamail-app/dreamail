import XCTest

/// Issue #384: ceilings on Gmail responses and messages before they are
/// decoded or walked. Each limit is tested at its edge: at the limit still
/// works, one past it is refused.
final class GmailLimitsTests: XCTestCase {

    // MARK: - Fixtures

    private func message(_ payload: String) throws -> GMessage {
        try JSONDecoder().decode(
            GMessage.self, from: Data(#"{"id":"m1","threadId":"t1","payload":\#(payload)}"#.utf8))
    }

    /// A root part with `count - 1` leaf children: `count` parts in all.
    private func flatPayload(parts count: Int) -> String {
        #"{"mimeType":"multipart/mixed","parts":["#
            + Array(repeating: #"{"mimeType":"text/plain"}"#, count: count - 1).joined(separator: ",")
            + "]}"
    }

    /// A chain of `depth` parts, each the only child of the one above.
    private func nestedPayload(depth: Int) -> String {
        String(repeating: #"{"parts":["#, count: depth - 1) + "{}"
            + String(repeating: "]}", count: depth - 1)
    }

    private func headerPayload(totalBytes: Int) -> String {
        let name = "X-Test"
        let value = String(repeating: "a", count: totalBytes - name.utf8.count)
        return #"{"headers":[{"name":"\#(name)","value":"\#(value)"}]}"#
    }

    // MARK: - Response size

    func testResponseAtTheLimitFitsAndOnePastDoesNot() {
        XCTAssertTrue(GmailLimits.responseFits(bytes: GmailLimits.maxResponseBytes))
        XCTAssertFalse(GmailLimits.responseFits(bytes: GmailLimits.maxResponseBytes + 1))
    }

    /// Gmail's largest message (70 MB after encoding) as base64url must fit.
    func testLargestGmailRawMessageFits() {
        XCTAssertTrue(GmailLimits.responseFits(bytes: 70_000_000 * 4 / 3 + 4096))
    }

    // MARK: - Header block

    func testHeaderBlockAtTheLimitIsAccepted() throws {
        let m = try message(headerPayload(totalBytes: GmailLimits.maxHeaderBytes))
        XCTAssertNil(GmailLimits.violation(in: m))
    }

    func testHeaderBlockPastTheLimitIsRefused() throws {
        let m = try message(headerPayload(totalBytes: GmailLimits.maxHeaderBytes + 1))
        XCTAssertEqual(GmailLimits.violation(in: m), .headerBytes)
    }

    // MARK: - MIME parts

    func testPartCountAtTheLimitIsAccepted() throws {
        let m = try message(flatPayload(parts: GmailLimits.maxMimeParts))
        XCTAssertNil(GmailLimits.violation(in: m))
    }

    func testPartCountPastTheLimitIsRefused() throws {
        let m = try message(flatPayload(parts: GmailLimits.maxMimeParts + 1))
        XCTAssertEqual(GmailLimits.violation(in: m), .mimeParts)
    }

    // MARK: - Nesting depth

    func testNestingAtTheLimitIsAccepted() throws {
        let m = try message(nestedPayload(depth: GmailLimits.maxMimeDepth))
        XCTAssertNil(GmailLimits.violation(in: m))
    }

    func testNestingPastTheLimitIsRefused() throws {
        let m = try message(nestedPayload(depth: GmailLimits.maxMimeDepth + 1))
        XCTAssertEqual(GmailLimits.violation(in: m), .mimeDepth)
    }

    func testMessageWithoutPayloadIsAccepted() throws {
        let m = try JSONDecoder().decode(GMessage.self, from: Data(#"{"id":"m1","threadId":"t1"}"#.utf8))
        XCTAssertNil(GmailLimits.violation(in: m))
    }

    /// Foundation decodes no JSON nested deeper than 512 levels, so the walk
    /// above never sees such a message.
    func testNestingIsCountedOnTheRawJSON() {
        XCTAssertFalse(GmailLimits.nestsTooDeep(Data(
            #"{"messages":[{"payload":\#(nestedPayload(depth: GmailLimits.maxMimeDepth))}]}"#.utf8)))
        XCTAssertTrue(GmailLimits.nestsTooDeep(Data(#"{"payload":\#(nestedPayload(depth: 256))}"#.utf8)))
        let text = String(repeating: #"{[\""#, count: 300)
        XCTAssertFalse(GmailLimits.nestsTooDeep(Data(#"{"snippet":"\#(text)"}"#.utf8)), "text is not nesting")
        XCTAssertFalse(GmailLimits.nestsTooDeep(Data("<html>{}</html>".utf8)))
    }

    // MARK: - Over a limit: skipped, logged redacted, never fatal to the sync

    func testOverLimitIsAPerMessageSkip() {
        let error = GmailError.overLimit(.mimeParts)
        XCTAssertEqual(MessageFetchFailureKind.classify(error), .fatal)
        XCTAssertTrue(MessageFetchFailureKind.isPerMessagePermanent(error))
        XCTAssertEqual(DiagnosticLog.describe(error), "error=overLimit limit=mimeParts")
        XCTAssertEqual(error.errorDescription,
                       "This message is too large for DreaMail to read. Open it in Gmail.")
    }

    func testGetMessagesSkipsOnlyTheMessageOverTheLimit() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [LimitsStubProtocol.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let client = GmailClient(accountEmail: "ada@example.com",
                                 testSession: session, testAccessToken: "test-token")

        LimitsStubProtocol.body = Data(
            #"{"id":"m1","threadId":"t1","payload":\#(flatPayload(parts: GmailLimits.maxMimeParts + 1))}"#.utf8)
        let refused = try await client.getMessages(ids: ["m1"])
        XCTAssertEqual(refused.skippedIds, ["m1"])
        XCTAssertTrue(refused.messages.isEmpty)
        XCTAssertTrue(refused.retryExhaustedIds.isEmpty, "a skip must not pin the history id")

        LimitsStubProtocol.body = Data(
            #"{"id":"m1","threadId":"t1","payload":\#(flatPayload(parts: GmailLimits.maxMimeParts))}"#.utf8)
        let accepted = try await client.getMessages(ids: ["m1"])
        XCTAssertEqual(accepted.messages.map(\.id), ["m1"])
        XCTAssertTrue(accepted.skippedIds.isEmpty)

        LimitsStubProtocol.body = Data(
            #"{"id":"m1","threadId":"t1","payload":\#(nestedPayload(depth: 300))}"#.utf8)
        let deep = try await client.getMessages(ids: ["m1"])
        XCTAssertEqual(deep.skippedIds, ["m1"])
        XCTAssertTrue(deep.retryExhaustedIds.isEmpty, "too deep to decode is a skip too")
    }

    /// Every new message over a limit: Gmail delivered them, so the account
    /// works. They are skipped, and the history id moves on.
    func testEveryMessageOverTheLimitIsNotAnAccountFailure() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [LimitsStubProtocol.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let client = GmailClient(accountEmail: "ada@example.com",
                                 testSession: session, testAccessToken: "test-token")

        LimitsStubProtocol.body = Data(
            #"{"id":"m1","threadId":"t1","payload":\#(flatPayload(parts: GmailLimits.maxMimeParts + 1))}"#.utf8)
        let report = try await client.getMessages(ids: ["m1", "m2", "m3"])
        XCTAssertEqual(Set(report.skippedIds), ["m1", "m2", "m3"])
        XCTAssertTrue(report.retryExhaustedIds.isEmpty, "a skip must not pin the history id")

        // Every message refused by Gmail is still an account failure.
        LimitsStubProtocol.status = 400
        defer { LimitsStubProtocol.status = 200 }
        let refused = try await client.getMessages(ids: ["m1", "m2", "m3"])
        XCTAssertEqual(Set(refused.retryExhaustedIds), ["m1", "m2", "m3"])
        XCTAssertTrue(refused.skippedIds.isEmpty)
    }

    /// Skipped from the batch answer, not downloaded a second time alone
    /// (the stub's multipart body would not decode as one message).
    func testBatchPartOverTheLimitIsSkippedAtOnce() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [LimitsStubProtocol.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let client = GmailClient(accountEmail: "ada@example.com",
                                 testSession: session, testAccessToken: "test-token")

        let big = flatPayload(parts: GmailLimits.maxMimeParts + 1)
        let parts = ["m1", "m2"].enumerated().map { index, id in
            "--b\r\nContent-Type: application/http\r\nContent-ID: <response-item\(index)>\r\n\r\n"
                + "HTTP/1.1 200 OK\r\n\r\n" + #"{"id":"\#(id)","threadId":"t1","payload":\#(big)}"# + "\r\n"
        }
        LimitsStubProtocol.body = Data((parts.joined() + "--b--").utf8)
        LimitsStubProtocol.contentType = "multipart/mixed; boundary=b"
        defer { LimitsStubProtocol.contentType = "application/json" }
        let report = try await client.getMessages(ids: ["m1", "m2"])
        XCTAssertEqual(Set(report.skippedIds), ["m1", "m2"])
        XCTAssertTrue(report.overLimit)
        XCTAssertTrue(report.retryExhaustedIds.isEmpty)
    }

    func testGetThreadDropsOnlyTheMessageOverTheLimit() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [LimitsStubProtocol.self]
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }
        let client = GmailClient(accountEmail: "ada@example.com",
                                 testSession: session, testAccessToken: "test-token")

        LimitsStubProtocol.body = Data((#"{"id":"t1","messages":["#
            + #"{"id":"ok","threadId":"t1","payload":\#(flatPayload(parts: GmailLimits.maxMimeParts))},"#
            + #"{"id":"big","threadId":"t1","payload":\#(flatPayload(parts: GmailLimits.maxMimeParts + 1))}"#
            + "]}").utf8)
        let thread = try await client.getThread(id: "t1")
        XCTAssertEqual(thread.messages?.map(\.id), ["ok"])
    }
}

/// Answers every request with `status` and `body`.
final class LimitsStubProtocol: URLProtocol {
    nonisolated(unsafe) static var body = Data()
    nonisolated(unsafe) static var status = 200
    nonisolated(unsafe) static var contentType = "application/json"

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let response = HTTPURLResponse(url: request.url!, statusCode: Self.status,
                                       httpVersion: "HTTP/1.1", headerFields: ["Content-Type": Self.contentType])!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Self.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

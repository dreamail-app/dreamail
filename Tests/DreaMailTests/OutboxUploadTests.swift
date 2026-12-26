import XCTest

/// The Outbox flush: a draft Gmail refuses (400 "Invalid To header") used
/// to come back as a raw API error at every flush. It must not hold up the
/// other drafts, must stay in the Outbox, and the message names the draft.
@MainActor
final class OutboxUploadTests: XCTestCase {
    private struct Row: Equatable {
        var name: String
        var account = "a@example.com"
    }
    private let rejected = GmailError.http(400, "Invalid To header")

    private func run(_ rows: [String], failing: [String: Error]) async
        -> (report: OutboxUpload.Report<Row>, tried: [String]) {
        await run(rows.map { Row(name: $0) }, failing: failing)
    }

    private func run(_ rows: [Row], signedOut: Set<String> = [], failing: [String: Error]) async
        -> (report: OutboxUpload.Report<Row>, tried: [String]) {
        var tried: [String] = []
        let report = await OutboxUpload.run(
            rows,
            account: \.account,
            isSignedOut: signedOut.contains,
            needsReauthorization: { error in
                if case GmailError.noRefreshToken = error { return true }
                return false
            }
        ) { row in
            tried.append(row.name)
            if let error = failing[row.name] { throw error }
            return true
        }
        return (report, tried)
    }

    func testRejectedDraftDoesNotBlockTheOthers() async {
        let (report, tried) = await run(["a", "b", "c"], failing: ["a": rejected])
        XCTAssertEqual(tried, ["a", "b", "c"])
        XCTAssertEqual(report.uploaded, [Row(name: "b"), Row(name: "c")])
        XCTAssertEqual(report.rejected.map(\.row), [Row(name: "a")])
        XCTAssertFalse(report.wentOffline)
    }

    func testConnectivityFailureStopsTheRun() async {
        let (report, tried) = await run(["a", "b", "c"],
                                        failing: ["b": URLError(.notConnectedToInternet)])
        XCTAssertEqual(tried, ["a", "b"])
        XCTAssertEqual(report.uploaded, [Row(name: "a")])
        XCTAssertTrue(report.rejected.isEmpty)
        XCTAssertTrue(report.wentOffline)
    }

    /// One signed-out account used to stop every account's drafts.
    func testSignInToRenewHoldsBackOnlyThatAccount() async {
        let b = "b@example.com", c = "c@example.com"
        let rows = [Row(name: "a1"), Row(name: "b1", account: b), Row(name: "a2"),
                    Row(name: "c1", account: c), Row(name: "b2", account: b)]
        let (report, tried) = await run(rows, failing: [
            "a1": GmailError.noRefreshToken("a@example.com"), "c1": GmailError.noRefreshToken(c),
        ])
        XCTAssertEqual(tried, ["a1", "b1", "c1", "b2"], "a2 is not tried: it would fail as a1")
        XCTAssertEqual(report.uploaded.map(\.name), ["b1", "b2"])
        XCTAssertEqual(report.needingSignIn, ["a@example.com", c])
        XCTAssertTrue(report.rejected.isEmpty)
        XCTAssertFalse(report.wentOffline)
    }

    func testKnownSignedOutAccountIsNotTried() async {
        let rows = [Row(name: "a"), Row(name: "b", account: "b@example.com")]
        let (report, tried) = await run(rows, signedOut: ["a@example.com"], failing: [:])
        XCTAssertEqual(tried, ["b"])
        XCTAssertEqual(report.needingSignIn, ["a@example.com"])
    }

    func testSkippedRowIsNeitherUploadedNorRejected() async {
        let report = await OutboxUpload.run(["a", "b"].map { Row(name: $0) }, account: \.account,
                                            needsReauthorization: { _ in false }) { $0.name == "b" }
        XCTAssertEqual(report.uploaded, [Row(name: "b")])
        XCTAssertTrue(report.rejected.isEmpty)
    }

    func testCancelledRunStops() async {
        var count = 0
        let report = await OutboxUpload.run(["a", "b"].map { Row(name: $0) }, account: \.account,
                                            isCancelled: { count > 0 },
                                            needsReauthorization: { _ in false }) { _ in
            count += 1
            return true
        }
        XCTAssertEqual(report.uploaded, [Row(name: "a")])
    }

    // MARK: - Messages

    func testRejectionMessageNamesTheDraftNotTheAPIError() {
        let text = OutboxUpload.rejectionMessage(subject: "Budget 2027")
        XCTAssertTrue(text.contains("“Budget 2027”"))
        XCTAssertTrue(text.contains("Outbox"))
        XCTAssertFalse(text.contains("400"))
        XCTAssertFalse(text.contains("invalidArgument"))
        XCTAssertTrue(OutboxUpload.rejectionMessage(subject: " ").contains("(no subject)"))
        // Gmail's reason, when there is one, comes after the advice.
        let withReason = OutboxUpload.rejectionMessage(subject: "Hi", reason: "Message too large")
        XCTAssertTrue(withReason.hasSuffix("discard it. (Message too large)"), withReason)
        XCTAssertTrue(OutboxUpload.rejectionMessage(count: 3).contains("3 offline drafts"))
    }

    func testDraftNameIsClippedAndOnOneLine() {
        XCTAssertEqual(OutboxUpload.draftName(subject: "a\nb"), "“a b”")
        let long = OutboxUpload.draftName(subject: String(repeating: "x", count: 100))
        XCTAssertEqual(long.count, 42)
        XCTAssertTrue(long.hasSuffix("…”"))
    }
}

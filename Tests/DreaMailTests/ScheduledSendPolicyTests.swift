import XCTest

final class ScheduledSendPolicyTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    // MARK: Failed send

    func testNoNetworkStopsTheSweep() {
        XCTAssertEqual(
            ScheduledSendPolicy.action(afterSendFailure: URLError(.notConnectedToInternet),
                                       composeIsOpen: false, failingSince: nil, now: now),
            .stopSweep)
    }

    func testReauthKeepsTheRowWaitingForSignIn() {
        for error: Error in [OAuthError.invalidGrant, GmailError.noRefreshToken("a@x.com")] {
            XCTAssertEqual(
                ScheduledSendPolicy.action(afterSendFailure: error, composeIsOpen: false,
                                           failingSince: nil, now: now),
                .hold(.signIn))
        }
    }

    func testRateLimitAndServerErrorKeepTheRowForRetry() {
        for code in [429, 500, 503] {
            XCTAssertEqual(
                ScheduledSendPolicy.action(afterSendFailure: GmailError.http(code, ""),
                                           composeIsOpen: false, failingSince: nil, now: now),
                .hold(.retry), "\(code)")
        }
    }

    func testPermanentRejectionGoesBackToCompose() {
        XCTAssertEqual(
            ScheduledSendPolicy.action(afterSendFailure: GmailError.http(400, "Invalid To header"),
                                       composeIsOpen: false, failingSince: nil, now: now),
            .restoreToCompose)
    }

    /// The compose card holds one message. A second rejected row in the same
    /// sweep (or one that fails while the user is writing something else)
    /// must stay in the schedule instead of replacing the open card.
    func testPermanentRejectionNeverReplacesAnOpenComposeCard() {
        XCTAssertEqual(
            ScheduledSendPolicy.action(afterSendFailure: GmailError.http(400, ""),
                                       composeIsOpen: true, failingSince: nil, now: now),
            .hold(.rejected))
    }

    func testRetryableFailureIsHandedToTheUserAfterTheGiveUpWindow() {
        let justUnder = now.addingTimeInterval(-ScheduledSendPolicy.retryGiveUp + 1)
        let over = now.addingTimeInterval(-ScheduledSendPolicy.retryGiveUp)
        XCTAssertEqual(
            ScheduledSendPolicy.action(afterSendFailure: GmailError.http(503, ""),
                                       composeIsOpen: false, failingSince: justUnder, now: now),
            .hold(.retry))
        XCTAssertEqual(
            ScheduledSendPolicy.action(afterSendFailure: GmailError.http(503, ""),
                                       composeIsOpen: false, failingSince: over, now: now),
            .restoreToCompose)
        XCTAssertEqual(
            ScheduledSendPolicy.action(afterSendFailure: GmailError.http(503, ""),
                                       composeIsOpen: true, failingSince: over, now: now),
            .hold(.rejected))
        // A dead sign-in is the user's to fix; it never times out into compose.
        XCTAssertEqual(
            ScheduledSendPolicy.action(afterSendFailure: OAuthError.invalidGrant,
                                       composeIsOpen: false, failingSince: over, now: now),
            .hold(.signIn))
    }

    // MARK: Failed already-sent check

    /// A replay after an ambiguous failure must not go out while the
    /// "did Gmail already take it?" lookup itself cannot answer.
    func testUnansweredSentCheckBlocksTheResend() {
        XCTAssertEqual(
            ScheduledSendPolicy.action(afterSentCheckFailure: URLError(.timedOut),
                                       failingSince: nil, now: now),
            .stopSweep)
        XCTAssertEqual(
            ScheduledSendPolicy.action(afterSentCheckFailure: GmailError.http(429, ""),
                                       failingSince: nil, now: now),
            .hold(.retry))
        XCTAssertEqual(
            ScheduledSendPolicy.action(afterSentCheckFailure: GmailError.noRefreshToken("a@x.com"),
                                       failingSince: nil, now: now),
            .hold(.signIn))
    }

    /// A lookup Gmail rejects outright will never answer; the send proceeds
    /// (nil) so the row cannot be stuck forever behind it.
    func testRejectedSentCheckLetsTheSendProceed() {
        XCTAssertNil(
            ScheduledSendPolicy.action(afterSentCheckFailure: GmailError.http(400, ""),
                                       failingSince: nil, now: now))
        XCTAssertNil(
            ScheduledSendPolicy.action(
                afterSentCheckFailure: GmailError.http(503, ""),
                failingSince: now.addingTimeInterval(-ScheduledSendPolicy.retryGiveUp), now: now))
    }

    // MARK: Send pressed on a message tried before (DEC-307)

    func testOnlyAFailureThatMayHaveArrivedIsLookedUp() {
        for error: Error in [URLError(.timedOut), URLError(.networkConnectionLost),
                             GmailError.http(500, ""), GmailError.http(503, ""), GmailError.http(408, ""),
                             SMTPError.outcomeUnknown, SMTPError.protocolError] {
            XCTAssertTrue(ScheduledSendPolicy.mayHaveArrived(error), "\(error)")
        }
        for error: Error in [GmailError.http(400, ""), GmailError.http(429, ""),
                             GmailError.noRefreshToken("a@example.com"),
                             SMTPError.temporary(451, ""), SMTPError.rejected(550, ""), SMTPError.unreachable] {
            XCTAssertFalse(ScheduledSendPolicy.mayHaveArrived(error), "\(error)")
        }
    }

    func testAResendGoesOnlyWhenGmailSaysTheEarlierTryIsMissing() {
        let copy = GMessageList.Ref(id: "m1", threadId: "t1")
        func outcome(_ check: ScheduledSendPolicy.SentCheck, edited: Bool, smtp: Date? = nil) -> String {
            switch ScheduledSendPolicy.resend(after: check, edited: edited, lastSMTPAttempt: smtp, now: now) {
            case .send: return "send"
            case .alreadySent(let ref): return "already \(ref.id)"
            case .handBack: return "hand back"
            case .wait(let error): return error == nil ? "wait" : "wait: no answer"
            }
        }
        XCTAssertEqual(outcome(.sent(copy), edited: false), "already m1")
        // Neither sent as a second message nor dropped as "already sent".
        XCTAssertEqual(outcome(.sent(copy), edited: true), "hand back")
        for edited in [false, true] {
            XCTAssertEqual(outcome(.notSent, edited: edited), "send")
            XCTAssertEqual(outcome(.notSent, edited: edited, smtp: now.addingTimeInterval(-5)), "wait")
            XCTAssertEqual(outcome(.unknown(GmailError.http(400, "")), edited: edited), "wait: no answer")
        }
    }

    /// The wiring, read from the source: `MailStore` is app-only.
    func testEveryResendLooksUpTheEarlierTryFirst() throws {
        let store = try ForkIdentityTests.repoFile("Sources/DreaMail/App/MailStore+Compose.swift")
        func body(_ start: String, _ end: String) throws -> Substring {
            let from = try XCTUnwrap(store.range(of: start), start)
            return store[from.upperBound..<(try XCTUnwrap(store.range(of: end, range: from.upperBound..<store.endIndex))).lowerBound]
        }
        // Undo window, Send Now, and Send again after a failure all end here.
        let attempt = try body("private func attemptSend(", "private func finishAlreadySent(")
        XCTAssertLessThan(try XCTUnwrap(attempt.range(of: "ScheduledSendPolicy.resend(after: await sentCheck(attempt)")).lowerBound,
                          try XCTUnwrap(attempt.range(of: "try await deliver(p)")).lowerBound)
        XCTAssertTrue(attempt.contains("if ScheduledSendPolicy.mayHaveArrived(error) { p.attempt = ownAttempt(p) }"))
        XCTAssertTrue(try body("private func pendingSend(from s: ScheduledSend)", "private func armScheduledSendTimer")
            .contains("p.attempt = s.attempt ?? (s.sendAt <= Date() ? ownAttempt(p) : nil)"))
        // The sweep records the edited version before that one goes.
        let sweep = try body("func fireDueScheduledSends() async {", "func send(from accountId")
        XCTAssertLessThan(try XCTUnwrap(sweep.range(of: "ScheduledSend.forgetAttempt(db, id: rowId)")).lowerBound,
                          try XCTUnwrap(sweep.range(of: "try await deliver(p)")).lowerBound)
        let compose = try ForkIdentityTests.repoFile("Sources/DreaMail/UI/ComposeView.swift")
        XCTAssertTrue(compose.contains("pending.continueAttempt(of: restored,"))
    }

    func testHoldSkipsTheRestOfTheAccountExceptForARejectedMessage() {
        XCTAssertTrue(ScheduledSendPolicy.Hold.signIn.blocksAccount)
        XCTAssertTrue(ScheduledSendPolicy.Hold.retry.blocksAccount)
        XCTAssertFalse(ScheduledSendPolicy.Hold.rejected.blocksAccount)
    }

    // MARK: Timer

    func testHeldDueRowBacksOffInsteadOfTheOneSecondFloor() {
        let delay = ScheduledSendPolicy.timerDelay(
            rows: [(sendAt: now.addingTimeInterval(-30), held: true)],
            isOffline: false, now: now)
        XCTAssertEqual(delay, ScheduledSendPolicy.heldRetry)
    }

    func testDueRowThatIsNotHeldKeepsTheFloor() {
        let delay = ScheduledSendPolicy.timerDelay(
            rows: [(sendAt: now.addingTimeInterval(-30), held: true),
                   (sendAt: now, held: false)],
            isOffline: false, now: now)
        XCTAssertEqual(delay, OfflinePolicy.sendRetryFloor)
    }

    func testFutureRowIsNotDelayedByAHeldOne() {
        let delay = ScheduledSendPolicy.timerDelay(
            rows: [(sendAt: now.addingTimeInterval(-30), held: true),
                   (sendAt: now.addingTimeInterval(10), held: false)],
            isOffline: false, now: now)
        XCTAssertEqual(delay ?? 0, 10, accuracy: 0.001)
    }

    func testOfflineDueRowBacksOff() {
        let delay = ScheduledSendPolicy.timerDelay(
            rows: [(sendAt: now.addingTimeInterval(-30), held: false)],
            isOffline: true, now: now)
        XCTAssertEqual(delay, OfflinePolicy.offlineSendRetry)
    }

    func testNoRowsNoTimer() {
        XCTAssertNil(ScheduledSendPolicy.timerDelay(rows: [], isOffline: false, now: now))
    }

    // MARK: Hold bookkeeping

    func testHoldKeepsItsFirstFailureTime() {
        let first = now.addingTimeInterval(-120)
        let previous = ScheduledSendPolicy.HoldState(hold: .retry, since: first)
        XCTAssertEqual(
            ScheduledSendPolicy.HoldState.next(.retry, previous: previous, now: now).since, first)
        XCTAssertEqual(
            ScheduledSendPolicy.HoldState.next(.retry, previous: nil, now: now).since, now)
    }

    func testPruneDropsHoldsForRowsThatAreGone() {
        let state = ScheduledSendPolicy.HoldState(hold: .signIn, since: now)
        XCTAssertEqual(
            ScheduledSendPolicy.prune([1: state, 2: state], keeping: [2, 3]),
            [2: state])
    }

    // MARK: Scheduled list label

    func testStatusLabel() {
        let past = now.addingTimeInterval(-60)
        XCTAssertNil(ScheduledSendPolicy.waitingStatus(
            sendAt: now.addingTimeInterval(60), hold: nil, now: now))
        XCTAssertEqual(
            ScheduledSendPolicy.waitingStatus(sendAt: past, hold: nil, now: now)?.text,
            OfflinePolicy.waitingForConnectionLabel)
        XCTAssertEqual(
            ScheduledSendPolicy.waitingStatus(sendAt: past, hold: .signIn, now: now)?.text,
            "Waiting for sign-in")
        XCTAssertEqual(
            ScheduledSendPolicy.waitingStatus(sendAt: past, hold: .retry, now: now)?.text,
            "Gmail is busy — retrying")
        XCTAssertEqual(
            ScheduledSendPolicy.waitingStatus(sendAt: past, hold: .rejected, now: now)?.text,
            "Not sent — edit to fix")
    }
}

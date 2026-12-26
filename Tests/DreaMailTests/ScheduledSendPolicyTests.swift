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
            case .handBack(let reason): return "hand back: \(reason)"
            case .wait(let error): return error == nil ? "wait" : "wait: no answer"
            }
        }
        XCTAssertEqual(outcome(.sent(copy), edited: false), "already m1")
        // Neither sent as a second message nor dropped as "already sent".
        XCTAssertEqual(outcome(.sent(copy), edited: true), "hand back: sent")
        XCTAssertEqual(outcome(.unanswerable, edited: true), "hand back: unknown")
        XCTAssertEqual(outcome(.unanswerable, edited: false), "wait")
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
        XCTAssertLessThan(try XCTUnwrap(attempt.range(of: "let check = await sentCheck(attempt)")).lowerBound,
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
        // Taking the row forgets its hold, so it is read before.
        let now = try body("func sendScheduledNow(", "func discardScheduledSend(")
        XCTAssertLessThan(try XCTUnwrap(now.range(of: "let hold =")).lowerBound,
                          try XCTUnwrap(now.range(of: "takeScheduledSend(s)")).lowerBound)
        // Quitting knows every send: none is started outside `startSend`.
        XCTAssertEqual(store.components(separatedBy: "await self.performSend(").count - 1, 1)
        let app = try ForkIdentityTests.repoFile("Sources/DreaMail/App/MailStore.swift")
        XCTAssertLessThan(try XCTUnwrap(app.range(of: "await finishRunningSendsForQuit()")).lowerBound,
                          try XCTUnwrap(app.range(of: "await DatabaseLifecycle.shutDown(")).lowerBound)
    }

    /// The sweep: an edited row waits for an answer, and once there is none
    /// to come goes back to the user, never out by itself.
    func testAnEditedRowIsNeverSentOverItsEarlierVersion() {
        let copy = GMessageList.Ref(id: "m1", threadId: "t1")
        let failed = ScheduledSendPolicy.SentCheck.unknown(GmailError.http(503, ""))
        func rule(_ check: ScheduledSendPolicy.SentCheck, gaveUp: Bool = false) -> EarlierVersionError? {
            ScheduledSendPolicy.earlierVersion(after: check, edited: true, gaveUp: gaveUp)
        }
        XCTAssertEqual(rule(.sent(copy)), .sent)
        XCTAssertNil(rule(.notSent))
        XCTAssertNil(rule(failed))
        XCTAssertEqual(rule(failed, gaveUp: true), .unknown)
        XCTAssertEqual(rule(.unanswerable), .unknown)
        for check in [.sent(copy), failed, .unanswerable] as [ScheduledSendPolicy.SentCheck] {
            XCTAssertNil(ScheduledSendPolicy.earlierVersion(after: check, edited: false, gaveUp: true))
        }
    }

    /// An edited, encrypted row cannot go back to compose: Send Now after
    /// the warning is the user's choice, or it would wait forever.
    func testSendNowAfterTheWarningSendsAnEncryptedEditedRow() {
        XCTAssertTrue(ScheduledSendPolicy.sendsBothVersions(hold: .rejected, edited: true, reopensInCompose: false))
        // Not warned yet (also right after a relaunch), not edited, or compose can take it.
        XCTAssertFalse(ScheduledSendPolicy.sendsBothVersions(hold: nil, edited: true, reopensInCompose: false))
        XCTAssertFalse(ScheduledSendPolicy.sendsBothVersions(hold: .retry, edited: true, reopensInCompose: false))
        XCTAssertFalse(ScheduledSendPolicy.sendsBothVersions(hold: .rejected, edited: false, reopensInCompose: false))
        XCTAssertFalse(ScheduledSendPolicy.sendsBothVersions(hold: .rejected, edited: true, reopensInCompose: true))
    }

    func testAnyChangedFieldMakesAnotherMessage() {
        let file = MIMEBuilder.Attachment(filename: "a.txt", mimeType: "text/plain", data: Data("a".utf8))
        let sent = SendContent(accountId: "a@example.com", fromEmail: "a@example.com", to: "b@example.com",
                               cc: "", bcc: "", subject: "Hi", body: "Text", attachments: [file],
                               plainText: false, signed: false, encrypted: false)
        let same = sent
        XCTAssertEqual(same, sent)
        let edits: [(inout SendContent) -> Void] = [
            { $0.accountId = "c@example.com" }, { $0.fromEmail = "alias@example.com" },
            { $0.to = "d@example.com" }, { $0.cc = "d@example.com" }, { $0.bcc = "d@example.com" },
            { $0.subject = "Hi!" }, { $0.body = "Text." }, { $0.attachments = [] },
            { $0.attachments = [MIMEBuilder.Attachment(filename: "a.txt", mimeType: "text/plain", data: Data("b".utf8))] },
            { $0.plainText = true }, { $0.signed = true }, { $0.encrypted = true },
        ]
        for (index, edit) in edits.enumerated() {
            var changed = sent
            edit(&changed)
            XCTAssertNotEqual(changed, sent, "edit \(index)")
        }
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

import Foundation

/// What the due-sweep does with a scheduled send that did not go out.
/// Pure so the rules are unit-tested; `MailStore.fireDueScheduledSends`
/// owns the rows.
///
/// Two outcomes are unacceptable: a message sent twice and a message lost.
/// So a row leaves the schedule only when Gmail has the message, or when
/// the message is handed back to a compose card that is free to hold it.
enum ScheduledSendPolicy {
    /// Why a due row is still in the schedule.
    enum Hold: Equatable {
        /// The sending account must be reauthorized first.
        case signIn
        /// Rate limit / server error / unknown outcome: retried on a backoff.
        case retry
        /// Gmail rejected the message, but the compose card is occupied.
        /// Handed back as soon as it is free.
        case rejected
        /// A signed or encrypted message, and the account has no (or no longer has)
        /// Google's permission to send it over SMTP (DEC-104). Waits until
        /// the user allows it again.
        case sendPermission
        /// The address's own SMTP server refused its password (DEC-270).
        /// Waits, without trying the server again, until the user enters it
        /// again.
        case password
        /// An address's own SMTP server could not be reached (DEC-270):
        /// retried on the backoff, given up like `retry`. Only that
        /// address's messages wait; Gmail may be reachable.
        case unreachable(host: String)

        /// Whether later rows of the same account are skipped this sweep.
        /// A rejection is about one message; a missing permission for signed or encrypted mail
        /// only about the account's signed or encrypted messages, and a
        /// refused password only about that address's, not the others. The
        /// other two are about the account and would fail the same way for
        /// each of its rows.
        var blocksAccount: Bool { self == .signIn || self == .retry }
    }

    struct HoldState: Equatable {
        var hold: Hold
        /// First failure of the current streak (drives `retryGiveUp`).
        var since: Date

        static func next(_ hold: Hold, previous: HoldState?, now: Date) -> HoldState {
            HoldState(hold: hold, since: previous?.since ?? now)
        }
    }

    enum Action: Equatable {
        /// No network: keep every row and end the sweep.
        case stopSweep
        /// Keep the row and move on.
        case hold(Hold)
        /// Delete the row and reopen the message in compose with the error.
        case restoreToCompose
    }

    /// Backoff for the timer while a due row is held. The poll tick and the
    /// reconnect edge also sweep, so this is a ceiling, not the only retry.
    static let heldRetry: TimeInterval = 60
    /// How long a row may keep failing with a retryable error before it is
    /// handed to the user. Without this a 5xx Gmail returns for one specific
    /// message would leave it silently unsent forever.
    static let retryGiveUp: TimeInterval = 15 * 60

    /// `messages.send` threw.
    static func action(afterSendFailure error: Error, composeIsOpen: Bool,
                       failingSince: Date?, now: Date = Date()) -> Action {
        let handBack: Action = composeIsOpen ? .hold(.rejected) : .restoreToCompose
        if needsSendPermission(error) { return .hold(.sendPermission) }
        if SMTPError.unwrap(error) == .passwordRejected { return .hold(.password) }
        if let own = error as? OwnServerError, own.error == .unreachable {
            return gaveUp(failingSince: failingSince, now: now) ? handBack : .hold(.unreachable(host: own.host))
        }
        switch RemoteFailureKind.classify(error) {
        case .offline: return .stopSweep
        case .reauth: return .hold(.signIn)
        case .permanent: return handBack
        case .retryable:
            return gaveUp(failingSince: failingSince, now: now) ? handBack : .hold(.retry)
        }
    }

    /// The "did Gmail already take this Message-ID?" lookup threw. Sending
    /// anyway is how an ambiguous failure becomes a duplicate, so the row
    /// waits until the lookup can answer. `nil` means go ahead and send:
    /// Gmail rejected the lookup itself (it will never answer), or it has
    /// been failing for the whole give-up window.
    static func action(afterSentCheckFailure error: Error,
                       failingSince: Date?, now: Date = Date()) -> Action? {
        switch RemoteFailureKind.classify(error) {
        case .offline: return .stopSweep
        case .reauth: return .hold(.signIn)
        case .permanent: return nil
        case .retryable:
            return gaveUp(failingSince: failingSince, now: now) ? nil : .hold(.retry)
        }
    }

    /// Gmail's answer about an earlier try.
    enum SentCheck {
        case sent(GMessageList.Ref)
        case notSent
        /// The lookup itself failed; whether Gmail has the message is unknown.
        case unknown(Error)
        /// The account it was tried from was removed: nobody can answer.
        case unanswerable
    }

    /// Whether a failed send may have reached Gmail all the same: a
    /// timeout, a 5xx, an answer that could not be read.
    static func mayHaveArrived(_ error: Error) -> Bool {
        if let smtp = SMTPError.unwrap(error) { return smtp == .outcomeUnknown || smtp == .protocolError }
        if case GmailError.http(let code, _) = error { return code == 408 || code >= 500 }
        let kind = RemoteFailureKind.classify(error)
        return kind == .offline || kind == .retryable
    }

    enum Resend {
        case send
        case alreadySent(GMessageList.Ref)
        /// The version before the user's edit arrived, or may have: the
        /// edited one goes back to compose, neither lost nor sent unasked.
        case handBack(EarlierVersionError)
        /// No answer yet (the error), or too early after an SMTP try (nil):
        /// it waits in Scheduled, whose sweep looks again.
        case wait(Error?)
    }

    /// Send pressed on a message tried before.
    static func resend(after check: SentCheck, edited: Bool, lastSMTPAttempt: Date?,
                       now: Date = Date()) -> Resend {
        if let earlier = earlierVersion(after: check, edited: edited, gaveUp: false) { return .handBack(earlier) }
        switch check {
        case .sent(let copy): return .alreadySent(copy)
        case .notSent: return waitsForSentCopy(lastSMTPAttempt: lastSMTPAttempt, now: now) ? .wait(nil) : .send
        case .unknown(let error): return .wait(error)
        case .unanswerable: return .wait(nil)
        }
    }

    /// Why an edited message must not go without the user's word; nil when
    /// it may. `gaveUp`: the sweep stopped waiting for an answer.
    static func earlierVersion(after check: SentCheck, edited: Bool, gaveUp: Bool) -> EarlierVersionError? {
        guard edited else { return nil }
        switch check {
        case .sent: return .sent
        case .notSent: return nil
        case .unknown: return gaveUp ? .unknown : nil
        case .unanswerable: return .unknown
        }
    }

    /// Send Now on an edited row the sweep already held for its earlier
    /// version, and which cannot go back to compose (encrypted): the user
    /// was told and wants both, so nothing is looked up again.
    static func sendsBothVersions(hold: Hold?, edited: Bool) -> Bool {
        hold == .rejected && edited
    }

    /// How long after an SMTP attempt a Sent check that finds nothing is
    /// not trusted: Gmail files a message sent over SMTP in Sent by itself,
    /// a little after accepting it.
    static let sentCopyGrace: TimeInterval = 60

    /// The Sent check found nothing, but the message went to SMTP less than
    /// `sentCopyGrace` ago and its outcome may be "taken": wait and look
    /// again rather than send it twice.
    static func waitsForSentCopy(lastSMTPAttempt: Date?, now: Date = Date()) -> Bool {
        guard let lastSMTPAttempt else { return false }
        return now.timeIntervalSince(lastSMTPAttempt) < sentCopyGrace
    }

    /// The permission to send signed or encrypted mail is missing or was refused by the server.
    static func needsSendPermission(_ error: Error) -> Bool {
        error as? SMTPSendPermissionError == .notGranted
            || error as? SMTPError == .authenticationFailed
    }

    private static func gaveUp(failingSince: Date?, now: Date) -> Bool {
        guard let failingSince else { return false }
        return now.timeIntervalSince(failingSince) >= retryGiveUp
    }

    /// Delay before the scheduled-send timer fires again; nil with no rows.
    ///
    /// A due row that is held (or due while offline) is waiting on something
    /// other than the clock, so it must not re-arm the timer at the 1s floor
    /// — that is a full MIME build and a Gmail call every second. Rows that
    /// are not held keep their exact time.
    static func timerDelay(rows: [(sendAt: Date, held: Bool)], isOffline: Bool,
                           now: Date = Date()) -> TimeInterval? {
        rows.map { row -> TimeInterval in
            let remaining = row.sendAt.timeIntervalSince(now)
            if remaining > OfflinePolicy.sendRetryFloor { return remaining }
            if row.held { return heldRetry }
            return isOffline ? OfflinePolicy.offlineSendRetry : OfflinePolicy.sendRetryFloor
        }.min()
    }

    /// Holds for rows that still exist.
    static func prune(_ holds: [Int64: HoldState], keeping ids: [Int64]) -> [Int64: HoldState] {
        let live = Set(ids)
        return holds.filter { live.contains($0.key) }
    }

    /// Scheduled-list status for a row whose time has passed; nil while the
    /// row is still waiting on the clock. `editable`: false for an encrypted
    /// row, which cannot go back to compose.
    static func waitingStatus(sendAt: Date, hold: Hold?, editable: Bool = true,
                              now: Date = Date()) -> (text: String, systemImage: String)? {
        guard OfflinePolicy.isWaitingForConnection(sendAt: sendAt, now: now) else { return nil }
        switch hold {
        case nil:
            return (OfflinePolicy.waitingForConnectionLabel, "wifi.slash")
        case .signIn:
            return ("Waiting for sign-in", "person.crop.circle.badge.exclamationmark")
        case .retry:
            return ("Gmail is busy — retrying", "arrow.clockwise")
        case .rejected:
            return (editable ? "Not sent — edit to fix" : "Not sent — send now or discard", "exclamationmark.triangle")
        case .sendPermission:
            return ("Waiting for permission to send signed or encrypted mail", "lock.trianglebadge.exclamationmark")
        case .password:
            return ("Waiting for the address’s SMTP password", "key")
        case .unreachable(let host):
            return ("\(host) can’t be reached — retrying", "arrow.clockwise")
        }
    }
}

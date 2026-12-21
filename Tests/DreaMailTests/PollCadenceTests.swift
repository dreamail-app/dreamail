import XCTest

final class PollCadenceTests: XCTestCase {
    func testFrontmostAppPollsAtTheActiveInterval() {
        XCTAssertEqual(PollCadence.interval(appActive: true, lowPowerMode: false),
                       PollCadence.active)
    }

    func testBackgroundedAppBacksOff() {
        XCTAssertEqual(PollCadence.interval(appActive: false, lowPowerMode: false),
                       PollCadence.background)
        XCTAssertGreaterThan(PollCadence.background, PollCadence.active)
    }

    func testLowPowerModeWinsOverFocus() {
        XCTAssertEqual(PollCadence.interval(appActive: true, lowPowerMode: true),
                       PollCadence.lowPower)
        XCTAssertEqual(PollCadence.interval(appActive: false, lowPowerMode: true),
                       PollCadence.lowPower)
    }

    /// The backoff exists to save wake-ups, not to strand mail. Notifications
    /// only arrive on a poll, so the backgrounded interval has to stay within
    /// a few minutes — this is the guardrail on tuning it later.
    func testBackgroundBackoffStaysWithinNotificationTolerance() {
        XCTAssertLessThanOrEqual(PollCadence.background, 300)
        XCTAssertLessThanOrEqual(PollCadence.lowPower, 600)
    }

    // MARK: - TimerTolerance

    func testToleranceIsTenPercentUnderCap() {
        XCTAssertEqual(TimerTolerance.forInterval(60, cap: TimerTolerance.pollCap), 6)
        XCTAssertEqual(TimerTolerance.forInterval(180, cap: TimerTolerance.pollCap), 18)
    }

    func testToleranceIsCapped() {
        XCTAssertEqual(TimerTolerance.forInterval(300, cap: TimerTolerance.pollCap), 30)
        XCTAssertEqual(TimerTolerance.forInterval(3_600, cap: TimerTolerance.updateCheckCap), 300)
        // A scheduled send an hour out still fires within a second.
        XCTAssertEqual(TimerTolerance.forInterval(3_600, cap: TimerTolerance.scheduledSendCap), 1)
    }

    func testToleranceNonPositiveInputsAreZero() {
        XCTAssertEqual(TimerTolerance.forInterval(0, cap: 1), 0)
        XCTAssertEqual(TimerTolerance.forInterval(-5, cap: 1), 0)
        XCTAssertEqual(TimerTolerance.forInterval(10, cap: 0), 0)
    }

    // MARK: - Check for new mail (DEC-297)

    private let now = Date(timeIntervalSince1970: 1_000_000)
    private func ago(_ seconds: TimeInterval) -> Date { now.addingTimeInterval(-seconds) }
    private func allows(_ mode: MailCheckFrequency, lastAttempt: Date?,
                        appActive: Bool = true, lowPower: Bool = false) -> Bool {
        PollCadence.shouldAutoSync(mode, lastAttempt: lastAttempt, now: now,
                                   appActive: appActive, lowPowerMode: lowPower)
    }

    /// Automatically leaves today's rules to the callers: every tick syncs.
    func testAutomaticallyKeepsTodaysCadence() {
        for last in [nil, ago(0), ago(10), ago(3_600)] {
            XCTAssertTrue(allows(.automatic, lastAttempt: last))
            XCTAssertTrue(allows(.automatic, lastAttempt: last, appActive: false, lowPower: true))
        }
    }

    func testEveryNMinutesSkipsBeforeAndSyncsAfter() {
        for (mode, minutes) in [(MailCheckFrequency.every5, 5.0), (.every15, 15), (.every30, 30)] {
            let interval = minutes * 60
            XCTAssertTrue(allows(mode, lastAttempt: nil), "\(mode)")
            XCTAssertFalse(allows(mode, lastAttempt: ago(60)), "\(mode)")
            XCTAssertFalse(allows(mode, lastAttempt: ago(interval - PollCadence.dueSlack - 1)), "\(mode)")
            XCTAssertTrue(allows(mode, lastAttempt: ago(interval)), "\(mode)")
            XCTAssertTrue(allows(mode, lastAttempt: ago(interval + 60)), "\(mode)")
        }
    }

    /// The tick due at N minutes still syncs although the last pass ended a
    /// few seconds after the previous tick.
    func testTheDueTickIsNotPushedOneTickLater() {
        XCTAssertTrue(allows(.every5, lastAttempt: ago(300 - 5)))
    }

    /// Never faster than today: each choice's floor is at least today's
    /// interval, Low Power included.
    func testNeverFasterThanToday() {
        for mode in [MailCheckFrequency.every5, .every15, .every30] {
            for (active, low) in [(true, false), (false, false), (true, true), (false, true)] {
                let today = PollCadence.interval(appActive: active, lowPowerMode: low)
                XCTAssertFalse(allows(mode, lastAttempt: ago(today - PollCadence.dueSlack - 1),
                                      appActive: active, lowPower: low), "\(mode) \(active) \(low)")
            }
        }
        // Low Power's 300 s is the floor of the shortest choice.
        XCTAssertFalse(allows(.every5, lastAttempt: ago(200), lowPower: true))
    }

    func testManuallyNeverAutoSyncs() {
        for last in [nil, ago(0), ago(86_400)] {
            XCTAssertFalse(allows(.manual, lastAttempt: last))
            XCTAssertFalse(allows(.manual, lastAttempt: last, appActive: false, lowPower: true))
        }
    }

    func testUnknownStoredValueMeansAutomatically() {
        XCTAssertEqual(MailCheckFrequency.from(raw: nil), .automatic)
        XCTAssertEqual(MailCheckFrequency.from(raw: ""), .automatic)
        XCTAssertEqual(MailCheckFrequency.from(raw: "every2"), .automatic)
        for mode in MailCheckFrequency.allCases {
            XCTAssertEqual(MailCheckFrequency.from(raw: mode.rawValue), mode)
        }
    }

    func testTheChoiceTravelsInSettingsBackup() {
        XCTAssertEqual(SettingsBackup.preferences[MailCheckFrequency.storageKey], .string(maxLength: 200))
    }
}

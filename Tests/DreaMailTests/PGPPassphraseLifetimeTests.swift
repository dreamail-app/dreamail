import AppKit
import XCTest

/// "Remember passphrase" (DEC-251): a typed passphrase stays in memory for
/// the lifetime chosen when it was typed, counted from then (a use does not
/// extend it), 8 hours unless the user picks another; "Until DreaMail quits"
/// has no time limit. A lock or sleep clears it only with "Forget when the
/// Mac locks or sleeps" on.
final class PGPPassphraseLifetimeTests: XCTestCase {

    private final class Clock: @unchecked Sendable {
        private let lock = NSLock()
        private var seconds: TimeInterval = 1_800_000_000
        var now: Date { lock.withLock { Date(timeIntervalSince1970: seconds) } }
        func advance(_ by: TimeInterval) { lock.withLock { seconds += by } }
    }

    /// Wipes waiting to run, by delay.
    private final class Later: @unchecked Sendable {
        private let lock = NSLock()
        private var queued: [(TimeInterval, @Sendable () -> Void)] = []
        var delays: [TimeInterval] { lock.withLock { queued.map(\.0) } }
        func add(_ delay: TimeInterval, _ work: @escaping @Sendable () -> Void) {
            lock.withLock { queued.append((delay, work)) }
        }
        func runAll() {
            let all = lock.withLock { () -> [(TimeInterval, @Sendable () -> Void)] in
                defer { queued = [] }
                return queued
            }
            for (_, work) in all { work() }
        }
    }

    private final class Choice: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: PGPPassphraseLifetime
        init(_ value: PGPPassphraseLifetime) { stored = value }
        var value: PGPPassphraseLifetime {
            get { lock.withLock { stored } }
            set { lock.withLock { stored = newValue } }
        }
    }

    private let typedAt = Date(timeIntervalSince1970: 1_800_000_000)

    func testExpiryCountsFromWhenThePassphraseWasTyped() {
        let limits: [(PGPPassphraseLifetime, TimeInterval)] = [
            (.fiveMinutes, 5 * 60), (.oneHour, 3_600), (.fourHours, 4 * 3_600),
            (.eightHours, 8 * 3_600), (.oneDay, 24 * 3_600),
        ]
        for (lifetime, limit) in limits {
            XCTAssertFalse(lifetime.isExpired(enteredAt: typedAt, now: typedAt), "\(lifetime)")
            XCTAssertFalse(lifetime.isExpired(enteredAt: typedAt, now: typedAt + limit - 1), "\(lifetime)")
            XCTAssertTrue(lifetime.isExpired(enteredAt: typedAt, now: typedAt + limit), "\(lifetime)")
            XCTAssertTrue(lifetime.isExpired(enteredAt: typedAt, now: typedAt - 1), "clock set back: \(lifetime)")
        }
        // 24 hours is a real cap: asked again a day on, DreaMail open or not.
        XCTAssertTrue(PGPPassphraseLifetime.oneDay.isExpired(enteredAt: typedAt, now: typedAt + 86_400))
        let untilQuit = PGPPassphraseLifetime.untilQuit
        XCTAssertFalse(untilQuit.isExpired(enteredAt: typedAt, now: typedAt + 365 * 86_400))
        XCTAssertFalse(untilQuit.isExpired(enteredAt: typedAt, now: typedAt - 60))
        XCTAssertNil(untilQuit.seconds)
    }

    func testTheChoicesAndTheirDefault() {
        XCTAssertEqual(PGPPassphraseLifetime.allCases.map(\.title),
                       ["5 minutes", "1 hour", "4 hours", "8 hours", "24 hours", "Until DreaMail quits"])
        XCTAssertEqual(PGPPassphraseLifetime.defaultLifetime, .eightHours)
        XCTAssertEqual(PGPPassphraseLifetime.resolved(storedRaw: nil), .eightHours)
        XCTAssertEqual(PGPPassphraseLifetime.resolved(storedRaw: "forever"), .eightHours, "another build's value")
        XCTAssertEqual(PGPPassphraseLifetime.resolved(storedRaw: "untilQuit"), .untilQuit)
        XCTAssertEqual(PGPPassphraseLifetime.eightHours.note, "Kept in memory for up to 8 hours; never saved.")
        XCTAssertEqual(PGPPassphraseLifetime.untilQuit.note, "Kept in memory until DreaMail quits; never saved.")
    }

    // MARK: - The reading passphrase

    func testTheReadingPassphraseExpiresAndIsWipedOnTime() {
        let clock = Clock(), later = Later()
        let passphrases = PGPPassphrases(now: { clock.now }, lifetime: { .fourHours },
                                         after: { later.add($0, $1) })
        passphrases.set(Data("pw".utf8), accountId: "a@example.com")
        XCTAssertEqual(later.delays, [4 * 3_600 + 1])
        clock.advance(4 * 3_600 - 1)
        XCTAssertEqual(passphrases.passphrase(accountId: "a@example.com"), Data("pw".utf8))
        clock.advance(2)
        later.runAll()
        XCTAssertNil(passphrases.passphrase(accountId: "a@example.com"))
    }

    /// The center drops what that account decrypted (`PGPCenter.passphraseExpired`).
    func testAnExpiredReadingPassphraseNamesItsAccount() {
        let clock = Clock(), later = Later()
        let expired = Expired()
        let passphrases = PGPPassphrases(now: { clock.now }, lifetime: { .fiveMinutes },
                                         after: { later.add($0, $1) })
        passphrases.onExpire = { expired.add($0) }
        passphrases.set(Data("pw".utf8), accountId: "a@example.com")
        passphrases.set(Data("pw".utf8), accountId: "b@example.com")
        passphrases.forget(accountId: "b@example.com")
        clock.advance(5 * 60 + 1)
        later.runAll()
        XCTAssertEqual(expired.ids, ["a@example.com"], "a forgotten one is not reported as expired")
    }

    private final class Expired: @unchecked Sendable {
        private let lock = NSLock()
        private var all: [String] = []
        var ids: [String] { lock.withLock { all } }
        func add(_ id: String) { lock.withLock { all.append(id) } }
    }

    func testUntilQuitSchedulesNoWipe() {
        let clock = Clock(), later = Later()
        let passphrases = PGPPassphrases(now: { clock.now }, lifetime: { .untilQuit },
                                         after: { later.add($0, $1) })
        passphrases.set(Data("pw".utf8), accountId: "a@example.com")
        XCTAssertEqual(later.delays, [])
        clock.advance(30 * 86_400)
        XCTAssertEqual(passphrases.passphrase(accountId: "a@example.com"), Data("pw".utf8))
    }

    /// A choice made later (a settings import) does not stretch or cut a
    /// passphrase already typed: its timer was set for its own lifetime.
    func testEachPassphraseKeepsTheLifetimeItWasTypedWith() {
        let clock = Clock(), choice = Choice(.fiveMinutes)
        let reading = PGPPassphrases(now: { clock.now }, lifetime: { choice.value }, after: { _, _ in })
        let signing = PGPSigningPassphrases(now: { clock.now }, lifetime: { choice.value }, after: { _, _ in })
        let owner = PGPSecretKeyOwner(accountId: "a@example.com", key: FakeOpenPGPEngine.alice.key)
        reading.set(Data("pw".utf8), accountId: "a@example.com")
        signing.set(Data("pw".utf8), for: owner)
        choice.value = .untilQuit
        clock.advance(5 * 60)
        XCTAssertNil(reading.passphrase(accountId: "a@example.com"))
        XCTAssertNil(signing.take(owner))
    }

    // MARK: - Lock and sleep

    /// Off (the default): a lock or sleep keeps what is remembered, as
    /// GnuPG does. On: each of them clears it, as before DEC-251.
    func testLockAndSleepClearOnlyWithTheSwitchOn() throws {
        let lockAndSleep: Set<Notification.Name> = [
            NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
            NSWorkspace.sessionDidResignActiveNotification, Notification.Name("com.apple.screenIsLocked"),
        ]
        XCTAssertEqual(PGPForgetOnLock.events, lockAndSleep)
        for event in lockAndSleep {
            XCTAssertTrue(PGPForgetOnLock.clears(event, switchOn: true), event.rawValue)
            XCTAssertFalse(PGPForgetOnLock.clears(event, switchOn: false), event.rawValue)
        }
        XCTAssertFalse(PGPForgetOnLock.clears(NSWorkspace.didWakeNotification, switchOn: true))
        let suite = "PGPForgetOnLock-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        XCTAssertFalse(PGPForgetOnLock.isOn(defaults), "off by default")
        defaults.set(true, forKey: PGPForgetOnLock.storageKey)
        XCTAssertTrue(PGPForgetOnLock.isOn(defaults))
    }

    func testOnlyTheChoicesTravelInASettingsFile() {
        // SettingsBackup names the key as a literal; this keeps the two in step.
        XCTAssertEqual(SettingsBackup.preferences[PGPPassphraseLifetime.storageKey], .string(maxLength: 200))
        // An imported file that changes it says so in the confirmation.
        XCTAssertEqual(SettingsBackup.notable[PGPPassphraseLifetime.storageKey], "how long passphrases are remembered")
        XCTAssertEqual(SettingsBackup.preferences[PGPForgetOnLock.storageKey], .bool)
        XCTAssertEqual(SettingsBackup.notable[PGPForgetOnLock.storageKey],
                       "forgetting passphrases when the Mac locks or sleeps")
    }
}

import AppKit
import GRDB

/// A snooze coming due, as in Gmail web (DEC-292): the conversation goes
/// back to the top of the Inbox, unread. Its messages keep their dates; the
/// row sorts and shows at the wake (`MailThread.wokeAt`) until newer mail
/// passes it. Pure so the round trip is tested against the database.
enum SnoozeWake {
    /// Local side: out of the snooze, into the Inbox, unread, at `now`.
    static func apply(_ t: inout MailThread, at now: Date) {
        ThreadUndo.unsnooze(&t)
        t.isUnread = true
        t.wokeAt = now
        t.lastDate = max(t.lastDate, now)
    }

    /// Gmail side: INBOX on the conversation, UNREAD on its newest message
    /// (the whole conversation when none is known).
    static func remote(newestMessageId: String?) -> RemoteThreadChange {
        guard let id = newestMessageId else { return .modify(add: ["INBOX", "UNREAD"]) }
        return .sequence([.modify(add: ["INBOX"]), .modifyMessages(ids: [id], add: ["UNREAD"])])
    }

    /// Back from a snooze with no mail from others since: nothing in it is
    /// new, so a sign-in code in it is not copied as one that just arrived.
    static func isWokenOnly(_ t: MailThread) -> Bool {
        guard let woke = t.wokeAt else { return false }
        return (t.lastInboundDate ?? .distantPast) <= woke
    }

    /// Gmail id of the conversation's newest message, drafts and trashed
    /// messages left out.
    static func newestMessageId(_ db: Database, threadId: String) throws -> String? {
        try String.fetchOne(db, sql: """
            SELECT gmailId FROM message WHERE threadId = ?
            AND (' ' || labelIds || ' ') NOT LIKE '% DRAFT %'
            AND (' ' || labelIds || ' ') NOT LIKE '% TRASH %'
            ORDER BY date DESC LIMIT 1
            """, arguments: [threadId])
    }
}

/// The wake sweep's clock: a one-shot timer at the earliest due snooze and
/// a sweep on system wake (a timer does not count the time asleep). The
/// poll tick stays as a backstop. Same pattern as the scheduled sends.
@MainActor
final class SnoozeWakeTimer {
    /// Retry for a snooze already due when armed: the sweep that just ran
    /// could not wake it (a refused write), so not once a second.
    static let overdueRetry: TimeInterval = 60

    private(set) var fireDate: Date?
    private var timer: Timer?
    private var observer: NSObjectProtocol?
    private let center: NotificationCenter
    private let fire: @MainActor () -> Void

    init(center: NotificationCenter = NSWorkspace.shared.notificationCenter,
         fire: @escaping @MainActor () -> Void) {
        self.center = center
        self.fire = fire
        observer = center.addObserver(forName: NSWorkspace.didWakeNotification,
                                      object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.fire() }
        }
    }

    /// Seconds until `next` is due; nil with no snooze.
    static func delay(until next: Date?, now: Date = Date()) -> TimeInterval? {
        guard let next else { return nil }
        let remaining = next.timeIntervalSince(now)
        return remaining > 0 ? max(remaining, 1) : overdueRetry
    }

    /// Arms for `next` (a snooze just set, or the earliest one after a
    /// sweep), unless an arming still ahead fires sooner: an early fire only
    /// sweeps again and arms anew, so a snooze removed or set while a sweep
    /// read the database never costs a wake. Nil with none ahead stops.
    func arm(_ next: Date?, now: Date = Date()) {
        let delay = Self.delay(until: next, now: now)
        if let fireDate, fireDate > now,
           delay.map({ fireDate <= now.addingTimeInterval($0) }) ?? true { return }
        timer?.invalidate()
        timer = nil
        fireDate = nil
        guard let delay else { return }
        fireDate = now.addingTimeInterval(delay)
        let timer = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.fireDate = nil
                self.fire()
            }
        }
        // Tight: the user chose this time (see `TimerTolerance`).
        timer.tolerance = TimerTolerance.forInterval(delay, cap: TimerTolerance.scheduledSendCap)
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        fireDate = nil
        if let observer { center.removeObserver(observer) }
        observer = nil
    }
}

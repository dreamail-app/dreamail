import AppKit
import GRDB

/// A snooze coming due, as in Gmail web (DEC-292): the conversation goes
/// back to the top of the Inbox, unread. Its messages keep their dates; the
/// row sorts and shows at the wake (`MailThread.wokeAt`) until newer mail
/// passes it. Pure so the round trip is tested against the database.
enum SnoozeWake {
    /// Local side: out of the snooze, into the Inbox and unread, placed at
    /// the snooze's own time even when this Mac wakes it later (asleep or
    /// closed then), as Gmail does. `markUnread` is false when no message
    /// can carry the UNREAD (see `remote`). A muted conversation comes back
    /// too, and its mute ends, as with "Move to inbox"
    /// (`ConversationAction.apply`): the snooze the user set is not lost.
    static func apply(_ t: inout MailThread, now: Date, markUnread: Bool = true) {
        let woke = min(t.snoozeUntil ?? now, now)
        ThreadUndo.unsnooze(&t)
        t.mutedAt = nil
        if markUnread { t.isUnread = true }
        t.wokeAt = woke
        t.lastDate = max(t.lastDate, woke)
    }

    /// Gmail side: INBOX on the conversation, UNREAD on its newest message.
    /// With no such message known, INBOX only: a thread-wide UNREAD would
    /// reach its drafts and trashed messages.
    static func remote(newestMessageId: String?) -> RemoteThreadChange {
        guard let id = newestMessageId else { return .modify(add: ["INBOX"]) }
        return .sequence([.modify(add: ["INBOX"]), .modifyMessages(ids: [id], add: ["UNREAD"])])
    }

    /// A blocked sender's conversation coming due goes to Spam instead, as
    /// `MailStore.applyBlocklist` would move it once in the Inbox: one Gmail
    /// change, never an Inbox moment in between.
    static let blockedRemote = RemoteThreadChange.modify(add: ["SPAM"], remove: ["INBOX"])

    static func applyBlocked(_ t: inout MailThread) {
        t.snoozeUntil = nil
        t.applyLabelMutation(add: ["SPAM"], remove: ["INBOX"])
    }

    /// The newest message's date as far as the row tells. `lastDate`,
    /// except while the row sorts at its wake: then the newest inbound
    /// date, which is the newest message's unless that one is the user's
    /// own (then nothing matches it, `distantPast`).
    static func newestMessageDate(_ t: MailThread) -> Date {
        guard let woke = t.wokeAt, woke == t.lastDate else { return t.lastDate }
        return t.lastInboundDate ?? .distantPast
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

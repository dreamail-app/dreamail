import CoreGraphics
import Foundation

/// Settings ▸ General ▸ "Notification style" (DEC-218): macOS notifications
/// or a pill that grows out of the notch of the built-in display (the
/// default, DEC-285). Gmail has nothing like it; the owner asked for it. Without any
/// display to show it on the notch style falls back to macOS notifications.
enum NotificationStyle: String, CaseIterable, Identifiable {
    case system, notch

    static let storageKey = "notificationStyle"
    static let defaultStyle = NotificationStyle.notch

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: "macOS notifications"
        case .notch: "Notch"
        }
    }

    static func current(_ defaults: UserDefaults = .standard) -> NotificationStyle {
        NotificationStyle(rawValue: defaults.string(forKey: storageKey) ?? "") ?? defaultStyle
    }
}

/// "Show on" under the notch style (DEC-235): the built-in display (the
/// Mac's own screen), the main display (the one with the menu bar; the
/// default), or every display. A display without a notch gets the pill
/// dropping from the top centre, below the menu bar. The values stored
/// before keep their meaning; none stored, or an unknown one, is Main.
enum NotchDisplays: String, CaseIterable, Identifiable {
    case builtIn, main, all

    static let storageKey = "notchDisplays"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .builtIn: "Built-in display"
        case .main: "Main display"
        case .all: "All displays"
        }
    }

    static func current(_ defaults: UserDefaults = .standard) -> NotchDisplays {
        NotchDisplays(rawValue: defaults.string(forKey: storageKey) ?? "") ?? .main
    }

    /// The ids of the displays that get a pill. Built-in gets none without a
    /// built-in screen (lid closed, a desktop Mac): new mail then uses macOS
    /// notifications, and Settings says why.
    static func choose(_ mode: NotchDisplays,
                       from screens: [(id: Int, isBuiltIn: Bool, isMain: Bool)]) -> [Int] {
        switch mode {
        case .all: screens.map(\.id)
        case .builtIn: screens.filter(\.isBuiltIn).map(\.id)
        case .main: (screens.first(where: \.isMain) ?? screens.first).map { [$0.id] } ?? []
        }
    }
}

/// "Keep on screen" under the notch style (DEC-301): how long a new mail's
/// pill stays. Other pills keep their own times.
enum NotchPillDuration: String, CaseIterable, Identifiable {
    case short, normal, long, untilClosed

    static let storageKey = "notchPillDuration"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .short: "4 seconds"
        case .normal: "6 seconds"
        case .long: "12 seconds"
        case .untilClosed: "Until I close it"
        }
    }

    /// Nil: no time limit.
    var seconds: TimeInterval? {
        switch self {
        case .short: 4
        case .normal: 6
        case .long: 12
        case .untilClosed: nil
        }
    }

    static func current(_ defaults: UserDefaults = .standard) -> NotchPillDuration {
        NotchPillDuration(rawValue: defaults.string(forKey: storageKey) ?? "") ?? .normal
    }
}

/// One pill in the notch: a new mail, or a message waiting out Undo send.
/// In memory only, never stored.
struct NotchPill: Equatable, Identifiable {
    enum Kind: Equatable {
        /// New mail, or a Chat message (`opensOnly`): the queue treats them alike.
        case mail
        /// In the undo-send window; Undo runs the toast's own undo (`undoId`).
        case sending(undoId: UUID)
        case sent
    }

    /// The notification identifier for mail (`NotificationContent`), so
    /// the actions and the withdrawals work as for a notification;
    /// `send:<Message-ID>` for a send.
    var id: String
    var kind: Kind = .mail
    var accountId = ""
    /// The receiving account as the app names it (`AccountLabelColor.title`).
    var accountTitle = ""
    var threadId = ""
    var title: String
    var detail = ""
    var code: String? = nil
    /// When the queue takes the code off the pill; set on its way in.
    var codeUntil: Date? = nil
    /// The message the pill shows, which its Reply answers.
    var messageId: String? = nil
    /// Already on the clipboard (DEC-222): the pill says "Code copied".
    var codeCopied = false
    var canReply = false
    /// "Send test notification" (DEC-228): no mail behind it, so every
    /// action only closes it.
    var isSample = false
    /// No mail behind it, a Chat message (DEC-348): a click opens it, with no mail actions.
    var opensOnly = false

    /// Goes once its conversation is no longer new mail.
    var isNewMail: Bool { kind == .mail && !isSample && !opensOnly }

    /// What the user is looking at: a later message of a conversation is a
    /// new pill to them, under the same `id`.
    var identity: String { "\(id)|\(messageId ?? "")" }

    /// `messageId` as a reply carries it (`NotificationActions.shownMessage`).
    var messageKey: String? {
        messageId.map { NotificationContent.hashed($0, salt: NotificationContent.identifierSalt) }
    }

    /// A code stays as long as the menu bar offers it, also in the preview.
    mutating func expireCode(now: Date) {
        guard let code, let codeUntil, now >= codeUntil else { return }
        detail = detail.replacingOccurrences(of: code, with: "••••")
        self.code = nil
        self.codeUntil = nil
        codeCopied = false
    }

    /// Sender and subject are shown, so the avatar is the sender's; for mail
    /// Reply is offered exactly then (DEC-014). For Chat the detail is the
    /// space's name, there only with the sender.
    var showsSender: Bool { canReply || opensOnly && !detail.isEmpty }

    /// What a new mail's pill says. Each account's privacy setting applies
    /// as for a notification (DEC-014, DEC-056): a generic account shows
    /// "New mail" and the account only, no sender, subject or preview, and
    /// no Reply. A code is shown in both (owner's choice, DEC-217).
    static func mail(_ item: NotificationContent.MailItem, preview: String, detailed: Bool,
                     accountTitle: String,
                     salt: String = NotificationContent.identifierSalt) -> NotchPill {
        let id = NotificationContent.threadIdentifiers(
            accountId: item.accountId, threadId: item.threadId, salt: salt)[0]
        guard detailed else {
            return NotchPill(id: id, accountId: item.accountId, accountTitle: accountTitle,
                             threadId: item.threadId, title: "New mail", code: item.code,
                             messageId: item.messageId,
                             codeCopied: item.codeCopied)
        }
        let subject = item.subject.isEmpty ? "(no subject)" : item.subject
        let lines = preview.trimmingCharacters(in: .whitespacesAndNewlines)
        return NotchPill(id: id, accountId: item.accountId, accountTitle: accountTitle,
                         threadId: item.threadId, title: LinkHoverLabel.displayAddress(item.sender),
                         detail: lines.isEmpty ? subject : subject + "\n" + lines,
                         code: item.code, messageId: item.messageId, codeCopied: item.codeCopied,
                         canReply: true)
    }

    /// A Chat notification as a pill: the same words.
    static func chat(_ request: NotificationContent.Request, item: NotificationContent.ChatItem,
                     accountTitle: String) -> NotchPill {
        NotchPill(id: request.id, accountId: item.accountId, accountTitle: accountTitle,
                  title: request.title, detail: request.body, messageId: item.message, opensOnly: true)
    }

    /// The invented mail of "Send test notification" (DEC-228).
    static let sampleItem = NotificationContent.MailItem(
        accountId: "", threadId: "", sender: "Alex Rivera", subject: "Lunch on Friday?")
    static let samplePreview = "Are you free at 12:30? I booked a table for two."

    /// The sample as `accountId` would show it, with its privacy setting.
    static func sample(accountId: String, accountTitle: String, detailed: Bool) -> NotchPill {
        var item = sampleItem
        item.accountId = accountId
        var pill = mail(item, preview: samplePreview, detailed: detailed, accountTitle: accountTitle)
        pill.id = "sample"
        pill.isSample = true
        return pill
    }

    static func sending(messageId: String, undoId: UUID) -> NotchPill {
        NotchPill(id: "send:\(messageId)", kind: .sending(undoId: undoId), title: "Sending…")
    }

    /// What VoiceOver reads for the pill.
    var accessibilityLabel: String {
        var parts = [title]
        if !accountTitle.isEmpty { parts.append(accountTitle) }
        if !detail.isEmpty { parts.append(detail.replacingOccurrences(of: "\n", with: ", ")) }
        if let code { parts.append("code \(code.map(String.init).joined(separator: " "))") }
        if codeCopied { parts.append(NotificationContent.codeCopiedText) }
        return parts.joined(separator: ", ")
    }
}

/// The pills waiting for the notch, one shown at a time (no stacked
/// windows): each mail for `mailDuration`, held while the pointer is over it
/// or a reply is being typed, then the next one. Pure, so timing is tested.
struct NotchQueue: Equatable {
    /// "Sent" only confirms; it goes sooner.
    static let sentFor: TimeInterval = 2.5
    /// A "Sending…" pill waits for its outcome; this is only a fallback in
    /// case the send never reports back (the undo window is far shorter).
    static let sendingFor: TimeInterval = 60

    /// Set by `apply`. Until closed, the pills behind wait ("+N"), oldest first;
    /// closing takes them too (`close`).
    private(set) var mailDuration = NotchPillDuration.normal
    private(set) var current: NotchPill?
    private(set) var waiting: [NotchPill] = []
    /// Mail the user moved past with the arrows (DEC-306), nearest last.
    private(set) var passed: [NotchPill] = []
    /// When the current pill tucks back; nil while it waits for an update
    /// (a send in its undo window) or to be closed.
    private(set) var deadline: Date?
    private(set) var held = false
    /// The reply being typed in the current pill. Goes with the pill: text
    /// written for one conversation never moves to the next one.
    private(set) var replyDraft = ""
    /// Drafts of pills another one went in front of, by `identity`.
    private var drafts: [String: String] = [:]
    /// The newest code that found the pill on screen in use and has not been
    /// shown yet, by `identity`.
    private var heldCode: String?
    /// When the pill before the current one left the screen (`distantPast`
    /// when none did); an update in place keeps it.
    private(set) var shownAt: Date?

    var isEmpty: Bool { current == nil }

    /// The current pill is a mail that only the user closes.
    var holdsMailUntilClosed: Bool { current?.kind == .mail && deadline == nil }

    /// Whether a click on pill `id`'s buttons may act now: only the pill on
    /// screen, and only `armDelay` (the double-click interval) after the pill
    /// before it left. It ignores the rest of a click or double click meant
    /// for that one:
    /// its Delete can sit where the previous pill's button was (owner's
    /// report on 0.12.0: a click after Copy code trashed the next mail).
    /// The second click of a double click (`clickCount` > 1) never acts:
    /// the first one already did. `now`: when the user clicked.
    func accepts(_ id: String, clickCount: Int = 1, now: Date, armDelay: TimeInterval) -> Bool {
        guard clickCount <= 1, current?.id == id, let shownAt else { return false }
        return now.timeIntervalSince(shownAt) >= armDelay
    }
    /// The other pills, for the "+N" count.
    var moreCount: Int { passed.count + waiting.count }

    var canGoBack: Bool { !passed.isEmpty }
    /// Not onto a send: it has no arrows to come back.
    var canGoForward: Bool { waiting.first?.kind == .mail }

    /// "1 of 3" between the arrows.
    var positionText: String { "\(passed.count + 1) of \(moreCount + 1)" }

    /// The arrows: the mail left stays in the queue, with its draft.
    mutating func browse(forward: Bool, now: Date) {
        guard let shown = current, shown.kind == .mail, forward ? canGoForward : canGoBack else { return }
        if !replyDraft.isEmpty { drafts[shown.identity] = replyDraft }
        if forward {
            passed.append(shown)
            show(waiting.removeFirst(), now: now)
        } else {
            waiting.insert(shown, at: 0)
            show(passed.removeLast(), now: now)
        }
    }

    /// New mail, newest first as it is posted: the codes go in from the
    /// oldest, so the newest one ends up on screen.
    mutating func push(_ pills: [NotchPill], now: Date) {
        for pill in pills.reversed() where pill.code != nil { push(pill, now: now) }
        for pill in pills where pill.code == nil { push(pill, now: now) }
    }

    /// A pill with an id already queued replaces it in place, but a later
    /// message never takes the place of one with a reply being written: it
    /// waits next. `front`: shown now, the current one goes back to the head
    /// of the line (a send; the test sample is always shown now). A mail with
    /// a sign-in code too (DEC-304), but behind a send or a pill in use
    /// (pointer, reply) it waits next.
    mutating func push(_ pill: NotchPill, now: Date, front: Bool = false) {
        var pill = pill
        if pill.code != nil, pill.codeUntil == nil {
            pill.codeUntil = now.addingTimeInterval(MenuBarContent.codeWindow)
        }
        if let shown = current, shown.id == pill.id {
            // A busy Chat conversation never keeps the others waiting for
            // good: its later message takes its turn behind them.
            if pill.opensOnly, !waiting.isEmpty {
                waiting.removeAll { $0.id == pill.id }
                return waiting.append(pill)
            }
            if replyDraft.isEmpty || shown.messageId == pill.messageId {
                current = pill
                deadline = deadline(for: pill, now: now)
            } else {
                waiting.removeAll { $0.id == pill.id && drafts[$0.identity] == nil }
                waitNext(pill)
            }
            return
        }
        // A queued pill with a draft is replaced only by its own message.
        let replaces = { [drafts] (old: NotchPill) in
            old.id == pill.id && (old.identity == pill.identity || drafts[old.identity] == nil)
        }
        // A later message of a mail moved past is new again.
        passed.removeAll(where: replaces)
        if let i = waiting.firstIndex(where: replaces) {
            guard pill.isSample || pill.code != nil else { return waiting[i] = pill }
            waiting.remove(at: i)
        }
        guard let shown = current else { return show(pill, now: now) }
        guard front || pill.isSample || pill.code != nil else { return waiting.append(pill) }
        if pill.code != nil, shown.kind != .mail || held || !replyDraft.isEmpty {
            return waitNext(pill)
        }
        // Comes back with its pill.
        if !replyDraft.isEmpty { drafts[shown.identity] = replyDraft }
        waiting.insert(shown, at: 0)
        show(pill, now: now)
    }

    private mutating func waitNext(_ pill: NotchPill) {
        waiting.insert(pill, at: 0)
        if pill.code != nil { heldCode = pill.identity }
    }

    private func isHeldCode(_ pill: NotchPill) -> Bool {
        pill.code != nil && pill.identity == heldCode
    }

    /// The pill on screen is no longer in use: the code that waited for it
    /// comes up. True when it changed.
    mutating func showHeldCode(now: Date) -> Bool {
        guard !held, replyDraft.isEmpty, let shown = current, shown.kind == .mail,
              let i = waiting.firstIndex(where: isHeldCode) else { return false }
        let code = waiting.remove(at: i)
        waiting.insert(shown, at: 0)
        show(code, now: now)
        return true
    }

    /// Off screen, not removed, while the user presents (DEC-236).
    private(set) var quiet = false

    /// The test sample always shows.
    var hidesWhilePresenting: Bool { current?.kind == .mail && current?.isSample == false }

    mutating func setPresenting(_ on: Bool, now: Date) {
        let next = on && hidesWhilePresenting
        guard next != quiet else { return }
        quiet = next
        // Back in view: its full time, it was not seen meanwhile.
        if !next { restart(now: now) }
    }

    func hasStaleCode(now: Date) -> Bool {
        (passed + waiting + [current].compactMap { $0 }).contains { $0.codeUntil.map { now >= $0 } == true }
    }

    mutating func expireCodes(now: Date) {
        current?.expireCode(now: now)
        for i in waiting.indices { waiting[i].expireCode(now: now) }
        for i in passed.indices { passed[i].expireCode(now: now) }
    }

    /// The settings, also on a pill already up (DEC-301): a new time starts
    /// now, and without the notch style the mail pills go (#665: none stays
    /// for good). True when the queue changed.
    @discardableResult
    mutating func apply(_ duration: NotchPillDuration, style: NotificationStyle, now: Date) -> Bool {
        if style != .notch, current?.kind == .mail || (passed + waiting).contains(where: { $0.kind == .mail }) {
            remove(now: now) { $0.kind == .mail }
            return true
        }
        guard duration != mailDuration else { return false }
        mailDuration = duration
        if current?.kind == .mail { restart(now: now) }
        return true
    }

    /// The current pill's full time again: it was off screen.
    mutating func restart(now: Date) {
        if let current { deadline = deadline(for: current, now: now) }
    }

    /// Pointer over the pill or a reply being typed. Letting go restarts the
    /// full time, so the pill never vanishes under the pointer's last move.
    mutating func hold(_ on: Bool, now: Date) {
        guard on != held else { return }
        held = on
        if !on, let current { deadline = deadline(for: current, now: now) }
    }

    /// A pill just came up: the pointer may still be there, or it may bring
    /// its draft back. No field has the focus yet.
    mutating func holdOnShow(hovering: Bool, now: Date) {
        hold(shouldHold(hovering: hovering, typing: false), now: now)
    }

    /// Whether the current pill must stay: pointer, typing or a draft.
    func shouldHold(hovering: Bool, typing: Bool) -> Bool {
        hovering || typing || !replyDraft.isEmpty
    }

    /// What still holds the pill, checked against reality: a display counts
    /// as hovered only while the pointer is in its panel's frame, and typing
    /// only while a panel is the key window. A missed "mouse exited" or focus
    /// change would otherwise hold the pill for good. The frame is widened by
    /// a point: at the screen's top edge the pointer's y equals the frame's
    /// maxY, which `contains` excludes.
    static func realHold(hovered: Set<Int>, typing: Bool, pointer: CGPoint, panelFrames: [Int: CGRect],
                         hasKeyPanel: Bool) -> (hovered: Set<Int>, typing: Bool) {
        (hovered.filter { panelFrames[$0]?.insetBy(dx: -1, dy: -1).contains(pointer) == true }, typing && hasKeyPanel)
    }

    /// The current pill's time is up. Read-only, so a holder can ask
    /// without publishing a change (`tick` is a mutation even when idle).
    func isDue(now: Date) -> Bool {
        guard current != nil, !held, !quiet, let deadline else { return false }
        return now >= deadline
    }

    /// Moves on when the current pill's time is up. True when it changed.
    @discardableResult
    mutating func tick(now: Date) -> Bool {
        guard isDue(now: now) else { return false }
        // The mail moved past was seen: it goes with the last one.
        if waiting.isEmpty, current?.kind == .mail { passed.removeAll { drafts[$0.identity] == nil } }
        advance(now: now)
        return true
    }

    /// Closes the current pill (an action done).
    mutating func dismiss(now: Date) {
        guard current != nil else { return }
        advance(now: now)
    }

    /// The user closes the pill (X or Esc). With "Until I close it" the mail
    /// waiting behind goes too (DEC-303), except a code not shown yet and a
    /// reply half written (a send, then a code, went in front of it). The
    /// test sample closes only itself.
    mutating func close(now: Date) {
        if holdsMailUntilClosed, current?.isSample == false {
            waiting = waiting.filter { $0.kind != .mail || drafts[$0.identity] != nil || isHeldCode($0) }
            passed.removeAll { drafts[$0.identity] == nil }
        }
        dismiss(now: now)
    }

    /// Drops every pill that matches: a withdrawal (DEC-019), or mail read
    /// or deleted elsewhere.
    mutating func remove(now: Date, where match: (NotchPill) -> Bool) {
        for pill in passed + waiting where match(pill) { drafts[pill.identity] = nil }
        passed.removeAll(where: match)
        waiting.removeAll(where: match)
        if let current, match(current) { advance(now: now) }
    }

    /// Takes mail pills off because newer alerts or the settings call for it,
    /// but never one with a reply being written.
    mutating func removeMail(now: Date, where match: (NotchPill) -> Bool) {
        var writing = Set(drafts.keys)
        if !replyDraft.isEmpty, let current { writing.insert(current.identity) }
        remove(now: now) { $0.kind == .mail && !$0.isSample && !writing.contains($0.identity) && match($0) }
    }

    private mutating func advance(now: Date) {
        held = false
        replyDraft = ""
        guard !waiting.isEmpty else {
            if let last = passed.popLast() { return show(last, now: now) }
            current = nil
            deadline = nil
            // The notch emptied now: a pill arriving within `armDelay`
            // could still catch the rest of a click meant for this one.
            shownAt = now
            return
        }
        show(waiting.remove(at: waiting.firstIndex(where: isHeldCode) ?? 0), now: now)
    }

    /// The reply field's text; typing holds the pill like the pointer does.
    mutating func setReply(_ text: String) {
        guard current?.canReply == true else { return }
        replyDraft = text
    }

    private mutating func show(_ pill: NotchPill, now: Date) {
        if pill.identity == heldCode { heldCode = nil }
        if current?.id != pill.id || current?.messageId != pill.messageId {
            replyDraft = drafts.removeValue(forKey: pill.identity) ?? ""
            // Armed from when the previous pill left: now when it is
            // replaced, else when the notch emptied (never: at once).
            if current != nil { shownAt = now } else if shownAt == nil { shownAt = .distantPast }
        }
        current = pill
        deadline = deadline(for: pill, now: now)
    }

    private func deadline(for pill: NotchPill, now: Date) -> Date? {
        switch pill.kind {
        case .mail: mailDuration.seconds.map { now.addingTimeInterval($0) }
        case .sending: now.addingTimeInterval(Self.sendingFor)
        case .sent: now.addingTimeInterval(Self.sentFor)
        }
    }
}

/// Where the pill goes on the notched display. Pure: the app passes in the
/// screen's numbers (`NSScreen`), a UI test a simulated notch.
enum NotchGeometry {
    /// The notch of a screen, in screen coordinates; nil without one.
    /// `safeTop` is `NSScreen.safeAreaInsets.top`, the areas
    /// `auxiliaryTopLeftArea` and `auxiliaryTopRightArea`.
    static func notch(screenFrame: CGRect, safeTop: CGFloat,
                      leftArea: CGRect?, rightArea: CGRect?) -> CGRect? {
        guard safeTop > 0 else { return nil }
        let top = screenFrame.maxY - safeTop
        if let leftArea, let rightArea, rightArea.minX > leftArea.maxX {
            return CGRect(x: leftArea.maxX, y: top, width: rightArea.minX - leftArea.maxX,
                          height: safeTop)
        }
        // shortcut: no side areas reported; assumes a centred 200 pt notch.
        return CGRect(x: screenFrame.midX - 100, y: top, width: 200, height: safeTop)
    }

    /// A notch for UI tests on a screen without one: 200 × 32 pt, centred.
    static func simulatedNotch(screenFrame: CGRect) -> CGRect {
        CGRect(x: screenFrame.midX - 100, y: screenFrame.maxY - 32, width: 200, height: 32)
    }

    /// The pill's window: centred under the notch, its top at `top` (the top
    /// of the screen; below the menu bar without a notch), at least as wide
    /// as the notch plus its shoulders, inside the screen.
    static func pillFrame(notch: CGRect, screenFrame: CGRect, size: CGSize,
                          top: CGFloat? = nil) -> CGRect {
        let width = min(max(size.width, notch.width + 80), screenFrame.width)
        let x = min(max(notch.midX - width / 2, screenFrame.minX), screenFrame.maxX - width)
        return CGRect(x: x, y: (top ?? screenFrame.maxY) - size.height, width: width, height: size.height)
    }
}

/// The undo-send pill (DEC-218, owner's addition): shown only with the
/// notch style on a display with a pill while DreaMail is not the active app;
/// in front, the window's own toast is the only one.
enum NotchSend {
    static func showsPill(style: NotificationStyle, hasDisplay: Bool, appActive: Bool) -> Bool {
        style == .notch && hasDisplay && !appActive
    }

    /// The pill's Undo: runs the undo of the send window still open, the
    /// one the toast runs, only when it is the pill's own (a later send
    /// replaced it otherwise). True when it ran.
    @discardableResult
    static func undo(pillUndoId: UUID, window: (id: UUID, run: () -> Void)?) -> Bool {
        guard let window, window.id == pillUndoId else { return false }
        window.run()
        return true
    }
}

/// While the user presents, new mail skips the pill and goes to macOS
/// notifications, which apply the user's own rules (DEC-236). Focus and
/// screen sharing are not readable here: see DEC-236.
enum NotchQuiet {
    /// An on-screen window as the window server lists it, without its name.
    struct Window {
        var pid: pid_t
        var layer: Int
        var bounds: CGRect
    }

    /// The app whose window above the normal level covers a whole display:
    /// the frontmost one, or `last`, so a slideshow stays one when another
    /// app takes the focus.
    /// shortcut: any such window counts as a slideshow, so an app with a
    /// permanent full-screen overlay that was frontmost once keeps the notch
    /// quiet until the overlay goes; telling them apart needs window names
    /// (Screen Recording).
    static func slideshow(displays: [CGRect], windows: [Window],
                          frontmostPid: pid_t?, last: pid_t?) -> pid_t? {
        windows.first { window in
            window.layer > 0 && (window.pid == frontmostPid || window.pid == last)
                && displays.contains { window.bounds.contains($0) }
        }?.pid
    }

    /// Presenting: a display is mirrored, or a window covers a whole display
    /// above the normal level and belongs to a `slideshow` app
    /// or sits at the captured-display shield level. A full-screen app in its
    /// own Space stays at the normal level: macOS still shows banners there.
    /// `frontmostPid` is nil when DreaMail itself is in front.
    static func presenting(mirrored: Bool, displays: [CGRect], windows: [Window],
                           frontmostPid: pid_t?, last: pid_t? = nil, shieldLayer: Int) -> Bool {
        mirrored
            || slideshow(displays: displays, windows: windows,
                         frontmostPid: frontmostPid, last: last) != nil
            || windows.contains { window in
                window.layer >= shieldLayer && displays.contains { window.bounds.contains($0) }
            }
    }
}

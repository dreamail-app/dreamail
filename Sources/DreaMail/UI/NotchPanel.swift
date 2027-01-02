import AppKit
import SwiftUI

/// The notch presentation of new mail (DEC-218): one borderless,
/// non-activating panel per chosen display (`NotchDisplays`), above the menu
/// bar, all showing `NotchQueue`'s current pill. It takes no focus from the
/// user's app unless the reply field is clicked.
@MainActor @Observable
final class NotchCenter {
    static let shared = NotchCenter()

    private(set) var queue = NotchQueue()
    /// The reply field, kept in the queue so it goes with its pill.
    var replyText: String {
        get { queue.replyDraft }
        set {
            queue.setReply(newValue)
            updateHold()
        }
    }
    @ObservationIgnored weak var store: MailStore?
    /// Pill top inset per display id: the notch's height, small without one.
    private(set) var insets: [Int: CGFloat] = [:]
    @ObservationIgnored private var panels: [Int: NotchPanel] = [:]
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var hideTask: Task<Void, Never>?
    @ObservationIgnored private var shownId: String?
    private init() {
        Notifier.onWithdraw = { [weak self] match in
            self?.remove { match($0.id) }
        }
        // Both live as long as the app. A settings import posts the first too.
        _ = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.settingsChanged() }
        }
        _ = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.screensChanged() }
        }
    }

    /// Posted for every default, so it redraws only for what a pill depends on.
    private func settingsChanged() {
        guard !queue.isEmpty else { return }
        var next = queue
        let changed = next.apply(.current(), style: .current(), now: Date())
        if changed { queue = next }
        // "Show on" too.
        if changed || (!queue.quiet && Set(Self.targets().map(\.id)) != Set(insets.keys)) { refresh() }
    }

    private func screensChanged() {
        guard !queue.isEmpty else { return }
        // Back on a display: not expired while nobody could see it.
        if shownId == nil { queue.restart(now: Date()) }
        refresh()
    }

    // MARK: Screen

    /// A display that gets a pill. `top` is where the pill's top edge goes:
    /// the screen's top at a notch, below the menu bar without one.
    struct Target {
        var id: Int
        var screenFrame: CGRect
        var notch: CGRect
        var top: CGFloat
        var inset: CGFloat
    }

    /// The displays that get a pill now, per "Show on". UI tests simulate a
    /// notched built-in display on the main screen
    /// (`DREAMAIL_UI_TEST_NOTCH_SCREEN=1`) and an external one without a
    /// notch in its lower left corner (`DREAMAIL_UI_TEST_EXTRA_DISPLAY=1`).
    static func targets() -> [Target] {
        let env = ProcessInfo.processInfo.environment
        var all: [(isBuiltIn: Bool, isMain: Bool, target: Target)] = []
        if env["DREAMAIL_UI_TEST"] == "1", env["DREAMAIL_UI_TEST_NOTCH_SCREEN"] == "1",
           UITestIdentity.isUITestBundle(Bundle.main.bundleIdentifier),
           let main = NSScreen.main {
            let notch = NotchGeometry.simulatedNotch(screenFrame: main.frame)
            all.append((true, true, Target(id: 1, screenFrame: main.frame, notch: notch,
                                           top: main.frame.maxY, inset: notch.height)))
            if env["DREAMAIL_UI_TEST_EXTRA_DISPLAY"] == "1" {
                let frame = CGRect(x: main.frame.minX, y: main.frame.minY, width: 700, height: 400)
                all.append((false, false, plain(id: 2, frame: frame, visibleTop: frame.maxY - 24)))
            }
        } else {
            for screen in NSScreen.screens {
                let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
                guard let number else { continue }
                let display = number.uint32Value
                let notch = NotchGeometry.notch(
                    screenFrame: screen.frame, safeTop: screen.safeAreaInsets.top,
                    leftArea: screen.auxiliaryTopLeftArea, rightArea: screen.auxiliaryTopRightArea)
                let target = notch.map {
                    Target(id: Int(display), screenFrame: screen.frame, notch: $0,
                           top: screen.frame.maxY, inset: $0.height)
                } ?? plain(id: Int(display), frame: screen.frame, visibleTop: screen.visibleFrame.maxY)
                all.append((CGDisplayIsBuiltin(display) != 0, CGDisplayIsMain(display) != 0, target))
            }
        }
        let ids = NotchDisplays.choose(NotchDisplays.current(),
                                       from: all.map { ($0.target.id, $0.isBuiltIn, $0.isMain) })
        return all.map(\.target).filter { ids.contains($0.id) }
    }

    /// A display without a notch: the pill drops from the top centre.
    private static func plain(id: Int, frame: CGRect, visibleTop: CGFloat) -> Target {
        Target(id: id, screenFrame: frame,
               notch: CGRect(x: frame.midX, y: visibleTop, width: 0, height: 0),
               top: visibleTop, inset: 4)
    }

    /// Whether new mail goes to the notch now: the style is on, a display
    /// is attached, the user is not presenting, and macOS lets DreaMail show
    /// alerts with previews (not "Never", DEC-285). Focus is not readable without a provisioning profile (DEC-236):
    /// the notch shows during Focus.
    static func takesNewMail() async -> Bool {
        guard NotificationStyle.current() == .notch, !targets().isEmpty, !presenting() else { return false }
        return await Notifier.alertsShowContent()
    }

    /// The last slideshow app seen (`NotchQuiet.slideshow`).
    private static var slideshowPid: pid_t?

    /// Read per new mail or Chat sound, and every few seconds while a pill
    /// waits to be closed. Only owner PID, layer and bounds:
    /// window names need Screen Recording and are not read.
    static func presenting() -> Bool {
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        var count: UInt32 = 0
        guard CGGetActiveDisplayList(UInt32(ids.count), &ids, &count) == .success else { return false }
        let displays = ids.prefix(Int(count))
        let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                              kCGNullWindowID) as? [[String: Any]] ?? []
        let windows = info.compactMap { entry -> NotchQuiet.Window? in
            guard let pid = entry[kCGWindowOwnerPID as String] as? pid_t,
                  let layer = entry[kCGWindowLayer as String] as? Int,
                  let raw = entry[kCGWindowBounds as String] as? NSDictionary,
                  let bounds = CGRect(dictionaryRepresentation: raw as CFDictionary) else { return nil }
            return NotchQuiet.Window(pid: pid, layer: layer, bounds: bounds)
        }
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let frontmost = front == ProcessInfo.processInfo.processIdentifier ? nil : front
        let bounds = displays.map { CGDisplayBounds($0) }
        let last = slideshowPid
        slideshowPid = NotchQuiet.slideshow(displays: bounds, windows: windows,
                                            frontmostPid: frontmost, last: last)
        return NotchQuiet.presenting(
            mirrored: displays.contains { CGDisplayIsInMirrorSet($0) != 0 },
            displays: bounds, windows: windows, frontmostPid: frontmost, last: last,
            shieldLayer: Int(CGShieldingWindowLevel()))
    }

    // MARK: Queue

    func show(_ pills: [NotchPill]) {
        let now = Date()
        queue.apply(.current(), style: .current(), now: now)
        queue.push(pills, now: now)
        refresh()
    }

    func remove(where match: (NotchPill) -> Bool) {
        guard !queue.isEmpty else { return }
        queue.remove(now: Date(), where: match)
        refresh()
    }

    /// `NotchQueue.removeMail`.
    func removeMail(where match: (NotchPill) -> Bool) {
        guard !queue.isEmpty else { return }
        queue.removeMail(now: Date(), where: match)
        refresh()
    }

    /// Mail read, archived or deleted anywhere closes its pill.
    func closeThread(_ threadId: String) {
        remove { $0.kind == .mail && $0.threadId == threadId }
    }

    /// X or Esc (`NotchQueue.close`).
    func close() {
        queue.close(now: Date())
        refresh()
    }

    /// Panels the pointer is over (a pill on each display): moving between
    /// two displays enters one before it leaves the other.
    @ObservationIgnored private var hovered: Set<Int> = []
    private var hovering: Bool { !hovered.isEmpty }
    @ObservationIgnored private var typing = false
    /// Focus can come a moment before the panel is key: skip one check.
    @ObservationIgnored private var typingGrace = false

    /// The pointer is over the pill.
    func setHover(_ on: Bool, displayId: Int) {
        // A set, not a count: a repeated enter cannot stack.
        if on { hovered.insert(displayId) } else { hovered.remove(displayId) }
        updateHold()
    }

    private func updateHold() {
        let hold = queue.shouldHold(hovering: hovering, typing: typing)
        // Asked first: a mutating call re-renders the pill even when idle.
        guard hold != queue.held else { return }
        queue.hold(hold, now: Date())
        if queue.showHeldCode(now: Date()) { refresh() }
    }

    /// The reply field has focus.
    func setTyping(_ on: Bool) {
        typing = on
        typingGrace = on
        updateHold()
    }

    // MARK: Undo send (owner's addition to DEC-218)

    func sendQueued(messageId: String, undoId: UUID) {
        guard NotchSend.showsPill(style: NotificationStyle.current(), hasDisplay: !Self.targets().isEmpty,
                                  appActive: NSApp.isActive) else { return }
        queue.push(.sending(messageId: messageId, undoId: undoId), now: Date(), front: true)
        refresh()
    }

    /// The send left its undo window: "Sent", or gone when it was undone or
    /// failed (the window says why).
    func sendFinished(messageId: String, sent: Bool) {
        let id = "send:\(messageId)"
        guard queue.current?.id == id || queue.waiting.contains(where: { $0.id == id }) else { return }
        if sent {
            queue.push(NotchPill(id: id, kind: .sent, title: "Sent"), now: Date())
        } else {
            queue.remove(now: Date()) { $0.id == id }
        }
        refresh()
    }

    // MARK: Actions

    /// A click on pill `pillId`'s buttons may act (`NotchQueue.accepts`),
    /// judged on the click itself, not on when a busy app gets to it:
    /// - the second click of a double click never acts: the first one
    ///   already did, on this pill or on the one it replaced;
    /// - the arm delay counts to when the user clicked (the event's time).
    func accepts(_ pillId: String) -> Bool {
        // Only a mouse click counts: `clickCount` raises on other events,
        // and a key or VoiceOver press has no click to judge.
        let click = NSApp.currentEvent.flatMap {
            [.leftMouseDown, .leftMouseUp].contains($0.type) ? $0 : nil
        }
        let clicked = click.map {
            Date(timeIntervalSinceNow: $0.timestamp - ProcessInfo.processInfo.systemUptime)
        } ?? Date()
        return queue.accepts(pillId, clickCount: click?.clickCount ?? 1, now: clicked,
                             armDelay: NSEvent.doubleClickInterval)
    }

    /// The same handler as a notification's action, for the pill whose
    /// button it is; the code is copied from the pill, which already holds
    /// it. Copy code keeps the pill, now saying "Code copied": closing it
    /// would bring the next pill, and its buttons, under the pointer.
    func perform(_ action: NotificationActions.Action, pillId: String) {
        guard accepts(pillId), let pill = queue.current, pill.kind == .mail else { return }
        if action == .copyCode, let code = pill.code {
            if !pill.isSample {
                NotificationActions.copyConcealed(code)
                // The pill's own thread, captured with its code (DEC-248).
                store?.trashCodeMail(threadId: pill.threadId, code: code)
            }
            var copied = pill
            copied.codeCopied = true
            queue.push(copied, now: Date())
            return refresh()
        }
        // The sample has no mail behind it (DEC-228).
        if !pill.isSample { store?.handleNotification(action, requestId: pill.id) }
        typing = false
        queue.dismiss(now: Date())
        refresh()
    }

    /// The arrows. No arm delay: they stay in place from pill to pill, so
    /// quick clicks are meant, and they change no mail.
    func browse(forward: Bool, pillId: String) {
        guard queue.current?.id == pillId else { return }
        queue.browse(forward: forward, now: Date())
        refresh()
    }

    /// The Close button: as Esc, for its own pill only.
    func close(pillId: String) {
        guard accepts(pillId) else { return }
        close()
    }

    /// The pill's Undo: the toast's own undo of the same send window. A
    /// "Sending…" pill comes in front of the one a reply was sent from:
    /// the rest of that click must not undo it.
    func undoSend(pillId: String) {
        guard accepts(pillId), case .sending(let undoId) = queue.current?.kind,
              let store else { return }
        let window = store.sendWindow.map { (id: $0.undo.id, run: $0.undo.undo) }
        if NotchSend.undo(pillUndoId: undoId, window: window) {
            // The undone message is back in compose: show it.
            MainWindow.show()
        }
    }

    // MARK: Panel

    private func refresh() {
        let now = Date()
        if queue.hasStaleCode(now: now) { queue.expireCodes(now: now) }
        // No mail comes up in front of an audience (DEC-236). Asked first: a
        // mutating call re-renders the pill even when nothing changes.
        let presenting = queue.hidesWhilePresenting && Self.presenting()
        if presenting != queue.quiet { queue.setPresenting(presenting, now: now) }
        let targets = queue.quiet ? [] : Self.targets()
        guard queue.current != nil, !targets.isEmpty else {
            shownId = nil
            hidePanels(Array(panels.keys))
            if queue.quiet {
                // It looks for the end of the presentation.
                startTicker()
            } else {
                ticker?.cancel()
                ticker = nil
            }
            return
        }
        hideTask?.cancel()
        insets = Dictionary(uniqueKeysWithValues: targets.map { ($0.id, $0.inset) })
        for target in targets {
            let panel = panels[target.id] ?? makePanel(target.id)
            panels[target.id] = panel
            panel.place(target)
            if !panel.isVisible { panel.orderFrontRegardless() }
        }
        // A display no longer chosen or attached.
        hidePanels(panels.keys.filter { id in !targets.contains { $0.id == id } })
        let shown = panels[targets[0].id]
        if let pill = queue.current, pill.identity != shownId {
            shownId = pill.identity
            typing = false
            // Still under the pointer: the next pill is held too.
            queue.holdOnShow(hovering: hovering, now: Date())
            // The next pill must not inherit the keyboard: hand it back.
            for panel in panels.values where panel.isKeyWindow {
                panel.orderOut(nil)
                panel.orderFrontRegardless()
            }
            if let shown {
                NSAccessibility.post(element: shown, notification: .announcementRequested,
                                     userInfo: [.announcement: pill.accessibilityLabel,
                                                .priority: NSAccessibilityPriorityLevel.high.rawValue])
            }
        }
        startTicker()
    }

    private func startTicker() {
        guard ticker == nil else { return }
        ticker = Task { [weak self] in
            var ticks = 0
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self else { return }
                // Asked first: a mutating call on the observed queue
                // re-renders the pill every 250 ms even when nothing is due.
                let now = Date()
                if self.queue.isDue(now: now), self.queue.tick(now: now) { self.refresh() }
                if self.queue.held { self.releaseStaleHold() }
                // Every 3 s: `presenting` lists all windows.
                ticks += 1
                if ticks % 12 == 0, self.queue.quiet || self.queue.holdsMailUntilClosed,
                   (self.queue.hidesWhilePresenting && Self.presenting()) != self.queue.quiet {
                    self.refresh()
                }
                if self.queue.hasStaleCode(now: now) { self.refresh() }
            }
        }
    }

    /// Hover and focus follow events, and a missed "mouse exited" would hold
    /// the pill for good: check them against where the pointer and the key
    /// window really are.
    private func releaseStaleHold() {
        let frames = panels.filter { $0.value.isVisible }.mapValues(\.frame)
        let real = NotchQueue.realHold(hovered: hovered, typing: typing, pointer: NSEvent.mouseLocation,
                                       panelFrames: frames, hasKeyPanel: typingGrace || panels.values.contains(where: \.isKeyWindow))
        typingGrace = false
        hovered = real.hovered
        typing = real.typing
        // Even when the flags did not change: `hidePanels` clears `hovered`
        // (a display gone, asleep) and the queue can still be held.
        updateHold()
    }

    private func hidePanels(_ ids: [Int]) {
        let visible = ids.compactMap { panels[$0] }.filter(\.isVisible)
        guard !visible.isEmpty else { return }
        // Ordered out, a panel gets no "mouse exited": do not stay held.
        hovered = []
        // Time for the pill to tuck back into the notch.
        hideTask = Task {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            for panel in visible { panel.orderOut(nil) }
        }
    }

    private func makePanel(_ id: Int) -> NotchPanel {
        NotchPanel(content: NotchPillView(center: self, displayId: id)) { [weak self] in self?.close() }
    }
}

/// Borderless, non-activating, above the menu bar and over full-screen apps.
final class NotchPanel: NSPanel {
    private let hosting: NotchHostingView

    private let onEscape: () -> Void

    init(content: NotchPillView, onEscape: @escaping () -> Void) {
        self.onEscape = onEscape
        hosting = NotchHostingView(rootView: content)
        super.init(contentRect: CGRect(x: 0, y: 0, width: NotchPillView.width, height: 120),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        isReleasedWhenClosed = false
        contentView = hosting
        setAccessibilityIdentifier("notch.panel")
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// Esc while the pill has focus (only the reply field gives it focus).
    /// Caught here: the field editor would take it for completion.
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, event.keyCode == 53 { return onEscape() }
        super.sendEvent(event)
    }

    func place(_ target: NotchCenter.Target) {
        // SwiftUI shows a new pill on its next pass: measured before it, a
        // panel shown again is sized for its last (empty) content, then grows
        // upwards off the top of the screen.
        hosting.layoutSubtreeIfNeeded()
        let size = hosting.fittingSize
        setFrame(NotchGeometry.pillFrame(notch: target.notch, screenFrame: target.screenFrame,
                                         size: CGSize(width: max(size.width, NotchPillView.width),
                                                      height: size.height),
                                         top: target.top),
                 display: true)
    }
}

/// Clicks act at once in an inactive app's panel, and hover is tracked
/// whether DreaMail is active or not.
final class NotchHostingView: NSHostingView<NotchPillView> {
    private var tracking: NSTrackingArea?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                  owner: self, userInfo: nil)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        super.mouseEntered(with: event)
        MainActor.assumeIsolated { NotchCenter.shared.setHover(true, displayId: rootView.displayId) }
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        MainActor.assumeIsolated { NotchCenter.shared.setHover(false, displayId: rootView.displayId) }
    }
}

struct NotchPillView: View {
    @Bindable var center: NotchCenter
    /// The display this view is on: its top inset differs with a notch.
    let displayId: Int
    @FocusState private var replyFocused: Bool

    /// Compact (DEC-228): readable at a glance, and only a little wider
    /// than the notch with its shoulders.
    static let width: CGFloat = 360

    var body: some View {
        VStack(spacing: 0) {
            // Nothing while hidden: the panel takes a moment to order out.
            if let pill = center.queue.current, !center.queue.quiet {
                content(pill)
                    .transition(.scale(scale: 0.2, anchor: .top).combined(with: .opacity))
            }
        }
        .frame(width: Self.width, alignment: .top)
        .animation(.spring(duration: 0.35), value: center.queue.current?.id)
        .environment(\.colorScheme, .dark)
    }

    private func content(_ pill: NotchPill) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if pill.kind == .mail, center.queue.moreCount > 0 { browseRow(pill) }
            // Without Reply the buttons fit beside the text: one row.
            if pill.kind == .mail, !pill.canReply {
                HStack(spacing: 6) {
                    openButton(pill)
                    mailButtons(pill)
                }
            } else {
                openButton(pill)
            }
            if let code = pill.code, pill.kind == .mail {
                codeRow(pill, code)
            }
            actions(pill)
        }
        .padding(.horizontal, 14)
        .padding(.top, notchHeight + 4)
        .padding(.bottom, 10)
        .frame(width: Self.width, alignment: .leading)
        .background(UnevenRoundedRectangle(bottomLeadingRadius: 18, bottomTrailingRadius: 18)
            .fill(.black))
        .foregroundStyle(.white)
        .onChange(of: replyFocused) { center.setTyping($1) }
        // A new pill is a new view: focus and the field do not carry over.
        .id(pill.identity)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(pill.opensOnly ? "New message notification"
                            : pill.kind == .mail ? "New mail notification" : pill.title)
        .accessibilityIdentifier("notch.pill")
    }

    private var notchHeight: CGFloat { center.insets[displayId] ?? 32 }

    /// "‹ 1 of 3 ›" (DEC-306), at the top: the arrows stay under the pointer
    /// while the pills' heights change.
    private func browseRow(_ pill: NotchPill) -> some View {
        HStack(spacing: 6) {
            arrow("chevron.left", "Previous notification", id: "notch.previous",
                  enabled: center.queue.canGoBack) { center.browse(forward: false, pillId: pill.id) }
            Text(center.queue.positionText)
                .font(.caption.weight(.semibold)).monospacedDigit()
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("notch.position")
            arrow("chevron.right", "Next notification", id: "notch.next",
                  enabled: center.queue.canGoForward) { center.browse(forward: true, pillId: pill.id) }
        }
        .frame(maxWidth: .infinity)
    }

    private func arrow(_ symbol: String, _ label: String, id: String, enabled: Bool,
                       action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .bold))
                .frame(width: 28, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .help(label)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }

    private func openButton(_ pill: NotchPill) -> some View {
        Button { center.perform(.open, pillId: pill.id) } label: {
            header(pill)
        }
        .buttonStyle(.plain)
        .disabled(pill.kind != .mail)
        .accessibilityLabel(pill.accessibilityLabel)
        .accessibilityHint(pill.kind == .mail ? "Opens the conversation" : "")
        .accessibilityIdentifier("notch.pill.open")
    }

    private func header(_ pill: NotchPill) -> some View {
        HStack(alignment: pill.showsSender ? .top : .center, spacing: 10) {
            if pill.kind == .mail { avatar(pill) }
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(pill.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        .layoutPriority(1)
                    Spacer(minLength: 4)
                    if pill.showsSender {
                        Text(pill.accountTitle).font(.caption).foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    // Mail has its arrows (`browseRow`).
                    if pill.kind != .mail, center.queue.moreCount > 0 {
                        Text("+\(center.queue.moreCount)")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .background(.white.opacity(0.18), in: Capsule())
                            .accessibilityLabel("\(center.queue.moreCount) more")
                    }
                }
                if !pill.detail.isEmpty {
                    Text(pill.detail).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(2)
                } else if !pill.showsSender, !pill.accountTitle.isEmpty {
                    Text(pill.accountTitle).font(.system(size: 12)).foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .contentShape(Rectangle())
    }

    /// The sender's initials on a neutral disc, with the account's badge at
    /// its lower right; both sit inside the account-coloured ring. A generic
    /// account's pill shows the account instead, never the sender.
    private func avatar(_ pill: NotchPill) -> some View {
        let account = center.store?.accounts.first { $0.id == pill.accountId }
        let photo = center.store?.accountPhotos[pill.accountId]
        let color = Color(nsColor: AccountLabelColor.nsColor(hex: account?.labelColor,
                                                             accountId: pill.accountId))
        let initials = pill.title.split(separator: " ").prefix(2).compactMap(\.first)
            .map(String.init).joined().uppercased()
        let ring = AccountAvatarView.Ring(storedHex: account?.labelColor, surface: .notch)
        // The photo keeps its 32 pt; the 4 pt ring (3 + 1 gap) is drawn outside
        // it without layout space (negative padding), in the pill's padding.
        return Group {
            if pill.showsSender {
                AccountAvatarView(name: pill.title, key: pill.accountId, size: 40, ring: ring,
                                  decorative: true, neutralInitials: initials)
                    .padding(-4)
                    .overlay(alignment: .bottomTrailing) {
                        Group {
                            if let photo {
                                Image(nsImage: photo).resizable().scaledToFill()
                            } else {
                                color
                            }
                        }
                        .frame(width: 15, height: 15)
                        .clipShape(Circle())
                        .padding(2)
                        .background(Circle().fill(.black))
                        .offset(x: 5, y: 5)
                        .accessibilityHidden(true)
                    }
            } else {
                AccountAvatarView(name: pill.accountTitle, key: pill.accountId, size: 40,
                                  photo: photo, ring: ring, decorative: true)
                    .padding(-4)
            }
        }
    }

    private func codeRow(_ pill: NotchPill, _ code: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "key.fill").foregroundStyle(.secondary).accessibilityHidden(true)
            Text(code).font(.system(size: 22, weight: .semibold, design: .monospaced))
                .accessibilityHidden(true)
            Spacer()
            Button { center.perform(.copyCode, pillId: pill.id) } label: {
                if pill.codeCopied {
                    Label(NotificationContent.codeCopiedText, systemImage: "checkmark")
                } else {
                    Label("Copy", systemImage: "doc.on.doc")
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .accessibilityLabel(
                "\(pill.codeCopied ? NotificationContent.codeCopiedText + ":" : "Copy code") \(code.map(String.init).joined(separator: " "))")
            .accessibilityIdentifier("notch.copyCode")
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
        .background(.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 10))
    }

    /// A round, icon-only action; the tooltip and VoiceOver name it.
    private func roundButton(_ symbol: String, _ label: String, help: String? = nil, id: String,
                             action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .frame(width: 26, height: 26)
                .background(Circle().fill(.white.opacity(0.16)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(help ?? label)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }

    @ViewBuilder
    private func mailButtons(_ pill: NotchPill) -> some View {
        if !pill.opensOnly {
            roundButton("archivebox", "Archive", id: "notch.archive") {
                center.perform(.archive, pillId: pill.id)
            }
            roundButton("trash", "Delete, moves to Trash", help: "Delete", id: "notch.delete") {
                center.perform(.trash, pillId: pill.id)
            }
            roundButton("envelope.open", "Mark as read", id: "notch.markRead") {
                center.perform(.markRead, pillId: pill.id)
            }
        }
        roundButton("xmark", "Close", help: "Close (Esc)", id: "notch.close") { center.close(pillId: pill.id) }
    }

    @ViewBuilder
    private func actions(_ pill: NotchPill) -> some View {
        switch pill.kind {
        case .mail:
            // Without Reply the buttons are on the first row (`content`).
            if pill.canReply {
                HStack(spacing: 6) {
                    TextField("Reply", text: $center.replyText)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.small)
                        .focused($replyFocused)
                        .onSubmit { sendReply(pill) }
                        .accessibilityLabel("Reply to \(pill.title)")
                        .accessibilityIdentifier("notch.reply")
                    roundButton("arrow.up", "Send reply", id: "notch.send") { sendReply(pill) }
                        .disabled(center.replyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    mailButtons(pill)
                }
            }
        case .sending:
            Button("Undo") { center.undoSend(pillId: pill.id) }
                .accessibilityLabel("Undo send")
                .accessibilityIdentifier("notch.undoSend")
        case .sent:
            EmptyView()
        }
    }

    private func sendReply(_ pill: NotchPill) {
        let text = center.replyText
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        center.perform(.reply(text, message: pill.messageKey), pillId: pill.id)
        replyFocused = false
    }
}

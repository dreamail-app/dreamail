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
            queue.hold(hovering || typing || !newValue.isEmpty, now: Date())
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
    /// is attached, and macOS lets DreaMail show alerts. Focus is
    /// not readable through public API: the notch shows during Focus.
    static func takesNewMail() async -> Bool {
        guard NotificationStyle.current() == .notch, !targets().isEmpty else { return false }
        return await Notifier.authorization() == .allowed(alerts: true)
    }

    // MARK: Queue

    func show(_ pills: [NotchPill]) {
        let now = Date()
        for pill in pills { queue.push(pill, now: now) }
        refresh()
    }

    func remove(where match: (NotchPill) -> Bool) {
        guard !queue.isEmpty else { return }
        queue.remove(now: Date(), where: match)
        refresh()
    }

    /// Mail read, archived or deleted anywhere closes its pill.
    func closeThread(_ threadId: String) {
        remove { $0.kind == .mail && $0.threadId == threadId }
    }

    func dismiss() {
        queue.dismiss(now: Date())
        refresh()
    }

    /// Panels the pointer is over (a pill on each display): moving between
    /// two displays enters one before it leaves the other.
    @ObservationIgnored private var hoverCount = 0
    private var hovering: Bool { hoverCount > 0 }
    @ObservationIgnored private var typing = false

    /// The pointer is over the pill.
    func setHover(_ on: Bool) {
        hoverCount = max(0, hoverCount + (on ? 1 : -1))
        queue.hold(hovering || typing || !replyText.isEmpty, now: Date())
    }

    /// The reply field has focus.
    func setTyping(_ on: Bool) {
        typing = on
        queue.hold(hovering || typing || !replyText.isEmpty, now: Date())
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

    /// The same handler as a notification's action; the code is copied
    /// from the pill, which already holds it.
    func perform(_ action: NotificationActions.Action) {
        guard let pill = queue.current, pill.kind == .mail else { return }
        if action == .copyCode, let code = pill.code {
            NotificationActions.copyConcealed(code)
        } else {
            store?.handleNotification(action, requestId: pill.id)
        }
        typing = false
        dismiss()
    }

    /// The pill's Undo: the toast's own undo of the same send window.
    func undoSend() {
        guard case .sending(let undoId) = queue.current?.kind, let store else { return }
        let window = store.sendWindow.map { (id: $0.undo.id, run: $0.undo.undo) }
        if NotchSend.undo(pillUndoId: undoId, window: window) {
            // The undone message is back in compose: show it.
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    // MARK: Panel

    private func refresh() {
        let targets = Self.targets()
        guard queue.current != nil, !targets.isEmpty else {
            ticker?.cancel()
            ticker = nil
            shownId = nil
            hidePanels(Array(panels.keys))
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
        if let pill = queue.current, pill.id != shownId {
            shownId = pill.id
            typing = false
            // Still under the pointer: the next pill is held too.
            queue.hold(hovering, now: Date())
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
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard let self else { return }
                if self.queue.tick(now: Date()) { self.refresh() }
            }
        }
    }

    private func hidePanels(_ ids: [Int]) {
        let visible = ids.compactMap { panels[$0] }.filter(\.isVisible)
        guard !visible.isEmpty else { return }
        // Ordered out, a panel gets no "mouse exited": do not stay held.
        hoverCount = 0
        // Time for the pill to tuck back into the notch.
        hideTask = Task {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            for panel in visible { panel.orderOut(nil) }
        }
    }

    private func makePanel(_ id: Int) -> NotchPanel {
        NotchPanel(content: NotchPillView(center: self, displayId: id)) { [weak self] in self?.dismiss() }
    }
}

/// Borderless, non-activating, above the menu bar and over full-screen apps.
final class NotchPanel: NSPanel {
    private let hosting: NotchHostingView

    private let onEscape: () -> Void

    init(content: NotchPillView, onEscape: @escaping () -> Void) {
        self.onEscape = onEscape
        hosting = NotchHostingView(rootView: content)
        super.init(contentRect: CGRect(x: 0, y: 0, width: 420, height: 140),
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
        let size = hosting.fittingSize
        setFrame(NotchGeometry.pillFrame(notch: target.notch, screenFrame: target.screenFrame,
                                         size: CGSize(width: max(size.width, 420), height: size.height),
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
        MainActor.assumeIsolated { NotchCenter.shared.setHover(true) }
    }

    override func mouseExited(with event: NSEvent) {
        super.mouseExited(with: event)
        MainActor.assumeIsolated { NotchCenter.shared.setHover(false) }
    }
}

struct NotchPillView: View {
    @Bindable var center: NotchCenter
    /// The display this view is on: its top inset differs with a notch.
    let displayId: Int
    @FocusState private var replyFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            if let pill = center.queue.current {
                content(pill)
                    .transition(.scale(scale: 0.2, anchor: .top).combined(with: .opacity))
            }
        }
        .frame(width: 420, alignment: .top)
        .animation(.spring(duration: 0.35), value: center.queue.current?.id)
        .environment(\.colorScheme, .dark)
    }

    private func content(_ pill: NotchPill) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { center.perform(.open) } label: {
                header(pill)
            }
            .buttonStyle(.plain)
            .disabled(pill.kind != .mail)
            .accessibilityLabel(pill.accessibilityLabel)
            .accessibilityHint(pill.kind == .mail ? "Opens the conversation" : "")
            .accessibilityIdentifier("notch.pill.open")
            if let code = pill.code, pill.kind == .mail {
                Button { center.perform(.copyCode) } label: {
                    HStack {
                        Text(code).font(.system(size: 26, weight: .semibold, design: .monospaced))
                        Spacer()
                        if pill.codeCopied {
                            Label(NotificationContent.codeCopiedText, systemImage: "checkmark")
                        } else {
                            Label("Copy code", systemImage: "doc.on.doc")
                        }
                    }
                }
                .buttonStyle(.bordered)
                .accessibilityLabel(
                    "\(pill.codeCopied ? NotificationContent.codeCopiedText + ":" : "Copy code") \(code.map(String.init).joined(separator: " "))")
                .accessibilityIdentifier("notch.copyCode")
            }
            actions(pill)
        }
        .padding(.horizontal, 18)
        .padding(.top, notchHeight + 6)
        .padding(.bottom, 14)
        .frame(width: 420, alignment: .leading)
        .background(UnevenRoundedRectangle(bottomLeadingRadius: 22, bottomTrailingRadius: 22)
            .fill(.black))
        .foregroundStyle(.white)
        .onChange(of: replyFocused) { center.setTyping($1) }
        // A new pill is a new view: focus and the field do not carry over.
        .id(pill.id)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(pill.kind == .mail ? "New mail notification" : pill.title)
        .accessibilityIdentifier("notch.pill")
    }

    private var notchHeight: CGFloat { center.insets[displayId] ?? 32 }

    private func header(_ pill: NotchPill) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text(pill.title).font(.headline).lineLimit(1)
                if !pill.detail.isEmpty {
                    Text(pill.detail).font(.subheadline).foregroundStyle(.secondary).lineLimit(3)
                }
            }
            Spacer(minLength: 8)
            if center.queue.moreCount > 0 {
                Text("+\(center.queue.moreCount)")
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(.white.opacity(0.18), in: Capsule())
                    .accessibilityLabel("\(center.queue.moreCount) more")
            }
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func actions(_ pill: NotchPill) -> some View {
        switch pill.kind {
        case .mail:
            if pill.canReply {
                HStack {
                    TextField("Reply", text: $center.replyText)
                        .textFieldStyle(.roundedBorder)
                        .focused($replyFocused)
                        .onSubmit(sendReply)
                        .accessibilityLabel("Reply to \(pill.title)")
                        .accessibilityIdentifier("notch.reply")
                    Button("Send", action: sendReply)
                        .disabled(center.replyText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("notch.send")
                }
            }
            HStack {
                Button("Archive") { center.perform(.archive) }
                    .accessibilityIdentifier("notch.archive")
                Button("Delete") { center.perform(.trash) }
                    .accessibilityLabel("Delete, moves to Trash")
                    .accessibilityIdentifier("notch.delete")
                Button("Mark as read") { center.perform(.markRead) }
                    .accessibilityIdentifier("notch.markRead")
                Spacer()
                Button { center.dismiss() } label: { Image(systemName: "xmark") }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Close")
                    .help("Close (Esc)")
            }
            .controlSize(.small)
        case .sending:
            Button("Undo") { center.undoSend() }
                .accessibilityLabel("Undo send")
                .accessibilityIdentifier("notch.undoSend")
        case .sent:
            EmptyView()
        }
    }

    private func sendReply() {
        let text = center.replyText
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        center.perform(.reply(text))
        replyFocused = false
    }
}

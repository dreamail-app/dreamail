import AppKit
import SwiftUI

/// The notch presentation of new mail (DEC-218): one borderless,
/// non-activating panel above the menu bar of the notched display, showing
/// `NotchQueue`'s current pill. It takes no focus from the user's app
/// unless the reply field is clicked.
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
    @ObservationIgnored private var panel: NotchPanel?
    @ObservationIgnored private var ticker: Task<Void, Never>?
    @ObservationIgnored private var hideTask: Task<Void, Never>?
    @ObservationIgnored private var shownId: String?

    private init() {
        Notifier.onWithdraw = { [weak self] match in
            self?.remove { match($0.id) }
        }
    }

    // MARK: Screen

    /// The notched built-in display and its notch; nil without one. UI tests
    /// may simulate one on the main screen (`DREAMAIL_UI_TEST_NOTCH_SCREEN=1`).
    static func notchScreen() -> (screen: NSScreen, notch: CGRect)? {
        let env = ProcessInfo.processInfo.environment
        if env["DREAMAIL_UI_TEST"] == "1", env["DREAMAIL_UI_TEST_NOTCH_SCREEN"] == "1",
           UITestIdentity.isUITestBundle(Bundle.main.bundleIdentifier),
           let main = NSScreen.main {
            return (main, NotchGeometry.simulatedNotch(screenFrame: main.frame))
        }
        for screen in NSScreen.screens {
            let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
            guard let number, CGDisplayIsBuiltin(number.uint32Value) != 0,
                  let notch = NotchGeometry.notch(
                    screenFrame: screen.frame, safeTop: screen.safeAreaInsets.top,
                    leftArea: screen.auxiliaryTopLeftArea, rightArea: screen.auxiliaryTopRightArea)
            else { continue }
            return (screen, notch)
        }
        return nil
    }

    /// Whether new mail goes to the notch now: the style is on, a notched
    /// display is attached, and macOS lets DreaMail show alerts. Focus is
    /// not readable through public API: the notch shows during Focus.
    static func takesNewMail() async -> Bool {
        guard NotificationStyle.current() == .notch, notchScreen() != nil else { return false }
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

    @ObservationIgnored private var hovering = false
    @ObservationIgnored private var typing = false

    /// The pointer is over the pill.
    func setHover(_ on: Bool) {
        hovering = on
        queue.hold(hovering || typing || !replyText.isEmpty, now: Date())
    }

    /// The reply field has focus.
    func setTyping(_ on: Bool) {
        typing = on
        queue.hold(hovering || typing || !replyText.isEmpty, now: Date())
    }

    // MARK: Undo send (owner's addition to DEC-218)

    func sendQueued(messageId: String, undoId: UUID) {
        guard NotchSend.showsPill(style: NotificationStyle.current(), hasNotch: Self.notchScreen() != nil,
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
        guard queue.current != nil, let (screen, notch) = Self.notchScreen() else {
            ticker?.cancel()
            ticker = nil
            shownId = nil
            // Ordered out, the panel gets no "mouse exited".
            hovering = false
            hidePanel()
            return
        }
        hideTask?.cancel()
        let panel = self.panel ?? makePanel()
        self.panel = panel
        panel.place(screen: screen, notch: notch)
        if !panel.isVisible { panel.orderFrontRegardless() }
        if let pill = queue.current, pill.id != shownId {
            shownId = pill.id
            typing = false
            // Still under the pointer: the next pill is held too.
            queue.hold(hovering, now: Date())
            // The next pill must not inherit the keyboard: hand it back.
            if panel.isKeyWindow {
                panel.orderOut(nil)
                panel.orderFrontRegardless()
            }
            NSAccessibility.post(element: panel, notification: .announcementRequested,
                                 userInfo: [.announcement: pill.accessibilityLabel,
                                            .priority: NSAccessibilityPriorityLevel.high.rawValue])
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

    private func hidePanel() {
        guard let panel, panel.isVisible else { return }
        // Time for the pill to tuck back into the notch.
        hideTask = Task { [weak panel] in
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            panel?.orderOut(nil)
        }
    }

    private func makePanel() -> NotchPanel {
        NotchPanel(content: NotchPillView(center: self)) { [weak self] in self?.dismiss() }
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

    func place(screen: NSScreen, notch: CGRect) {
        let size = hosting.fittingSize
        setFrame(NotchGeometry.pillFrame(notch: notch, screenFrame: screen.frame,
                                         size: CGSize(width: max(size.width, 420), height: size.height)),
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

    private var notchHeight: CGFloat { NotchCenter.notchScreen()?.notch.height ?? 32 }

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

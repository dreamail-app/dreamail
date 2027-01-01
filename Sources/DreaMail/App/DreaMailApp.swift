import SwiftUI

/// On quit: flush a pending undo-send (so mail isn't lost inside the 10s
/// window) and shut down database work before process teardown. Background
/// GRDB readers must finish before SQLCipher's atexit shutdown or we crash
/// in sqlcipher_page_hmac (use-after-free on a live reader connection).
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static weak var store: MailStore?
    private var memoryPressureSource: DispatchSourceMemoryPressure?

    /// The notification delegate goes in before launch finishes, as the
    /// framework asks: without it, new mail posted while DreaMail is
    /// frontmost never appears (DEC-122).
    func applicationWillFinishLaunching(_ notification: Notification) {
        Notifier.installPresenter()
        MenuIconTint.install()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Apply a forced Light/Dark theme before the first window draws so a
        // non-system choice doesn't flash the system appearance at launch.
        AppTheme.apply(.current)
        // Compile the remote-image content rule once so the first message open
        // never pays the WKContentRuleList async hop.
        HTMLRemoteImageBlocker.prepareAtLaunch()
        let source = DispatchSource.makeMemoryPressureSource(
            eventMask: [.warning, .critical],
            queue: .main)
        source.setEventHandler {
            // Delivered on the main queue (see `queue:` above).
            MainActor.assumeIsolated { AppDelegate.releaseCaches() }
        }
        source.resume()
        memoryPressureSource = source
    }

    /// Out of use (another app in front; hiding always comes after this):
    /// give back what memory pressure would, before the system has to ask.
    /// Only caches go: the open conversation keeps its live view, and the
    /// next ↓ / ↑ opens cold once, then neighbours warm again.
    func applicationDidResignActive(_ notification: Notification) { Self.releaseCaches() }

    /// The parked web views (each a WebContent process), the reading-pane
    /// payloads and SQLite's page caches; then the freed malloc pages.
    static func releaseCaches() {
        HTMLWebViewPool.drain()
        store?.releaseMemoryUnderPressure()
        MemoryRelief.shared.notePeak()
    }

    /// The Dock icon, or DreaMail opened again: the hidden main window comes
    /// back (DEC-344), also with Settings or About open.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        guard MainWindow.isHidden else { return true }
        MainWindow.show()
        return false
    }

    /// The Dock icon's menu (DEC-227): each account with its colour and the
    /// Dock badge's count for it, then New Message and Check for Mail.
    /// macOS adds the window list and its own items around it.
    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        guard let store = Self.store else { return nil }
        let menu = NSMenu()
        let rows = DockMenuContent.rows(accounts: store.accounts, unread: store.accountUnread,
                                        badgeAccount: store.dockBadgeAccount)
        for row in rows {
            let item = NSMenuItem(title: row.title, action: #selector(openAccountInbox(_:)),
                                  keyEquivalent: "")
            item.target = self
            item.representedObject = row.id
            item.image = AccountLabelColor.dotImage(hex: row.colorHex, accountId: row.id)
            if let count = row.count { item.badge = NSMenuItemBadge(count: count) }
            menu.addItem(item)
        }
        if !rows.isEmpty { menu.addItem(.separator()) }
        for (title, action) in [("New Message", #selector(newMessage)),
                                ("Check for Mail", #selector(checkForMail))] {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        return menu
    }

    @objc private func openAccountInbox(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        MainWindow.show()
        Self.store?.openAccountInbox(id)
    }

    @objc private func newMessage() {
        MainWindow.show()
        Self.store?.openCompose(.init(replyTo: nil))
    }

    @objc private func checkForMail() {
        guard let store = Self.store else { return }
        Task { await store.syncAll() }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let store = Self.store else { return .terminateNow }
        // The updater quits via `NSApp.terminate` from inside a main-actor
        // task, after awaiting this same shutdown. Answering `.terminateLater`
        // there deadlocks: AppKit spins a nested event loop inside `terminate`
        // waiting for the reply, but a nested loop can't re-enter the main
        // dispatch queue while the updater's callout is still on the stack, so
        // the replying Task below never runs. When the shutdown has already
        // run to completion there is nothing left to wait for — quit
        // synchronously.
        guard !store.hasCompletedTermination else { return .terminateNow }
        Task { @MainActor in
            await store.prepareForTermination()
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }
}

/// The standard macOS About panel, with a short description and the credit
/// to the project DreaMail derives from added to the credits.
enum AboutPanel {
    @MainActor
    static func show() {
        let credits = NSMutableAttributedString(
            string: "A native, local-first Gmail client for macOS.\n\n"
                + "Based on MishMail.",
            attributes: [
                .font: NSFont.systemFont(ofSize: 11),
                .foregroundColor: NSColor.secondaryLabelColor,
            ])
        let upstream = (credits.string as NSString).range(of: "MishMail")
        credits.addAttribute(.link, value: URL(string: "https://github.com/ronboger/mishmail")!,
                             range: upstream)

        // The three support buttons in a row under the credit, each a link.
        credits.append(NSAttributedString(string: "\n\n"))
        for (index, link) in SupportLink.allCases.enumerated() {
            let attachment = NSTextAttachment()
            attachment.image = link.nsImage(height: 20)
            let button = NSMutableAttributedString(attachment: attachment)
            button.addAttributes([.link: link.url, .toolTip: link.label],
                                 range: NSRange(location: 0, length: button.length))
            if index > 0 { credits.append(NSAttributedString(string: " ")) }
            credits.append(button)
        }

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .center
        credits.addAttribute(.paragraphStyle, value: paragraph,
                             range: NSRange(location: 0, length: credits.length))

        NSApplication.shared.activate(ignoringOtherApps: true)
        let info = Bundle.main.infoDictionary
        NSApplication.shared.orderFrontStandardAboutPanel(options: [
            .credits: credits,
            // Shown as "Version 0.7.0 (build 1234 · abc1234, 6 Dec 2026)".
            .version: BuildIdentity.text(build: info?["CFBundleVersion"] as? String,
                                         commit: info?["DreaMailCommit"] as? String,
                                         commitDate: info?["DreaMailCommitDate"] as? String),
        ])
    }
}

/// App menu item; own view so the menu observes the checker and disables
/// itself while a check or an install runs (as the Settings button does).
private struct CheckForUpdatesButton: View {
    @ObservedObject private var updates = UpdateChecker.shared
    var body: some View {
        Button("Check for Updates…") { Task { await updates.checkFromMenu() } }
            .disabled(updates.checking || updates.installing)
    }
}

/// SwiftUI's own ⌘N item would add a second window next to the hidden one.
private struct NewWindowButton: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        Button("New Window", systemImage: "macwindow.badge.plus") {
            if MainWindow.isHidden { MainWindow.show() } else { openWindow(id: "main") }
        }
        .keyboardShortcut("n", modifiers: .command)
    }
}

@main
struct DreaMailApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    // UI tests: the settings a previous test left are cleared before the
    // store, or any view, reads them (`UITestLaunchDefaults`).
    @State private var store: MailStore = {
        // First: a UI test outside `make ui-test` (Xcode's Cmd+U, a plain
        // xcodebuild) launches the daily Debug app; it quits before reading
        // or writing anything.
        UITestIdentity.quitIfForeignUITestLaunch()
        UITestLaunchDefaults.resetIfUITest()
        return MailStore()
    }()
    @AppStorage("fontScale") private var fontScale = AppFontScale.defaultValue
    // Same key and default as ContentView; ←/→ animate it the same way.
    @AppStorage("sidebarHidden") private var sidebarHidden = true
    // Same keys and defaults as ContentView.
    @AppStorage("readingPaneHidden") private var readingPaneHidden = false
    @AppStorage(ThreadOpenStyle.storageKey) private var threadOpenStyleRaw = ThreadOpenStyle.defaultStyle.rawValue
    /// The Calendar side panel's open state (View › Show Calendar, ⌥⌘K).
    @AppStorage(CalendarPanelLayout.shownKey) private var calendarPanelShown = false
    @AppStorage(AppTheme.storageKey) private var appThemeRaw = AppTheme.system.rawValue
    /// Settings ▸ General ▸ "Show in menu bar" (DEC-223), off by default.
    @AppStorage(MenuBarContent.storageKey) private var showMenuBarExtra = false

    init() {
        // Before any window reads the policy: a legacy "don't load" choice
        // must become an explicit `ask` before a card can fall back to the
        // `.always` default.
        RemoteImagePolicy.migrateIfNeeded()
        // Before any model call: removed subscription sign-ins lose their
        // tokens and become API-key rows (DEC-162). Not in demo or UI-test
        // runs: they share the Debug app's defaults but not its Keychain.
        if OAuthConfig.usesKeychain(environment: ProcessInfo.processInfo.environment) {
            LLMProviderStore.retireRemovedSignIns {
                [errSecSuccess, errSecItemNotFound].contains(Keychain.deleteReportingStatus($0))
            }
        }
        // The price editor is gone (DEC-166): drop its stored overrides.
        UserDefaults.standard.removeObject(forKey: LLMTokens.retiredPricesKey)
        // "Use Ollama" gets its first value: on if Ollama answers (DEC-167).
        Task { await Ollama.decideEnabledIfNeeded() }
    }

    // From `menuFacts`, which changes only when a value flips: reading the
    // list or the open conversation here rebuilt the menus on every change.
    private var hasMessageSelection: Bool { store.menuFacts.hasSelection }

    private var hasSingleThreadSelection: Bool { store.menuFacts.hasSingleSelection }

    var body: some Scene {
        // A fixed id gives the window a stable frame autosave name
        // ("main-AppWindow-1"). Without it SwiftUI derives the name from the
        // root view's full type (module, every modifier, runtime addresses),
        // which differs between launches, so the saved size is never found.
        WindowGroup(id: "main") {
            ContentView()
                .environment(store)
                .environmentObject(store.listFocus)
                // The accent provider: environment value and `.tint` for
                // everything in the window, sheets and popovers included.
                .mailAccentRoot()
                .frame(minWidth: 900 + AccountRail.width, minHeight: 560)
                #if DEBUG
                .background {
                    if FrameIntervalRecorder.isOn { FrameIntervalRecorder().frame(width: 1, height: 1) }
                    if SwitchBench.isOn { Color.clear.task { await SwitchBench.run(store) } }
                }
                #endif
                .onChange(of: appThemeRaw) {
                    AppTheme.apply(.from(raw: appThemeRaw))
                }
                // `[store]`: the store this window already keeps alive, named
                // so the weak captures below do not imply a strong one
                // (#ImplicitStrongCapture, Swift 6.4).
                .onAppear { [store] in
                    AppDelegate.store = store
                    store.installNotificationActions()
                    store.checkDownloadFolder()
                    AppTheme.apply(.from(raw: appThemeRaw))
                    UpdateChecker.shared.prepareForQuit = { [weak store] in
                        await store?.prepareForTermination()
                    }
                    UpdateChecker.shared.hasOpenDraft = { [weak store] in
                        !(store?.mountedComposes.isEmpty ?? true)
                    }
                    UpdateChecker.shared.startPeriodicChecks()
                }
                // mailto: from browsers / other apps when we're the default
                // email reader (Settings → General can claim that role).
                .onOpenURL { store.handleOpenURL($0) }
                // Route external URLs to the window that is already open.
                // Without this a WindowGroup answers a mailto: from another
                // app (browser, calendar app, …) by spawning a second
                // DreaMail window — and since both observe the same store,
                // the compose card shows up twice.
                .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
        }
        // Wide enough for the default reading-pane layout to open as three
        // panes (MailLayout.threePaneMinimumWidth) rather than swapping the
        // list and the conversation.
        .defaultSize(width: MailLayout.defaultWindowWidth, height: 640)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About DreaMail") { AboutPanel.show() }
                CheckForUpdatesButton()
            }
            CommandGroup(replacing: .newItem) { NewWindowButton() }
            CommandGroup(after: .newItem) {
                Button("Sync All") { Task { await store.syncAll() } }
                    .appShortcut(.syncAll)
            }
            // No key equivalents here on purpose: menu chords reach AppKit
            // even while a text field is typing (⌘⌫ would trash a thread from
            // inside compose). The single-key shortcuts in ContentView's key
            // monitor already carry the typing and focus gates.
            CommandMenu("Message") {
                Button("Reply") { store.perform(.reply) }
                    .disabled(!hasSingleThreadSelection)
                Button("Reply All") { store.perform(.replyAll) }
                    .disabled(!hasSingleThreadSelection)
                Button("Forward") { store.perform(.forward) }
                    .disabled(!hasSingleThreadSelection)
                Divider()
                // Gmail: Move to Inbox in place of Archive when no target
                // is in the Inbox.
                if store.menuFacts.offersMoveToInbox {
                    Button(InboxMove.title) { store.perform(.moveToInbox) }
                        .disabled(!hasMessageSelection)
                } else {
                    Button("Archive") { store.perform(.archive) }
                        .disabled(!hasMessageSelection)
                }
                Button("Delete") { store.perform(.trash) }
                    .disabled(!hasMessageSelection)
                Button("Star/Unstar") {
                    store.perform(.toggleStar)
                }
                .disabled(!hasMessageSelection)
                Button("Mark Read/Unread") { store.perform(.toggleRead) }
                    .disabled(!hasMessageSelection)
                Button("Snooze…") { store.perform(.snooze) }
                    .disabled(!hasMessageSelection)
                Button("Label…") { store.perform(.label) }
                    .disabled(!hasSingleThreadSelection)
                // Same targets as `v`: the checked rows, else the focused one.
                Button("Move to…") { store.perform(.moveTo) }
                    .disabled(!hasMessageSelection)
                Button("Mute/Unmute") { store.perform(.mute) }
                    .disabled(!hasMessageSelection)
                Button("Mark as Important") { store.perform(.markImportant) }
                    .disabled(!hasMessageSelection)
                Button("Mark as Not Important") { store.perform(.markNotImportant) }
                    .disabled(!hasMessageSelection)
                Divider()
                Button("Next Message") { store.perform(.nextMessage) }
                    .disabled(!store.menuFacts.hasOpenConversation)
                Button("Previous Message") { store.perform(.previousMessage) }
                    .disabled(!store.menuFacts.hasOpenConversation)
                Button("Expand All Messages") { store.perform(.expandAll) }
                    .disabled(!store.menuFacts.hasOpenConversation)
                Button("Collapse All Messages") { store.perform(.collapseAll) }
                    .disabled(!store.menuFacts.hasOpenConversation)
            }
            CommandMenu("Go") {
                Button("Inbox") { store.goTo(.inbox) }
                Button("Starred") { store.goTo(.starred) }
                Button("Important") { store.goTo(.important) }
                Button("Sent") { store.goTo(.sent) }
                Button("Drafts") { store.goTo(.drafts) }
                Button("All Mail") { store.goTo(.allMail) }
                Button("Spam") { store.goTo(.spam) }
                Button("Trash") { store.goTo(.trash) }
                Button("Snoozed") { store.goTo(.snoozed) }
                Button("Reminders") { store.goTo(.reminders) }
                // All labelled mail in one list (`g l`); the sidebar now
                // lists the labels themselves.
                Button("Labels") { store.goTo(.labels) }
                ForEach(store.visibleSavedViews) { view in
                    Button(view.name) {
                        store.goTo(.saved(view.id ?? -1, view.name))
                    }
                }
            }
            // Slack/Chrome/VS Code convention. System "Paste and Match Style"
            // stays on ⌥⇧⌘V; this is the muscle-memory chord for plain paste
            // in any focused text field (compose, subject, search, settings).
            CommandGroup(after: .pasteboard) {
                Button("Paste without Formatting") {
                    NSApp.sendAction(#selector(NSTextView.pasteAsPlainText(_:)), to: nil, from: nil)
                }
                .keyboardShortcut("v", modifiers: [.command, .shift])
            }
            CommandGroup(after: .sidebar) {
                // ⌃⌘S writes `sidebarHidden` itself, like ←/→, so the menu,
                // the keys and the split view never disagree. Not animated:
                // the sidebar shows and hides at once (DEC-231).
                Button(sidebarHidden ? "Show Sidebar" : "Hide Sidebar") {
                    sidebarHidden.toggle()
                }
                .appShortcut(.sidebar)
                // ⌥⌘0 lives here, not on the toolbar button: every layout
                // rebuilds that button in another column's toolbar, and the
                // key did nothing right after (a fixed title, as the panels).
                Toggle(isOn: Binding(get: { !readingPaneHidden }, set: {
                    // The new layout rebuilds the column that holds a dialog,
                    // with what was typed in it. Any window's: Settings can be
                    // in front of the one with the dialog.
                    if !NSApp.windows.contains(where: { DialogKeyOwnership.owns($0) }) { readingPaneHidden = !$0 }
                })) {
                    Label("Reading Pane", systemImage: "sidebar.trailing")
                        .labelStyle(.titleAndIcon)
                }
                .appShortcut(.readingPane)
                // The other styles have no reading pane.
                .disabled(ThreadOpenStyle.resolved(storedRaw: threadOpenStyleRaw) != .readingPane)
                Divider()
                Button("Increase Text Size") {
                    fontScale = AppFontScale.step(fontScale, direction: 1)
                }
                    .keyboardShortcut("+", modifiers: .command)
                Button("Decrease Text Size") {
                    fontScale = AppFontScale.step(fontScale, direction: -1)
                }
                    .keyboardShortcut("-", modifiers: .command)
                Button("Reset Text Size") { fontScale = AppFontScale.defaultValue }
                    .keyboardShortcut("0", modifiers: .command)
                Divider()
                Button("Reset Sidebar Order") { store.sidebarOrderResetToken &+= 1 }
                Divider()
                // The panels: one fixed title each (macOS remaps a shortcut by
                // the item's title, so it must not change with the state) and
                // a checkmark while open. Each works wherever the focus is.
                if CalendarFeatures.isEnabled {
                    Toggle("Calendar", isOn: Binding(get: { calendarPanelShown }, set: { open in
                        // Closing asks first when the panel's editor holds changes.
                        if open { calendarPanelShown = true } else {
                            CalendarPanelCloseGuard.shared.close { calendarPanelShown = false }
                        }
                    }))
                    .appShortcut(.calendar)
                }
                // ⌥⌘J opens and closes the Chat panel (DEC-118).
                if store.chatButtonShown {
                    Toggle("Chat", isOn: Binding(get: { ChatShell.shared.panelShown },
                                                 set: { _ in ChatShell.shared.toggle() }))
                        .appShortcut(.chat)
                }
                if AIFeatures.isEnabled {
                    Toggle("Ask AI", isOn: Binding(get: { store.showAskAI },
                                                   set: { store.showAskAI = $0 }))
                        .appShortcut(.askAI)
                }
                // As the rail's Contacts button: there where it is (DEC-289).
                if store.contactsButtonShown {
                    Toggle("Contacts", isOn: Binding(get: { ContactsPanelShell.shared.panelShown },
                                                     set: { _ in ContactsPanelShell.shared.toggle() }))
                        .appShortcut(.contacts)
                }
                Divider()
            }
            CommandGroup(after: .help) {
                Button("Keyboard Shortcuts") {
                    if MainWindow.isHidden { MainWindow.show() }
                    store.showShortcutsHelp = true
                }
            }
        }
        Settings {
            SettingsView()
                .environment(store)
                .mailAccentRoot()
        }
        // Closing the last window never quits DreaMail (a WindowGroup app),
        // so the icon also serves while no window is open.
        MenuBarExtra(isInserted: $showMenuBarExtra) {
            MenuBarMenu().environment(store)
        } label: {
            MenuBarLabel().environment(store)
        }
    }
}

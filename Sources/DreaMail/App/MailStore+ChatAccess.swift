import AppKit
import Foundation

/// The Google Chat actions of Settings → Accounts and the Chat polling
/// (behind `ChatFeatures`). Each goes through `ChatIntegration`, the Chat
/// folder's only door. Nothing is logged.
extension MailStore {
    /// Whether any Chat UI is shown: the build switch on, and a real
    /// account (the demo inbox has no Google account behind it).
    var chatUIEnabled: Bool {
        ChatFeatures.isEnabled && !demoMode
    }

    /// The accounts of the context on screen that connected Chat (DEC-289).
    var chatPanelAccounts: [String] {
        RailPanelAccess.chatAccounts(contextAccountIds(in: activeAccountId), demo: demoMode) {
            ChatIntegration.shared.status(for: $0)
        }
    }

    var chatButtonShown: Bool { chatButtonShown(in: activeAccountId) }

    func chatButtonShown(in scope: String?) -> Bool {
        RailPanelAccess.chatShown(contextAccountIds(in: scope), enabled: ChatFeatures.isEnabled, demo: demoMode) {
            ChatIntegration.shared.status(for: $0)
        }
    }

    func connectChat(accountId: String) async {
        guard chatUIEnabled else { return }
        do {
            if try await ChatIntegration.shared.connect(accountId: accountId) {
                showNotice("Google Chat connected for \(accountId)")
            }
        } catch {
            lastError = ChatIntegration.message(for: error)
        }
    }

    func disconnectChat(accountId: String) async {
        guard chatUIEnabled else { return }
        do {
            try await ChatIntegration.shared.disconnect(accountId: accountId)
            showNotice("Google Chat disconnected for \(accountId)")
        } catch {
            lastError = ChatIntegration.message(for: error)
        }
    }

    /// Starts Chat's polling (§9.2), once, with the mail polling: it reads
    /// the panel's state, the app's and the connection's at each tick.
    /// Opening Chat, the app becoming active and waking the Mac poll at
    /// once.
    func startChatSync() {
        guard chatUIEnabled else { return }
        // Created now, not at the first poll: its scheduled messages' timer.
        _ = ChatShell.shared
        let chat = ChatIntegration.shared
        chat.sound = ChatSound(
            viewing: { ChatShell.shared.isViewing($0) },
            quiet: { ChatSound.screenLocked() || NotchCenter.presenting() })
        chat.startSync { [weak self] in
            let shell = ChatShell.shared
            // Not on screen: no read of the open conversation. Another app
            // being frontmost does not stop them (DEC-339).
            let visible = shell.onScreen
            return ChatPollContext(
                accountIds: self?.accounts.map(\.id).filter(ChatFeatures.isOffered(accountId:)) ?? [],
                panelShown: shell.panelVisible && visible, openSpace: shell.openSpace,
                appActive: (NSApp?.isActive ?? true) && visible,
                lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled,
                offline: self?.isOffline ?? true)
        }
        activityObservers.append(NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { _ in
            Task { @MainActor in ChatIntegration.shared.pollNow(); ChatShell.shared.markSeen() }
        })
        // A window shown or covered (the display asleep too): the open
        // conversation's 3 s reads stop or start then, not at the next due time.
        activityObservers.append(NotificationCenter.default.addObserver(
            forName: NSWindow.didChangeOcclusionStateNotification, object: nil, queue: .main
        ) { _ in
            Task { @MainActor in ChatIntegration.shared.wakeSync(); ChatShell.shared.markSeen() }
        })
        // The user looks at another window: its card may show the end.
        activityObservers.append(NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification, object: nil, queue: .main
        ) { _ in
            Task { @MainActor in ChatShell.shared.markSeen() }
        })
        // The screen unlocked: the reads stopped by the lock start again now.
        activityObservers.append(DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main
        ) { _ in
            Task { @MainActor in ChatIntegration.shared.wakeSync(); ChatShell.shared.markSeen() }
        })
        activityObservers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { _ in
            Task { @MainActor in
                // The time asleep is no gap between two reads.
                ChatIntegration.shared.pace.openStopped()
                ChatIntegration.shared.pollNow()
            }
        })
    }

    /// Account removal: the integration's memory of the account goes with
    /// it (DEC-019). The Keychain token goes with the purge.
    func forgetChat(accountId: String) {
        guard ChatFeatures.isEnabled else { return }
        Task { await ChatIntegration.shared.forget(accountId: accountId) }
    }
}

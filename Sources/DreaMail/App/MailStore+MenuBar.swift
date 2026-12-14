import AppKit
import GRDB
import SwiftUI

extension MailStore {
    /// Reads what the menu bar icon shows (`MenuBarContent`): called with
    /// every Dock badge repaint, so its count is the badge's and its list
    /// the conversations the badge counts. Nothing is read while the icon
    /// is off. shortcut: a code past `codeWindow` stays until the next
    /// repaint (any sync or list reload); a timer would drop it on the minute.
    func refreshMenuBar() {
        guard UserDefaults.standard.bool(forKey: MenuBarContent.storageKey) else { return }
        menuBarGeneration += 1
        let generation = menuBarGeneration
        let count = dockBadge.count
        let account = dockBadgeAccount
        let hide = inboxBadgeHideCategories
        let off = categoryRowsOff
        // The demo's clock in UI tests (`AppClock`), which dates the demo mail.
        let now = AppClock.now
        let pool = db
        Task { [weak self] in
            let read = try? await pool.read {
                try MenuBarContent.fetch($0, badgeAccount: account, hideCategories: hide,
                                         categoryRowsOff: off, now: now)
            }
            guard let self, let read, generation == self.menuBarGeneration else { return }
            // Details only where the loaded account still allows them, as for notifications.
            let details = read.details.intersection(
                self.accounts.filter(\.notificationDetails).map(\.id))
            let snapshot = MenuBarContent.snapshot(count: count, unread: read.unread,
                                                   counts: read.counts, accounts: self.accounts,
                                                   recent: read.recent,
                                                   detailAccounts: details, now: now)
            if snapshot != self.menuBar { self.menuBar = snapshot }
        }
    }

    /// An account picked in the Dock or menu bar menu: its Inbox, as a
    /// click on the account rail and then on Inbox.
    func openAccountInbox(_ accountId: String) {
        guard accounts.contains(where: { $0.id == accountId }) else { return }
        setActiveAccount(accountId)
        guard selectedView != .inbox else { return }
        goTo(.inbox)
        // ContentView's onChange reloads too, but only while a window is open.
        reloadThreads()
    }

    /// A conversation picked in the menu bar: the window comes forward on it.
    func openFromMenuBar(threadId: String) {
        guard let thread = try? db.read({ try MailThread.fetchOne($0, key: threadId) })
        else { return }
        openFromOutside(thread)
    }

    /// Opens a conversation picked outside the window (notification, notch
    /// pill, menu bar, Gmail link), as Gmail does: the window comes forward
    /// on the conversation in its own account's Inbox. `openThread` alone
    /// pins the row into whatever list is on screen, which is another
    /// account's, so nothing opened. "All accounts" already holds it.
    func openFromOutside(_ thread: MailThread) {
        MainWindow.show()
        let otherAccount = activeAccountId.map { $0 != thread.accountId } ?? false
        let elsewhere = otherAccount
            || (selectedView != .inbox && !threads.contains { $0.id == thread.id })
        guard elsewhere else { return openThread(thread) }
        if otherAccount { setActiveAccount(thread.accountId, keepView: true) }
        if selectedView != .inbox { goTo(.inbox) }
        // Opened by the reload that lands for the new scope: selecting now
        // would be cleared by ContentView's selectedView onChange.
        pendingThreadRestore = ThreadRestore(threadId: thread.id, view: .inbox,
                                             account: activeAccountId)
    }

    /// UI tests only: `DREAMAIL_DEMO_MENU_BAR_CODE=1` (with `DREAMAIL_UI_TEST=1`,
    /// the UI-test build and the demo inbox) delivers a demo sign-in code
    /// into t2 as new mail, through `DemoArrival`, then shows the icon's
    /// menu content in a panel once the code is in it. macOS draws status
    /// items and their menus outside the app, where XCUITest cannot reach.
    func deliverDemoCodeIfRequested() {
        let env = ProcessInfo.processInfo.environment
        guard demoMode, env["DREAMAIL_UI_TEST"] == "1",
              UITestIdentity.isUITestBundle(Bundle.main.bundleIdentifier),
              env["DREAMAIL_DEMO_MENU_BAR_CODE"] == "1", Self.menuBarPreview == nil else { return }
        let id = "\(DemoSeed.account):t2"
        guard (try? DemoArrival.deliver(db, threadId: id,
                                        snippet: "Your sign-in code is 482913.")) == true
        else { return }
        applyThreadContentChange(.threads([id]))
        reloadThreads()
        Task { [weak self] in
            var tries = 0
            while self?.menuBar.code == nil, tries < 40 {
                tries += 1
                try? await Task.sleep(for: .milliseconds(250))
            }
            guard let self, UserDefaults.standard.bool(forKey: MenuBarContent.storageKey)
            else { return }
            let panel = NSPanel(contentRect: NSRect(x: 80, y: 80, width: 380, height: 360),
                                styleMask: [.titled], backing: .buffered, defer: false)
            panel.isReleasedWhenClosed = false
            panel.contentView = NSHostingView(rootView: VStack(alignment: .leading) {
                MenuBarMenu()
            }.padding().environment(self))
            panel.orderFront(nil)
            Self.menuBarPreview = panel
        }
    }

    /// The UI-test panel above, kept alive while it shows.
    @MainActor static var menuBarPreview: NSPanel?
}

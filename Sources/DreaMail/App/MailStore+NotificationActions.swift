import AppKit
import GRDB

extension MailStore {
    /// Hands the notification actions to this store (`NotificationPresenter`).
    func installNotificationActions() {
        Notifier.presenter.handler = { [weak self] action, id in
            self?.handleNotification(action, requestId: id)
        }
        NotchCenter.shared.store = self
        runDemoNotificationActionsIfRequested()
        showDemoNotchIfRequested()
        deliverDemoCodeIfRequested()
    }

    /// Runs what the user picked on the notification `requestId` (DEC-217),
    /// through the same store operations as the window, Gmail sync and
    /// offline queue included, then withdraws the notification. Only `.open`
    /// brings DreaMail forward.
    func handleNotification(_ action: NotificationActions.Action, requestId: String) {
        if NotificationContent.isChat(requestId) { return openChatNotification(requestId) }
        let pool = db
        // Removed accounts are not candidates: nothing of theirs is acted on.
        let accountIds = accounts.map(\.id)
        Task { [weak self] in
            let thread: MailThread? = (try? await pool.read { db in
                guard let target = NotificationActions.target(
                    of: requestId, accounts: accountIds,
                    threadIds: { account in
                        (try? String.fetchAll(db, sql: "SELECT id FROM thread WHERE accountId = ?",
                                              arguments: [account])) ?? []
                    }) else { return nil }
                return try MailThread.fetchOne(db, key: target.threadId)
            }) ?? nil
            guard let self, !self.isShuttingDown else { return }
            // macOS takes an answered notification away itself; withdrawing
            // would also drop a later message's pill (`NotchQueue.push`).
            if case .reply = action {} else {
                Notifier.removeNotifications(withIdentifiers: [requestId])
            }
            guard let thread else {
                if action == .open { MainWindow.show() }
                return
            }
            self.perform(action, on: thread)
        }
    }

    private func perform(_ action: NotificationActions.Action, on thread: MailThread) {
        switch action {
        case .open:
            openFromOutside(thread)
        case .archive:
            archive(thread)
        case .trash:
            trash(thread)
        case .markRead:
            if thread.isUnread { setRead(thread, read: true) }
        case .copyCode:
            guard let code = VerificationCode.find(in: thread.subject + "\n" + thread.snippet)
            else { return }
            NotificationActions.copyConcealed(code)
            trashCodeMail(threadId: thread.id, code: code)
        case .reply(let text, let message):
            replyFromNotification(thread, text: text, message: message)
        }
    }

    /// "Copy sign-in codes as they arrive" (DEC-222): copies the newest new
    /// mail's code and marks its item, so the alert says "Code copied".
    func autoCopyCode(_ items: inout [NotificationContent.MailItem]) {
        let on = NotificationActions.autoCopyOn()
        guard let code = NotificationActions.autoCopy(&items, enabled: on),
              let threadId = items.first(where: \.codeCopied)?.threadId else { return }
        NotificationActions.copyConcealed(code)
        // The user may not have read the code yet: its mail goes to Trash
        // only once the menu bar stops offering the code (DEC-248).
        codeTrashTasks[threadId]?.cancel()
        codeTrashTasks[threadId] = Task { [weak self] in
            try? await Task.sleep(for: .seconds(MenuBarContent.codeWindow))
            guard !Task.isCancelled else { return }
            self?.trashCodeMail(threadId: threadId, code: code)
        }
    }

    /// "Delete code mails after copying" (DEC-248, DEC-294): after `code`
    /// was copied from thread `threadId`, moves the message of that thread
    /// that carries it to Trash through `trashMessage`, undo included, when
    /// the setting is on and a message, read again from the database, still
    /// holds that code. Never deletes for good.
    func trashCodeMail(threadId: String, code: String) {
        codeTrashTasks.removeValue(forKey: threadId)?.cancel()
        let pool = db
        Task { [weak self] in
            let messages = (try? await pool.read {
                try Message.filter(Column("threadId") == threadId).fetchAll($0)
            }) ?? []
            guard let self, !self.isShuttingDown, let first = messages.first,
                  self.accounts.contains(where: { $0.id == first.accountId }),
                  let message = NotificationActions.messageToTrash(
                      after: code, in: messages, accountId: first.accountId,
                      enabled: UserDefaults.standard.bool(forKey: NotificationActions.deleteAfterCopyKey))
            else { return }
            // The code mail only; the last live message takes the
            // conversation with it, with that action's undo (DEC-081).
            self.trashMessage(message)
        }
    }

    /// The name the pill shows for an account (DEC-228); the address when
    /// it is no longer listed.
    func accountTitle(_ accountId: String) -> String {
        accounts.first { $0.id == accountId }.map(AccountLabelColor.title) ?? accountId
    }

    /// "Send test notification" (DEC-228): an invented mail in the chosen
    /// style, with the privacy setting of the account in view (else the
    /// first). Nothing behind it: no thread, no account data. The pill's
    /// actions only close it; the macOS one offers no actions.
    func sendTestNotification() {
        let account = accounts.first { $0.id == activeAccountId } ?? accounts.first
        let id = account?.id ?? ""
        let title = account.map(AccountLabelColor.title) ?? "DreaMail"
        let detailed = account?.notificationDetails ?? false
        if NotificationStyle.current() == .notch, !NotchCenter.targets().isEmpty {
            NotchCenter.shared.show([.sample(accountId: id, accountTitle: title, detailed: detailed)])
            Task { await NotchSound.play() }
            return
        }
        var item = NotchPill.sampleItem
        item.accountId = id
        guard var request = NotificationContent.newMail(
            [item], detailAccounts: detailed ? [id] : []).first else { return }
        request.id = "sample"
        request.category = nil
        Notifier.notify(request)
    }

    /// A plain Reply typed in a notification goes through `queueSend`, so the
    /// undo-send window, the outbox and the offline queue apply as for
    /// compose. Only for an account that shows sender and subject (the only
    /// one offered Reply). An encrypted original, or an account that signs or
    /// encrypts by default, opens compose with the text instead: signing
    /// and encrypting need the window. It answers the message the alert
    /// showed (`message`); when that is unknown or gone, compose opens too.
    func replyFromNotification(_ thread: MailThread, text: String, message: String?) {
        let messages = TrashedMessages.withoutSpam(messages(inThread: thread.id))
            .filter { !$0.labelIds.split(separator: " ").contains("DRAFT") }
        let shown = NotificationActions.shownMessage(message, in: messages)
        guard accounts.first(where: { $0.id == thread.accountId })?.notificationDetails == true,
              let original = shown ?? messages.last
        else { return }
        if shown == nil || replyNeedsCompose(to: original) {
            MainWindow.show()
            // Opens in its account's context, as Gmail's notification opens
            // that account's tab; "All accounts" shows it already (DEC-288).
            if let active = activeAccountId, active != thread.accountId {
                setActiveAccount(thread.accountId)
            }
            openCompose(ComposeRequest(replyTo: original, prefillBody: text))
            return
        }
        let accountAddresses = ownAddresses(ofAccount: thread.accountId)
        guard let reply = NotificationActions.reply(
            text: text, to: original, ownAddresses: ownEmailAddresses,
            accountAddresses: accountAddresses,
            signature: { [weak self] from in
                self?.defaultSignature(use: .reply, accountId: thread.accountId,
                                       email: from.isEmpty ? thread.accountId : from)
            }) else { return }
        queueSend(PendingSend(
            accountId: thread.accountId, fromEmail: reply.fromEmail,
            to: reply.to, cc: "", bcc: "", subject: reply.subject, body: reply.body,
            replyTo: original, forward: false, attachments: [], replacingDraft: nil,
            signatureStyle: reply.signatureStyle))
    }

    /// UI tests only: `DREAMAIL_DEMO_NOTCH=t1` (with `DREAMAIL_UI_TEST=1`,
    /// the UI-test build and the demo inbox) shows that demo conversation's
    /// pill as new mail would, in the notch `DREAMAIL_UI_TEST_NOTCH_SCREEN=1`
    /// simulates. `t1:detailed` first turns the demo account's "Show sender
    /// and subject in notifications" on, through the real setting. `chat` (a
    /// build with Chat): the first unread demo conversation's pill.
    private func showDemoNotchIfRequested() {
        let env = ProcessInfo.processInfo.environment
        guard demoMode, env["DREAMAIL_UI_TEST"] == "1",
              UITestIdentity.isUITestBundle(Bundle.main.bundleIdentifier),
              let raw = env["DREAMAIL_DEMO_NOTCH"], !raw.isEmpty else { return }
        let parts = raw.split(separator: ":").map(String.init)
        // `t1,t2`: several pills, the first shown and the others waiting.
        let keys = parts[0].split(separator: ",").map { "\(DemoSeed.account):\($0)" }
        if parts.last == "detailed" { setNotificationDetails(DemoSeed.account, true) }
        if parts[0] == "chat" { return showDemoChatNotch(detailed: parts.last == "detailed") }
        let pool = db
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(2))
            let found = try? await pool.read { db -> ([MailThread], Set<String>, [String: String]) in
                let threads = try keys.compactMap { try MailThread.fetchOne(db, key: $0) }
                return (threads, NotificationContent.detailAccounts(db),
                        try NotificationActions.shownMessageIds(db, threads: threads))
            }
            guard let self, let (threads, details, shown) = found, !threads.isEmpty else { return }
            // The demo inbox holds no code: `DREAMAIL_DEMO_NOTCH_CODE` is
            // text to find one in, as in a mail's preview (first pill only).
            var items = threads.enumerated().map { i, thread in
                let text = i == 0 ? env["DREAMAIL_DEMO_NOTCH_CODE"] : nil
                return NotificationContent.MailItem(
                    accountId: thread.accountId, threadId: thread.id, sender: thread.fromDisplay,
                    subject: thread.subject,
                    code: VerificationCode.find(in: text ?? thread.subject + "\n" + thread.snippet),
                    messageId: shown[thread.id])
            }
            self.autoCopyCode(&items)
            NotchCenter.shared.show(zip(items, threads).map { item, thread in
                NotchPill.mail(item, preview: thread.snippet,
                               detailed: details.contains(thread.accountId),
                               accountTitle: self.accountTitle(thread.accountId))
            })
        }
    }

    /// UI tests only: `DREAMAIL_DEMO_NOTIFICATION_ACTIONS=archive:t5,markRead:t1`
    /// (with `DREAMAIL_UI_TEST=1`, the UI-test build and the demo inbox) runs
    /// those actions on the demo conversations as a notification would,
    /// through `handleNotification`, once the inbox has loaded.
    private func runDemoNotificationActionsIfRequested() {
        let env = ProcessInfo.processInfo.environment
        guard demoMode, env["DREAMAIL_UI_TEST"] == "1",
              UITestIdentity.isUITestBundle(Bundle.main.bundleIdentifier),
              let raw = env["DREAMAIL_DEMO_NOTIFICATION_ACTIONS"] else { return }
        let picks: [(NotificationActions.Action, String)] = raw.split(separator: ",").compactMap {
            let pair = $0.split(separator: ":", maxSplits: 1).map(String.init)
            guard pair.count == 2 else { return nil }
            let action: NotificationActions.Action? = switch pair[0] {
            case "archive": .archive
            case "trash": .trash
            case "markRead": .markRead
            default: nil
            }
            guard let action else { return nil }
            guard let id = NotificationContent.threadIdentifiers(
                accountId: DemoSeed.account, threadId: "\(DemoSeed.account):\(pair[1])").first
            else { return nil }
            return (action, id)
        }
        Task { [weak self] in
            // Past the first list load, so the test sees the rows change.
            try? await Task.sleep(for: .seconds(3))
            for (action, id) in picks { self?.handleNotification(action, requestId: id) }
        }
    }
}

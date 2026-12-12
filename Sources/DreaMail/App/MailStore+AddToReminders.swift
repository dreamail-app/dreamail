import AppKit
import SwiftUI

extension MailStore {
    /// What `⇧T` acts on: the checked conversations, else the focused one.
    var reminderTargets: [MailThread] {
        if !checkedThreadIds.isEmpty { return checkedThreadsInOrder }
        return selectedThread.map { [$0] } ?? []
    }

    /// Gmail's "Add to Tasks", into Apple's Reminders (DEC-224): one
    /// reminder per conversation, then a toast whose Undo deletes them.
    func addToReminders(_ threads: [MailThread], due: ReminderDue = .none) {
        guard !threads.isEmpty else { return }
        let detailed = Set(accounts.filter(\.notificationDetails).map(\.id))
        let drafts = threads.map {
            ReminderDraft.make(subject: $0.subject, sender: $0.fromDisplay, snippet: $0.snippet,
                               encrypted: $0.isEncrypted, accountEmail: $0.accountId,
                               gmailThreadId: $0.gmailThreadId,
                               detailed: detailed.contains($0.accountId), due: due)
        }
        let store = reminderStore
        Task { @MainActor [weak self] in
            guard await store.requestAccess() == .granted else {
                Self.explainRemindersDenied()
                return
            }
            guard let self else { return }
            do {
                let ids = try store.addAll(drafts)
                self.offerUndo(ids.count == 1 ? "Added to Reminders" : "\(ids.count) added to Reminders") {
                    store.removeAll(ids)
                }
            } catch {
                self.lastError = "Could not add to Reminders: \(error.localizedDescription)"
            }
        }
    }

    /// Access refused (now or earlier): only System Settings can change it.
    private static func explainRemindersDenied() {
        let alert = NSAlert()
        alert.messageText = "DreaMail can't add reminders"
        alert.informativeText = "Allow DreaMail in System Settings ▸ Privacy & Security ▸ Reminders, then try again."
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn,
              let url = EventKitReminderStore.settingsURL else { return }
        NSWorkspace.shared.open(url)
    }

    func dismissReminderDatePicker() {
        guard reminderDateTargets != nil else { return }
        var t = Transaction()
        t.disablesAnimations = true
        withTransaction(t) { mailboxOverlay = nil }
    }
}

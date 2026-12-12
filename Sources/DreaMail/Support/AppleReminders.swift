import EventKit
import Foundation

/// "Add to Reminders", DreaMail's version of Gmail's "Add to Tasks" (`⇧T`,
/// DEC-224): a conversation becomes a reminder in Apple's Reminders, in the
/// default list, with a link back to the conversation.

/// What one reminder carries, built from a conversation.
struct ReminderDraft: Equatable {
    var title: String
    var notes: String
    var url: URL?
    var due: DateComponents?
    /// A due time also rings, as a Gmail task with a time notifies.
    var alarm: Date?

    static let snippetLimit = 200

    /// Title: the subject. Notes: sender and a short snippet only when the
    /// account shows sender and subject in notifications (`detailed`,
    /// DEC-014, DEC-056); then the link, which Reminders makes clickable
    /// (its URL field is not shown on every device).
    static func make(subject: String, sender: String, snippet: String, encrypted: Bool,
                     accountEmail: String, gmailThreadId: String, detailed: Bool,
                     due: Date?, calendar: Calendar = .current) -> ReminderDraft {
        let title = subject.trimmingCharacters(in: .whitespacesAndNewlines)
        // The app's own link, with Gmail's as the fallback for odd ids.
        let url = DreaMailDeepLinks.threadURL(accountEmail: accountEmail, token: gmailThreadId)
            ?? GmailWebLinks.threadURL(accountEmail: accountEmail, gmailThreadId: gmailThreadId)
        var lines: [String] = []
        if detailed {
            let from = sender.trimmingCharacters(in: .whitespacesAndNewlines)
            if !from.isEmpty { lines.append("From: \(from)") }
            // An encrypted conversation's snippet is ciphertext, never shown.
            let text = encrypted ? "" : snippet.trimmingCharacters(in: .whitespacesAndNewlines)
            if !text.isEmpty {
                lines.append(text.count > snippetLimit
                             ? String(text.prefix(snippetLimit)) + "…" : text)
            }
        }
        if let url { lines.append(url.absoluteString) }
        return ReminderDraft(title: title.isEmpty ? "(no subject)" : title,
                             notes: lines.joined(separator: "\n"), url: url,
                             due: due.map {
                                 calendar.dateComponents([.year, .month, .day, .hour, .minute], from: $0)
                             }, alarm: due)
    }
}

enum ReminderAccess { case granted, denied }

enum ReminderStoreError: LocalizedError {
    case noDefaultList
    var errorDescription: String? {
        "Reminders has no default list. Choose one in Reminders ▸ Settings."
    }
}

/// Where reminders go: EventKit in the app, an in-memory list in the demo
/// inbox and in tests, so neither asks for access or touches real data.
@MainActor
protocol ReminderStore: AnyObject {
    func requestAccess() async -> ReminderAccess
    /// Saves the reminder; returns its identifier, for Undo.
    func add(_ draft: ReminderDraft) throws -> String
    func remove(id: String) throws
}

extension ReminderStore {
    /// Adds every draft, or none: a failure removes the ones already saved,
    /// so a half-done batch never stays behind without an Undo.
    func addAll(_ drafts: [ReminderDraft]) throws -> [String] {
        var ids: [String] = []
        do {
            for draft in drafts { ids.append(try add(draft)) }
        } catch {
            removeAll(ids)
            throw error
        }
        return ids
    }

    /// Undo: best effort, a reminder already deleted in Reminders is skipped.
    func removeAll(_ ids: [String]) {
        for id in ids { try? remove(id: id) }
    }
}

/// The demo inbox's Reminders.
@MainActor
final class InMemoryReminderStore: ReminderStore {
    private(set) var reminders: [String: ReminderDraft] = [:]

    func requestAccess() async -> ReminderAccess { .granted }

    func add(_ draft: ReminderDraft) throws -> String {
        let id = UUID().uuidString
        reminders[id] = draft
        return id
    }

    func remove(id: String) throws { reminders[id] = nil }
}

/// Apple's Reminders, through EventKit. Full access: write-only access does
/// not exist for reminders, and Undo has to find the reminder again.
@MainActor
final class EventKitReminderStore: ReminderStore {
    private let store = EKEventStore()

    func requestAccess() async -> ReminderAccess {
        switch EKEventStore.authorizationStatus(for: .reminder) {
        case .fullAccess:
            return .granted
        case .notDetermined:
            let granted = (try? await store.requestFullAccessToReminders()) ?? false
            return granted ? .granted : .denied
        default:
            return .denied
        }
    }

    func add(_ draft: ReminderDraft) throws -> String {
        guard let list = store.defaultCalendarForNewReminders() else {
            throw ReminderStoreError.noDefaultList
        }
        let reminder = EKReminder(eventStore: store)
        reminder.calendar = list
        reminder.title = draft.title
        reminder.notes = draft.notes.isEmpty ? nil : draft.notes
        reminder.url = draft.url
        reminder.dueDateComponents = draft.due
        if let alarm = draft.alarm { reminder.addAlarm(EKAlarm(absoluteDate: alarm)) }
        try store.save(reminder, commit: true)
        return reminder.calendarItemIdentifier
    }

    func remove(id: String) throws {
        guard let reminder = store.calendarItem(withIdentifier: id) as? EKReminder else { return }
        try store.remove(reminder, commit: true)
    }

    /// System Settings ▸ Privacy & Security ▸ Reminders.
    static let settingsURL = URL(string:
        "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders")
}

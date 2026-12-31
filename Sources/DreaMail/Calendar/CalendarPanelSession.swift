import Foundation
import Observation

/// What the Calendar panel must not lose when it is rebuilt: the event being
/// written, the questions and the write that follow "Save", the day shown
/// and what Google answered for it. Another layout (a window resized past three panes, split compose,
/// the reading pane shown or hidden, a conversation in full) puts the panel
/// in another column as a new view; the main window keeps this one object
/// until the panel closes.
@MainActor
@Observable
final class CalendarPanelSession {
    var dayStart = Calendar.current.startOfDay(for: Date())
    /// A day outside the cached window, read online: kept for that day and
    /// view, so the panel's other updates do not ask Google again. A write
    /// drops it, also when a layout change rebuilt the panel meanwhile.
    var remoteDay: (key: RemoteKey, records: [CalendarPanelEventRecord])?
    /// The large editor.
    var sheet: Editing?
    /// The editor in the panel, in place of the day (DEC-129): "+", a
    /// click, double click or drag on an empty slot (DEC-132), Edit and
    /// "Create event" from a message open it. Its ↗ is Gmail's "More
    /// options": the large editor (`sheet`).
    var inline: Editing?
    var pendingPrompt: CalendarGuestPrompt?
    var pendingWrite: PendingWrite?
    /// The guest prompt is up; `promptAnswer` is its button's choice, read
    /// once it has gone (nil: "Back", Esc, or closed another way).
    var promptShown = false
    var promptAnswer: CalendarSendUpdates?
    var writing = false
    var writeMessage: String?
    /// "This event / All events" before a write on a series (§10.5).
    var scopeQuestion: PendingWrite?
    var scopeShown = false
    var scopeChoice: CalendarRecurrenceScope?
    /// The edit changes the series' calendar or rule: "All events" only.
    var scopeAllOnly = false
    /// PR 5: "This and following events" is in the dialog (an edit or a
    /// delete the user may split, not on the series' first event).
    var followingOffered = false
    /// Events after this one changed on their own (DEC-126): the dialog
    /// warns that the split does not keep their changes.
    var followingChanged: Int?
    /// Google is being asked what the dialog offers: another write waits.
    var askingScope = false

    struct RemoteKey: Hashable {
        var day: Date
        var scope: String?
        var accounts: [String]
    }

    /// Where the editor is: the Calendar panel in place of the day, or the
    /// large editor in a sheet.
    enum EditorLayout { case panel, sheet }

    struct Editing: Identifiable {
        let id = UUID()
        var draft: CalendarEventDraft
        /// The guests field's text not yet a chip.
        var guestInput = ""
        /// As the editor first opened: Cancel asks only when it changed.
        var initial: CalendarEventDraft
        /// Nil for a new event.
        var original: CalendarPanelEventRecord?
        var layout: EditorLayout
        /// The cursor is in the title, or goes there when the editor
        /// appears: at once for a new event. A rebuilt panel takes the
        /// keyboard only if it had it.
        var titleFocused: Bool
        /// A line under the description ("Create event" from an encrypted
        /// message).
        var notice: String?

        init(draft: CalendarEventDraft, original: CalendarPanelEventRecord?, layout: EditorLayout,
             notice: String? = nil) {
            self.draft = draft
            initial = draft
            self.original = original
            self.layout = layout
            titleFocused = original == nil
            self.notice = notice
        }
    }

    struct PendingWrite {
        enum Kind {
            case create(CalendarEventDraft)
            case update(CalendarPanelEventRecord, CalendarEventDraft)
            case delete(CalendarPanelEventRecord)
            case respond(CalendarPanelEventRecord, CalendarResponse)
        }
        var kind: Kind
        /// The editor to reopen on "Back to editing".
        var editing: Editing?
        /// On an instance of a series: the instance or the whole series.
        var scope: CalendarRecurrenceScope = .thisEvent
        /// A drag's event: drawn at its new time until the write ends.
        var dragged: String?

        var record: CalendarPanelEventRecord? {
            switch kind {
            case .create: return nil
            case .update(let record, _), .delete(let record), .respond(let record, _): return record
            }
        }
    }

    /// The editor, in the panel or expanded, differs from how it opened, a
    /// guest still being typed included.
    var editorHasChanges: Bool {
        guard let open = inline ?? sheet else { return false }
        var draft = open.draft
        draft.guests = CalendarGuestChips.guests(chips: draft.guests, typed: open.guestInput)
        return CalendarEventDraft.hasUnsavedChanges(from: open.initial, to: draft)
    }

    /// The editor again where it was, with what was typed.
    func reopen(_ editing: Editing) {
        switch editing.layout {
        case .panel: inline = editing
        case .sheet: sheet = editing
        }
    }

    /// A new panel view took over. The large editor and a question after
    /// "Save" went with the old view's window sheet: what was typed is back
    /// in the panel's editor, and nothing is written.
    func resume() {
        if var editing = sheet ?? pendingWrite?.editing ?? scopeQuestion?.editing {
            editing.layout = .panel
            inline = editing
        }
        sheet = nil
        pendingWrite = nil
        promptShown = false
        scopeQuestion = nil
        scopeShown = false
    }

    /// "Deleted means gone" (DEC-019): the account was removed, or its
    /// Calendar disconnected. Its event leaves the editor and the questions.
    func forget(accountId: String) {
        func isGone(_ editing: Editing?) -> Bool { editing?.draft.accountId == accountId }
        func isGone(_ write: PendingWrite?) -> Bool {
            write?.record?.accountId == accountId || isGone(write?.editing)
        }
        if isGone(inline) { inline = nil }
        if isGone(sheet) { sheet = nil }
        if isGone(pendingWrite) {
            pendingWrite = nil
            pendingPrompt = nil
            promptShown = false
        }
        if isGone(scopeQuestion) {
            scopeQuestion = nil
            scopeShown = false
        }
        remoteDay = nil
    }
}

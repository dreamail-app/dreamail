import Foundation
import Observation

/// The Calendar panel's editor holds changes (DEC-129): whatever would close
/// the panel with it (the panel's button, ⌥⌘K, Ask AI opening, ⌘W or the
/// window's close button) asks Gmail's "Discard unsaved changes?" first,
/// as Cancel, Esc and the editor's x do. The main window shows the question
/// while `pending` is set and answers with `discard()` or `keep()`. The
/// Contacts panel has one of its own for "Edit contact".
@MainActor
@Observable
final class CalendarPanelCloseGuard {
    static let shared = CalendarPanelCloseGuard()

    /// Set by the main window while the editor's draft differs from how it opened.
    @ObservationIgnored var editorHasChanges = false
    /// The close waiting for an answer; non-nil while the question is up.
    private(set) var pending: (() -> Void)?
    @ObservationIgnored private var onKeep: (() -> Void)?
    /// The panel session of the window being closed, for its identity only:
    /// just that window asks. Nil for the panel's own closes, which are
    /// every main window's.
    private var session: AnyObject?

    /// The main window with `session` shows the question.
    func asks(_ session: AnyObject) -> Bool {
        pending != nil && (self.session == nil || self.session === session)
    }

    /// Close now when nothing would be lost, else ask first. `onKeep`
    /// undoes what started the close (Ask AI opening) when the user keeps
    /// editing.
    func close(for session: AnyObject? = nil, _ action: @escaping () -> Void,
               onKeep: (() -> Void)? = nil) {
        guard editorHasChanges else { action(); return }
        self.session = session
        pending = action
        self.onKeep = onKeep
    }

    /// "Discard": the changes go, the close goes on.
    func discard() {
        let action = pending
        pending = nil
        session = nil
        onKeep = nil
        editorHasChanges = false
        action?()
    }

    /// "Cancel": back to the editor, nothing closed.
    func keep() {
        guard pending != nil else { return }
        let undo = onKeep
        pending = nil
        session = nil
        onKeep = nil
        undo?()
    }
}

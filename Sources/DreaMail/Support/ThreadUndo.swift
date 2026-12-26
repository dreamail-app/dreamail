import Foundation

/// The local and Gmail sides of the undoable triage actions, and of their
/// undo. Pure so the round trip is tested against the database.
///
/// Two constraints shape the undo:
/// - `OptimisticThreadWrite` persists only the columns that differ from its
///   base, so the undo must start from the post-action copy (`acted`). From
///   the pre-action snapshot no column differs and the row keeps the action.
/// - The undo restores INBOX only when the thread had it. A thread trashed
///   from All Mail, Sent or a search goes back where it was, not to the inbox.
enum ThreadUndo {
    enum Action: Equatable {
        case archive
        case trash
        case spam
        case notSpam
        case snooze(until: Date)
    }

    struct Plan {
        let acted: MailThread
        let actRemote: RemoteThreadChange
        let restored: MailThread
        let undoRemote: RemoteThreadChange
    }

    // MARK: - Action

    static func apply(_ action: Action, _ t: inout MailThread) {
        switch action {
        case .archive:
            // Inbox only: the read state stays, as in Gmail web (DEC-264).
            t.inInbox = false
        case .trash:
            // Keep labelIds and the denormalized flags coherent so search
            // filters on inTrash and labelIds-based UI agree.
            t.applyLabelMutation(add: ["TRASH"], remove: ["INBOX"])
        case .spam:
            t.applyLabelMutation(add: ["SPAM"], remove: ["INBOX"])
        case .notSpam:
            t.applyLabelMutation(add: ["INBOX"], remove: ["SPAM"])
        case .snooze(let until):
            t.snoozeUntil = until
            t.inInbox = false
        }
    }

    /// Wake or unsnooze: back to the Inbox now. INBOX goes into `labelIds`
    /// too, not only the flag: a re-snooze before the next sync then still
    /// reads as "archive not confirmed yet", instead of a stale label set
    /// without INBOX that a sync would take for "moved back to Inbox" and
    /// clear the new date (`SyncEngine.preservedSnoozeUntil`).
    static func unsnooze(_ t: inout MailThread) {
        t.snoozeUntil = nil
        t.applyLabelMutation(add: ["INBOX"])
    }

    static func remote(_ action: Action) -> RemoteThreadChange {
        switch action {
        case .archive: return .modify(remove: ["INBOX"])
        case .trash: return .trash
        case .spam: return .modify(add: ["SPAM"], remove: ["INBOX"])
        case .notSpam: return .modify(add: ["INBOX"], remove: ["SPAM"])
        case .snooze: return .modify(remove: ["INBOX"])
        }
    }

    /// A snooze's Gmail side: nothing for a conversation not in the Inbox.
    /// Queued offline, the removal would cancel out with the INBOX its wake
    /// adds (`RemoteThreadChange.merged`), and Gmail would never get that.
    static func snoozeRemote(_ t: MailThread) -> RemoteThreadChange {
        .modify(remove: t.inInbox ? ["INBOX"] : [])
    }

    // MARK: - Undo

    /// Local undo. `t` must be the post-action copy; `wasInInbox` comes from
    /// the pre-action snapshot.
    static func restore(_ action: Action, wasInInbox: Bool, _ t: inout MailThread) {
        let inbox: Set<String> = wasInInbox ? ["INBOX"] : []
        switch action {
        case .archive:
            t.inInbox = wasInInbox
        case .trash:
            t.applyLabelMutation(add: inbox, remove: ["TRASH"])
        case .spam:
            t.applyLabelMutation(add: inbox, remove: ["SPAM"])
        case .notSpam:
            t.applyLabelMutation(add: ["SPAM"], remove: ["INBOX"])
        case .snooze:
            t.snoozeUntil = nil
            t.inInbox = wasInInbox
        }
    }

    /// A thread's messages just before a trash (Gmail ids, drafts left out).
    struct TrashState: Equatable, Sendable {
        var liveIds: [String]
        var trashedIds: [String]
    }

    /// Undo of a trash. `threads.trash` reaches every message Gmail holds,
    /// including ones this Mac does not store (pruned by date, or arrived
    /// after the last sync), so the undo always un-trashes the whole
    /// thread: no mail the trash reached can stay behind in Gmail's Trash.
    /// When the thread already had trashed messages, those are put back in
    /// the trash afterwards (deleted earlier: they stay deleted).
    /// - Nothing trashed before, or unknown state (nil): the thread-level
    ///   un-trash alone, as before.
    /// - A conversation entirely in the trash is never trashed again
    ///   (`MailStore.trash`), so there is no undo for it to get wrong.
    /// Queued with a trash not sent yet, the pair folds so the trash is
    /// never sent (`RemoteThreadChange.merged`).
    static func undoTrashRemote(wasInInbox: Bool, before: TrashState?) -> RemoteThreadChange {
        let untrash = undoRemote(.trash, wasInInbox: wasInInbox)
        guard let before, !before.trashedIds.isEmpty else { return untrash }
        let inbox = wasInInbox ? ["INBOX"] : []
        return .sequence([untrash, .modifyMessages(ids: before.trashedIds, add: ["TRASH"], remove: inbox)])
    }

    /// Gmail side of the undo. Can be empty (archive or snooze of a thread
    /// that had no INBOX): the caller must not send an empty modify.
    static func undoRemote(_ action: Action, wasInInbox: Bool) -> RemoteThreadChange {
        let inbox = wasInInbox ? ["INBOX"] : []
        switch action {
        case .archive, .snooze: return .modify(add: inbox)
        case .trash: return .modify(add: inbox, remove: ["TRASH"])
        case .spam: return .modify(add: inbox, remove: ["SPAM"])
        case .notSpam: return .modify(add: ["SPAM"], remove: ["INBOX"])
        }
    }

    /// Gmail side of the undo of "Report spam" and "Not spam": the messages
    /// that were spam before go back to Spam, the others stay out of it.
    /// `spamIds`: `BlockedArrivals.spamIds`; nil is a conversation all in
    /// Spam. Nil on a live one with spam in it (the read failed): no undo, a
    /// conversation-wide change would move the wrong messages.
    /// shortcut: a spam message Gmail has and this Mac does not comes out of
    /// Spam with the others; list the thread's ids from Gmail if it is seen.
    static func undoSpamRemote(_ action: Action, original: MailThread,
                               spamIds: [String]?) -> RemoteThreadChange? {
        if spamIds == nil, original.hasSpam, !original.inSpam { return nil }
        let inbox = original.inInbox ? ["INBOX"] : []
        let base: RemoteThreadChange
        if spamIds == nil, original.inSpam {
            // Reported when it was all spam already: nothing to undo.
            return action == .spam ? .modify() : undoRemote(action, wasInInbox: original.inInbox)
        } else if action == .spam {
            base = undoRemote(action, wasInInbox: original.inInbox)
        } else {
            base = .modify(remove: original.inInbox ? [] : ["INBOX"])
        }
        return .ordered([base, .modifyMessages(ids: spamIds ?? [], add: ["SPAM"],
                                               remove: action == .spam ? inbox : ["INBOX"])])
    }

    /// Its local side; `t` is the post-action copy.
    static func restoreSpam(_ action: Action, original: MailThread, _ t: inout MailThread) {
        restore(action, wasInInbox: original.inInbox, &t)
        t.applyLabelMutation(add: Set((original.inInbox ? ["INBOX"] : []) + (original.hasSpam ? ["SPAM"] : [])),
                             remove: original.hasSpam ? [] : ["SPAM"])
        t.inSpam = original.inSpam
    }

    /// Bulk undo: one group per pre-action inbox state, because one bulk
    /// mutation carries one Gmail change. `acted` are the post-action copies
    /// (the diff base); `originals` are the pre-action snapshots. List order
    /// is kept inside each group; empty groups are dropped.
    static func undoGroups(
        acted: [MailThread], originals: [MailThread]
    ) -> [(wasInInbox: Bool, threads: [MailThread])] {
        let inboxIds = Set(originals.lazy.filter(\.inInbox).map(\.id))
        let inInbox = acted.filter { inboxIds.contains($0.id) }
        let outside = acted.filter { !inboxIds.contains($0.id) }
        var groups: [(wasInInbox: Bool, threads: [MailThread])] = []
        if !inInbox.isEmpty { groups.append((true, inInbox)) }
        if !outside.isEmpty { groups.append((false, outside)) }
        return groups
    }

    /// The whole round trip for one thread.
    static func plan(_ action: Action, original: MailThread) -> Plan {
        var acted = original
        apply(action, &acted)
        var restored = acted
        restore(action, wasInInbox: original.inInbox, &restored)
        return Plan(acted: acted, actRemote: remote(action),
                    restored: restored,
                    undoRemote: undoRemote(action, wasInInbox: original.inInbox))
    }
}

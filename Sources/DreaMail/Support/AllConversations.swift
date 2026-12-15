import Foundation

/// Gmail web's "Select all N conversations" (DEC-262). The select-all box
/// checks the rows the list has loaded (Gmail's "page"); a banner then
/// offers every conversation of the view or search. A bulk action on all of
/// them asks first, then goes to Gmail one conversation at a time through
/// `GmailFilterApply` (as DEC-213), so it reaches mail this Mac never
/// synced. No undo, as in Gmail: the confirm is the safeguard.
/// Pure parts only, so hostless tests pin them.
enum AllConversations {
    /// N: exact (a label's `threadsTotal`; in the demo, the local count) or
    /// Gmail's `resultSizeEstimate`, written "about N".
    struct Count: Equatable, Sendable {
        var value: Int
        var estimate: Bool

        static func + (a: Count, b: Count) -> Count {
            Count(value: a.value + b.value, estimate: a.estimate || b.estimate)
        }

        var number: String {
            NumberFormatter.localizedString(from: NSNumber(value: value), number: .decimal)
        }
    }

    /// The list a selection belongs to: another view, search or account ends it.
    struct Key: Equatable, Sendable {
        var view: MailboxView
        var search: String
        var accountId: String?
    }

    /// "Every conversation" chosen from the banner, for the checks it was
    /// chosen over. Any other set of checks (a row ticked or unticked by
    /// hand, Clear selection, an action) ends it.
    struct Selection: Equatable {
        var key: Key
        var checked: Set<String>
        var total: Count
    }

    enum Phase: Equatable {
        case hidden
        /// Every loaded row is checked and the view holds more.
        case page(loaded: Int, total: Count)
        /// Every conversation of the view is selected.
        case all(Count)

        var isAll: Bool {
            if case .all = self { return true }
            return false
        }
    }

    static func phase(order: [String], checked: Set<String>, key: Key,
                      total: Count?, selection: Selection?) -> Phase {
        if let selection, selection.key == key, selection.checked == checked, !checked.isEmpty {
            return .all(selection.total)
        }
        guard let total, !order.isEmpty, checked.count == order.count,
              order.allSatisfy(checked.contains), total.value > order.count else { return .hidden }
        return .page(loaded: order.count, total: total)
    }

    /// The Gmail listing behind a list, nil where the banner is not offered:
    /// a search (Gmail's `q`, spam and trash left out, as Gmail web), or a
    /// view with a Gmail listing (`OlderMail.spec`, plus Starred). Not in
    /// Drafts (no conversation actions), Spam and Trash (a Trash row can be
    /// part of a live conversation, DEC-081), nor the local lists. The
    /// Categories chip, saved per view, becomes Gmail's `category:` terms,
    /// so the listing holds exactly the categories the list shows; any other
    /// chip: nil (the filtered list is not a Gmail listing, as DEC-124).
    static func spec(view: MailboxView, search: String, chips: FilterChips) -> OlderMail.Spec? {
        // A search list ignores the chips.
        if !search.isEmpty {
            switch SearchQuery.parse(search).location {
            case .trash, .spam, .anywhere: return nil
            case .standard: return OlderMail.Spec(query: search, labelIds: [], accountId: nil)
            }
        }
        var others = chips
        others.category = CategoryFilter()
        guard others == FilterChips.defaults(for: view) else { return nil }
        var spec: OlderMail.Spec
        switch view {
        case .drafts: return nil
        case .starred: spec = OlderMail.Spec(query: nil, labelIds: ["STARRED"], accountId: nil)
        default:
            guard let s = OlderMail.spec(for: view) else { return nil }
            spec = s
        }
        let terms = categoryTerms(chips.category)
        if !terms.isEmpty { spec.query = ([spec.query].compactMap { $0 } + [terms]).joined(separator: " ") }
        return spec
    }

    /// "-category:promotions -category:social", or "{category:updates category:forums}".
    static func categoryTerms(_ c: CategoryFilter) -> String {
        func term(_ id: String) -> String {
            "category:" + id.replacingOccurrences(of: "CATEGORY_", with: "").lowercased()
        }
        var parts = c.hide.sorted().map { "-" + term($0) }
        if !c.show.isEmpty { parts.append("{" + c.show.sorted().map(term).joined(separator: " ") + "}") }
        return parts.joined(separator: " ")
    }

    /// Where the conversations are, for the banner and the confirm.
    static func scope(view: MailboxView, search: String) -> String {
        search.isEmpty ? view.title : "this search"
    }

    // MARK: - Texts (Gmail web's)

    static func pageText(loaded: Int) -> String {
        loaded == 1 ? "The conversation on this page is selected."
            : "All \(Count(value: loaded, estimate: false).number) conversations on this page are selected."
    }

    static func selectAllLink(_ total: Count, scope: String) -> String {
        "Select all \(total.estimate ? "about " : "")\(total.number) conversations in \(scope)"
    }

    static func allText(_ total: Count, scope: String) -> String {
        total.estimate
            ? "All conversations in \(scope) are selected (about \(total.number))."
            : "All \(total.number) conversations in \(scope) are selected."
    }

    static let clearLink = "Clear selection"
    static let confirmTitle = "Confirm bulk action"

    static func confirmMessage(_ total: Count, scope: String) -> String {
        let all = total.estimate
            ? "all conversations in \(scope) (about \(total.number))"
            : "all \(total.number) conversations in \(scope)"
        return "This action will affect \(all). Are you sure you want to continue?"
    }

    // MARK: - Actions

    /// The bulk actions that reach every conversation. Star, snooze, mute,
    /// forward and reminders stay on the loaded rows' own paths: Gmail
    /// stars a message, and the others need each conversation here.
    enum Action: Equatable {
        case archive, trash, markRead, markUnread, spam, notSpam
        case important, notImportant, moveToInbox
        case addLabel(String), removeLabel(String)
        case move(labelId: String, alsoRemove: [String])

        var remote: RemoteThreadChange {
            switch self {
            case .archive: return ThreadUndo.remote(.archive)
            // `threads.trash`, never a permanent delete (DEC-019, DEC-095).
            case .trash: return ThreadUndo.remote(.trash)
            case .markRead: return .modify(remove: ["UNREAD"])
            case .markUnread: return .modify(add: ["UNREAD"])
            case .spam: return ThreadUndo.remote(.spam)
            case .notSpam: return ThreadUndo.remote(.notSpam)
            case .important: return ConversationAction.markImportant.remote
            case .notImportant: return ConversationAction.markNotImportant.remote
            case .moveToInbox: return .modify(add: [ConversationAction.inboxLabel])
            case .addLabel(let id): return .modify(add: [id])
            case .removeLabel(let id): return .modify(remove: [id])
            case .move(let id, let alsoRemove):
                return ConversationAction.moveTo(labelId: id, alsoRemove: alsoRemove).remote
            }
        }

        /// The label's account: labels belong to one account.
        var needsOneAccount: Bool {
            switch self {
            case .addLabel, .removeLabel, .move: return true
            default: return false
            }
        }

        /// "Archiving: 40 of 1,234 conversations…"
        var doing: String {
            switch self {
            case .archive: return "Archiving"
            case .trash: return "Moving to Trash"
            case .markRead: return "Marking as read"
            case .markUnread: return "Marking as unread"
            case .spam: return "Reporting spam"
            case .notSpam: return "Marking as not spam"
            case .important: return "Marking as important"
            case .notImportant: return "Marking as not important"
            case .moveToInbox, .move: return "Moving"
            case .addLabel: return "Labelling"
            case .removeLabel: return "Removing the label"
            }
        }

        /// "Archived 1,234 conversations", `n` being "1,234 conversations".
        func done(_ n: String) -> String {
            switch self {
            case .archive: return "Archived \(n)"
            case .trash: return "Moved \(n) to Trash"
            case .markRead: return "Marked \(n) as read"
            case .markUnread: return "Marked \(n) as unread"
            case .spam: return "Marked \(n) as spam"
            case .notSpam: return "Marked \(n) as not spam"
            case .important: return "Marked \(n) as important"
            case .notImportant: return "Marked \(n) as not important"
            case .moveToInbox: return "Moved \(n) to Inbox"
            case .move: return "Moved \(n)"
            case .addLabel: return "Labelled \(n)"
            case .removeLabel: return "Removed the label from \(n)"
            }
        }

        /// The list's auto-advance name (`mutateThreads`), for the loaded rows.
        var advance: String? {
            switch self {
            case .archive: return "archive"
            case .trash: return "trash"
            case .spam: return "spam"
            case .notSpam: return "not-spam"
            case .move: return "move"
            default: return nil
            }
        }
    }

    /// The change on a local row: `GmailFilterApply.applyLocally`, which
    /// also reads UNREAD added as unread.
    static func applyLocally(_ change: RemoteThreadChange, to thread: inout MailThread) {
        GmailFilterApply.applyLocally(change, to: &thread)
        if change.addLabels.contains("UNREAD") { thread.isUnread = true }
    }

    static func progress(_ action: Action, done: Int, of total: Int) -> String {
        "\(action.doing): \(number(done)) of \(number(total)) conversations…"
    }

    private static func number(_ v: Int) -> String { Count(value: v, estimate: false).number }

    /// The notice after a run. A partial failure says how many failed; a
    /// stopped run says how far it got. What succeeded stays.
    static func summary(_ action: Action, _ outcome: GmailFilterApply.Outcome,
                        stopped: Bool) -> String {
        let total = outcome.applied + outcome.failed + outcome.notTried
        let noun = total == 1 ? "conversation" : "conversations"
        if stopped {
            return "Stopped. " + action.done("\(number(outcome.applied)) of \(number(total)) \(noun)") + "."
        }
        if outcome.failed == 0, outcome.notTried == 0 {
            return action.done("\(number(total)) \(noun)") + "."
        }
        var text = action.done("\(number(outcome.applied)) of \(number(total)) \(noun)")
            + "; \(number(outcome.failed + outcome.notTried)) couldn't be changed"
        if let lastError = outcome.lastError { text += " (\(lastError))" }
        return text + "."
    }

    /// Gmail ids still to send: those listed minus the loaded rows, which
    /// the list's own path already sends.
    static func remaining(listed: [String], loaded: Set<String>) -> [String] {
        var seen = loaded
        return listed.filter { seen.insert($0).inserted }
    }
}

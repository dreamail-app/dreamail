import AppKit
import Observation

/// One row of the Contacts panel: a name and the addresses of a cached Google
/// contact (DEC-145; saved ones are editable, DEC-281).
struct ContactsPanelRow: Identifiable, Equatable, Sendable {
    /// The source too: "Add to contacts" moves an address from one section
    /// to the other, and the moved row must not keep the old one's view.
    var id: String { accountId + "|" + source.rawValue + "|" + (resourceName.isEmpty ? email : resourceName) }
    /// What the accessibility identifiers are built on: the first address,
    /// and for a second row with the same one, the resource name too.
    var identifier: String { anchor ?? email }
    var anchor: String?
    let accountId: String
    let name: String
    /// The contact's first address, where the row writes to.
    let email: String
    /// All its addresses, in Google's order (`email` first).
    var emails: [String] = []
    let starred: Bool
    var resourceName = ""
    var source: ContactSource = .saved
    /// The name, or the address of a contact without one.
    var title: String { name.isEmpty ? email : name }
}

/// The panel's sections, built from the cache. Pure.
enum ContactsPanelModel {
    struct Sections: Equatable {
        var saved: [ContactsPanelRow] = []
        var other: [ContactsPanelRow] = []
        var isEmpty: Bool { saved.isEmpty && other.isEmpty }
    }

    /// "Contacts" and "Other contacts" for `accounts`, from lists already in
    /// `order` (`ContactsStore.contacts` sorts them once, and the rows keep
    /// that order). One row per contact, as Google Contacts, with all its
    /// addresses in Google's order, even those another row shows too. Only
    /// other contacts hide: one is hidden when any of its addresses belongs
    /// to a saved row shown. A contact matches when its name or any address
    /// does: a substring match, ignoring case and diacritics.
    static func sections(saved: [PeopleContact], other: [PeopleContact], accounts: Set<String>,
                         matching query: String) -> Sections {
        let q = PeopleContact.fold(query.trimmingCharacters(in: .whitespaces))
        func groups(_ contacts: [PeopleContact]) -> [[PeopleContact]] {
            var byContact: [String: [PeopleContact]] = [:]
            var keys: [String] = []
            for contact in contacts where accounts.contains(contact.accountId) {
                let key = contact.accountId + "|" + (contact.resourceName.isEmpty ? contact.email : contact.resourceName)
                if byContact[key] == nil { keys.append(key) }
                byContact[key, default: []].append(contact)
            }
            return keys.map { byContact[$0]!.sorted { $0.position < $1.position } }
                .filter { $0.contains { matches($0, q) } }
        }
        var anchors = Set<String>()
        func rows(_ groups: [[PeopleContact]]) -> [ContactsPanelRow] {
            groups.map { group in
                let first = group[0]
                var row = ContactsPanelRow(accountId: first.accountId, name: first.name, email: first.email,
                                           emails: group.map(\.email), starred: first.starred,
                                           resourceName: first.resourceName, source: first.source)
                if !anchors.insert(first.email.lowercased()).inserted { row.anchor = first.email + "#" + row.id }
                return row
            }
        }
        let savedRows = rows(groups(saved))
        let shown = Set(savedRows.flatMap(\.emails).map { $0.lowercased() })
        let otherRows = rows(groups(other).filter { !$0.contains { shown.contains($0.email.lowercased()) } })
        return Sections(saved: savedRows, other: otherRows)
    }

    private static func matches(_ contact: PeopleContact, _ q: String) -> Bool {
        q.isEmpty || contact.searchKey.contains(q)
    }

    /// Starred, then named before unnamed, by name, by address.
    static func order(_ a: PeopleContact, _ b: PeopleContact) -> Bool {
        if a.starred != b.starred { return a.starred }
        if a.name.isEmpty != b.name.isEmpty { return !a.name.isEmpty }
        let byName = a.name.localizedStandardCompare(b.name)
        if byName != .orderedSame { return byName == .orderedAscending }
        return a.email < b.email
    }

    /// What the empty panel says for `accounts` instead of "No contacts": a
    /// missing permission or the last sync's failure, else the first sync
    /// running. Prefixed with the account when the scope has several.
    static func emptyNotice(accounts: [String], status: (String) -> ContactsAccountStatus,
                            syncing: Set<String>, errors: [String: String]) -> String? {
        let lines = accounts.compactMap { id -> String? in
            let line = status(id) == .needsConsent ? needsConsentNotice : errors[id]
            return line.map { accounts.count > 1 ? "\(id): \($0)" : $0 }
        }
        if !lines.isEmpty { return lines.joined(separator: "\n") }
        return accounts.contains(where: syncing.contains) ? "Syncing contacts…" : nil
    }

    static let needsConsentNotice = "Google no longer gives DreaMail access to your contacts. Reconnect and allow Contacts."

    /// What the panel offers without a consent: nothing while an account in
    /// scope is connected; else the first account without one.
    static func connectTarget(accounts: [String], status: (String) -> ContactsAccountStatus) -> String? {
        guard !accounts.contains(where: { status($0) == .connected }) else { return nil }
        return accounts.first { status($0) == .notConnected }
    }
}

/// The Contacts panel's state: shown or not, the search text and whether the
/// search field has the focus (Esc acts only from inside the panel).
@MainActor
@Observable
final class ContactsPanelShell {
    static let shared = ContactsPanelShell()

    var panelShown = false {
        didSet {
            if panelShown { refocusSearch = true } else { query = ""; hasFocus = false; listFocused = false; editor = nil; notice = nil; pendingDelete = nil }
        }
    }
    var query = ""
    var hasFocus = false
    /// The list has the keyboard (mirrored by the view).
    @ObservationIgnored var listFocused = false
    /// "Edit contact" in place of the list (DEC-281).
    var editor: ContactEditor? {
        didSet {
            guard editor == nil, oldValue != nil else { return }
            // The search takes the focus back only from the form: a save
            // ending late must not pull the keys out of a reply being typed.
            refocusSearch = editorHasFocus
            editorHasFocus = false
        }
    }
    /// The search field takes the focus when it next appears: on opening
    /// the panel, and after a form that had the focus closes.
    var refocusSearch = true
    /// A field of the form has the focus (mirrored by the form's onChange).
    var editorHasFocus = false
    /// The window that shows the panel: Esc pressed in another one (a
    /// compose window, Settings) is never the panel's, even though SwiftUI
    /// keeps the panel's focus state while its window is not key.
    @ObservationIgnored weak var panelWindow: NSWindow?
    /// The saved contact whose deletion waits for its confirmation.
    var pendingDelete: ContactsPanelRow?
    /// The last failed delete or "Add to contacts", above the list.
    var notice: ContactsPanelNotice?

    /// True when `window` shows the panel and its list has the keys: the
    /// mailbox shortcuts must not act on them.
    func listOwnsKeys(in window: NSWindow?) -> Bool {
        panelShown && listFocused && window != nil && window === panelWindow
    }

    /// The rail button and ⌥⌘P: one card at a time in the Chat card's place.
    func toggle() {
        panelShown.toggle()
        if panelShown { ChatShell.shared.panelShown = false }
    }

    /// Closes `editor`'s form, and only it: a save that ends after the
    /// user moved on to another contact must not close that one.
    func closeEditor(_ editor: ContactEditor) {
        if self.editor === editor { self.editor = nil }
    }

    /// Esc pressed in `window`: closes the form, else clears the search
    /// first, then closes. Only from inside the panel. True when handled.
    func escape(from window: NSWindow?) -> Bool {
        guard panelShown, let window, window === panelWindow else { return false }
        if let editor {
            // The form has no search field: its own fields' focus counts,
            // or nothing to lose (loading, or a failed read).
            guard editorHasFocus || editor.base == nil else { return false }
            self.editor = nil
            return true
        }
        guard hasFocus else { return false }
        if query.isEmpty { panelShown = false } else { query = "" }
        return true
    }
}

/// A failed write from the list, and the account to reconnect when Google
/// lacks the permission.
struct ContactsPanelNotice: Equatable {
    var text: String
    var reconnect: String?

    @MainActor static func failure(_ error: Error, accountId: String) -> ContactsPanelNotice {
        (error as? ContactsError) == .notGranted
            ? ContactsPanelNotice(text: ContactEditor.needsWriteNotice, reconnect: accountId)
            : ContactsPanelNotice(text: ContactsIntegration.message(for: error))
    }
}

/// "Edit contact" (DEC-281), as Gmail's side panel: the person read fresh
/// from Google, the form, Save and Cancel. A failure keeps the form and
/// what the user typed; a contact changed elsewhere comes back as Google
/// has it now, to review.
@MainActor
@Observable
final class ContactEditor {
    let accountId: String
    let resourceName: String
    private(set) var base: ContactEditBase?
    var draft = ContactDraft()
    private(set) var loading = true
    private(set) var saving = false
    private(set) var error: String?
    /// Google lacks the permission: the form offers a reconnect.
    private(set) var needsReconnect = false
    /// The contact changed elsewhere and the form now shows Google's version.
    private(set) var changedElsewhere = false
    /// Google took the save: the form is done, even if it was parked in
    /// another account context when the answer came (DEC-288).
    private(set) var saved = false

    static let needsWriteNotice =
        "DreaMail needs permission to change your Google contacts. Reconnect and allow Contacts."
    static let changedElsewhereNotice =
        "This contact changed in Google Contacts since you opened it. DreaMail loaded the current version and kept your changes where Google's did not differ: review it and save again."

    init(accountId: String, resourceName: String) {
        self.accountId = accountId
        self.resourceName = resourceName
    }

    var canSave: Bool { base != nil && !saving && draft != base?.draft }

    /// Once: the view's task runs again when the card comes back from its
    /// collapsed bar, and must not replace what the user typed.
    func load(_ people: ContactsIntegration) async {
        guard base == nil else { return }
        loading = true
        defer { loading = false }
        do {
            let read = try await people.contactForEditing(accountId: accountId, resourceName: resourceName)
            base = read
            draft = read.draft
            error = nil
        } catch {
            fail(error)
        }
    }

    /// True when Google took the change and the form can close.
    func save(_ people: ContactsIntegration) async -> Bool {
        guard let base, !saving else { return false }
        if let problem = draft.problem {
            error = problem
            needsReconnect = false
            return false
        }
        saving = true
        defer { saving = false }
        do {
            switch try await people.saveContact(accountId: accountId, base: base, draft: draft) {
            case .saved:
                saved = true
                return true
            case .changedElsewhere(let fresh):
                self.base = fresh
                draft = Self.rebased(draft, from: base.draft, onto: fresh.draft)
                changedElsewhere = true
                error = nil
                return false
            }
        } catch {
            fail(error)
            return false
        }
    }

    /// Google's current version, with what the user typed kept in each
    /// part (first name, last name, the address list) Google did not change
    /// meanwhile. Rows keep their `original`, so a kept list still points at
    /// the same entries; a list changed upstream comes back as Google's.
    static func rebased(_ typed: ContactDraft, from old: ContactDraft, onto fresh: ContactDraft) -> ContactDraft {
        var draft = fresh
        if fresh.givenName == old.givenName { draft.givenName = typed.givenName }
        if fresh.familyName == old.familyName { draft.familyName = typed.familyName }
        if fresh.emails.map(\.original) == old.emails.map(\.original) { draft.emails = typed.emails }
        return draft
    }

    func addEmail() { draft.emails.append(.init(original: nil, value: "")) }

    func removeEmail(_ id: UUID) { draft.emails.removeAll { $0.id == id } }

    private func fail(_ error: Error) {
        needsReconnect = (error as? ContactsError) == .notGranted
        self.error = needsReconnect ? Self.needsWriteNotice : ContactsIntegration.message(for: error)
    }
}

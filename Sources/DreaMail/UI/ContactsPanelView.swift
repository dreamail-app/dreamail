import SwiftUI

/// The Contacts button in the account rail, above Chat: opens and closes the
/// Contacts panel. Drawn as the gear and the Chat button are.
struct ContactsRailButton: View {
    private var shell: ContactsPanelShell { .shared }

    var body: some View {
        Button { shell.toggle() } label: {
            Image(systemName: "person.2")
                .font(.system(size: 18))
                .foregroundStyle(AccountRailPalette.glyph)
                .frame(width: AccountRail.avatarSize, height: AccountRail.avatarSize)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Contacts", shortcut: .contacts)
        .accessibilityLabel("Contacts")
        .accessibilityAddTraits(shell.panelShown ? .isSelected : [])
        .accessibilityIdentifier("accountRail.contacts")
    }
}

/// The Contacts panel: a card placed like the Chat card (`ChatPanelLayout`),
/// a search field and the saved and other contacts of the rail's scope.
/// A row starts a new message to the address, as Google Contacts' email
/// button does; a saved contact's pencil edits it and its ⋮ menu deletes
/// it, and an other contact's button adds it to the contacts (DEC-281).
struct ContactsPanelView: View {
    @Environment(MailStore.self) private var store
    @Bindable var shell: ContactsPanelShell
    let frame: ChatPanelLayout.Frame
    /// The collapsed bar's click: makes room, then the card shows again.
    let onExpand: () -> Void
    @FocusState private var searchFocused: Bool
    @FocusState private var focusedRow: String?

    var body: some View {
        if frame.collapsed { collapsedBar } else { card }
    }

    private var collapsedBar: some View {
        PanelCollapsedBar(title: "Contacts", frame: frame, action: onExpand) { EmptyView() }
            .help("Open Contacts")
            .accessibilityLabel("Contacts")
            .accessibilityHint("Opens the Contacts panel")
            .accessibilityIdentifier("contactsPanel.bar")
            // Opened as the bar: no search field waits for the focus, and a
            // later expand leaves it where it is, as Chat does.
            .onAppear { shell.refocusSearch = false }
    }

    private var card: some View {
        let people = store.peopleContacts
        let accounts = ChatPanelView.scoped(store.activeAccountId, store.accounts.map(\.id))
        let target = ContactsPanelModel.connectTarget(accounts: accounts) { people.status(for: $0) }
        let sections = ContactsPanelModel.sections(saved: people.saved, other: people.other,
                                                   accounts: Set(accounts), matching: shell.query)
        return VStack(spacing: 0) {
            header
            Divider()
            if let editor = shell.editor {
                ContactEditView(editor: editor, onClose: { shell.closeEditor(editor) },
                                onFocus: { shell.editorHasFocus = $0 })
                    .id(ObjectIdentifier(editor))
            } else if let target {
                connectState(target, busy: people.connecting.contains(target))
            } else {
                TextField("Search contacts", text: $shell.query)
                    .textFieldStyle(.roundedBorder)
                    .focused($searchFocused)
                    .padding(10)
                    .accessibilityIdentifier("contactsPanel.search")
                    // On opening, and back from the form: the panel keeps the
                    // focus, so Esc goes on clearing the search, then closing.
                    // A turn later: the form's field leaving the window in
                    // the same update would drop a focus set now.
                    .onAppear {
                        guard shell.refocusSearch else { return }
                        shell.refocusSearch = false
                        DispatchQueue.main.async { searchFocused = true }
                    }
                if let notice = shell.notice { noticeBar(notice) }
                list(sections, accounts: accounts)
            }
        }
        .frame(width: frame.width, height: frame.height)
        .background(Color.mailContent)
        .clipShape(RoundedRectangle(cornerRadius: PMRadius.lg))
        .pmCardElevation(cornerRadius: PMRadius.lg, intense: true)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("contactsPanel")
        .background(ContactsPanelWindowReader(shell: shell))

        .alert("Delete this contact?", isPresented: Binding(get: { shell.pendingDelete != nil },
                                                            set: { if !$0 { shell.pendingDelete = nil } }),
               presenting: shell.pendingDelete) { row in
            Button("Delete", role: .destructive) { delete(row) }
                .accessibilityIdentifier("contactsPanel.deleteConfirm")
            Button("Cancel", role: .cancel) {}
                .accessibilityIdentifier("contactsPanel.deleteCancel")
        } message: { row in
            Text("\(row.title) is deleted from your Google contacts (\(row.accountId)). DreaMail cannot undo this.")
        }
        .onChange(of: searchFocused) { _, _ in shell.hasFocus = searchFocused || focusedRow != nil }
        .onChange(of: focusedRow) { _, _ in shell.hasFocus = searchFocused || focusedRow != nil }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("Contacts").font(.headline)
            Spacer(minLength: 0)
            Button { shell.panelShown = false } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 18, height: 18)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Close")
            .pmHitTarget()
            .accessibilityLabel("Close")
            .accessibilityIdentifier("contactsPanel.close")
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
    }

    private func noticeBar(_ notice: ContactsPanelNotice) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(notice.text)
                .font(.caption).foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("contactsPanel.actionError")
            Spacer(minLength: 0)
            if let account = notice.reconnect {
                Button("Reconnect contacts") {
                    shell.notice = nil
                    Task { await store.connectContacts(accountId: account) }
                }
                .accessibilityIdentifier("contactsPanel.actionReconnect")
            }
        }
        .padding(.horizontal, 12).padding(.bottom, 6)
    }

    private func delete(_ row: ContactsPanelRow) {
        let people = store.peopleContacts
        Task {
            do {
                try await people.deleteContact(accountId: row.accountId, resourceName: row.resourceName)
                shell.notice = nil
            } catch {
                shell.notice = .failure(error, accountId: row.accountId)
            }
        }
    }

    private func addToContacts(_ row: ContactsPanelRow) {
        let people = store.peopleContacts
        Task {
            do {
                try await people.addToContacts(accountId: row.accountId, resourceName: row.resourceName)
                shell.notice = nil
            } catch {
                shell.notice = .failure(error, accountId: row.accountId)
            }
        }
    }

    /// The pencil and ⋮ of a saved contact, "Add to contacts" of an other.
    @ViewBuilder
    private func actions(_ row: ContactsPanelRow) -> some View {
        let busy = store.peopleContacts.mutating.contains(row.accountId)
        HStack(spacing: 2) {
            if row.source == .saved {
                Button {
                    shell.notice = nil
                    shell.editor = ContactEditor(accountId: row.accountId, resourceName: row.resourceName)
                } label: { actionIcon("pencil") }
                .buttonStyle(.plain)
                .pmHitTarget()
                .help("Edit contact")
                .accessibilityLabel("Edit contact \(row.title)")
                .accessibilityIdentifier("contactsPanel.row." + row.email + ".edit")
                Menu {
                    Button("Delete", role: .destructive) { shell.pendingDelete = row }
                        .accessibilityIdentifier("contactsPanel.row." + row.email + ".delete")
                } label: { actionIcon("ellipsis") }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("More actions")
                .accessibilityLabel("More actions for \(row.title)")
                .accessibilityIdentifier("contactsPanel.row." + row.email + ".more")
            } else {
                Button { addToContacts(row) } label: { actionIcon("person.badge.plus") }
                    .buttonStyle(.plain)
                    .pmHitTarget()
                    .help("Add to contacts")
                    .accessibilityLabel("Add \(row.title) to contacts")
                    .accessibilityIdentifier("contactsPanel.row." + row.email + ".addToContacts")
            }
        }
        .disabled(busy || row.resourceName.isEmpty)
        .padding(.trailing, 8)
    }

    private func actionIcon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 12))
            .foregroundStyle(.secondary)
            .frame(width: 22, height: 22)
            .contentShape(Rectangle())
    }

    private func connectState(_ accountId: String, busy: Bool) -> some View {
        VStack(spacing: 12) {
            Text("Connect Google Contacts to see your saved contacts and other contacts here.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            Button(busy ? "Connecting…" : "Connect contacts") {
                Task { await store.connectContacts(accountId: accountId) }
            }
            .disabled(busy)
            .help("Connect Google Contacts for \(accountId)")
            .accessibilityIdentifier("contactsPanel.connect")
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("contactsPanel.empty")
        // No search field here: the panel itself owns Esc.
        .onAppear { shell.hasFocus = true; shell.refocusSearch = false }
        .onDisappear { shell.hasFocus = false }
    }

    @ViewBuilder
    private func list(_ sections: ContactsPanelModel.Sections, accounts: [String]) -> some View {
        let people = store.peopleContacts
        if sections.isEmpty, shell.query.isEmpty,
           let notice = ContactsPanelModel.emptyNotice(accounts: accounts, status: { people.status(for: $0) },
                                                       syncing: people.syncing, errors: people.syncErrors) {
            VStack(spacing: 12) {
                Text(notice)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("contactsPanel.notice")
                if let reconnect = accounts.first(where: { people.status(for: $0) == .needsConsent }) {
                    let busy = people.connecting.contains(reconnect)
                    Button(busy ? "Connecting…" : "Reconnect contacts") {
                        Task { await store.connectContacts(accountId: reconnect) }
                    }
                    .disabled(busy)
                    .help("Connect Google Contacts again for \(reconnect)")
                    .accessibilityIdentifier("contactsPanel.reconnect")
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if sections.isEmpty {
            Text(shell.query.isEmpty ? "No contacts" : "No matches")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityIdentifier("contactsPanel.noMatches")
        } else {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    section("Contacts", sections.saved)
                    section("Other contacts", sections.other)
                }
            }
            .accessibilityIdentifier("contactsPanel.list")
        }
    }

    @ViewBuilder
    private func section(_ title: String, _ rows: [ContactsPanelRow]) -> some View {
        if !rows.isEmpty {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 12).padding(.top, 8).padding(.bottom, 4)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("contactsPanel.section." + title)
            ForEach(rows) { row in
                HStack(spacing: 0) {
                    Button {
                        store.openCompose(.init(replyTo: nil, prefillTo: row.email))
                    } label: {
                        HStack(spacing: 10) {
                            AccountAvatarView(name: row.title, key: row.email, size: 28,
                                              photo: store.peopleContacts.photos.photo(email: row.email),
                                              decorative: true)
                            VStack(alignment: .leading, spacing: 1) {
                                HStack(spacing: 4) {
                                    Text(row.title).lineLimit(1)
                                    if row.starred {
                                        Image(systemName: "star.fill").font(.system(size: 9))
                                            .foregroundStyle(.yellow).accessibilityHidden(true)
                                    }
                                }
                                if !row.name.isEmpty {
                                    Text(row.email).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 12).padding(.vertical, 5)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .focused($focusedRow, equals: row.id)
                    .help("New message to \(row.email)")
                    .accessibilityLabel(row.name.isEmpty ? row.email : "\(row.name), \(row.email)")
                    .accessibilityHint("Writes a new message to this address")
                    .accessibilityIdentifier("contactsPanel.row." + row.email)
                    actions(row)
                }
            }
        }
    }
}

/// Tells the panel's shell which window shows it, for Esc.
private struct ContactsPanelWindowReader: NSViewRepresentable {
    let shell: ContactsPanelShell

    func makeNSView(context: Context) -> ReaderView {
        let view = ReaderView()
        view.shell = shell
        return view
    }

    func updateNSView(_ view: ReaderView, context: Context) { view.report() }

    static func dismantleNSView(_ view: ReaderView, coordinator: ()) {
        if view.shell?.panelWindow === view.window { view.shell?.panelWindow = nil }
    }

    final class ReaderView: NSView {
        weak var shell: ContactsPanelShell?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); report() }
        func report() { if let window { shell?.panelWindow = window } }
    }
}

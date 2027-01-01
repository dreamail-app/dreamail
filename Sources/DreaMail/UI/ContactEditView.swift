import SwiftUI

/// "Edit contact" in the Contacts panel (DEC-281), as Gmail's side panel:
/// first and last name, the email addresses, Cancel and Save. Other fields
/// of the contact stay as they are at Google.
struct ContactEditView: View {
    @Environment(MailStore.self) private var store
    @Bindable var editor: ContactEditor
    /// More than one account is in the panel's scope: the header names this contact's.
    let showsAccount: Bool
    let onSaved: () -> Void
    let onCancel: () -> Void
    /// Its window's card: Esc closes the form only from one of its fields.
    let card: ContactsCard
    @FocusState private var focus: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Edit contact")
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 12).padding(.top, 10)
                .accessibilityAddTraits(.isHeader)
            if showsAccount {
                Text(editor.accountId).font(.caption).foregroundStyle(.secondary)
                    .padding(.horizontal, 12)
                    .accessibilityIdentifier("contactsPanel.edit.account")
            }
            if editor.loading && editor.base == nil {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if editor.base == nil {
                messages.padding(12)
                Spacer(minLength: 0)
            } else {
                ScrollView { fields.padding(12) }
            }
            Divider()
            buttons
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("contactsPanel.edit")
        .modifier(ContactFormFocus(editor: editor, card: card, people: store.peopleContacts, focus: $focus))
    }

    private var fields: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("First name").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            TextField("First name", text: $editor.draft.givenName)
                .textFieldStyle(.roundedBorder)
                .focused($focus, equals: ContactFormFocus.firstField)
                .accessibilityIdentifier("contactsPanel.edit.givenName")
            Text("Last name").font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.top, 4)
            TextField("Last name", text: $editor.draft.familyName)
                .textFieldStyle(.roundedBorder)
                .focused($focus, equals: "familyName")
                .accessibilityIdentifier("contactsPanel.edit.familyName")
            Text("Email").font(.caption.weight(.semibold)).foregroundStyle(.secondary).padding(.top, 4)
            ForEach(Array(editor.draft.emails.enumerated()), id: \.element.id) { index, email in
                HStack(spacing: 6) {
                    TextField("Email", text: binding(email.id))
                        .textFieldStyle(.roundedBorder)
                        .focused($focus, equals: email.id.uuidString)
                        .accessibilityIdentifier("contactsPanel.edit.email.\(index)")
                    Button { editor.removeEmail(email.id) } label: {
                        Image(systemName: "minus.circle").foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .pmHitTarget()
                    .help("Remove this email address")
                    .accessibilityLabel("Remove email address")
                    .accessibilityIdentifier("contactsPanel.edit.email.\(index).remove")
                }
            }
            if editor.draft.emails.count < ContactDraft.maxEmails {
                Button("Add email") { editor.addEmail() }
                    .buttonStyle(.link)
                    .accessibilityIdentifier("contactsPanel.edit.addEmail")
            }
            messages
        }
    }

    /// One row's text, found by id: removing a row never shifts another's.
    private func binding(_ id: UUID) -> Binding<String> {
        Binding(get: { editor.draft.emails.first { $0.id == id }?.value ?? "" },
                set: { value in
                    if let i = editor.draft.emails.firstIndex(where: { $0.id == id }) {
                        editor.draft.emails[i].value = value
                    }
                })
    }

    @ViewBuilder
    private var messages: some View {
        if editor.changedElsewhere {
            Text(ContactEditor.changedElsewhereNotice)
                .font(.caption).foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("contactsPanel.edit.changedElsewhere")
        }
        if let error = editor.error {
            Text(error)
                .font(.caption).foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("contactsPanel.edit.error")
            if editor.needsReconnect {
                Button("Reconnect contacts") {
                    Task { await store.connectContacts(accountId: editor.accountId) }
                }
                .help("Connect Google Contacts again for \(editor.accountId)")
                .accessibilityIdentifier("contactsPanel.edit.reconnect")
            }
        }
    }

    private var buttons: some View {
        HStack {
            Spacer()
            Button("Cancel", action: onCancel)
                .accessibilityIdentifier("contactsPanel.edit.cancel")
            Button(editor.saving ? "Saving…" : "Save") {
                Task { if await editor.save(store.peopleContacts) { onSaved() } }
            }
            // The window's default button: Return in a mail field is not for it.
            .keyboardShortcut(focus == nil ? nil : .defaultAction)
            .disabled(!editor.canSave)
            .accessibilityIdentifier("contactsPanel.edit.save")
        }
        .padding(10)
    }
}

import SwiftUI

/// Settings ▸ Accounts, one account: its addresses of other providers and
/// the SMTP server each goes through from DreaMail once its password is
/// saved (DEC-270). Gmail's wording, from its "Send mail as" settings.
struct ExternalSenderSettings: View {
    @Environment(MailStore.self) private var store
    let accountId: String
    @State private var editing: ExternalSender?
    @State private var addingNew = false

    var body: some View {
        ForEach(store.externalSenders[accountId] ?? []) { sender in
            ExternalSenderRow(accountId: accountId, sender: sender) {
                addingNew = false
                editing = sender
            }
        }
        LabeledContent("Send mail as") {
            Button("Add Another Address…") {
                addingNew = true
                editing = ExternalSender(email: "", displayName: "", host: "", port: 587,
                                         security: .startTLS, username: "")
            }
            .accessibilityIdentifier("settings.account.externalSender.add.\(accountId)")
            .accentTextTint()
        }
        .sheet(item: $editing) { sender in
            ExternalSenderEditor(accountId: accountId, isNew: addingNew, sender: sender)
        }
    }
}

/// One address: where it is sent through, its password and the test.
private struct ExternalSenderRow: View {
    @Environment(MailStore.self) private var store
    let accountId: String
    let sender: ExternalSender
    let edit: () -> Void
    @State private var password = ""
    @State private var testing = false
    @State private var result: (text: String, failed: Bool)?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(sender.email).fontWeight(.medium)
                Spacer()
                Button("Edit Info…", action: edit)
                    .accentTextTint()
            }
            Text("Send through \(sender.host) from DreaMail")
            Text("\(sender.connectionText). \(status)")
                .font(.caption)
                .foregroundStyle(sender.password == .rejected ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
            HStack {
                SecureField("", text: $password, prompt: Text(sender.password == .notSaved ? "Password" : "New password"))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
                    .frame(minWidth: 140)
                    .textContentType(.password)
                    .onSubmit(save)
                    .accessibilityLabel("SMTP password for \(sender.email)")
                Button("Save", action: save).disabled(password.isEmpty)
                    .accentTextTint()
                if sender.password != .notSaved {
                    Button("Remove Password") {
                        store.removeExternalSenderPassword(email: sender.email, accountId: accountId)
                        result = nil
                    }
                        .accentTextTint()
                }
                Button(testing ? "Testing…" : "Test Connection", action: test)
                    .disabled(testing || (password.isEmpty && sender.password != .saved))
                    .accentTextTint()
            }
            if let result {
                Text(result.text)
                    .font(.caption)
                    .foregroundStyle(result.failed ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
                    .textSelection(.enabled)
            }
        }
    }

    private var status: String {
        switch sender.password {
        case .notSaved: return "Sent by Gmail with its \"Send mail as\" setting. Add the password to send from DreaMail through this server."
        case .saved: return "Password saved."
        case .rejected: return "\(sender.domain) rejected the password. Enter it again."
        }
    }

    private func save() {
        guard !password.isEmpty else { return }
        do {
            try store.setExternalSenderPassword(password, email: sender.email, accountId: accountId)
            password = ""
            result = nil
        } catch {
            result = (error.localizedDescription, true)
        }
    }

    /// With the password typed, or else the saved one.
    private func test() {
        let typed = password.isEmpty ? nil : password
        testing = true
        result = nil
        Task {
            do {
                try await store.testExternalSender(sender, accountId: accountId, password: typed)
                result = ("\(sender.host) accepted the password. No mail was sent.", false)
            } catch {
                result = (error.localizedDescription, true)
            }
            testing = false
        }
    }
}

/// Gmail's "Edit email address" dialog, for an address added by hand or
/// one Gmail listed.
private struct ExternalSenderEditor: View {
    @Environment(MailStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let accountId: String
    let isNew: Bool
    @State var sender: ExternalSender

    private var trimmed: ExternalSender {
        var s = sender
        s.email = s.email.trimmingCharacters(in: .whitespaces)
        s.displayName = s.displayName.trimmingCharacters(in: .whitespaces)
        s.host = s.host.trimmingCharacters(in: .whitespaces).lowercased()
        s.username = s.username.trimmingCharacters(in: .whitespaces)
        return s
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(isNew ? "Add another email address you own" : "Edit email address").font(.headline)
            Form {
                TextField("Name", text: $sender.displayName)
                TextField("Email address", text: $sender.email).disabled(!isNew)
                TextField("SMTP Server", text: $sender.host)
                TextField("Port", value: $sender.port, format: .number.grouping(.never))
                TextField("Username", text: $sender.username)
                Picker("Security", selection: $sender.security) {
                    Text("Secured connection using TLS (recommended)").tag(ExternalSender.Security.startTLS)
                    Text("Secured connection using SSL").tag(ExternalSender.Security.tls)
                }
                .pickerStyle(.radioGroup)
            }
            // As in Gmail: the port follows the choice.
            .onChange(of: sender.security) { sender.port = sender.security == .tls ? 465 : 587 }
            HStack {
                // Gmail still lists it: it would come back. "Remove Password"
                // sends it through Gmail instead.
                if !isNew && !(store.gmailListedSenders[accountId] ?? []).contains(sender.id) {
                    Button("Delete Address", role: .destructive) {
                        store.removeExternalSender(email: sender.email, accountId: accountId)
                        dismiss()
                    }
                        .accentTextTint()
                }
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .accentTextTint()
                Button(isNew ? "Add Address" : "Save Changes") {
                    store.saveExternalSender(trimmed, accountId: accountId)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(!trimmed.isUsable)
            }
        }
        .padding(20)
        .frame(width: 460)
    }
}

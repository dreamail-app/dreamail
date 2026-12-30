import SwiftUI

/// Settings → Blocked senders: DreaMail's own list, for all accounts. Gmail's
/// API has no access to Gmail's blocked addresses.
struct BlockedSendersSettings: View {
    @Environment(MailStore.self) private var store
    @State private var typed = ""
    /// Why the last block or unblock was not done.
    @State private var refusal: String?
    @State private var blocking: BlockTarget?
    @State private var unblocking: String?

    var body: some View {
        // The real list survives in the demo inbox: never shown there.
        let emails = store.demoMode ? [] : store.blockedEmails.sorted()
        PaneScaffold(title: "Blocked senders",
                     subtitle: "New mail from these addresses goes to Spam, in all accounts in DreaMail.") {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    // Verbatim: in a localized string the address becomes a blue link.
                    TextField("Block an address", text: $typed,
                              prompt: Text(verbatim: "Block an address: email@example.com"))
                        .textFieldStyle(.roundedBorder)
                        .onChange(of: typed) { refusal = nil }
                        .onSubmit(ask)
                        .accessibilityIdentifier("settings.blocked.address")
                    Button("Block", action: ask)
                        .disabled(typed.allSatisfy(\.isWhitespace))
                        .accentTextTint()
                }
                .padding(.horizontal, 20).padding(.vertical, 12)
                if let refusal {
                    Label(refusal, systemImage: "exclamationmark.triangle")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                        .padding(.horizontal, 20).padding(.bottom, 12)
                        .accessibilityIdentifier("settings.blocked.refusal")
                }
                Divider().padding(.horizontal, 20)

                ScrollView {
                    LazyVStack(spacing: 0) {
                        ForEach(emails, id: \.self) { email in
                            row(email)
                            Divider().padding(.leading, 20)
                        }
                        if emails.isEmpty {
                            Text("No blocked senders.")
                                .font(.system(size: 12)).foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(20)
                        }
                    }
                }
                .frame(maxHeight: .infinity)

                Divider().padding(.horizontal, 20)
                Text("While DreaMail isn't running, mail from these addresses can reach the Inbox, for example on your phone. Blocks made in Gmail aren't shown here, and these aren't in Gmail.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 20).padding(.vertical, 12)
            }
        }
        .blockSenderConfirmation($blocking) {
            let reason = store.blockTypedSender($0.email)
            report(reason)
            if reason == nil { typed = "" }
        }
        // Asked, as in Gmail's settings: the rows move up, so the second
        // click of a double click would unblock the next one.
        .confirmationDialog("Unblock sender?",
                            isPresented: Binding(get: { unblocking != nil },
                                                 set: { if !$0 { unblocking = nil } }),
                            presenting: unblocking) { email in
            Button("Unblock") { report(store.unblockSender(email)) }
            Button("Cancel", role: .cancel) {}
        } message: { email in
            Text("New mail from \(LinkHoverLabel.displayAddress(email)) can reach the Inbox again. Mail already in Spam stays there.")
        }
    }

    private func row(_ email: String) -> some View {
        let shown = LinkHoverLabel.displayAddress(email)
        return HStack {
            Text(shown)
                .lineLimit(1).truncationMode(.middle)
                .help(shown)
            Spacer()
            Button("Unblock") { unblocking = email }
                .font(.system(size: 12))
                .accessibilityLabel("Unblock \(shown)")
                .accentTextTint()
        }
        .padding(.horizontal, 20).padding(.vertical, 8)
    }

    private func ask() {
        guard !typed.allSatisfy(\.isWhitespace) else { return }
        let checked = store.checkTypedBlock(typed)
        report(checked.refusal)
        blocking = checked.email.map { BlockTarget(email: $0, accountId: nil) }
    }

    private func report(_ reason: String?) {
        refusal = reason
        if let reason { AccessibilityNotification.Announcement(reason).post() }
    }
}

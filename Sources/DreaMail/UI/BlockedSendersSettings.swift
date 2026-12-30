import SwiftUI

/// Settings → Blocked senders: DreaMail's own list, for all accounts. Gmail's
/// API has no access to Gmail's blocked addresses.
struct BlockedSendersSettings: View {
    @Environment(MailStore.self) private var store
    @State private var typed = ""
    /// Why the typed address was not blocked.
    @State private var refusal: String?

    var body: some View {
        let emails = store.blockedEmails.sorted()
        PaneScaffold(title: "Blocked senders",
                     subtitle: "New mail from these addresses goes to Spam, in all accounts in DreaMail.") {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    TextField("Block an address: email@example.com", text: $typed)
                        .textFieldStyle(.roundedBorder)
                        .onChange(of: typed) { refusal = nil }
                        .onSubmit(block)
                        .accessibilityIdentifier("settings.blocked.address")
                    Button("Block", action: block)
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
                Text("Blocking also moves the sender's Inbox mail to Spam; unblocking doesn't move it back. While DreaMail isn't running, their mail can reach the Inbox, for example on your phone. Blocks made in Gmail aren't shown here, and these aren't in Gmail.")
                    .font(.caption).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 20).padding(.vertical, 12)
            }
        }
    }

    private func row(_ email: String) -> some View {
        let shown = LinkHoverLabel.displayAddress(email)
        return HStack {
            Text(shown)
                .lineLimit(1).truncationMode(.middle)
                .help(shown)
            Spacer()
            Button("Unblock") { store.unblockSender(email) }
                .font(.system(size: 12))
                .disabled(store.demoMode)
                .accessibilityLabel("Unblock \(shown)")
                .accentTextTint()
        }
        .padding(.horizontal, 20).padding(.vertical, 8)
    }

    private func block() {
        guard !typed.allSatisfy(\.isWhitespace) else { return }
        refusal = store.blockTypedSender(typed)
        if let refusal { AccessibilityNotification.Announcement(refusal).post() } else { typed = "" }
    }
}

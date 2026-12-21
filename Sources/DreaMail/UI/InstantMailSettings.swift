import SwiftUI

/// Settings → Accounts, per account: "Instant new mail" (DEC-295). On, an
/// IMAP IDLE connection syncs as soon as Gmail says the Inbox changed.
/// It uses the full-mail grant signed and encrypted sending also uses: one consent.
struct InstantMailSettings: View {
    @Environment(MailStore.self) private var store
    let accountId: String
    @State private var on = false
    @State private var revoked = false
    @State private var busy = false
    @State private var error: String?

    static let explanation = "Needs Google’s permission for full access to your Gmail. "
        + "Instant new mail uses it only to learn when new mail arrives."

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle("Instant new mail", isOn: Binding(get: { on }, set: { set($0) }))
                .disabled(busy)
                .accessibilityIdentifier("settings.account.instantMail.\(accountId)")
            Text(Self.explanation).font(.caption).foregroundStyle(.secondary)
            if let note {
                Label(note, systemImage: "exclamationmark.triangle.fill")
                    .labelStyle(.titleAndIcon)
                    .font(.caption).foregroundStyle(.orange)
            }
        }
        .onAppear(perform: refresh)
    }

    private var note: String? {
        if let error { return error }
        if revoked || store.instantMail?.revoked.contains(accountId) == true {
            // Withdrawn by Google, or forgotten after Gmail refused it.
            return "Permission needed again. Turn on to allow it."
        }
        if on, store.instantMail?.refused.contains(accountId) == true {
            return "Gmail refused the connection. New mail arrives at the next check."
        }
        return nil
    }

    private func refresh() {
        on = store.isInstantMailOn(accountId: accountId)
        revoked = FullMailGrant.isRevoked(.instantMail, accountId: accountId)
    }

    private func set(_ value: Bool) {
        guard store.isKnownAccount(accountId) else { return }
        busy = true
        error = nil
        Task {
            defer { busy = false; refresh() }
            do {
                try await store.setInstantMail(value, accountId: accountId)
            } catch SMTPSendPermissionError.notGranted {
                error = "Google didn’t give the permission."
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}

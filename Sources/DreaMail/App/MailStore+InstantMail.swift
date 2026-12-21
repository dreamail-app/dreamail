import AppKit
import Foundation

/// Instant new mail (DEC-295): an IMAP IDLE connection per account that
/// syncs as soon as Gmail says the Inbox changed. The poll stays the
/// backstop for everything else (other labels, accounts without the grant).
// shortcut: the background poll keeps its cadence for IDLE accounts; stretch it if battery matters.
extension MailStore {
    /// Called once the poll starts; never in demo mode.
    func startInstantMail() {
        guard !demoMode, !isShuttingDown, instantMail == nil else { return }
        instantMail = IMAPIdleCenter(environment: .init(
            accessToken: { try await SMTPSendAuthorization.accessToken(accountId: $0) },
            connect: { try await NWSMTPTransport.connect(host: IMAPIdle.host, port: IMAPIdle.port, keepalive: true) },
            sync: { [weak self] in await self?.sync(accountId: $0) },
            // A later consent for signed sending must not turn it on again.
            revoked: { FullMailGrant.release(.instantMail, accountId: $0) }))
        // Sockets do not survive sleep: connect again on wake.
        activityObservers.append(NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.instantMail?.reconnectAll() }
        })
        updateInstantMail()
    }

    /// Connects the accounts with the switch on and the grant, stops the rest.
    func updateInstantMail() {
        guard let instantMail else { return }
        let wanted = demoMode || isShuttingDown ? [] : accounts.map(\.id).filter {
            !accountsNeedingReauth.contains($0) && FullMailGrant.isOn(.instantMail, accountId: $0)
        }
        instantMail.update(accounts: Set(wanted))
    }

    func isInstantMailOn(accountId: String) -> Bool {
        FullMailGrant.isOn(.instantMail, accountId: accountId)
    }

    /// Settings' switch. On asks Google for the full-mail grant in the
    /// browser unless signed and encrypted sending already has it; off forgets the token
    /// unless signed and encrypted sending still uses it.
    func setInstantMail(_ on: Bool, accountId: String) async throws {
        if on {
            if !SMTPSendAuthorization.isGranted(accountId: accountId) {
                try await SMTPSendAuthorization.request(accountId: accountId, steps: .openPGPSending)
            }
            FullMailGrant.add(.instantMail, accountId: accountId)
        } else {
            FullMailGrant.release(.instantMail, accountId: accountId)
        }
        // Off and on again retries an account Gmail refused.
        instantMail?.retry(accountId)
        updateInstantMail()
    }
}

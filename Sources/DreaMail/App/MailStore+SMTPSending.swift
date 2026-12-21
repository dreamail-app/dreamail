import Foundation

/// signed or encrypted messages go out through Gmail's SMTP server (DEC-104): Gmail's
/// API rebuilds a message's MIME before delivering it, which breaks RFC 3156
/// signatures and encrypted messages. Everything else still uses the API.
extension MailStore {
    /// Whether `accountId` has Google's permission to send signed or encrypted mail.
    func hasOpenPGPSendPermission(accountId: String) -> Bool {
        FullMailGrant.isOn(.openPGPSending, accountId: accountId)
    }

    /// The separate consent in the browser, for this account only, on an
    /// explicit user action (first signed or encrypted send, or Settings).
    /// A grant already saved for instant new mail is reused: no browser.
    func allowOpenPGPSending(accountId: String) async throws {
        try await allowFullMail(.openPGPSending, accountId: accountId)
    }

    /// Turns `use` of the full-mail grant on: the browser consent only when
    /// no token is saved. The use is recorded before the token, so a quit
    /// in between cannot leave a token that nothing uses; a failed consent
    /// takes it back.
    func allowFullMail(_ use: FullMailGrant.Use, accountId: String) async throws {
        if !SMTPSendAuthorization.isGranted(accountId: accountId) {
            let listed = FullMailGrant.uses(accountId: accountId).contains(use)
            FullMailGrant.add(use, accountId: accountId)
            do {
                try await SMTPSendAuthorization.request(accountId: accountId, steps: .openPGPSending)
            } catch {
                if !listed { FullMailGrant.release(use, accountId: accountId) }
                throw error
            }
        } else {
            FullMailGrant.add(use, accountId: accountId)
        }
        updateInstantMail()
    }

    /// Forgets the permission on this Mac, unless instant new mail still
    /// uses it. The grant itself stays in the Google account until the user
    /// removes it there, as for Calendar.
    func removeOpenPGPSendPermission(accountId: String) {
        FullMailGrant.release(.openPGPSending, accountId: accountId)
        updateInstantMail()
    }

    /// Sends `raw` as it is from `accountId`'s mailbox over SMTP. A refused
    /// token is forgotten, so the next send asks for the permission again.
    func sendOverSMTP(raw: Data, accountId: String, messageId: String?) async throws {
        // A message SMTP cannot carry fails here, before any network.
        _ = try GmailSMTP.envelope(of: raw)
        let token: String
        do {
            token = try await SMTPSendAuthorization.accessToken(accountId: accountId)
        } catch SMTPSendPermissionError.notGranted {
            // `invalid_grant` turned instant mail off too: its socket closes now.
            updateInstantMail()
            throw SMTPSendPermissionError.notGranted
        }
        let transport = try await NWSMTPTransport.connect()
        if let messageId { smtpAttemptAt[messageId] = Date() }
        do {
            try await GmailSMTP.send(raw: raw, user: accountId, accessToken: token, over: transport)
        } catch SMTPError.authenticationFailed {
            // The token goes, the uses stay: both show as withdrawn, and
            // one new consent brings both back.
            Keychain.delete(SMTPSendAuthorization.keychainKey(accountId: accountId))
            updateInstantMail()
            throw SMTPError.authenticationFailed
        }
    }

    /// Gmail files a message sent over SMTP in Sent by itself, a moment
    /// later: a short wait, then a sync updates the thread, labels and Sent
    /// list as after an API send. Nothing is inserted: the copy Gmail filed
    /// is the only one.
    func adoptSentCopy(accountId: String) async {
        try? await Task.sleep(for: .seconds(3))
        await sync(accountId: accountId)
    }
}

// MARK: - An address's own SMTP server (DEC-270)

/// A message from an address of another provider, with its password set
/// in Settings ▸ Accounts, goes through that provider's SMTP server, signed,
/// encrypted or plain; DreaMail then files the copy in the Gmail account's
/// Sent. Without a password nothing changes.
extension MailStore {
    /// Whether a message from `fromEmail` goes through its own server.
    func sendsThroughOwnServer(accountId: String, fromEmail: String) -> Bool {
        ExternalSenders.route(fromEmail: fromEmail, in: ExternalSenders.load(accountId: accountId)) != nil
    }

    /// `accountId`'s list, here and in the defaults.
    func setExternalSenders(_ senders: [ExternalSender], accountId: String) {
        if ExternalSenders.load(accountId: accountId) != senders {
            ExternalSenders.save(senders, accountId: accountId)
        }
        if externalSenders[accountId] != senders { externalSenders[accountId] = senders }
    }

    /// Adds `sender`, or replaces the one with its address: that one's
    /// password stays only if the server, port, security and user name do.
    func saveExternalSender(_ sender: ExternalSender, accountId: String) {
        var list = ExternalSenders.load(accountId: accountId)
        if let i = list.firstIndex(where: { $0.id == sender.id }) {
            var edited = sender
            if list[i].keepsPassword(edited) {
                edited.password = list[i].password
            } else {
                Keychain.deleteAll(prefix: ExternalSenders.passwordPrefix(accountId: accountId, email: sender.email))
                edited.password = .notSaved
            }
            list[i] = edited
        } else {
            list.append(sender)
        }
        setExternalSenders(list, accountId: accountId)
    }

    func removeExternalSender(email: String, accountId: String) {
        Keychain.deleteAll(prefix: ExternalSenders.passwordPrefix(accountId: accountId, email: email))
        setExternalSenders(ExternalSenders.load(accountId: accountId)
            .filter { $0.id != email.lowercased() }, accountId: accountId)
        Task { await refreshSendIdentities(accountId: accountId) }
    }

    /// Every address's password of the account, whatever the list says.
    static func removeExternalSenderPasswords(accountId: String) {
        Keychain.deleteAll(prefix: ExternalSenders.passwordPrefix(accountId: accountId))
    }

    /// For the address as stored, so for its stored server.
    func setExternalSenderPassword(_ password: String, email: String, accountId: String) throws {
        guard let sender = ExternalSenders.load(accountId: accountId)
            .first(where: { $0.id == email.lowercased() }) else { return }
        try Keychain.set(password, forKey: ExternalSenders.passwordKey(accountId: accountId, sender: sender))
        setPasswordState(.saved, email: email, accountId: accountId)
        // The From menu keeps the address after Gmail drops it.
        Task { await refreshSendIdentities(accountId: accountId) }
    }

    func removeExternalSenderPassword(email: String, accountId: String) {
        Keychain.deleteAll(prefix: ExternalSenders.passwordPrefix(accountId: accountId, email: email))
        setPasswordState(.notSaved, email: email, accountId: accountId)
        Task { await refreshSendIdentities(accountId: accountId) }
    }

    private func setPasswordState(_ state: ExternalSender.Password, email: String, accountId: String) {
        setExternalSenders(ExternalSenders.load(accountId: accountId).map {
            var sender = $0
            if sender.id == email.lowercased() { sender.password = state }
            return sender
        }, accountId: accountId)
    }

    /// Settings' "Test connection": TLS and sign-in, then QUIT. No mail.
    /// `password` nil: the saved one.
    func testExternalSender(_ sender: ExternalSender, accountId: String, password: String?) async throws {
        let key = ExternalSenders.passwordKey(accountId: accountId, sender: sender)
        guard let password = password ?? Keychain.get(key) else {
            throw OwnServerError(error: .passwordRejected, host: sender.host, domain: sender.domain)
        }
        do {
            let transport = try await Self.connect(to: sender)
            try await GmailSMTP.testSignIn(.password(user: sender.username, password: password),
                                           startTLS: sender.security == .startTLS, over: transport)
        } catch let error as SMTPError {
            throw OwnServerError(error: error, host: sender.host, domain: sender.domain)
        }
    }

    /// Sends `raw` through `sender`'s own server, then files the same bytes
    /// in `accountId`'s Sent, in `threadId` for a reply. Returns the copy,
    /// nil when it could not be filed (the message went all the same).
    func sendThroughOwnServer(_ raw: Data, sender: ExternalSender, accountId: String,
                              threadId: String?, messageId: String?) async throws -> GMessageList.Ref? {
        let rejected = OwnServerError(error: .passwordRejected, host: sender.host, domain: sender.domain)
        // Refused once: never tried again until the user enters it again.
        guard sender.password == .saved else { throw rejected }
        let password: String
        switch Keychain.read(ExternalSenders.passwordKey(accountId: accountId, sender: sender)) {
        case .value(let value):
            password = value
        case .notFound:
            setPasswordState(.rejected, email: sender.email, accountId: accountId)
            throw rejected
        case .unavailable(let status):
            throw KeychainError.status(status)
        }
        let message = GmailSMTP.addingDateHeader(raw)
        do {
            // A message SMTP cannot carry fails here, before any network.
            _ = try GmailSMTP.envelope(of: message, bccInEnvelope: true)
            let transport = try await Self.connect(to: sender)
            if let messageId { smtpAttemptAt[messageId] = Date() }
            try await GmailSMTP.send(raw: message, login: .password(user: sender.username, password: password),
                                     startTLS: sender.security == .startTLS, over: transport)
        } catch {
            // That server's failure, not the Mac's: never "offline".
            let wrapped = OwnServerError.wrapping(error, host: sender.host, domain: sender.domain)
            if SMTPError.unwrap(wrapped) == .passwordRejected {
                setPasswordState(.rejected, email: sender.email, accountId: accountId)
            }
            // Nothing was handed over: no Sent copy to wait for.
            if SMTPError.unwrap(wrapped) == .unreachable, let messageId { smtpAttemptAt[messageId] = nil }
            throw wrapped
        }
        // Sent. Nothing past this point may throw: the caller would send it again.
        return await fileSentCopy(message, accountId: accountId, threadId: threadId)
    }

    /// The copy in Sent, as Gmail would have filed it: label SENT, read,
    /// in the reply's conversation. A Bcc line stays in this copy only.
    private func fileSentCopy(_ raw: Data, accountId: String, threadId: String?) async -> GMessageList.Ref? {
        let gmail = client(for: accountId)
        do {
            do {
                return try await gmail.insert(raw: raw, threadId: threadId, labelIds: ["SENT"])
            } catch where threadId != nil && SendThreading.isNotFound(error) {
                // The conversation is gone on the server: a new one.
                return try await gmail.insert(raw: raw, threadId: nil, labelIds: ["SENT"])
            }
        } catch {
            lastError = "Sent, but the copy couldn’t be saved in Sent: \(error.localizedDescription)"
            return nil
        }
    }

    private static func connect(to sender: ExternalSender) async throws -> SMTPTransport {
        switch sender.security {
        case .tls: return try await NWSMTPTransport.connect(host: sender.host, port: sender.port)
        case .startTLS: return StreamSMTPTransport(host: sender.host, port: sender.port)
        }
    }

    /// A failed send's banner, with "Enter Password…" when the address's
    /// own server refused its password.
    func presentSendFailure(_ prefix: String, _ error: Error) {
        presentedError = PresentedError(
            message: "\(prefix): \(error.localizedDescription)",
            recovery: SMTPError.unwrap(error) == .passwordRejected ? .enterSMTPPassword : .none)
    }
}

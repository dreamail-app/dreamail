import Foundation

/// Google's permission to send one account's signed or encrypted messages through
/// Gmail's SMTP server (DEC-104). SMTP with OAuth (XOAUTH2) accepts only
/// the full-mail scope, `https://mail.google.com/`, which the Gmail sign-in
/// does not ask for.
///
/// Desktop apps cannot extend an existing grant (see `CalendarAuthorization`),
/// so this is a second consent with only this scope and its own refresh
/// token, asked for one account at a time: when the user first sends a
/// signed or encrypted message from it, or allows it in Settings.
/// The Gmail sign-in and its token never change; an account that does not
/// sign or encrypt is never asked.
enum SMTPSendAuthorization {
    static let scope = "https://mail.google.com/"

    /// The refresh token's Keychain key, next to the Gmail and Calendar ones.
    static func keychainKey(accountId: String) -> String {
        "smtpRefreshToken.\(accountId)"
    }

    /// Whether a token response's `scope` field includes the SMTP scope.
    /// The user may untick it on the consent screen.
    static func grantsSMTP(_ scopeField: String?) -> Bool {
        (scopeField ?? "").split(whereSeparator: \.isWhitespace).contains { $0 == scope }
    }

    /// What the consent is for, before the browser opens.
    static func explanation(accountId: String) -> String {
        "Gmail changes signed and encrypted messages sent through its API, so recipients can’t verify "
            + "or read them. DreaMail sends them through Gmail’s mail server (SMTP) instead, which needs "
            + "Google’s permission for full access to the Gmail of \(accountId). DreaMail uses it only "
            + "to send your signed or encrypted messages and, with Instant new mail on, to learn when "
            + "new mail arrives. Google asks in your browser."
    }

    /// The compose error when the consent did not give the permission.
    /// With Encrypt on it never suggests sending in clear (DEC-097).
    static func refusedMessage(_ error: Error, encrypting: Bool) -> String {
        let head = "The message was not sent: \(error.localizedDescription)"
        return encrypting ? head : head + " To send it unsigned, turn off Sign."
    }

    /// Under "Remove" in Settings: what removing does, and does not, do.
    static let removeNote = "Forgets the permission on this Mac, unless Instant new mail still uses it; "
        + "to withdraw it from Google, use your Google Account’s third-party access page."

    /// The same browser consent, userinfo check and token response as the
    /// Calendar grant (`CalendarAuthorization.Steps`); only where the token
    /// is saved differs.
    typealias Steps = CalendarAuthorization.Steps

    /// Asks Google for the permission, for `accountId` only, on an explicit
    /// user action. The token is kept only when it belongs to that account
    /// and grants the SMTP scope.
    static func request(accountId: String, steps: Steps) async throws {
        let tokens = try await steps.authorize([scope, CalendarScope.identity], accountId)
        let email: String
        do {
            email = try await steps.signedInEmail(tokens.accessToken)
        } catch let error as CalendarError {
            // Its texts name Calendar: said here without it.
            throw SMTPSendPermissionError.accountUnchecked(error)
        }
        guard email.caseInsensitiveCompare(accountId) == .orderedSame else {
            throw SMTPSendPermissionError.wrongAccount
        }
        guard grantsSMTP(tokens.grantedScopes) else { throw SMTPSendPermissionError.notGranted }
        try steps.saveRefreshToken(tokens.refreshToken, accountId)
    }

    /// Whether the account has a saved permission. A Keychain that cannot
    /// be read answers true: the send then fails with the Keychain's own
    /// error instead of asking for a consent that already exists.
    static func isGranted(accountId: String,
                          read: (String) -> KeychainReadResult = { Keychain.read($0) }) -> Bool {
        if case .notFound = read(keychainKey(accountId: accountId)) { return false }
        return true
    }

    /// A fresh access token for one send or IMAP sign-in. Not cached: it is
    /// used for one AUTH command and dropped. A refresh token Google no
    /// longer accepts is forgotten (`FullMailGrant.withdrawn`), so the next
    /// send asks for the permission again.
    static func accessToken(
        accountId: String,
        read: (String) -> KeychainReadResult = { Keychain.read($0) },
        refresh: (String) async throws -> String = {
            try await OAuthService.refreshAccessToken(refreshToken: $0).token
        },
        forget: (String) -> Void = { Keychain.delete($0) },
        defaults: UserDefaults = .standard
    ) async throws -> String {
        let key = keychainKey(accountId: accountId)
        let stored: String
        switch read(key) {
        case .value(let value): stored = value
        case .notFound: throw SMTPSendPermissionError.notGranted
        case .unavailable(let status): throw KeychainError.status(status)
        }
        do {
            return try await refresh(stored)
        } catch OAuthError.invalidGrant {
            FullMailGrant.withdrawn(accountId: accountId, defaults: defaults, forget: forget)
            throw SMTPSendPermissionError.notGranted
        }
    }
}

enum SMTPSendPermissionError: LocalizedError, Equatable {
    /// No permission saved, or Google withdrew it.
    case notGranted
    /// The browser consented for another Google account.
    case wrongAccount
    /// Google did not say which account consented (network, 5xx).
    case accountUnchecked(CalendarError)

    var errorDescription: String? {
        switch self {
        case .notGranted:
            return "DreaMail isn’t allowed to send signed or encrypted mail for this account. "
                + "Allow it at the next signed or encrypted send, or in Settings, where your signing keys are."
        case .wrongAccount:
            return "Google recorded the permission for a different Google account, not this one. "
                + "Try again and choose this account in the browser; you can remove the other "
                + "account’s permission on its Google Account third-party access page."
        case .accountUnchecked:
            return "Google didn’t confirm which account gave the permission. Try again."
        }
    }
}

extension SMTPSendAuthorization.Steps {
    /// The app's steps: Calendar's browser consent and userinfo check, with
    /// the token saved under the SMTP key.
    static let openPGPSending = CalendarAuthorization.Steps(
        authorize: CalendarAuthorization.Steps.live.authorize,
        signedInEmail: CalendarAuthorization.Steps.live.signedInEmail,
        saveRefreshToken: { token, accountId in
            try Keychain.set(token, forKey: SMTPSendAuthorization.keychainKey(accountId: accountId))
        })
}

/// What uses an account's full-mail grant (`SMTPSendAuthorization`): signed and encrypted
/// sending (DEC-104), instant new mail over IMAP IDLE (DEC-295), or both.
/// One consent and one token serve both, but each use is turned on by the
/// user on its own. Releasing one use keeps the token while the other still
/// needs it; account removal deletes it whatever the list says
/// (`MailStore.removeOutsideDatabase`).
enum FullMailGrant {
    enum Use: String, CaseIterable {
        case openPGPSending, instantMail
    }

    static func defaultsKey(accountId: String) -> String { "fullMailGrantUses.\(accountId)" }

    /// The uses recorded for the account, whether or not the token is still
    /// there. No list: none.
    static func uses(accountId: String, defaults: UserDefaults = .standard) -> Set<Use> {
        Set((defaults.stringArray(forKey: defaultsKey(accountId: accountId)) ?? [])
            .compactMap(Use.init(rawValue:)))
    }

    static let migratedKey = "fullMailGrantUses.migrated"

    /// Once, at launch, before any consent can start: a token saved before
    /// the list existed was asked for signed and encrypted sending only.
    /// Instant new mail stays off until the user turns it on. Done only
    /// when every Keychain read was definite; an unreadable Keychain tries
    /// again at the next launch.
    static func migrate(accountIds: [String], defaults: UserDefaults = .standard,
                        read: (String) -> KeychainReadResult = { Keychain.read($0) }) {
        guard !defaults.bool(forKey: migratedKey) else { return }
        var definite = true
        for id in accountIds where defaults.object(forKey: defaultsKey(accountId: id)) == nil {
            switch read(SMTPSendAuthorization.keychainKey(accountId: id)) {
            case .value: save([.openPGPSending], accountId: id, defaults: defaults)
            case .notFound: break
            case .unavailable: definite = false
            }
        }
        if definite, !accountIds.isEmpty { defaults.set(true, forKey: migratedKey) }
    }

    static func pendingKey(accountId: String) -> String { "fullMailGrantPending.\(accountId)" }

    /// The browser consent per account, one at a time: a second caller
    /// waits for it instead of opening another tab.
    @MainActor private static var consents: [String: Task<Void, Error>] = [:]

    /// Turns `use` on: the browser consent only when no token is saved. The
    /// use is recorded, and marked pending, before the token is saved, so a
    /// quit in between leaves no token that nothing uses; a failed consent
    /// takes it back unless a token is there by then.
    @MainActor
    static func allow(_ use: Use, accountId: String, steps: SMTPSendAuthorization.Steps = .openPGPSending,
                      defaults: UserDefaults = .standard,
                      isGranted: (String) -> Bool = { SMTPSendAuthorization.isGranted(accountId: $0) },
                      forget: (String) -> Void = { Keychain.delete($0) }) async throws {
        let listed = uses(accountId: accountId, defaults: defaults).contains(use)
        add(use, accountId: accountId, defaults: defaults)
        guard !isGranted(accountId) else { return }
        let pending = pendingKey(accountId: accountId)
        if !listed { defaults.set((defaults.stringArray(forKey: pending) ?? []) + [use.rawValue], forKey: pending) }
        defer { defaults.set(defaults.stringArray(forKey: pending)?.filter { $0 != use.rawValue }, forKey: pending) }
        do {
            if let running = consents[accountId] {
                try await running.value
            } else {
                let consent = Task { try await SMTPSendAuthorization.request(accountId: accountId, steps: steps) }
                consents[accountId] = consent
                defer { consents[accountId] = nil }
                try await consent.value
            }
            add(use, accountId: accountId, defaults: defaults)
        } catch {
            if !listed && !isGranted(accountId) { release(use, accountId: accountId, defaults: defaults, forget: forget) }
            throw error
        }
    }

    /// At launch: a use still pending is from a consent abandoned by a quit
    /// or crash. Without a token it goes, so a later consent for the other
    /// use does not turn it on unasked.
    static func dropAbandoned(accountIds: [String], defaults: UserDefaults = .standard,
                              read: (String) -> KeychainReadResult = { Keychain.read($0) }) {
        for id in accountIds {
            let pending = Set((defaults.stringArray(forKey: pendingKey(accountId: id)) ?? []).compactMap(Use.init))
            guard !pending.isEmpty else { continue }
            switch read(SMTPSendAuthorization.keychainKey(accountId: id)) {
            case .value: break
            case .notFound: save(uses(accountId: id, defaults: defaults).subtracting(pending), accountId: id, defaults: defaults)
            case .unavailable: continue
            }
            defaults.removeObject(forKey: pendingKey(accountId: id))
        }
    }

    /// A consent that ended after its account was removed (DEC-019): what it
    /// saved goes, and nothing else. A removal still running deletes the
    /// token itself (`removeOutsideDatabase`), with the defaults it still
    /// needs, so then nothing is touched here.
    static func forgetAfterRemoval(accountId: String, defaults: UserDefaults = .standard,
                                   forget: (String) -> Void = { Keychain.delete($0) }) {
        guard !AccountLifecycle.pendingRemovals(defaults: defaults).contains(accountId) else { return }
        forgetAll(accountId: accountId, defaults: defaults, forget: forget)
    }

    /// The token, the uses and the pending mark. Account removal runs it
    /// last, right before the removal stops being pending, for a consent
    /// that saved its token during the removal's waits.
    static func forgetAll(accountId: String, defaults: UserDefaults = .standard,
                          forget: (String) -> Void = { Keychain.delete($0) }) {
        forget(SMTPSendAuthorization.keychainKey(accountId: accountId))
        defaults.removeObject(forKey: defaultsKey(accountId: accountId))
        defaults.removeObject(forKey: pendingKey(accountId: accountId))
    }

    /// Google withdrew the grant (`invalid_grant`), seen by a send or by
    /// IDLE: the token goes. Signed sending stays listed, shown as
    /// withdrawn until a new consent; instant new mail is turned off, so
    /// that consent does not bring it back unasked.
    static func withdrawn(accountId: String, defaults: UserDefaults = .standard,
                          forget: (String) -> Void = { Keychain.delete($0) }) {
        forget(SMTPSendAuthorization.keychainKey(accountId: accountId))
        var list = uses(accountId: accountId, defaults: defaults)
        if list.remove(.instantMail) != nil { save(list, accountId: accountId, defaults: defaults) }
    }

    /// The token is there and `use` is recorded.
    static func isOn(_ use: Use, accountId: String, defaults: UserDefaults = .standard,
                     isGranted: (String) -> Bool = { SMTPSendAuthorization.isGranted(accountId: $0) }) -> Bool {
        uses(accountId: accountId, defaults: defaults).contains(use) && isGranted(accountId)
    }

    /// `use` is recorded but the token is gone: Google withdrew it, or
    /// Gmail's SMTP server refused it.
    static func isRevoked(_ use: Use, accountId: String, defaults: UserDefaults = .standard,
                          isGranted: (String) -> Bool = { SMTPSendAuthorization.isGranted(accountId: $0) }) -> Bool {
        uses(accountId: accountId, defaults: defaults).contains(use) && !isGranted(accountId)
    }

    /// Records `use`, after the token is saved.
    static func add(_ use: Use, accountId: String, defaults: UserDefaults = .standard) {
        save(uses(accountId: accountId, defaults: defaults).union([use]), accountId: accountId, defaults: defaults)
    }

    /// Drops `use`; the token goes when no use is left.
    static func release(_ use: Use, accountId: String, defaults: UserDefaults = .standard,
                        forget: (String) -> Void = { Keychain.delete($0) }) {
        var list = uses(accountId: accountId, defaults: defaults)
        list.remove(use)
        save(list, accountId: accountId, defaults: defaults)
        if list.isEmpty { forget(SMTPSendAuthorization.keychainKey(accountId: accountId)) }
    }

    private static func save(_ list: Set<Use>, accountId: String, defaults: UserDefaults) {
        defaults.set(list.map(\.rawValue).sorted(), forKey: defaultsKey(accountId: accountId))
    }
}

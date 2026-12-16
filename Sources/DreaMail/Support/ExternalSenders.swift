import Foundation

/// An address of another provider that a Gmail account sends as, and the
/// SMTP server it can go through from DreaMail (DEC-270). The list is
/// DreaMail's own, per account, so it outlives Gmail's "Send mail as" alias
/// (Gmail stops sending as third-party addresses in January 2027).
struct ExternalSender: Codable, Hashable, Identifiable {
    enum Security: String, Codable, CaseIterable {
        /// STARTTLS, usually on 587.
        case startTLS
        /// TLS from the first byte, usually on 465.
        case tls
    }

    /// Whether the password is in the Keychain; never the password itself.
    enum Password: String, Codable {
        case notSaved
        case saved
        /// The server refused it: nothing is tried again until the user
        /// enters it again.
        case rejected
    }

    var email: String
    var displayName: String
    var host: String
    var port: UInt16
    var security: Security
    var username: String
    var password: Password = .notSaved

    var id: String { email.lowercased() }

    /// "example.edu" for alias@example.edu.
    var domain: String { String(email.split(separator: "@").last ?? "").lowercased() }

    /// Gmail's own words for the connection.
    var connectionText: String {
        "Secured connection on port \(port) using \(security == .tls ? "SSL" : "TLS")"
    }

    /// Whether a password saved for `self` still applies to `edited`: the
    /// same server, port, security and user name. Otherwise it is dropped,
    /// as Gmail asks for the SMTP password again when an address is edited.
    func keepsPassword(_ edited: ExternalSender) -> Bool {
        host.lowercased() == edited.host.lowercased() && port == edited.port
            && security == edited.security && username == edited.username
    }

    /// A server name, a port and a user name DreaMail can use: the host is
    /// letters, digits, dots and hyphens only.
    var isUsable: Bool {
        // "/" ends the address in its Keychain names (`passwordPrefix`).
        GmailSMTP.isPlainAddress(email) && !email.contains("/") && port > 0 && !username.isEmpty
            && !host.isEmpty && host.count <= 253
            && host.unicodeScalars.allSatisfy {
                CharacterSet.alphanumerics.contains($0) && $0.isASCII || $0 == "." || $0 == "-"
            }
    }
}

/// Where the list lives and the rules on it. Pure but for `UserDefaults`
/// (passed in) and the Keychain names, so the tests cover them.
enum ExternalSenders {
    /// The list, as JSON, in the defaults: not a secret, and not in a
    /// settings backup (`SettingsBackup.preferences` is an allow-list).
    static func defaultsKey(accountId: String) -> String { "externalSenders.\(accountId)" }

    /// The start of every SMTP password item of an account. "/" ends the
    /// account: no domain holds one, so another account's items never match.
    static func passwordPrefix(accountId: String) -> String { "smtpPassword.\(accountId)/" }

    /// The start of every SMTP password item of one address.
    static func passwordPrefix(accountId: String, email: String) -> String {
        passwordPrefix(accountId: accountId) + email.lowercased() + "/"
    }

    /// The Keychain item holding one address's SMTP password, bound to its
    /// server and port: once they change (an edit, or a preferences file
    /// changed behind DreaMail's back) there is no password to send.
    static func passwordKey(accountId: String, sender: ExternalSender) -> String {
        passwordPrefix(accountId: accountId, email: sender.email) + "\(sender.host.lowercased()):\(sender.port)"
    }

    static func load(accountId: String, defaults: UserDefaults = .standard) -> [ExternalSender] {
        guard let data = defaults.data(forKey: defaultsKey(accountId: accountId)) else { return [] }
        return (try? JSONDecoder().decode([ExternalSender].self, from: data)) ?? []
    }

    static func save(_ senders: [ExternalSender], accountId: String,
                     defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(senders) {
            defaults.set(data, forKey: defaultsKey(accountId: accountId))
        }
    }

    /// `kept` with each verified Gmail "Send mail as" address that has its
    /// own SMTP server (`smtpMsa`) and is not kept yet. Nothing is removed or
    /// changed: an address stays after Gmail drops it, and an edit made
    /// in DreaMail stays. An unverified one is left out, as in the From
    /// menu: anyone who could edit Gmail's settings could otherwise point
    /// an address at their own server and collect its password.
    static func prefilled(_ kept: [ExternalSender], from sendAs: [GSendAs]) -> [ExternalSender] {
        var out = kept
        for row in sendAs where row.isPrimary != true && row.verificationStatus?.lowercased() == "accepted" {
            guard let msa = row.smtpMsa, let host = msa.host, !host.isEmpty,
                  !out.contains(where: { $0.id == row.sendAsEmail.lowercased() }) else { continue }
            // Never in the clear: "none" becomes STARTTLS, which the server
            // must then offer.
            let security: ExternalSender.Security =
                msa.securityMode == "ssl" || (msa.securityMode != "starttls" && msa.port == 465)
                ? .tls : .startTLS
            let sender = ExternalSender(
                email: row.sendAsEmail, displayName: row.displayName ?? "", host: host,
                port: UInt16(clamping: msa.port ?? (security == .tls ? 465 : 587)),
                security: security, username: msa.username ?? row.sendAsEmail)
            if sender.isUsable { out.append(sender) }
        }
        return out
    }

    /// The kept address a message from `fromEmail` goes out through, or nil:
    /// then it goes through Gmail, as without this feature. Only an address
    /// with a password (saved or refused) is routed.
    static func route(fromEmail: String, in senders: [ExternalSender]) -> ExternalSender? {
        senders.first { $0.id == fromEmail.lowercased() && $0.password != .notSaved }
    }

    /// Compose's hint under a signed message: the address sends through
    /// Gmail's SMTP, which its own domain's SPF does not cover.
    static func signedMailMayBeRejected(fromEmail: String, in senders: [ExternalSender]) -> Bool {
        senders.contains { $0.id == fromEmail.lowercased() && $0.password == .notSaved }
    }

    /// `identities` plus each kept address with a password that Gmail no
    /// longer lists, so the From menu still offers it.
    static func identities(_ identities: [SendIdentity], adding senders: [ExternalSender],
                           accountId: String) -> [SendIdentity] {
        let listed = Set(identities.map { $0.email.lowercased() })
        return identities + senders
            .filter { $0.password != .notSaved && !listed.contains($0.id) }
            .map { SendIdentity(email: $0.email, displayName: $0.displayName, accountId: accountId,
                                isPrimary: false, isDefault: false) }
    }
}

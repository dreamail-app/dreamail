import Foundation

// Signing in the compose window (scope C, DEC-097, plan item 6): the
// passphrase remembered for signing, and what the user reads when a message
// cannot be signed. The signing itself is `PGPCenter.signedMessage`.

/// Passphrases typed to sign, per account and key, in memory only, each
/// for the lifetime chosen when it was typed (`PGPPassphraseLifetime`,
/// DEC-251; it was five minutes from last use, DEC-097). Never written to
/// disk, the database, the Keychain or a log. Apart from the reading
/// passphrases (`PGPPassphrases`), which follow the same choice. Also gone
/// when the account goes or its keys change, and on a lock or sleep if the
/// user asked (`PGPForgetOnLock`).
final class PGPSigningPassphrases: @unchecked Sendable {
    private struct Entry {
        var passphrase: Data
        let enteredAt: Date
        let lifetime: PGPPassphraseLifetime
    }

    private let lock = NSLock()
    private var entries: [PGPSecretKeyOwner: Entry] = [:]
    private let now: @Sendable () -> Date
    private let lifetime: @Sendable () -> PGPPassphraseLifetime
    /// Runs the closure after the delay: the wipe of a passphrase nobody
    /// uses again.
    private let after: @Sendable (TimeInterval, @escaping @Sendable () -> Void) -> Void

    /// `now`, `lifetime` and `after` are for tests.
    init(now: @escaping @Sendable () -> Date = { Date() },
         lifetime: @escaping @Sendable () -> PGPPassphraseLifetime = { .current },
         after: @escaping @Sendable (TimeInterval, @escaping @Sendable () -> Void) -> Void
            = PGPPassphraseLifetime.wipeLater) {
        self.now = now
        self.lifetime = lifetime
        self.after = after
    }

    /// The passphrase, if its time is not up. A use does not extend it; an
    /// expired one is wiped here.
    func take(_ owner: PGPSecretKeyOwner) -> Data? {
        lock.lock(); defer { lock.unlock() }
        purgeLocked()
        return entries[owner]?.passphrase
    }

    /// Whether a fresh passphrase is there.
    func has(_ owner: PGPSecretKeyOwner) -> Bool {
        lock.lock(); defer { lock.unlock() }
        purgeLocked()
        return entries[owner] != nil
    }

    /// Entries held right now, expired or not (tests).
    var storedCount: Int {
        lock.lock(); defer { lock.unlock() }
        return entries.count
    }

    /// Starts the passphrase's time. Whatever follows (a failed signing
    /// included), it leaves memory when that time is over.
    func set(_ passphrase: Data, for owner: PGPSecretKeyOwner) {
        lock.lock(); defer { lock.unlock() }
        wipe(owner)
        let lifetime = lifetime()
        entries[owner] = Entry(passphrase: passphrase, enteredAt: now(), lifetime: lifetime)
        if let seconds = lifetime.seconds {
            after(seconds + 1) { [weak self] in self?.purgeExpired() }
        }
    }

    func forget(_ owner: PGPSecretKeyOwner) {
        lock.lock(); defer { lock.unlock() }
        wipe(owner)
        entries[owner] = nil
    }

    func forget(accountId: String) {
        lock.lock(); defer { lock.unlock() }
        // Owners copied out first: wiping while the dictionary is being
        // iterated would zero a copy, not the stored bytes.
        for owner in Array(entries.keys) where owner.accountId == accountId {
            wipe(owner)
            entries[owner] = nil
        }
    }

    func forgetAll() {
        lock.lock(); defer { lock.unlock() }
        for owner in Array(entries.keys) { wipe(owner) }
        entries = [:]
    }

    /// Wipes what has expired; called on a timer too, so an unused
    /// passphrase does not wait for the next signing to leave memory.
    func purgeExpired() {
        lock.lock(); defer { lock.unlock() }
        purgeLocked()
    }

    private func purgeLocked() {
        let at = now()
        let expired = Array(entries.keys).filter { owner in
            entries[owner].map { $0.lifetime.isExpired(enteredAt: $0.enteredAt, now: at) } ?? false
        }
        for owner in expired {
            wipe(owner)
            entries[owner] = nil
        }
    }

    /// Zeroes the stored bytes before letting go of them. Best effort, as in
    /// `PGPPassphrases`.
    private func wipe(_ owner: PGPSecretKeyOwner) {
        guard let count = entries[owner]?.passphrase.count, count > 0 else { return }
        entries[owner]?.passphrase.resetBytes(in: 0..<count)
    }
}

/// What the compose window says when a message cannot be signed. In every
/// case nothing was sent and the message stays in the window.
enum PGPComposeSigning {
    /// The bytes `MailStore.send` hands to Gmail: the signed message when
    /// there is one, exactly as signed (`build` is not called); otherwise
    /// `build`'s.
    static func outgoingRaw(signed: Data?, build: () -> Data) -> Data {
        if let signed { return signed }
        return build()
    }

    /// The signing errors that are answered by asking the passphrase again.
    static func asksForPassphrase(_ error: Error) -> Bool {
        switch error as? PGPOutboundError {
        case .badPassphrase?, .passphraseRequired?: return true
        default: return false
        }
    }

    /// Shown when Sign is on and there are Bcc recipients: a signed message
    /// goes over SMTP as it is, Bcc header included (DEC-104).
    static let bccRefused = "Bcc can't be used with a signed message: everyone would see who got a copy. "
        + "Move them to To or Cc, or remove them."

    /// The text for a failed signing (analysis 6.4).
    static func message(for error: Error) -> String {
        let notSent = "The message was not sent."
        if let error = error as? PGPMessageSizeError { return PGPMessageSize.message(for: error) }
        if let error = error as? PGPMIMEBuilder.BuildError {
            switch error {
            case .entityNotTransportSafe:
                return "DreaMail can’t sign this message as it is: an attachment’s name or type "
                    + "can’t be carried unchanged in a signed message. \(notSent)"
            case .bccNotAllowed:
                return bccRefused
            case .notArmored, .boundaryInContent:
                return "DreaMail couldn’t sign this message. \(notSent)"
            }
        }
        switch error as? PGPOutboundError {
        case .badPassphrase?, .passphraseRequired?:
            return "That passphrase didn’t unlock your key."
        case .keyExpired?:
            return "Your key can’t sign: it has expired. \(notSent)"
        case .keyRevoked?:
            return "Your key can’t sign: it was revoked. \(notSent)"
        case .keyMayBeRevoked?:
            return "Your key can’t sign: it may be revoked. \(notSent)"
        case .noSigningKey?:
            return "DreaMail can’t sign with this key: it needs an Ed25519 or P-256 signing key. "
                + "Generate a new key in Settings › OpenPGP to send signed mail. \(notSent)"
        case .policyViolation?:
            // Also a secret key not protected as the library requires.
            return "DreaMail can’t sign with this key. Import it again with “Import your secret key…”, "
                + "or generate a new key in Settings › OpenPGP. \(notSent)"
        case .noSecretKey?, .invalidOptions?, .recipientKeyNotAccepted?:
            return "There’s no OpenPGP key to sign with for this address. \(notSent)"
        case .keysUnavailable?:
            return "Your OpenPGP key couldn’t be read just now. \(notSent)"
        case .tooLarge?:
            return "This message is too large to sign. \(notSent)"
        case .unavailable?:
            return "Signing isn’t available in this build. \(notSent)"
        default:
            return "DreaMail couldn’t sign this message. \(notSent)"
        }
    }
}

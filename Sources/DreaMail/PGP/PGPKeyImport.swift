import Foundation

// Settings → OpenPGP keys: what an import is, kept out of the view so it is
// compiled into the unit tests.

/// Which button started an import.
enum PGPKeyImportKind: Equatable {
    case publicKeys, secretKeys
}

/// The file panel of Settings → OpenPGP keys. What to import, and into
/// which account, is fixed when the panel opens and kept apart from
/// `isPresented`: SwiftUI sets that to false before it calls the panel's
/// completion, so a kind derived from it read as "public" there and a secret
/// key was imported as its public half only.
struct PGPImportPanel: Equatable {
    struct Request: Equatable {
        let kind: PGPKeyImportKind
        let accountId: String
    }

    var isPresented = false
    private(set) var request: Request?

    mutating func open(_ kind: PGPKeyImportKind, accountId: String) {
        request = Request(kind: kind, accountId: accountId)
        isPresented = true
    }
}

/// What Settings → OpenPGP says for an error of a key import, export or removal.
enum PGPErrorText {
    // Workaround: rPGP 0.23.1 refuses about 1 in 256 GnuPG Ed25519 secret keys
    // exported without a passphrase (rpgp/rpgp#901, dreamail-openpgp#16).
    // Remove this hint when the library accepts these keys.
    static let gnupgPassphraseHint = "If this key comes from GnuPG and has no passphrase, set one and export it again: "
        + "gpg --passwd <your address>, then gpg --armor --export-secret-keys <your address>."

    /// What deleting a key loses, or leaves unknown, of its revocation.
    private static func revocationWarning(_ validity: PGPKeyValidity) -> String {
        switch validity {
        case .revoked: return " It is revoked: once it is deleted, DreaMail no longer knows that."
        case .maybeRevoked: return " It may be revoked: once it is deleted, DreaMail no longer knows that."
        case .unsupported, .broken: return " DreaMail can’t tell whether it was revoked."
        case .valid, .expired: return ""
        }
    }

    /// Asked before a stored key is deleted.
    static func deletion(of key: PGPKeySummary) -> String {
        let consequence = key.hasSecretKey
            ? "The key and its secret half are removed from this Mac. Mail encrypted to it can no longer be read here."
            : "Signatures by this key will read “Can’t verify” again."
        return consequence + revocationWarning(key.validity)
    }

    /// What an import did. A key counts as imported where the file changed
    /// the stored certificate or its secret half went in.
    static func imported(_ keys: [PGPKeySummary]) -> String {
        let stored = keys.filter { !$0.notUpdated && (!$0.certificateUnchanged || $0.hasSecretKey) }.count
        let notValid = keys.filter { $0.validity != .valid }.count
        let known = keys.filter {
            $0.certificateUnchanged && !$0.notUpdated && !$0.hasSecretKey && !$0.secretHalfKept && [.valid, .expired].contains($0.validity)
        }.count
        // The fingerprint first: a key's owner chooses its names, and may
        // write another contact's.
        let notUpdated = keys.filter(\.notUpdated).map { key in
            PGPDisplay.grouped(key.key.fingerprint) + (key.userIDs.first.map { " (\(PGPDisplay.safeUserID($0)))" } ?? "")
        }
        let secretKept = keys.filter(\.secretHalfKept).count
        var sentences: [String] = []
        if stored > 0 { sentences.append(stored == 1 ? "Imported 1 key." : "Imported \(stored) keys.") }
        if notValid > 0 {
            sentences.append("Revoked, expired or unsupported: \(notValid). A stored copy that is revoked or can’t be read is kept; delete the key first to replace it.")
        }
        if known > 0 {
            sentences.append(keys.count == 1 ? "DreaMail already has everything in that file."
                                 : "Already in DreaMail, with nothing new in the file: \(known).")
        }
        if secretKept > 0 {
            sentences.append((keys.count == 1
                ? "The secret key in the file lacks a part of the one on this Mac, so the stored one was kept."
                : "Secret keys that lack a part of the ones on this Mac: \(secretKept). The stored ones were kept.")
                + " Keep the file if it holds a part this Mac doesn’t have.")
        }
        if !notUpdated.isEmpty {
            sentences.append("Not updated, because DreaMail can’t add what the file says to its stored copy: \(notUpdated.joined(separator: ", ")). "
                + "To use the file’s copy, delete the key first, then import the file again. "
                + "If it’s your own key, deleting it also deletes its secret key from this Mac: make sure you have a backup.")
        }
        return sentences.joined(separator: " ")
    }

    /// `secretImport`: the error comes from "Import your secret key…", where
    /// an unreadable file gets the GnuPG hint after the generic line.
    static func message(_ error: Error, secretImport: Bool = false) -> String {
        let unusable = "That file holds no key DreaMail can use."
            + (secretImport ? "\n" + gnupgPassphraseHint : "")
        if let stored = error as? PGPStoredKeyUnreadable {
            return "DreaMail can’t read its stored copy of this key. Delete the key from the list, then import it again."
                + revocationWarning(stored.validity)
        }
        switch error as? PGPKeyExportError {
        case .notStored?: return "That key is no longer stored in this account."
        case .notPublic?: return "That key can’t be exported: its stored copy isn’t a public key alone."
        case nil: break
        }
        switch error as? PGPKeyImportError {
        case .secretKeyInPublicImport?:
            return "That file holds a secret key. Use “Import your secret key…” to import it as your key."
        case .notListed?:
            return "The key was stored but doesn’t show as expected in this account’s list. Import it again."
        case nil: break
        }
        switch error as? PGPOutboundError {
        case .badPassphrase?: return "That passphrase doesn’t unlock the key. Import it again."
        case .noSecretKey?: return "Import one secret key at a time to re-protect it."
        case .policyViolation?: return "DreaMail can’t use that key."
        case .tooLarge?: return "That file or passphrase is too large."
        case .malformed?: return unusable
        case .unavailable?: return "This version of DreaMail has no OpenPGP support."
        case nil: break
        default: return "That didn’t work."
        }
        switch error as? PGPEngineError {
        case .noSecretKey?: return "No usable secret key in that file (it may be expired, revoked or public only)."
        case .malformed?, .unsupported?: return unusable
        case .tooLarge?: return "That file is too large (at most 1 MB and 50 keys)."
        case .unavailable?: return "This version of DreaMail has no OpenPGP support."
        case .passphraseRequired?, .notIntegrityProtected?, .weakKeyProtection?: return "That didn’t work."
        case .keysUnavailable?: return "Your keys can’t be read right now. Unlock your Mac and try again."
        case nil: return error.localizedDescription
        }
    }
}

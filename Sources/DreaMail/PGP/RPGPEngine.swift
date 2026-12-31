import Foundation
#if canImport(DreaMailRPGP)
import DreaMailRPGP
#endif

/// `OpenPGPEngine` over rPGP, through the dreamail-openpgp package (step 4B,
/// scope B: verify, decrypt, read and import keys; scope C's outbound calls
/// are in `RPGPOutbound.swift`).
///
/// Split in two so the part that can be wrong is tested without the
/// library: `RPGPEngine` turns calls into byte buffers and the library's
/// JSON answers into the engine types, and is compiled and tested always;
/// `LinkedRPGPBindings`, a few lines that call the C functions, is compiled
/// only when the `DreaMailRPGP` module is linked into the build.
///
/// The library is stateless. Keys live in `PGPKeyStore` (secret keys in the
/// Keychain, certificates in the encrypted database) and are read on every
/// call; nothing is cached here.
///
/// The C calls are synchronous and can take a while: they run on a queue of
/// their own, never on the main thread or the cooperative pool, with a
/// cancellation check on each side. Swift `Data` copies of the passphrase,
/// secret keys and plaintext cannot be wiped reliably; the library zeroes
/// its own buffers, the Swift side only keeps copies short-lived.
struct RPGPEngine: OpenPGPEngine {
    /// The library's own input limit (`MAX_INPUT` in dreamail-openpgp):
    /// larger input is refused here, before it is copied across.
    static let maxInputBytes = 48 * 1024 * 1024

    let bindings: any RPGPBindings
    let store: any PGPKeyStore
    var now: @Sendable () -> Date = { Date() }

    func verifyDetached(signedData: Data, signature: Data) async throws -> [PGPSignatureResult] {
        try Self.checkSize(signedData, signature)
        let certs = try await store.certificates()
        let now = unixNow
        return try await read(certificates: certs) { bindings, _, certs in
            bindings.verifyDetached(signedData, signature, certs, now)
        }.signatures
    }

    func verifyCleartext(_ message: Data) async throws -> PGPCleartextResult {
        try Self.checkSize(message)
        let certs = try await store.certificates()
        let now = unixNow
        let read = try await read(certificates: certs) { bindings, _, certs in
            bindings.verifyCleartext(message, certs, now)
        }
        return PGPCleartextResult(signedText: read.data, signatures: read.signatures)
    }

    /// Plaintext leaves only with the library's explicit statement that an
    /// integrity check was verified; anything else is discarded and reported
    /// as `.notIntegrityProtected`.
    func decrypt(_ message: Data) async throws -> PGPDecryptionResult {
        try Self.checkSize(message)
        let secrets = try await store.secretKeys()
        guard !secrets.isEmpty else { throw PGPEngineError.noSecretKey }
        let certs = try await store.certificates()
        let passphrase = try await store.passphrase()
        let now = unixNow
        let read = try await read(secrets: secrets, certificates: certs) { bindings, secrets, certs in
            bindings.decrypt(message, secrets, passphrase, certs, now)
        }
        guard read.reply.integrityProtected == true else { throw PGPEngineError.notIntegrityProtected }
        return PGPDecryptionResult(plaintext: read.data, signatures: read.signatures)
    }

    /// Runs `body` with the stored keys joined. One key the library cannot
    /// read makes it refuse the whole input as `.malformed`, as a damaged
    /// message does: `body` then runs once more without such keys, if there
    /// are any. A block cut short it skips without a word, so that one is
    /// left out from the start.
    private func read(secrets: [PGPArmoredKey] = [], certificates: [PGPArmoredKey],
                      _ body: @escaping @Sendable (any RPGPBindings, _ secrets: Data, _ certificates: Data) -> RPGPRawReply)
        async throws -> (data: Data, reply: RPGPReply, signatures: [PGPSignatureResult]) {
        func attempt(_ secrets: [PGPArmoredKey], _ readable: [PGPArmoredKey])
            async throws -> (data: Data, reply: RPGPReply, signatures: [PGPSignatureResult]) {
            let (secretData, certificateData) = (secrets.joined, readable.joined)
            let raw = try await call { body($0, secretData, certificateData) }
            let reply = try RPGPReply.decode(raw.json)
            let refused = Set(certificates.map(\.key)).subtracting(readable.map(\.key))
            return (raw.data, reply, try reply.signatures(certificates, refused: refused))
        }
        let whole = (secrets.filter(\.isWhole), certificates.filter(\.isWhole))
        do {
            return try await attempt(whole.0, whole.1)
        } catch PGPEngineError.malformed {
            let readable = (try await self.readable(whole.0), try await self.readable(whole.1))
            guard readable != whole else { throw PGPEngineError.malformed }
            return try await attempt(readable.0, readable.1)
        }
    }

    private func readable(_ keys: [PGPArmoredKey]) async throws -> [PGPArmoredKey] {
        let unreadable = Set(try await inspect(stored: keys).filter { $0.created == nil }.map(\.key))
        return keys.filter { !unreadable.contains($0.key) }
    }

    func inspectKeys(_ data: Data) async throws -> [PGPKeySummary] {
        try Self.checkSize(data)
        try Self.refuseNeutralized(data)
        let now = unixNow
        let reply = try await call { $0.inspectKeys(data, now) }
        return try RPGPReply.decode(reply.json).keys ?? []
    }

    /// Stores the certificates the library re-serialized after checking
    /// them, never `data` itself: one armored block per key, in the order of
    /// the keys the library lists. A stored revoked certificate is never
    /// replaced by a copy without the revocation (`keepingRevocations`).
    func importKeys(_ data: Data) async throws -> [PGPKeySummary] {
        try Self.checkSize(data)
        try Self.refuseNeutralized(data)
        let now = unixNow
        let reply = try await call { $0.importPublic(data, now) }
        let keys = try RPGPReply.decode(reply.json).keys ?? []
        let blocks = try Self.pair(keys, PGPArmorBlocks.split(reply.data))
        let (kept, summaries) = try await keepingRevocations(blocks, keys)
        try await store.addCertificates(kept)
        return summaries
    }

    /// An older copy of a key, without its revocation signature or with an
    /// older self-signature, must not make a revoked or expired key valid
    /// again: where the stored certificate is revoked (and the new one is
    /// not) or expired (and the new one is valid), the stored one stays, and
    /// its summary is what the import reports. So does one the library can
    /// no longer read or trust: it may be revoked. With nothing but such keys
    /// in the file, `PGPStoredKeyUnreadable` says so.
    ///
    /// A valid stored certificate stays where the file brings no revocation
    /// it lacks and is older: it expires earlier (or has expired), or lacks a
    /// revocation the stored one has. Where each has a revocation the other
    /// lacks, neither copy may stand for the key: the stored one stays and is
    /// marked as revoked, until the user deletes it.
    ///
    /// shortcut: a renewal of an expired key, an expiry its owner brought
    /// forward and a newer export without the old revocations are also kept
    /// out until the stored key is deleted, and an older copy that differs in
    /// neither way (e.g. only in a subkey's expiry) still replaces it; until
    /// the two are merged with the library's `dm_pgp_merge_certificates`.
    private func keepingRevocations(_ blocks: [PGPArmoredKey], _ keys: [PGPKeySummary])
        async throws -> ([PGPArmoredKey], [PGPKeySummary]) {
        var kept: [PGPArmoredKey] = []
        var summaries: [PGPKeySummary] = []
        for (block, key) in zip(blocks, keys) {
            var block = block, key = key
            key = key.standing(in: [block])
            block.revoked = key.validity == .revoked
            if let stored = try await store.certificate(block.key) {
                let old = try await inspect(stored: [stored])
                    .first { $0.key == block.key }
                if key.validity != .revoked, let old,
                   [.revoked, .maybeRevoked, .unsupported, .broken].contains(old.validity)
                    || (old.validity == .expired && key.validity == .valid) {
                    summaries.append(old)
                    continue
                }
                if key.validity != .revoked, var old, old.validity == .valid {
                    let (ours, theirs) = (PGPPackets.revoked(in: stored.armored), PGPPackets.revoked(in: block.armored))
                    let brings = !theirs.isSubset(of: ours), lacks = !ours.isSubset(of: theirs)
                    if brings && lacks {
                        var marked = stored
                        marked.revoked = true
                        kept.append(marked)
                        old.validity = .revoked
                        summaries.append(old)
                        continue
                    }
                    // An expired copy expires earlier than a valid one.
                    if !brings, lacks || (key.expires ?? .distantFuture) < (old.expires ?? .distantFuture) {
                        old.keptOverOlderCopy = true
                        summaries.append(old)
                        continue
                    }
                }
                // "Verified by you" (DEC-268) covers the user IDs the user
                // saw: a copy that brings another one drops the mark. The
                // names of an unreadable copy vouch for nothing.
                let known = old.map { $0.isUnusableCopy ? [] : $0.userIDs } ?? []
                block.addsUserIDs = !Set(key.userIDs).isSubset(of: known)
            }
            kept.append(block)
            summaries.append(key)
        }
        if kept.isEmpty, !summaries.isEmpty, summaries.allSatisfy(\.isUnusableCopy) {
            throw PGPStoredKeyUnreadable(validity: [.revoked, .maybeRevoked].first { worst in
                summaries.contains { $0.validity == worst }
            } ?? .unsupported)
        }
        return (kept, summaries)
    }

    /// A separate, explicit action: valid secret keys, re-serialized, into
    /// the secret store; their public halves into the certificates (first,
    /// so a key's secret half is never stored without its certificate).
    func importSecretKeys(_ data: Data) async throws -> [PGPKeySummary] {
        let read = try await parsedSecretKeys(data)
        let (kept, summaries) = try await keepingRevocations(read.publicBlocks, read.publicKeys)
        // No new secret half beside a stored certificate that cannot be read.
        let refused = summaries.filter(\.isUnusableCopy)
        // Beside a certificate kept over an older copy, the stored secret half
        // stays too: the file's may lack a newer subkey, and its mail could no
        // longer be read. Not one that must be re-protected or cannot be read
        // or used: there DreaMail itself asks for this import.
        var ownSecret: Set<PGPKeyReference> = []
        for key in summaries.filter(\.keptOverOlderCopy).map(\.key) {
            guard let secret = try await store.secretKey(key),
                  let own = try await inspect(stored: [PGPArmoredKey(key: key, armored: secret)]).first,
                  !own.needsReprotection, !own.isUnusableCopy else { continue }
            ownSecret.insert(key)
        }
        try await store.addCertificates(kept)
        try await store.addSecretKeys(read.secretBlocks.filter { block in
            !ownSecret.contains(block.key) && !refused.contains { $0.key == block.key }
        })
        // Each key's standing is the stored certificate's, not the file's.
        return read.keys.map { key in
            if let old = refused.first(where: { $0.key == key.key }) { return old }
            var key = key
            if let own = summaries.first(where: { $0.key == key.key }) {
                key.validity = own.validity
                key.keptOverOlderCopy = own.keptOverOlderCopy
                key.hasSecretKey = key.hasSecretKey && !ownSecret.contains(key.key)
            }
            return key
        }
    }

    func readSecretKeys(_ data: Data) async throws -> [PGPKeySummary] {
        try await parsedSecretKeys(data).keys
    }

    /// The library's reading of secret keys, shared by the import and the
    /// check of a key just made, so both read them the same way.
    private func parsedSecretKeys(_ data: Data) async throws
        -> (keys: [PGPKeySummary], secretBlocks: [PGPArmoredKey],
            publicKeys: [PGPKeySummary], publicBlocks: [PGPArmoredKey]) {
        try Self.checkSize(data)
        try Self.refuseNeutralized(data)
        let now = unixNow
        let secret = try await call { $0.importSecret(data, now) }
        let keys = try RPGPReply.decode(secret.json).keys ?? []
        guard !keys.isEmpty else { throw PGPEngineError.noSecretKey }
        let secretBlocks = try Self.pair(keys, PGPArmorBlocks.split(secret.data))
        let secretData = secret.data
        let publicHalves = try await call { $0.importPublic(secretData, now) }
        let publicKeys = try RPGPReply.decode(publicHalves.json).keys ?? []
        let publicBlocks = try Self.pair(publicKeys, PGPArmorBlocks.split(publicHalves.data))
        guard Set(publicBlocks.map(\.key)).isSuperset(of: secretBlocks.map(\.key)) else {
            throw PGPEngineError.malformed
        }
        return (keys, secretBlocks, publicKeys, publicBlocks)
    }

    /// Each store read on its own, merged by fingerprint: a key whose
    /// secret half is stored is listed once, with `hasSecretKey`. Signing
    /// and encrypting go by the certificate, so that is what is listed,
    /// unless only the secret half cannot be read or trusted. How that half
    /// is protected, only it can say; and it still names the owner where the
    /// certificate cannot be read. shortcut: the certificate can say "can
    /// sign" where this secret half cannot (a new signing subkey whose secret
    /// is elsewhere, an expired copy not protected as required): signing is
    /// then refused, until the library reads the two halves together.
    func keys() async throws -> [PGPKeySummary] {
        var merged = try await inspect(stored: store.secretKeys()).map(\.withSecret)
        for key in try await inspect(stored: store.certificates()) {
            guard let index = merged.firstIndex(where: { $0.key == key.key }) else {
                merged.append(key)
                continue
            }
            if !merged[index].isUnusableCopy || ![.valid, .expired].contains(key.validity) {
                let secret = merged[index]
                var own = key.withSecret
                own.needsReprotection = secret.needsReprotection
                own.isUnusableCopy = key.isUnusableCopy || secret.isUnusableCopy
                if key.isUnusableCopy { own.userIDs += secret.userIDs.filter { !key.userIDs.contains($0) } }
                merged[index] = own
            }
        }
        return merged
    }

    func deleteKey(_ key: PGPKeyReference) async throws {
        try await store.remove(key)
    }

    var unixNow: Int64 { Int64(now().timeIntervalSince1970) }

    /// A block neutralized as GnuPG does it (a colon before its BEGIN
    /// line, as in the revocation file of a key's backup) is not read: the
    /// library finds armor that does not start its line, so the colon alone
    /// would not stop an import from revoking the key.
    static func refuseNeutralized(_ data: Data) throws {
        if data.range(of: Data(":-----BEGIN PGP ".utf8)) != nil { throw PGPEngineError.malformed }
    }

    private static func checkSize(_ inputs: Data...) throws {
        if inputs.contains(where: { $0.count > maxInputBytes }) { throw PGPEngineError.tooLarge }
    }

    /// The library writes one armored block per listed key, in order. Any
    /// other count means the answer cannot be trusted to say which block is
    /// which key: nothing is stored.
    private static func pair(_ keys: [PGPKeySummary], _ blocks: [Data]) throws -> [PGPArmoredKey] {
        guard !keys.isEmpty, keys.count == blocks.count else { throw PGPEngineError.malformed }
        return zip(keys, blocks).map { PGPArmoredKey(key: $0.key, armored: $1) }
    }

    /// The library's calls run here: synchronous and possibly slow, so off
    /// the main thread and the cooperative pool.
    static let queue = DispatchQueue(label: "io.github.bateman.DreaMail.rpgp",
                                     qos: .userInitiated, attributes: .concurrent)

    /// Runs one library call on `queue`. A task cancelled while the call
    /// runs does not stop it: the result is discarded.
    func call<T: Sendable>(on queue: DispatchQueue = RPGPEngine.queue,
                           _ body: @escaping @Sendable (any RPGPBindings) -> T) async throws -> T {
        try Task.checkCancellation()
        let bindings = self.bindings
        let reply = await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: body(bindings)) }
        }
        try Task.checkCancellation()
        return reply
    }
}

private extension PGPKeySummary {
    /// The key as the library read it, unless DreaMail remembers it as
    /// revoked, or its stored copy holds a revocation the library does not
    /// count (DEC-338).
    func standing(in stored: [PGPArmoredKey]) -> PGPKeySummary {
        guard validity != .revoked, let own = stored.first(where: { $0.key == key }), own.mayBeRevoked
        else { return self }
        var copy = self
        copy.validity = own.revoked ? .revoked : .maybeRevoked
        return copy
    }

    var withSecret: PGPKeySummary {
        var copy = self
        copy.hasSecretKey = true
        return copy
    }
}

/// The engine of this build: rPGP when the library is linked, otherwise
/// one that refuses every call.
enum PGPEngines {
    static func engine(store: any PGPKeyStore) -> any OpenPGPEngine {
        #if canImport(DreaMailRPGP)
        RPGPEngine(bindings: LinkedRPGPBindings(), store: store)
        #else
        UnavailableOpenPGPEngine()
        #endif
    }
}

/// One key as the library re-serialized it: a single armored block.
struct PGPArmoredKey: Sendable, Equatable {
    let key: PGPKeyReference
    let armored: Data
    /// A re-import whose user IDs the stored copy did not all have.
    var addsUserIDs = false
    /// DreaMail remembers the key as revoked, whatever the library says now
    /// (DEC-338).
    var revoked = false

    var mayBeRevoked: Bool { revoked || PGPPackets.holdsRevocation(armored) }
    /// Not cut short: the library skips a block without its first or last
    /// line and says nothing.
    var isWhole: Bool { !PGPArmorBlocks.split(armored).isEmpty }
}

extension [PGPArmoredKey] {
    var joined: Data { reduce(into: Data()) { $0.append($1.armored) } }
}

extension OpenPGPEngine {
    /// What stored keys are, one bad key never hiding the others: where the
    /// library refuses them together, or leaves one out, each is read on its
    /// own, and one it cannot read (e.g. with a subkey of another version,
    /// since v0.4.2) is listed as `.unsupported`, with no creation date. An
    /// unsupported or broken key, whose user IDs the library does not give,
    /// has those in its packets. What DreaMail knows of a revocation comes first
    /// (`standing`).
    func inspect(stored keys: [PGPArmoredKey]) async throws -> [PGPKeySummary] {
        try await read(stored: keys).map { key in
            var key = key
            if [.unsupported, .broken].contains(key.validity),
               let stored = keys.first(where: { $0.key == key.key }) {
                key.isUnusableCopy = true
                key.userIDs = PGPPackets.read(stored.armored).filter { $0.tag == PGPPackets.userID }
                    .map { String(decoding: $0.body, as: UTF8.self) }
            }
            return key.standing(in: keys)
        }
    }

    private func read(stored keys: [PGPArmoredKey]) async throws -> [PGPKeySummary] {
        guard !keys.isEmpty else { return [] }
        do {
            let together = try await inspectKeys(keys.joined)
            if Set(together.map(\.key)).isSuperset(of: keys.map(\.key)) { return together }
        } catch PGPEngineError.malformed {}
        var out: [PGPKeySummary] = []
        for key in keys {
            var alone: [PGPKeySummary] = []
            do { alone = try await inspectKeys(key.armored) } catch PGPEngineError.malformed {}
            out.append(alone.first { $0.key == key.key }
                       ?? PGPKeySummary(key: key.key, userIDs: [], hasSecretKey: false,
                                        created: nil, expires: nil, validity: .unsupported))
        }
        return out
    }
}

/// The packets of one armored key (RFC 9580 §4.2), to name the owner of a
/// stored key the library cannot read or trust and to find a revocation it
/// no longer counts. Nothing here ever makes a key usable.
enum PGPPackets {
    static let userID: UInt8 = 13

    /// The revocations of the key, a subkey or a user ID in a certificate,
    /// each with its hash and the packet it revokes (it comes after it).
    static func revocations(_ certificate: Data) -> [(type: UInt8, hash: UInt8, target: Data)] {
        var target = Data()
        var found: [(type: UInt8, hash: UInt8, target: Data)] = []
        for packet in read(certificate) {
            guard packet.tag == 2 else { target = packet.body; continue }
            let head = [UInt8](packet.body.prefix(4))
            guard head.count == 4 else { continue }
            // Version, type, algorithm, hash; in v3 the type comes third, and
            // the hash too far on to matter.
            let (type, hash) = head[0] == 3 ? (head[2], 0) : (head[1], head[3])
            if [0x20, 0x28, 0x30].contains(type) { found.append((type, hash, target)) }
        }
        return found
    }

    /// What a certificate revokes, whichever signature does it: the same
    /// subkey revoked twice is not a new revocation.
    static func revoked(in certificate: Data) -> Set<Data> {
        Set(revocations(certificate).map { Data([$0.type]) + $0.target })
    }

    /// Whether a stored key holds a revocation of the key, or one of a subkey
    /// by an ECDSA key with a hash shorter than its curve: since v0.4.2 the
    /// library ignores the latter, the subkey would be usable again, and for
    /// a signature it does not say which subkey made it, so the whole key
    /// counts. Not verified here, but an import keeps only signatures that
    /// verify.
    static func holdsRevocation(_ certificate: Data) -> Bool {
        let revocations = revocations(certificate)
        if revocations.contains(where: { $0.type == 0x20 }) { return true }
        let primary = [UInt8](read(certificate).first?.body ?? Data())
        // Version, creation (4), algorithm, in v6 a length (4), then the
        // curve's OID after its length, and the point: its length in bits
        // (2), then 4, x, y.
        let oid = primary.first == 6 ? 10 : 6
        guard primary.count > oid, primary[5] == 19 else { return false }
        let point = oid + 1 + Int(primary[oid])
        guard primary.count > point + 1 else { return false }
        let field = (Int(primary[point]) << 8 | Int(primary[point + 1])) / 16
        let digestSizes: [UInt8: Int] = [2: 20, 11: 28, 8: 32, 12: 32, 9: 48, 10: 64, 14: 64]
        return revocations.contains { $0.type == 0x28 && digestSizes[$0.hash, default: 64] < min(field, 64) }
    }

    /// Stops at the first packet that is not whole.
    static func read(_ armored: Data) -> [(tag: UInt8, body: Data)] {
        let lines = String(decoding: PGPArmorBlocks.split(armored).first ?? armored, as: UTF8.self)
            .split(separator: "\n", omittingEmptySubsequences: false)
        let base64 = lines.drop { !$0.isEmpty }.dropFirst()
            .prefix { !$0.hasPrefix("=") && !$0.hasPrefix("-----") }.joined()
        var rest = Data(base64Encoded: String(base64.prefix(base64.count / 4 * 4))) ?? Data()
        func number(_ octets: Int) -> Int? {
            guard rest.count >= octets else { return nil }
            defer { rest = rest.dropFirst(octets) }
            return rest.prefix(octets).reduce(0) { $0 << 8 | Int($1) }
        }
        var packets: [(tag: UInt8, body: Data)] = []
        while let header = rest.popFirst(), header & 0x80 != 0 {
            let tag: UInt8, length: Int?
            if header & 0x40 != 0 {
                tag = header & 0x3F
                switch number(1) {
                case let first? where first < 192: length = first
                case let first? where first < 224: length = number(1).map { (first - 192) << 8 + $0 + 192 }
                case 255?: length = number(4)
                default: length = nil
                }
            } else {
                tag = (header >> 2) & 0x0F
                length = header & 3 == 3 ? nil : number(1 << Int(header & 3))
            }
            guard let length, length <= rest.count else { break }
            packets.append((tag, Data(rest.prefix(length))))
            rest = rest.dropFirst(length)
        }
        return packets
    }
}

/// Splits concatenated armored blocks (the library's own output) at their
/// framing lines. Framing only: nothing inside a block is read.
enum PGPArmorBlocks {
    static func split(_ data: Data) -> [Data] {
        var blocks: [Data] = []
        var current: [UInt8]?
        for line in data.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false) {
            let text = String(decoding: line, as: UTF8.self)
                .trimmingCharacters(in: CharacterSet(charactersIn: " \t\r"))
            if text.hasPrefix("-----BEGIN PGP ") { current = [] }
            if current != nil {
                current?.append(contentsOf: text.utf8)
                current?.append(UInt8(ascii: "\n"))
            }
            if text.hasPrefix("-----END PGP "), let block = current {
                blocks.append(Data(block))
                current = nil
            }
        }
        return blocks
    }
}

/// Where the keys are. The store owns the passphrase prompt and deletion
/// (`remove` leaves nothing behind, DEC-019); an account's keys go with the
/// account. It only ever receives keys the library re-serialized.
protocol PGPKeyStore: Sendable {
    /// Every certificate (public key).
    func certificates() async throws -> [PGPArmoredKey]
    /// The stored certificate of one key, if any.
    func certificate(_ key: PGPKeyReference) async throws -> PGPArmoredKey?
    /// Every secret key.
    func secretKeys() async throws -> [PGPArmoredKey]
    /// The secret key of one key, if it is stored.
    func secretKey(_ key: PGPKeyReference) async throws -> Data?
    /// The passphrase for the secret keys; empty when they have none.
    func passphrase() async throws -> Data
    /// Adds or replaces certificates, one per key.
    func addCertificates(_ keys: [PGPArmoredKey]) async throws
    /// Adds or replaces secret keys, one per key; each key's certificate is
    /// already stored.
    func addSecretKeys(_ keys: [PGPArmoredKey]) async throws
    /// Removes a key, public and secret parts.
    func remove(_ key: PGPKeyReference) async throws
}

/// The C functions as Swift closures, so tests can stand in for them.
protocol RPGPBindings: Sendable {
    func verifyDetached(_ data: Data, _ signature: Data, _ certs: Data, _ now: Int64) -> RPGPRawReply
    func verifyCleartext(_ message: Data, _ certs: Data, _ now: Int64) -> RPGPRawReply
    func decrypt(_ message: Data, _ secretKeys: Data, _ passphrase: Data, _ certs: Data,
                 _ now: Int64) -> RPGPRawReply
    func inspectKeys(_ data: Data, _ now: Int64) -> RPGPRawReply
    func importPublic(_ data: Data, _ now: Int64) -> RPGPRawReply
    func importSecret(_ data: Data, _ now: Int64) -> RPGPRawReply

    // Outbound (scope C). Options are the library's JSON; passphrases and
    // keys travel only in their own arguments.
    func capabilities() -> RPGPRawReply
    func generateKey(_ options: Data, _ passphrase: Data, _ now: Int64) -> RPGPKeyMaterial
    func signDetached(_ data: Data, _ certs: Data, _ secretKey: Data, _ passphrase: Data,
                      _ options: Data, _ now: Int64) -> RPGPRawReply
    func planEncryption(_ certs: Data, _ options: Data, _ now: Int64) -> RPGPRawReply
    func encrypt(_ data: Data, _ certs: Data, _ options: Data, _ now: Int64) -> RPGPRawReply
    func signEncrypt(_ data: Data, _ certs: Data, _ options: Data, _ secretKey: Data,
                     _ passphrase: Data, _ signingOptions: Data, _ now: Int64) -> RPGPRawReply
    func reprotectSecret(_ secretKey: Data, _ oldPassphrase: Data, _ newPassphrase: Data,
                         _ now: Int64) -> RPGPRawReply
}

struct RPGPRawReply: Sendable, Equatable {
    let json: Data
    let data: Data
}

/// The library's JSON answer (see `rust/src/lib.rs` in dreamail-openpgp).
struct RPGPReply: Decodable, Equatable {
    struct Key: Decodable, Equatable {
        let fingerprint: String
        let userIDs: [String]
        let hasSecret: Bool
        let created: Int64
        let expires: Int64?
        let validity: String
        let algorithm: String?
        let version: Int?
        let subkeys: [Subkey]?
        /// The primary key's own signing verdict (GnuPG's default keys sign
        /// with it). Absent before dreamail-openpgp's v4 signing release:
        /// nil, read as "does not sign".
        let canSign: Bool?
        let signingUsability: String?

        /// What the library says a subkey is and can do outbound.
        struct Subkey: Decodable, Equatable {
            let algorithm: String?
            let canSign: Bool?
            let canEncrypt: Bool?
            let signingUsability: String?

            enum CodingKeys: String, CodingKey {
                case algorithm
                case canSign = "can_sign_outbound"
                case canEncrypt = "can_encrypt_outbound"
                case signingUsability = "signing_usability"
            }
        }

        enum CodingKeys: String, CodingKey {
            case fingerprint, created, expires, validity, subkeys, algorithm, version
            case userIDs = "user_ids"
            case hasSecret = "has_secret"
            case canSign = "can_sign_outbound"
            case signingUsability = "signing_usability"
        }

        var summary: PGPKeySummary {
            PGPKeySummary(key: PGPKeyReference(fingerprint: fingerprint), userIDs: userIDs,
                          hasSecretKey: hasSecret,
                          created: Date(timeIntervalSince1970: TimeInterval(created)),
                          expires: expires.map { Date(timeIntervalSince1970: TimeInterval($0)) },
                          // An unknown state is not trusted.
                          validity: PGPKeyValidity(rawValue: validity) ?? .unsupported,
                          canSignOutbound: canSign == true || subkeys?.contains { $0.canSign == true } == true,
                          canEncryptOutbound: subkeys?.contains { $0.canEncrypt == true } ?? false,
                          // Only subkeys the outbound policy would use: an
                          // unbound, revoked or expired subkey appended to a
                          // legacy key must not make it look modern.
                          algorithms: ([algorithm] + (subkeys ?? [])
                              .filter { $0.canSign == true || $0.canEncrypt == true }
                              .map(\.algorithm)).compactMap { $0 },
                          version: version,
                          needsReprotection: ([signingUsability] + (subkeys ?? []).map(\.signingUsability))
                              .contains("needs_reprotection"))
        }
    }

    struct Signature: Decodable, Equatable {
        let status: String
        let signer: Key?
        let keyID: String?

        enum CodingKeys: String, CodingKey {
            case status, signer
            case keyID = "key_id"
        }
    }

    let ok: Bool
    let error: String?
    let integrityProtected: Bool?
    let rawSignatures: [Signature]?
    let rawKeys: [Key]?

    enum CodingKeys: String, CodingKey {
        case ok, error
        case integrityProtected = "integrity_protected"
        case rawSignatures = "signatures"
        case rawKeys = "keys"
    }

    var keys: [PGPKeySummary]? { rawKeys?.map(\.summary) }

    /// Unknown statuses are not trusted: they read as `.unsupported`. A
    /// "good" or "key not valid" without its signer is malformed. A signer
    /// that is or may be revoked, by what is `stored`, is never "good", nor
    /// is one whose certificate was `refused`: a revocation may be in there
    /// (DEC-338). A signature that names a refused key is not by an unknown
    /// one. Its subkeys are not known, so one of theirs stays "unknown".
    func signatures(_ stored: [PGPArmoredKey] = [], refused: Set<PGPKeyReference> = []) throws -> [PGPSignatureResult] {
        try (rawSignatures ?? []).map { sig in
            switch sig.status {
            case "good":
                guard let signer = sig.signer else { throw PGPEngineError.malformed }
                let summary = signer.summary.standing(in: stored)
                if [.revoked, .maybeRevoked].contains(summary.validity) { return .keyNotValid(signer: summary) }
                return refused.contains(summary.key) ? .unsupported : .good(signer: summary)
            case "key_not_valid":
                guard let signer = sig.signer else { throw PGPEngineError.malformed }
                return .keyNotValid(signer: signer.summary.standing(in: stored))
            case "bad": return .bad
            case "unknown_key":
                // A fingerprint, or a key ID: its last 16 digits, in v6 the first.
                let id = (sig.keyID ?? "").uppercased()
                let isRefused = !id.isEmpty && refused.contains {
                    $0.fingerprint.hasSuffix(id) || $0.fingerprint.hasPrefix(id)
                }
                return isRefused ? .unsupported : .unknownKey(keyID: sig.keyID ?? "")
            default: return .unsupported
            }
        }
    }

    /// Decodes a reply; a reply that says `ok: false` becomes its error.
    static func decode(_ json: Data) throws -> RPGPReply {
        guard let reply = try? JSONDecoder().decode(RPGPReply.self, from: json) else {
            throw PGPEngineError.malformed
        }
        guard reply.ok else {
            switch reply.error {
            case "no_secret_key": throw PGPEngineError.noSecretKey
            case "passphrase_required": throw PGPEngineError.passphraseRequired
            case "not_integrity_protected": throw PGPEngineError.notIntegrityProtected
            case "policy_violation": throw PGPEngineError.weakKeyProtection
            case "too_large": throw PGPEngineError.tooLarge
            case "unsupported": throw PGPEngineError.unsupported
            // "malformed", "internal" (a caught panic, a refused clock) and
            // anything unknown: nothing the library said can be used.
            default: throw PGPEngineError.malformed
            }
        }
        return reply
    }
}

#if canImport(DreaMailRPGP)
/// The linked library. Each call copies its result out and frees (and
/// zeroes) the library's buffers before returning.
struct LinkedRPGPBindings: RPGPBindings {
    func verifyDetached(_ data: Data, _ signature: Data, _ certs: Data, _ now: Int64) -> RPGPRawReply {
        Self.take(data.withUnsafeBytes { d in signature.withUnsafeBytes { s in certs.withUnsafeBytes { c in
            dm_pgp_verify_detached(Self.ptr(d), d.count, Self.ptr(s), s.count, Self.ptr(c), c.count, now)
        } } })
    }

    func verifyCleartext(_ message: Data, _ certs: Data, _ now: Int64) -> RPGPRawReply {
        Self.take(message.withUnsafeBytes { m in certs.withUnsafeBytes { c in
            dm_pgp_verify_cleartext(Self.ptr(m), m.count, Self.ptr(c), c.count, now)
        } })
    }

    func decrypt(_ message: Data, _ secretKeys: Data, _ passphrase: Data, _ certs: Data,
                 _ now: Int64) -> RPGPRawReply {
        Self.take(message.withUnsafeBytes { m in secretKeys.withUnsafeBytes { k in
            passphrase.withUnsafeBytes { p in certs.withUnsafeBytes { c in
                dm_pgp_decrypt(Self.ptr(m), m.count, Self.ptr(k), k.count, Self.ptr(p), p.count,
                               Self.ptr(c), c.count, now)
            } }
        } })
    }

    func inspectKeys(_ data: Data, _ now: Int64) -> RPGPRawReply {
        Self.take(data.withUnsafeBytes { d in dm_pgp_inspect_keys(Self.ptr(d), d.count, now) })
    }

    func importPublic(_ data: Data, _ now: Int64) -> RPGPRawReply {
        Self.take(data.withUnsafeBytes { d in dm_pgp_import_public(Self.ptr(d), d.count, now) })
    }

    func importSecret(_ data: Data, _ now: Int64) -> RPGPRawReply {
        Self.take(data.withUnsafeBytes { d in dm_pgp_import_secret(Self.ptr(d), d.count, now) })
    }

    static func ptr(_ buffer: UnsafeRawBufferPointer) -> UnsafePointer<UInt8>? {
        buffer.bindMemory(to: UInt8.self).baseAddress
    }

    static func copy(_ b: DMBuffer) -> Data {
        guard let p = b.ptr, b.len > 0 else { return Data() }
        return Data(bytes: p, count: b.len)
    }

    static func take(_ result: DMResult) -> RPGPRawReply {
        defer { dm_pgp_free(result) }
        return RPGPRawReply(json: copy(result.json), data: copy(result.data))
    }
}
#endif

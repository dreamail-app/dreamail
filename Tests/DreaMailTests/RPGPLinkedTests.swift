#if canImport(DreaMailRPGP)
import CryptoKit
import XCTest
import GRDB

/// The linked dreamail-openpgp library end to end, through `RPGPEngine`,
/// the database key store and `PGPInspection`: the bindings free what the
/// library returns, the JSON contract holds, and real signatures, cleartext
/// signatures and encrypted messages come out right.
///
/// The keys, signatures and messages are made at run time by GnuPG in a
/// throwaway home directory: no key material is in the repository. GnuPG is
/// part of the macOS runner image; a Mac without it fails here, saying so.
final class RPGPLinkedTests: XCTestCase {

    // MARK: - GnuPG, for making test data only

    private final class GnuPG {
        let gpg: String
        let home: URL

        init() throws {
            let candidates = ["/opt/homebrew/bin/gpg", "/usr/local/bin/gpg", "/usr/bin/gpg"]
            guard let gpg = candidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
                throw NSError(domain: "RPGPLinkedTests", code: 1, userInfo: [
                    NSLocalizedDescriptionKey: "GnuPG (gpg) is needed to make test keys; none at \(candidates)"])
            }
            self.gpg = gpg
            // Short: gpg-agent's socket path must fit in sockaddr_un.
            home = URL(fileURLWithPath: "/tmp/mmpgp-\(UUID().uuidString.prefix(8))")
            try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: 0o700])
        }

        func close() {
            let gpgconf = URL(fileURLWithPath: gpg).deletingLastPathComponent().appendingPathComponent("gpgconf")
            _ = try? run(["--homedir", home.path, "--kill", "all"], tool: gpgconf.path)
            try? FileManager.default.removeItem(at: home)
        }

        @discardableResult
        func run(_ args: [String], tool: String? = nil, input: Data? = nil) throws -> Data {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: tool ?? gpg)
            process.arguments = tool == nil ? ["--homedir", home.path, "--batch", "--no-tty", "--quiet"] + args : args
            let out = Pipe(), err = Pipe(), inPipe = Pipe()
            process.standardOutput = out
            process.standardError = err
            process.standardInput = inPipe
            try process.run()
            if let input { inPipe.fileHandleForWriting.write(input) }
            try inPipe.fileHandleForWriting.close()
            let data = out.fileHandleForReading.readDataToEndOfFile()
            _ = err.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else {
                throw NSError(domain: "RPGPLinkedTests", code: Int(process.terminationStatus),
                              userInfo: [NSLocalizedDescriptionKey: "gpg \(args.first ?? "") failed"])
            }
            return data
        }

        private func unlock(_ passphrase: String) -> [String] {
            ["--pinentry-mode", "loopback", "--passphrase", passphrase]
        }

        /// A new key (Ed25519 signing primary, Curve25519 encryption subkey);
        /// returns its fingerprint. GnuPG 2.4 marks its keys as taking its
        /// own OCB packet (type 20, not in RFC 9580) and then encrypts to
        /// them with it; unless `gnupgAEAD`, the preferences are reset so it
        /// writes standard SEIPD v1, as other clients do. A key whose secret
        /// export the library refuses (rpgp#901) is deleted and made again
        /// (`RPGPAcceptedKeys`).
        func makeKey(_ userID: String, passphrase: String = "", gnupgAEAD: Bool = false) async throws -> String {
            try await RPGPAcceptedKeys.make("GnuPG key \(userID)", {
                () throws -> (key: String, secretKey: Data) in
                let fingerprint = try newKey(userID, passphrase: passphrase, gnupgAEAD: gnupgAEAD)
                return (fingerprint, try secretKey(fingerprint, passphrase: passphrase))
            }, discard: { (fingerprint: String) in
                _ = try run(["--yes", "--delete-secret-and-public-key", fingerprint])
            })
        }

        private func newKey(_ userID: String, passphrase: String, gnupgAEAD: Bool) throws -> String {
            try run(unlock(passphrase) + ["--quick-gen-key", userID, "ed25519", "sign,cert", "never"])
            let fingerprint = try self.fingerprint(userID)
            try run(unlock(passphrase) + ["--quick-add-key", fingerprint, "cv25519", "encr", "never"])
            if !gnupgAEAD {
                try run(unlock(passphrase) + ["--command-fd", "0", "--edit-key", fingerprint],
                        input: Data("setpref AES256 AES128 SHA256 ZLIB\ny\nsave\n".utf8))
            }
            return fingerprint
        }

        /// GnuPG's RSA layout: an RSA [SC] primary key and an RSA
        /// encryption subkey of `bits`, without a passphrase.
        func makeRSAKey(_ userID: String, bits: Int) throws -> String {
            try run(unlock("") + ["--quick-gen-key", userID, "rsa\(bits)", "sign,cert", "never"])
            let fingerprint = try self.fingerprint(userID)
            try run(unlock("") + ["--quick-add-key", fingerprint, "rsa\(bits)", "encr", "never"])
            return fingerprint
        }

        func fingerprint(_ userID: String) throws -> String {
            let listing = String(decoding: try run(["--with-colons", "--list-keys", userID]), as: UTF8.self)
            return String(try XCTUnwrap(listing.split(separator: "\n")
                .first { $0.hasPrefix("fpr:") }?.split(separator: ":", omittingEmptySubsequences: false)[9]))
        }

        /// Primary key and subkeys: `never`, or e.g. `1y` from now.
        func setExpiry(_ fpr: String, _ expiry: String) throws {
            try run(unlock("") + ["--quick-set-expire", fpr, expiry])
            try run(unlock("") + ["--quick-set-expire", fpr, expiry, "*"])
        }

        func revokeSubkey(_ fpr: String) throws {
            try run(unlock("") + ["--command-fd", "0", "--edit-key", fpr],
                    input: Data("key 1\nrevkey\ny\n0\n\ny\nsave\n".utf8))
        }

        /// The revocation GnuPG makes with each key, without the colon that
        /// keeps it from being read by mistake.
        func revocation(_ fpr: String) throws -> Data {
            let file = try String(contentsOf: home.appendingPathComponent("openpgp-revocs.d/\(fpr).rev"), encoding: .utf8)
            return Data(file.replacingOccurrences(of: ":-----BEGIN", with: "-----BEGIN").utf8)
        }

        func publicKey(_ fpr: String) throws -> Data { try run(["--armor", "--export", fpr]) }
        func secretKey(_ fpr: String, passphrase: String = "") throws -> Data {
            try run(unlock(passphrase) + ["--armor", "--export-secret-keys", fpr])
        }
        func detachedSignature(_ data: Data, by fpr: String) throws -> Data {
            try run(unlock("") + ["--armor", "--local-user", fpr, "--detach-sign"], input: data)
        }
        func clearsign(_ text: String, by fpr: String) throws -> Data {
            try run(unlock("") + ["--local-user", fpr, "--clearsign"], input: Data(text.utf8))
        }
        func encrypt(_ data: Data, to fpr: String, signedBy signer: String?) throws -> Data {
            try run(unlock("") + ["--armor", "--trust-model", "always", "--recipient", fpr, "--encrypt"]
                        + (signer.map { ["--sign", "--local-user", $0] } ?? []), input: data)
        }
        func dearmor(_ data: Data) throws -> Data { try run(["--dearmor"], input: data) }
        func listPackets(_ data: Data) throws -> String {
            String(decoding: try run(unlock("") + ["--list-packets"], input: data), as: UTF8.self)
        }
    }

    private var gnupg: GnuPG!

    override func setUpWithError() throws {
        gnupg = try GnuPG()
    }

    override func tearDown() {
        gnupg?.close()
        gnupg = nil
    }

    private let account = "a@x.com"

    private func makeEngine() throws -> (RPGPEngine, MemorySecretKeys, PGPPassphrases, DatabaseQueue) {
        let q = try DatabaseQueue()
        try AppDatabase.migrator.migrate(q)
        try q.write { db in
            try Account(id: self.account, displayName: self.account, historyId: nil, lastSyncAt: nil,
                        senderName: "").insert(db)
        }
        let secrets = MemorySecretKeys(), passphrases = PGPPassphrases()
        let store = DatabasePGPKeyStore(accountId: account, database: q, secrets: secrets,
                                        passphrases: passphrases)
        return (RPGPEngine(bindings: LinkedRPGPBindings(), store: store), secrets, passphrases, q)
    }

    private func assertThrows(_ expected: PGPEngineError, file: StaticString = #filePath,
                              line: UInt = #line, _ body: () async throws -> Void) async {
        do {
            try await body()
            XCTFail("expected \(expected)", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? PGPEngineError, expected, file: file, line: line)
        }
    }

    // MARK: - Tests

    func testSignaturesVerifyThroughTheLinkedLibrary() async throws {
        let alice = try await gnupg.makeKey("Alice Example <alice@example.org>")
        let (engine, _, _, q) = try makeEngine()
        let signedPart = Data("Content-Type: text/plain; charset=utf-8\r\n\r\nHello Bob\r\n".utf8)
        let signature = try gnupg.detachedSignature(signedPart, by: alice)

        // No key yet: "cannot verify", never valid and never an error.
        let before = try await engine.verifyDetached(signedData: signedPart, signature: signature)
        guard case .unknownKey = before.first, before.count == 1 else { return XCTFail("\(before)") }

        let imported = try await engine.importKeys(try gnupg.publicKey(alice))
        XCTAssertEqual(imported.map(\.key.fingerprint), [alice])
        XCTAssertEqual(imported.first?.userIDs, ["Alice Example <alice@example.org>"])
        XCTAssertEqual(imported.first?.hasSecretKey, false)

        let good = try await engine.verifyDetached(signedData: signedPart, signature: signature)
        guard case .good(let signer) = good.first else { return XCTFail("\(good)") }
        XCTAssertEqual(signer.key.fingerprint, alice)
        let tampered = Data("Content-Type: text/plain; charset=utf-8\r\n\r\nHello Bab\r\n".utf8)
        let bad = try await engine.verifyDetached(signedData: tampered, signature: signature)
        XCTAssertEqual(bad, [.bad])

        // The whole path from a raw PGP/MIME message.
        let raw = Data(("""
            From: Alice Example <alice@example.org>\r
            To: Bob <bob@example.org>\r
            Subject: Signed\r
            MIME-Version: 1.0\r
            Content-Type: multipart/signed; micalg=pgp-sha256; protocol="application/pgp-signature"; boundary="sig"\r
            \r
            --sig\r

            """ + String(decoding: signedPart, as: UTF8.self) + """
            \r
            --sig\r
            Content-Type: application/pgp-signature; name="signature.asc"\r
            \r

            """ + String(decoding: signature, as: UTF8.self) + "\r\n--sig--\r\n").utf8)
        let checked = await PGPInspection.security(ofRaw: raw, engine: engine, enabled: true)
        let security = try XCTUnwrap(checked)
        let indicator = PGPSecurityRules.indicator(for: security)
        XCTAssertEqual(indicator.reason, .signed(address: "alice@example.org"))
        XCTAssertEqual(PGPDisplay.body(for: security, indicator: indicator), .text("Hello Bob\r\n"))

        // The certificate is in the database as the library re-serialized it.
        let rows = try await q.read { try PGPKeyTable.rows($0, accountId: self.account) }
        XCTAssertEqual(rows.map(\.fingerprint), [alice])
        XCTAssertTrue(String(decoding: rows[0].certificate, as: UTF8.self)
            .hasPrefix("-----BEGIN PGP PUBLIC KEY BLOCK-----"))
    }

    func testCleartextSignatureThroughTheLinkedLibrary() async throws {
        let alice = try await gnupg.makeKey("Alice Example <alice@example.org>")
        let (engine, _, _, _) = try makeEngine()
        _ = try await engine.importKeys(try gnupg.publicKey(alice))
        let signed = try gnupg.clearsign("Meet at noon.\n- dashes\n", by: alice)
        let result = try await engine.verifyCleartext(signed)
        guard case .good = result.signatures.first else { return XCTFail("\(result.signatures)") }
        XCTAssertTrue(String(decoding: result.signedText, as: UTF8.self).contains("Meet at noon."))

        let forged = Data(String(decoding: signed, as: UTF8.self)
            .replacingOccurrences(of: "noon", with: "dawn").utf8)
        let forgedResult = try await engine.verifyCleartext(forged)
        XCTAssertEqual(forgedResult.signatures, [.bad])
    }

    func testDecryptionWithAnImportedSecretKey() async throws {
        let alice = try await gnupg.makeKey("Alice Example <alice@example.org>")
        let bob = try await gnupg.makeKey("Bob <bob@example.org>")
        let (engine, secrets, _, q) = try makeEngine()
        _ = try await engine.importKeys(try gnupg.publicKey(alice))
        let message = try gnupg.encrypt(Data("Content-Type: text/plain\r\n\r\nThe plan\r\n".utf8),
                                        to: bob, signedBy: alice)

        await assertThrows(.noSecretKey) { _ = try await engine.decrypt(message) }

        let imported = try await engine.importSecretKeys(try gnupg.secretKey(bob))
        XCTAssertEqual(imported.map(\.key.fingerprint), [bob])
        XCTAssertEqual(Array(secrets.stored.keys), [PGPSecretKeyOwner(accountId: account,
                                                                      key: PGPKeyReference(fingerprint: bob))])
        // Only the flag is in the database; the certificate row holds a
        // public block.
        let row = try await q.read { try PGPKeyTable.rows($0, accountId: self.account) }
            .first { $0.fingerprint == bob }
        XCTAssertEqual(row?.hasSecretKey, true)
        XCTAssertTrue(String(decoding: row?.certificate ?? Data(), as: UTF8.self)
            .hasPrefix("-----BEGIN PGP PUBLIC KEY BLOCK-----"))

        let decrypted = try await engine.decrypt(message)
        XCTAssertEqual(decrypted.plaintext, Data("Content-Type: text/plain\r\n\r\nThe plan\r\n".utf8))
        guard case .good(let signer) = decrypted.signatures.first else {
            return XCTFail("\(decrypted.signatures)")
        }
        XCTAssertEqual(signer.key.fingerprint, alice)

        let listed = try await engine.keys()
        XCTAssertEqual(Set(listed.map(\.key.fingerprint)), [alice, bob])
        XCTAssertEqual(listed.first { $0.key.fingerprint == bob }?.hasSecretKey, true)

        // Deleted means gone: both halves.
        try await engine.deleteKey(PGPKeyReference(fingerprint: bob))
        XCTAssertEqual(secrets.stored, [:])
        let left = try await engine.keys()
        XCTAssertEqual(left.map(\.key.fingerprint), [alice])
        await assertThrows(.noSecretKey) { _ = try await engine.decrypt(message) }
    }

    func testALockedKeyNeedsItsPassphrase() async throws {
        let bob = try await gnupg.makeKey("Bob <bob@example.org>", passphrase: "correct horse")
        let (engine, _, passphrases, _) = try makeEngine()
        _ = try await engine.importSecretKeys(try gnupg.secretKey(bob, passphrase: "correct horse"))
        let message = try gnupg.encrypt(Data("secret".utf8), to: bob, signedBy: nil)

        await assertThrows(.passphraseRequired) { _ = try await engine.decrypt(message) }
        passphrases.set(Data("wrong".utf8), accountId: account)
        await assertThrows(.passphraseRequired) { _ = try await engine.decrypt(message) }
        passphrases.set(Data("correct horse".utf8), accountId: account)
        let decrypted = try await engine.decrypt(message)
        XCTAssertEqual(decrypted.plaintext, Data("secret".utf8))
    }

    /// GnuPG wrote its own OCB packet (type 20), not SEIPD (type 18). By
    /// tag: GnuPG versions name the packet differently ("aead" in 2.4.4,
    /// "ocb" later).
    private func assertGnuPGOCB(_ message: Data, file: StaticString = #filePath, line: UInt = #line) throws {
        let packets = try gnupg.listPackets(message)
        XCTAssertTrue(packets.contains(" tag=20 "), packets, file: file, line: line)
        XCTAssertFalse(packets.contains(" tag=18 "), packets, file: file, line: line)
    }

    /// GnuPG's own OCB packet (type 20, not in RFC 9580), which GnuPG 2.4
    /// sends by default to keys it generated, decrypts since library v0.1.1.
    /// Edited or truncated, it is an error, never plaintext, and reads like
    /// any other failed decryption.
    func testAGnuPGOCBMessage() async throws {
        let bob = try await gnupg.makeKey("Bob <bob@example.org>", gnupgAEAD: true)
        let (engine, _, _, _) = try makeEngine()
        _ = try await engine.importSecretKeys(try gnupg.secretKey(bob))
        let message = try gnupg.encrypt(Data("secret".utf8), to: bob, signedBy: nil)
        try assertGnuPGOCB(message)
        let decrypted = try await engine.decrypt(message)
        XCTAssertEqual(decrypted.plaintext, Data("secret".utf8))

        // The packet ends with the last chunk's tag, then the final tag
        // (16 bytes each); the last ciphertext byte is just before them.
        let binary = try gnupg.dearmor(message)
        var ciphertext = binary
        ciphertext[ciphertext.count - 33] ^= 0x01
        var finalTag = binary
        finalTag[finalTag.count - 1] ^= 0x01
        let edited: [(String, Data, PGPEngineError?)] = [
            ("ciphertext", ciphertext, .notIntegrityProtected),
            ("final tag", finalTag, .notIntegrityProtected),
            ("truncated", Data(binary.dropLast(16)), nil),
        ]
        for (name, bytes, expected) in edited {
            do {
                let out = try await engine.decrypt(bytes)
                XCTFail("\(name): decrypted \(out.plaintext.count) bytes of an edited message")
            } catch {
                let failure = try XCTUnwrap(error as? PGPEngineError, "\(name): \(error)")
                if let expected { XCTAssertEqual(failure, expected, name) }
                let security = PGPMessageSecurity(encryption: .failed(failure), signature: .unsigned,
                                                  fromHeader: "Alice <alice@example.org>")
                let body = PGPDisplay.body(for: security, indicator: PGPSecurityRules.indicator(for: security))
                guard case .notice(let notice) = body else { return XCTFail("\(name): \(body)") }
                XCTAssertEqual(notice.text, "This message could not be decrypted.", name)
            }
        }
    }

    /// The library's own verdict on what DreaMail can do outbound: GnuPG's
    /// Ed25519 key signs (DEC-230) and takes encrypted mail, as does an
    /// RSA-3072 key; RSA-2048 does not, and RSA never signs (DEC-234). The
    /// key list's dry run agrees, in SEIPD v1, and the notice names the
    /// RSA rule. A key the library makes qualifies.
    func testOutboundVerdictsOfGnuPGAndGeneratedKeys() async throws {
        let (engine, _, _, _) = try makeEngine()
        let legacy = try await gnupg.makeKey("Alice Example <alice@example.org>")
        let rsa2048 = try gnupg.makeRSAKey("Rita RSA <rita@example.org>", bits: 2048)
        let rsa3072 = try gnupg.makeRSAKey("Rob RSA <rob@example.org>", bits: 3072)

        for (fingerprint, signs, encrypts) in [(legacy, signsWithGnuPGKeys, true), (rsa2048, false, false),
                                               (rsa3072, false, true)] {
            let keys = try await engine.inspectKeys(try gnupg.publicKey(fingerprint))
            XCTAssertEqual(keys.map(\.version), [4], fingerprint)
            XCTAssertEqual(keys.map(\.canSignOutbound), [signs], fingerprint)
            XCTAssertEqual(keys.map(\.canEncryptOutbound), [encrypts], fingerprint)
            _ = try await engine.importKeys(try gnupg.publicKey(fingerprint))
            let toItself = PGPEncryptionRequest(sender: PGPKeyReference(fingerprint: fingerprint), recipients: [])
            if encrypts {
                let plan = try await engine.planEncryption(toItself)
                XCTAssertEqual(plan.seipdVersion, 1, "GnuPG keys don't take SEIPD v2: \(fingerprint)")
            } else {
                do {
                    _ = try await engine.planEncryption(toItself)
                    XCTFail("RSA-2048 must not be encrypted to")
                } catch {
                    XCTAssertEqual(PGPRecipientState.from(planError: error), .unsupported, "\(error)")
                }
                let notice = try XCTUnwrap(PGPOutboundNotice.text(for: try XCTUnwrap(keys.first), canEncrypt: false))
                XCTAssertTrue(notice.contains("RSA keys need 3072 bits or more"), notice)
            }
        }

        let made = try await engine.generateKey(PGPKeyGenerationRequest(userID: "Bob <bob@example.org>"),
                                                passphrase: bobPassphrase)
        let modern = try await engine.inspectKeys(made.publicKey)
        XCTAssertEqual(modern.map(\.canSignOutbound), [true])
        XCTAssertEqual(modern.map(\.canEncryptOutbound), [true])
    }

    /// The round trip above with both keys at GnuPG 2.4's default
    /// preferences, so GnuPG writes its OCB packet, signed inside.
    func testRoundTripWithGnuPGDefaultPreferences() async throws {
        let alice = try await gnupg.makeKey("Alice Example <alice@example.org>", gnupgAEAD: true)
        let bob = try await gnupg.makeKey("Bob <bob@example.org>", gnupgAEAD: true)
        let (engine, _, _, _) = try makeEngine()
        _ = try await engine.importKeys(try gnupg.publicKey(alice))
        _ = try await engine.importSecretKeys(try gnupg.secretKey(bob))
        let body = Data("Content-Type: text/plain\r\n\r\nThe plan\r\n".utf8)
        let message = try gnupg.encrypt(body, to: bob, signedBy: alice)
        try assertGnuPGOCB(message)

        let decrypted = try await engine.decrypt(message)
        XCTAssertEqual(decrypted.plaintext, body)
        guard decrypted.signatures.count == 1, case .good(let signer) = decrypted.signatures.first else {
            return XCTFail("\(decrypted.signatures)")
        }
        XCTAssertEqual(signer.key.fingerprint, alice)
    }

    // MARK: - Outbound (scope C), with keys the library makes at run time

    private let alicePassphrase = Data("alice's passphrase".utf8)
    private let bobPassphrase = Data("bob's passphrase".utf8)

    private func assertOutbound(_ expected: PGPOutboundError, file: StaticString = #filePath,
                                line: UInt = #line, _ body: () async throws -> Void) async {
        do {
            try await body()
            XCTFail("expected \(expected)", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? PGPOutboundError, expected, "\(error)", file: file, line: line)
        }
    }

    /// A key made by the library and imported into `engine`'s store, as a
    /// secret key from a file is. No retry: the library's v6 keys are not
    /// hit by rpgp#901, so any failure here is real.
    private func generatedKey(_ userID: String, profile: PGPKeyProfile = .modern, passphrase: Data,
                              into engine: RPGPEngine) async throws -> PGPGeneratedKey {
        let key = try await engine.generateKey(PGPKeyGenerationRequest(userID: userID, profile: profile),
                                               passphrase: passphrase)
        let imported = try await engine.importSecretKeys(key.secretKey)
        XCTAssertEqual(imported.map(\.key), [key.summary.key])
        return key
    }

    /// The backup's revocation file is neutralized as GnuPG does it:
    /// imported as it is, it revokes nothing; with the colon removed, it
    /// does (so it is a real revocation).
    func testTheRevocationFileImportedAsItIsRevokesNothing() async throws {
        let (engine, _, _, _) = try makeEngine()
        let alice = try await generatedKey("Alice Example <alice@example.org>", passphrase: alicePassphrase,
                                           into: engine)
        // The stored certificate, not `keys()`: that lists the secret key
        // first, which carries no revocation.
        func storedValidity() async throws -> PGPKeyValidity? {
            let stored = try await engine.store.certificate(alice.summary.key)
            let cert = try XCTUnwrap(stored)
            return try await engine.inspectKeys(cert.armored).first { $0.key == alice.summary.key }?.validity
        }
        // The check of a key just made reads it as the import did.
        let readBack = try await engine.readSecretKeys(alice.secretKey)
        XCTAssertEqual(readBack.map(\.key), [alice.summary.key])
        let file = PGPKeyBackup.contents(.revocation, of: alice)
        // The library finds armor after the colon: DreaMail refuses the file.
        do {
            _ = try await engine.importKeys(file)
            XCTFail("a neutralized revocation must not be imported")
        } catch {
            XCTAssertEqual(error as? PGPEngineError, .malformed)
        }
        do {
            _ = try await engine.importSecretKeys(file)
            XCTFail("nor imported as a secret key")
        } catch {
            XCTAssertEqual(error as? PGPEngineError, .malformed)
        }
        do {
            _ = try await engine.inspectKeys(file)
            XCTFail("nor shown for import")
        } catch {
            XCTAssertEqual(error as? PGPEngineError, .malformed)
        }
        let afterNeutralized = try await storedValidity()
        XCTAssertEqual(afterNeutralized, .valid)

        let text = String(decoding: file, as: UTF8.self)
        let restored = Data(text.replacingOccurrences(of: ":-----BEGIN ", with: "-----BEGIN ").utf8)
        _ = try await engine.importKeys(restored)
        let afterRestored = try await storedValidity()
        XCTAssertEqual(afterRestored, .revoked)
    }

    /// Each key type the library offers makes a key of the version and
    /// algorithms the summary states, at generation and when the
    /// certificate is read. Keys are made at run time; nothing is stored.
    func testEachProfileMakesTheKeyTypeItNames() async throws {
        let (engine, _, _, _) = try makeEngine()
        let expected: [PGPKeyProfile: String] = [.modern: "Ed25519 / X25519 · v6",
                                                  .nistCurves: "ECDSA / ECDH · v6",
                                                  .v4Compatible: "EdDSALegacy / ECDH · v4"]
        let offered = try await engine.capabilities().profiles
        XCTAssertEqual(Set(offered), Set(expected.keys))
        for profile in offered {
            let key = try await engine.generateKey(
                PGPKeyGenerationRequest(userID: "Alice Example <alice@example.org>", profile: profile),
                passphrase: alicePassphrase)
            XCTAssertEqual(key.profile, profile)
            XCTAssertEqual(PGPKeyAlgorithms.text(for: key.summary), expected[profile])
            let read = try await engine.inspectKeys(key.publicKey)
            XCTAssertEqual(read.map { PGPKeyAlgorithms.text(for: $0) }, [expected[profile]])
        }
    }

    /// DEC-234: from a generated v4 key, DreaMail signs and encrypts to
    /// GnuPG's default Ed25519 key and to an RSA-3072 key in SEIPD v1, and
    /// GnuPG, with the v4 public key imported, decrypts and verifies it.
    func testGnuPGReadsWhatAGeneratedV4KeySendsToGnuPGKeys() async throws {
        let (engine, _, passphrases, _) = try makeEngine()
        let sender = try await generatedKey("Sender <sender@example.org>", profile: .v4Compatible,
                                            passphrase: alicePassphrase, into: engine)
        XCTAssertEqual(sender.summary.version, 4)
        passphrases.set(alicePassphrase, accountId: account)
        try gnupg.run(["--import"], input: sender.publicKey)
        let ed25519 = try await gnupg.makeKey("Ed <ed@example.org>")
        let rsa3072 = try gnupg.makeRSAKey("Rob RSA <rob@example.org>", bits: 3072)
        let body = Data("Content-Type: text/plain\r\n\r\nTo GnuPG\r\n".utf8)
        for recipient in [ed25519, rsa3072] {
            _ = try await engine.importKeys(try gnupg.publicKey(recipient))
            let request = PGPEncryptionRequest(sender: sender.summary.key,
                                               recipients: [PGPKeyReference(fingerprint: recipient)])
            let message = try await engine.signEncrypt(body, request)
            XCTAssertEqual(message.plan.seipdVersion, 1, recipient)
            let out = gnupg.home.appendingPathComponent("out-\(recipient)")
            let status = String(decoding: try gnupg.run(["--pinentry-mode", "loopback", "--passphrase", "",
                                                         "--status-fd", "1", "--output", out.path, "--decrypt"],
                                                        input: message.armored), as: UTF8.self)
            XCTAssertTrue(status.contains("[GNUPG:] GOODSIG "), status)
            XCTAssertEqual(try Data(contentsOf: out), body, recipient)
        }
    }

    /// A generated v4 public key imports into GnuPG, which encrypts and
    /// signs to it; DreaMail decrypts and the signature verifies (DEC-234).
    func testGnuPGWritesToAGeneratedV4Key() async throws {
        let (engine, _, passphrases, _) = try makeEngine()
        let bob = try await generatedKey("Bob <bob@example.org>", profile: .v4Compatible,
                                         passphrase: bobPassphrase, into: engine)
        passphrases.set(bobPassphrase, accountId: account)
        try gnupg.run(["--import"], input: bob.publicKey)
        let alice = try await gnupg.makeKey("Alice Example <alice@example.org>")
        _ = try await engine.importKeys(try gnupg.publicKey(alice))
        let body = Data("Content-Type: text/plain\r\n\r\nFrom GnuPG\r\n".utf8)
        let message = try gnupg.encrypt(body, to: bob.summary.key.fingerprint, signedBy: alice)

        let decrypted = try await engine.decrypt(message)
        XCTAssertEqual(decrypted.plaintext, body)
        guard decrypted.signatures.count == 1, case .good(let signer) = decrypted.signatures.first else {
            return XCTFail("\(decrypted.signatures)")
        }
        XCTAssertEqual(signer.key.fingerprint, alice)
    }

    /// One v4 key among v6 ones makes the whole message SEIPD v1, and every
    /// recipient, v4 or v6, the sender included, reads it (DEC-234).
    func testMixedV4AndV6RecipientsShareOneSEIPDv1Message() async throws {
        let (aliceEngine, _, alicePassphrases, _) = try makeEngine()
        let (bobEngine, _, bobPassphrases, _) = try makeEngine()
        let (carolEngine, _, carolPassphrases, _) = try makeEngine()
        let alice = try await generatedKey("Alice Example <alice@example.org>", passphrase: alicePassphrase,
                                           into: aliceEngine)
        let bob = try await generatedKey("Bob <bob@example.org>", profile: .v4Compatible,
                                         passphrase: bobPassphrase, into: bobEngine)
        let carol = try await generatedKey("Carol <carol@example.org>", passphrase: bobPassphrase, into: carolEngine)
        _ = try await aliceEngine.importKeys(bob.publicKey)
        _ = try await aliceEngine.importKeys(carol.publicKey)
        alicePassphrases.set(alicePassphrase, accountId: account)
        bobPassphrases.set(bobPassphrase, accountId: account)
        carolPassphrases.set(bobPassphrase, accountId: account)

        let toCarol = PGPEncryptionRequest(sender: alice.summary.key, recipients: [carol.summary.key])
        let v6Only = try await aliceEngine.planEncryption(toCarol)
        XCTAssertEqual(v6Only.seipdVersion, 2, "v6 keys alone keep SEIPD v2")
        let request = PGPEncryptionRequest(sender: alice.summary.key, recipients: [bob.summary.key, carol.summary.key])
        let body = Data("Content-Type: text/plain\r\n\r\nTo all\r\n".utf8)
        let message = try await aliceEngine.encrypt(body, request)
        XCTAssertEqual(message.plan.seipdVersion, 1)
        XCTAssertEqual(message.plan.cipher, .aes256)
        for engine in [aliceEngine, bobEngine, carolEngine] {
            let plain = try await engine.decrypt(message.armored)
            XCTAssertEqual(plain.plaintext, body)
        }
    }

    func testAGeneratedKeySignsAndItsSignatureVerifies() async throws {
        let (engine, secrets, passphrases, q) = try makeEngine()
        let capabilities = try await engine.capabilities()
        XCTAssertEqual(capabilities.policyVersion, 1)
        XCTAssertTrue(capabilities.operations.isSuperset(of: [
            "generate_key", "sign_detached", "plan_encryption", "encrypt", "sign_encrypt"]))
        XCTAssertEqual(capabilities.profiles, [.modern, .nistCurves, .v4Compatible])
        XCTAssertTrue(capabilities.defaults.encryptToSelf)

        let alice = try await generatedKey("Alice Example <alice@example.org>", passphrase: alicePassphrase,
                                           into: engine)
        XCTAssertEqual(alice.summary.userIDs, ["Alice Example <alice@example.org>"])
        XCTAssertEqual(alice.summary.validity, .valid)
        XCTAssertNotNil(alice.summary.expires, "a generated key expires")
        XCTAssertEqual(alice.profile, .modern)
        XCTAssertTrue(String(decoding: alice.publicKey, as: UTF8.self)
            .hasPrefix("-----BEGIN PGP PUBLIC KEY BLOCK-----"))
        XCTAssertTrue(String(decoding: alice.secretKey, as: UTF8.self)
            .hasPrefix("-----BEGIN PGP " + "PRIVATE KEY BLOCK-----"))
        let revocation = try await engine.inspectKeys(alice.revocation)
        XCTAssertEqual(revocation.map(\.key), [alice.summary.key])
        XCTAssertEqual(revocation.map(\.validity), [.revoked], "the revocation certificate revokes the key")
        // The secret half in the secret store, a public block in the database.
        XCTAssertEqual(Array(secrets.stored.keys), [PGPSecretKeyOwner(accountId: account, key: alice.summary.key)])
        let rows = try await q.read { try PGPKeyTable.rows($0, accountId: self.account) }
        XCTAssertEqual(rows.map(\.hasSecretKey), [true])
        XCTAssertTrue(String(decoding: rows[0].certificate, as: UTF8.self)
            .hasPrefix("-----BEGIN PGP PUBLIC KEY BLOCK-----"))

        let entity = Data("Content-Type: text/plain; charset=utf-8\r\n\r\nHello Bob\r\n".utf8)
        await assertOutbound(.passphraseRequired) { _ = try await engine.signDetached(entity, signer: alice.summary.key) }
        passphrases.set(Data("wrong".utf8), accountId: account)
        await assertOutbound(.badPassphrase) { _ = try await engine.signDetached(entity, signer: alice.summary.key) }
        passphrases.set(alicePassphrase, accountId: account)
        let signed = try await engine.signDetached(entity, signer: alice.summary.key)
        XCTAssertEqual(signed.hash, .sha256)
        let signature = signed.armored
        XCTAssertTrue(String(decoding: signature, as: UTF8.self).hasPrefix("-----BEGIN PGP SIGNATURE-----"))

        let verified = try await engine.verifyDetached(signedData: entity, signature: signature)
        guard verified.count == 1, case .good(let signer) = verified.first else { return XCTFail("\(verified)") }
        XCTAssertEqual(signer.key, alice.summary.key)
        let tampered = Data("Content-Type: text/plain; charset=utf-8\r\n\r\nHello Bab\r\n".utf8)
        let bad = try await engine.verifyDetached(signedData: tampered, signature: signature)
        XCTAssertEqual(bad, [.bad])
    }

    func testEncryptionReachesTheRecipientAndTheSender() async throws {
        let (aliceEngine, _, alicePassphrases, _) = try makeEngine()
        let (bobEngine, _, bobPassphrases, _) = try makeEngine()
        let alice = try await generatedKey("Alice Example <alice@example.org>", passphrase: alicePassphrase,
                                           into: aliceEngine)
        let bob = try await generatedKey("Bob <bob@example.org>", passphrase: bobPassphrase, into: bobEngine)
        _ = try await aliceEngine.importKeys(bob.publicKey)
        _ = try await bobEngine.importKeys(alice.publicKey)
        alicePassphrases.set(alicePassphrase, accountId: account)
        bobPassphrases.set(bobPassphrase, accountId: account)

        let request = PGPEncryptionRequest(sender: alice.summary.key, recipients: [bob.summary.key])
        let plan = try await aliceEngine.planEncryption(request)
        XCTAssertEqual(plan.cipher, .aes256)
        XCTAssertEqual(Set(plan.recipients.map(\.key)), [alice.summary.key, bob.summary.key],
                       "always to the sender too")

        let body = Data("Content-Type: text/plain\r\n\r\nThe plan\r\n".utf8)
        let message = try await aliceEngine.encrypt(body, request)
        let signed = try await aliceEngine.signEncrypt(body, request)
        XCTAssertEqual(message.plan, plan)
        XCTAssertEqual(signed.plan, plan)
        XCTAssertFalse(String(decoding: message.armored, as: UTF8.self).contains("The plan"))
        XCTAssertFalse(String(decoding: signed.armored, as: UTF8.self).contains("The plan"))

        // Every planned recipient, the sender included (encrypted to self),
        // reads both messages with its own key; the signed one verifies.
        let holders = [alice.summary.key: aliceEngine, bob.summary.key: bobEngine]
        for recipient in plan.recipients {
            let engine = try XCTUnwrap(holders[recipient.key], "\(recipient.key)")
            let plain = try await engine.decrypt(message.armored)
            XCTAssertEqual(plain.plaintext, body)
            XCTAssertEqual(plain.signatures, [])
            let opened = try await engine.decrypt(signed.armored)
            XCTAssertEqual(opened.plaintext, body)
            guard opened.signatures.count == 1, case .good(let signer) = opened.signatures.first else {
                XCTFail("\(recipient.key): \(opened.signatures)")
                continue
            }
            XCTAssertEqual(signer.key, alice.summary.key)
        }
    }

    /// Compose encryption end to end (plan item 7): `PGPCenter` picks each
    /// To and Cc recipient's stored key, encrypts (and with Sign, signs
    /// inside) through the linked library, and the message each recipient
    /// and the sender receive reads back through `PGPInspection` with their
    /// own key. A recipient without a key gets nothing encrypted.
    @MainActor
    func testComposeEncryptionReadsBackForEveryRecipientAndTheSender() async throws {
        let q = try DatabaseQueue()
        try AppDatabase.migrator.migrate(q)
        try await q.write { db in
            try Account(id: self.account, displayName: self.account, historyId: nil, lastSyncAt: nil,
                        senderName: "").insert(db)
        }
        let secrets = MemorySecretKeys()
        let center = PGPCenter(database: q, enabled: true, secrets: secrets,
                               makeEngine: { RPGPEngine(bindings: LinkedRPGPBindings(), store: $0) },
                  forgetSendPermission: { _ in })
        let from = "alice@example.org"
        let alice = try await center.generateKey(accountId: account, name: "Alice Example", address: from,
                                                 passphrase: alicePassphrase)
        try await DatabasePGPKeyStore(accountId: account, database: q, secrets: secrets,
                                      passphrases: PGPPassphrases())
            .addGeneratedKey(alice, address: from)

        let carolPassphrase = Data("carol's passphrase".utf8)
        let (bobEngine, _, bobPassphrases, _) = try makeEngine()
        let (carolEngine, _, carolPassphrases, _) = try makeEngine()
        let bob = try await generatedKey("Bob <bob@example.org>", passphrase: bobPassphrase, into: bobEngine)
        let carol = try await generatedKey("Carol <carol@example.org>", passphrase: carolPassphrase,
                                           into: carolEngine)
        _ = try await center.importKeys(bob.publicKey, accountId: account, secret: false)
        _ = try await center.importKeys(carol.publicKey, accountId: account, secret: false)
        for engine in [bobEngine, carolEngine] { _ = try await engine.importKeys(alice.publicKey) }
        bobPassphrases.set(bobPassphrase, accountId: account)
        carolPassphrases.set(carolPassphrase, accountId: account)
        let alicePassphrases = PGPPassphrases()
        alicePassphrases.set(alicePassphrase, accountId: account)
        let aliceReader = RPGPEngine(bindings: LinkedRPGPBindings(),
                                     store: DatabasePGPKeyStore(accountId: account, database: q, secrets: secrets,
                                                                passphrases: alicePassphrases))

        let readiness = await center.encryptionReadiness(
            accountId: account, address: from,
            recipients: ["bob@example.org", "carol@example.org", "dave@example.org"])
        XCTAssertEqual(readiness?.sender, .ready(alice.summary.key))
        XCTAssertEqual(readiness?.recipients.map(\.state),
                       [.ready(bob.summary.key), .ready(carol.summary.key), .noKey])

        let envelope = MIMEBuilder.Envelope(from: "Alice Example <alice@example.org>", to: "Bob <bob@example.org>",
                                            cc: "carol@example.org", subject: "Plan", messageId: "<1@example.org>")
        let content = MIMEBuilder.Content(bodyText: "The plan\n")
        for sign in [false, true] {
            let raw = try await center.encryptedMessage(envelope, content, accountId: account, address: from,
                                                        sign: sign, passphrase: sign ? alicePassphrase : nil)
            XCTAssertTrue(PGPComposeEncryption.isEncrypted(raw: raw))
            XCTAssertFalse(String(decoding: raw, as: UTF8.self).contains("VGhlIHBsYW4"), "no cleartext body")
            XCTAssertEqual(RawMIME.parse(raw).header("subject"), "Plan")
            for (name, engine) in [("alice", aliceReader), ("bob", bobEngine), ("carol", carolEngine)] {
                let checked = await PGPInspection.security(ofRaw: raw, engine: engine, enabled: true)
                guard case .decrypted(let result, coversWholeMessage: true)? = checked?.encryption else {
                    XCTFail("\(name), sign \(sign): \(String(describing: checked))")
                    continue
                }
                let part = RawMIME.parse(result.plaintext)
                XCTAssertEqual(part.header("content-type"), "text/plain; charset=UTF-8", name)
                XCTAssertEqual(String(decoding: RawMIME.decodedBody(part, in: result.plaintext), as: UTF8.self),
                               "The plan\r\n", name)
                if sign {
                    guard result.signatures.count == 1, case .good(let signer) = result.signatures.first else {
                        XCTFail("\(name): \(result.signatures)")
                        continue
                    }
                    XCTAssertEqual(signer.key, alice.summary.key, name)
                } else {
                    XCTAssertEqual(result.signatures, [], name)
                }
            }
        }

        // Dave has no key: refused before anything is encrypted.
        var toDave = envelope
        toDave.cc = "dave@example.org"
        do {
            _ = try await center.encryptedMessage(toDave, content, accountId: account, address: from,
                                                  sign: true, passphrase: alicePassphrase)
            XCTFail("a recipient without a key must block the message")
        } catch {
            XCTAssertEqual(error as? PGPComposeEncryptionError, .recipientsNotReady(["dave@example.org"]))
        }
    }

    /// One stored key the library cannot read (here Bob's) affects only
    /// that key: the others verify, decrypt, are listed and take mail; mail
    /// to Bob is refused by name; and a file with a good copy of his key
    /// still imports its other keys. Bob's key is once cut short, which every
    /// version refuses, and once has a v6 subkey under its v4 primary key,
    /// which the library refuses since v0.4.2 and reads before.
    @MainActor
    func testAStoredKeyTheLibraryCannotReadAffectsOnlyItself() async throws {
        let alice = try await gnupg.makeKey("Alice Example <alice@example.org>")
        let bob = try await gnupg.makeKey("Bob <bob@example.org>")
        let carol = try await gnupg.makeKey("Carol <carol@example.org>")
        let bobKey = PGPKeyReference(fingerprint: bob), from = "alice@example.org"
        let part = Data("Content-Type: text/plain\r\n\r\nHello\r\n".utf8)
        let signature = try gnupg.detachedSignature(part, by: carol)
        let clearsigned = try gnupg.clearsign("Hello\n", by: carol)
        let message = try gnupg.encrypt(part, to: alice, signedBy: carol)
        let byBob = try gnupg.detachedSignature(part, by: bob)

        let publicPackets = PGPPackets.read(try gnupg.publicKey(bob))
        let secretPackets = PGPPackets.read(try gnupg.secretKey(bob))
        let (maker, _, _, _) = try makeEngine()
        let v6 = try await maker.generateKey(PGPKeyGenerationRequest(userID: "V6 <v6@example.org>"),
                                             passphrase: bobPassphrase)
        func subkey(_ armored: Data) -> [(tag: UInt8, body: Data)] {
            Array(PGPPackets.read(armored).drop { ![7, 14].contains($0.tag) }.prefix(2))
        }
        XCTAssertEqual(subkey(v6.publicKey).map(\.tag), [14, 2])
        let mixed = armor(publicPackets + subkey(v6.publicKey), "PUBLIC")
        let readsMixed = (try? await maker.inspectKeys(mixed)) != nil

        for (name, certificate, secret, reads) in [
            ("cut short", armor(publicPackets, "PUBLIC", dropLast: 9), armor(secretPackets, "PRIVATE", dropLast: 9), false),
            ("no last line", Data(armor(publicPackets, "PUBLIC").dropLast(35)),
             Data(armor(secretPackets, "PRIVATE").dropLast(36)), false),
            ("v6 subkey", mixed, armor(secretPackets + subkey(v6.secretKey), "PRIVATE"), readsMixed)] {
            let (engine, secrets, _, q) = try makeEngine()
            _ = try await engine.importSecretKeys(try gnupg.secretKey(alice))
            _ = try await engine.importKeys(try gnupg.publicKey(carol))
            try await engine.store.addCertificates([PGPArmoredKey(key: bobKey, armored: certificate)])
            try await engine.store.addSecretKeys([PGPArmoredKey(key: bobKey, armored: secret)])

            let detached = try await engine.verifyDetached(signedData: part, signature: signature)
            let cleartext = try await engine.verifyCleartext(clearsigned)
            let decrypted = try await engine.decrypt(message)
            XCTAssertEqual(decrypted.plaintext, part, name)
            for results in [detached, cleartext.signatures, decrypted.signatures] {
                guard results.count == 1, case .good(let signer)? = results.first else {
                    XCTFail("\(name): \(results)")
                    continue
                }
                XCTAssertEqual(signer.key.fingerprint, carol, name)
            }

            let bobs = try await engine.verifyDetached(signedData: part, signature: byBob)
            if reads {
                guard case .good? = bobs.first else { return XCTFail("\(name): \(bobs)") }
            } else {
                XCTAssertEqual(bobs, [.unsupported], "\(name): stored, so not an unknown key")
            }

            let listed = try await engine.keys()
            XCTAssertEqual(Set(listed.map(\.key.fingerprint)), [alice, bob, carol], name)
            let row = try XCTUnwrap(listed.first { $0.key == bobKey }, name)
            XCTAssertEqual(row.validity, reads ? .valid : .unsupported, name)
            XCTAssertEqual(row.userIDs, ["Bob <bob@example.org>"], "\(name): the row says whose key it is")
            XCTAssertTrue(row.hasSecretKey, name)

            // Compose.
            try await q.write {
                try PGPIdentityTable.set($0, accountId: self.account, address: from,
                                         key: PGPKeyReference(fingerprint: alice))
            }
            let center = PGPCenter(database: q, enabled: true, secrets: secrets,
                                   makeEngine: { RPGPEngine(bindings: LinkedRPGPBindings(), store: $0) },
                                   forgetSendPermission: { _ in })
            let readiness = await center.encryptionReadiness(
                accountId: account, address: from,
                recipients: ["carol@example.org", "bob@example.org", "dave@example.org"])
            XCTAssertEqual(readiness?.recipients.map(\.state),
                           [.ready(PGPKeyReference(fingerprint: carol)), reads ? .ready(bobKey) : .unsupported, .noKey], name)
            var envelope = MIMEBuilder.Envelope(from: from, to: "carol@example.org", cc: "", subject: "Plan",
                                                messageId: "<1@example.org>")
            let content = MIMEBuilder.Content(bodyText: "The plan\n")
            _ = try await center.encryptedMessage(envelope, content, accountId: account, address: from,
                                                  sign: false, passphrase: nil)
            guard !reads else { continue }
            envelope.cc = "Bob <bob@example.org>"
            do {
                _ = try await center.encryptedMessage(envelope, content, accountId: account, address: from,
                                                      sign: false, passphrase: nil)
                XCTFail("\(name): nobody may be left out")
            } catch {
                XCTAssertEqual(error as? PGPComposeEncryptionError, .recipientsNotReady(["bob@example.org"]), name)
            }
            // Bob's own unreadable key as the sender's.
            try await q.write { try PGPIdentityTable.set($0, accountId: self.account, address: from, key: bobKey) }
            let asSender = await center.encryptionReadiness(accountId: account, address: from,
                                                            recipients: ["carol@example.org"])
            XCTAssertEqual(asSender?.sender, .unsupported, name)

            // A good copy waits for the unreadable one to be deleted (it may
            // be revoked); the other key of the file goes in.
            let dave = try await gnupg.makeKey("Dave \(name) <dave@example.org>")
            let file = try gnupg.publicKey(bob) + gnupg.publicKey(dave)
            let first = try await engine.importKeys(file)
            XCTAssertEqual(first.map(\.validity), [.unsupported, .valid], name)
            let kept = try await engine.store.certificate(bobKey)
            XCTAssertEqual(kept?.armored, certificate, name)
            // The same for secret keys; and alone, the stored copy is blamed.
            let bobSecret = try gnupg.secretKey(bob)
            let secrets1 = try await engine.importSecretKeys(bobSecret + gnupg.secretKey(dave))
            XCTAssertEqual(Dictionary(uniqueKeysWithValues: secrets1.map { ($0.key.fingerprint, $0.hasSecretKey) }),
                           [bob: false, dave: true], name)
            let bobStored = try await engine.store.secretKey(bobKey)
            XCTAssertEqual(bobStored, secret, name)
            for blamed in [{ _ = try await center.importKeys(bobSecret, accountId: self.account, secret: true) },
                           { _ = try await center.exportPublicKey(bobKey, accountId: self.account) }]
                as [() async throws -> Void] {
                do {
                    try await blamed()
                    XCTFail(name)
                } catch {
                    XCTAssertEqual(error as? PGPStoredKeyUnreadable, PGPStoredKeyUnreadable(validity: .unsupported), name)
                }
            }
            try await engine.deleteKey(bobKey)
            let second = try await engine.importKeys(file)
            XCTAssertEqual(second.map(\.validity), [.valid, .valid], name)
        }
    }

    /// Packets as one armored key, its last `cut` bytes left out.
    private func armor(_ packets: [(tag: UInt8, body: Data)], _ kind: String, dropLast cut: Int = 0) -> Data {
        let bytes = packets.reduce(into: Data()) { out, packet in
            out.append(contentsOf: [0xC0 | packet.tag, 255])
            out.append(contentsOf: withUnsafeBytes(of: UInt32(packet.body.count).bigEndian, Array.init))
            out.append(packet.body)
        }
        let text = bytes.dropLast(cut).base64EncodedString(options: [.lineLength64Characters, .endLineWithLineFeed])
        return Data("-----BEGIN PGP \(kind) KEY BLOCK-----\n\n\(text)\n-----END PGP \(kind) KEY BLOCK-----\n".utf8)
    }

    /// A genuine signature by a key whose stored certificate is broken (a
    /// name its self-signature does not cover) can't be verified: neither
    /// valid nor "invalid", and by nobody. Altered data stays invalid.
    func testASignatureByABrokenKeyCantBeVerified() async throws {
        let (engine, _, _, _) = try makeEngine()
        let alice = try await gnupg.makeKey("Alice Example <alice@example.org>")
        let bob = try await gnupg.makeKey("Bob <bob@example.org>")
        _ = try await engine.importSecretKeys(try gnupg.secretKey(alice))
        let certificate = armor(PGPPackets.read(try gnupg.publicKey(bob)).map {
            $0.tag == PGPPackets.userID ? ($0.tag, Data("Mallory <mallory@example.net>".utf8)) : $0
        }, "PUBLIC")
        try await engine.store.addCertificates([PGPArmoredKey(key: PGPKeyReference(fingerprint: bob), armored: certificate)])
        let listed = try await engine.keys()
        XCTAssertEqual(listed.first { $0.key.fingerprint == bob }?.validity, .broken)

        let part = Data("Content-Type: text/plain\r\n\r\nHello\r\n".utf8)
        let signature = try gnupg.detachedSignature(part, by: bob)
        let detached = try await engine.verifyDetached(signedData: part, signature: signature)
        let decrypted = try await engine.decrypt(try gnupg.encrypt(part, to: alice, signedBy: bob))
        for results in [detached, decrypted.signatures] {
            guard results.count == 1, case .keyUnusable(let keyID)? = results.first else {
                XCTFail("\(results)")
                continue
            }
            XCTAssertEqual(keyID.uppercased(), bob)
        }
        let altered = try await engine.verifyDetached(signedData: part + Data("x".utf8), signature: signature)
        XCTAssertEqual(altered, [.bad])
    }

    /// DEC-338: a key stored as revoked before the mark existed is marked at
    /// launch, and stays revoked once the library no longer says so (here the
    /// stored certificate loses its revocation), until it is deleted.
    @MainActor
    func testARevokedKeyStaysRevokedWhateverTheLibrarySaysLater() async throws {
        let q = try DatabaseQueue(), secrets = MemorySecretKeys(), passphrases = PGPPassphrases()
        try AppDatabase.migrator.migrate(q, upTo: "v112")
        let engine = RPGPEngine(bindings: LinkedRPGPBindings(), store: DatabasePGPKeyStore(
            accountId: account, database: q, secrets: secrets, passphrases: passphrases))
        let alice = try await engine.generateKey(PGPKeyGenerationRequest(userID: "Alice <alice@example.org>"),
                                                 passphrase: alicePassphrase)
        let bob = try await engine.generateKey(PGPKeyGenerationRequest(userID: "Bob <bob@example.org>"),
                                               passphrase: bobPassphrase)
        let bobKey = bob.summary.key
        try await q.write { db in
            try Account(id: self.account, displayName: self.account, historyId: nil, lastSyncAt: nil,
                        senderName: "").insertIntoEarlierSchema(db)
            for (key, certificate) in [(alice.summary.key, alice.publicKey), (bobKey, bob.revocation)] {
                try db.execute(sql: "INSERT INTO pgpKey VALUES (?, ?, ?, 0, ?, NULL)",
                               arguments: [self.account, key.fingerprint, certificate, Date()])
            }
        }
        try AppDatabase.migrator.migrate(q)
        try await engine.store.addSecretKeys([alice, bob].map {
            PGPArmoredKey(key: $0.summary.key, armored: $0.secretKey)
        })
        await PGPCenter.rememberRevokedKeys(database: q, secrets: secrets)
        try await q.write { db in
            try PGPIdentityTable.set(db, accountId: self.account, address: "alice@example.org", key: alice.summary.key)
            try PGPIdentityTable.set(db, accountId: self.account, address: "bob@example.org", key: bobKey)
            try db.execute(sql: "UPDATE pgpKey SET certificate = ? WHERE fingerprint = ?",
                           arguments: [bob.publicKey, bobKey.fingerprint])
        }
        let reading = try await engine.inspectKeys(bob.publicKey)
        XCTAssertEqual(reading.map(\.validity), [.valid], "the library no longer says revoked")

        let listed = try await engine.keys()
        XCTAssertEqual(Dictionary(uniqueKeysWithValues: listed.map { ($0.key, $0.validity) }),
                       [alice.summary.key: .valid, bobKey: .revoked])
        let center = PGPCenter(database: q, enabled: true, secrets: secrets,
                               makeEngine: { RPGPEngine(bindings: LinkedRPGPBindings(), store: $0) },
                               forgetSendPermission: { _ in })
        let toBob = await center.encryptionReadiness(accountId: account, address: "alice@example.org",
                                                     recipients: ["bob@example.org"])
        XCTAssertEqual(toBob?.recipients.map(\.state), [.revoked])
        let fromBob = await center.encryptionReadiness(accountId: account, address: "bob@example.org",
                                                       recipients: ["alice@example.org"])
        XCTAssertEqual(fromBob?.sender, .revoked)

        passphrases.set(bobPassphrase, accountId: account)
        let body = Data("Hello\r\n".utf8)
        await assertOutbound(.keyRevoked) { _ = try await engine.signDetached(body, signer: bobKey) }
        let (elsewhere, _, theirPassphrases, _) = try makeEngine()
        _ = try await elsewhere.importSecretKeys(bob.secretKey)
        theirPassphrases.set(bobPassphrase, accountId: account)
        let signature = try await elsewhere.signDetached(body, signer: bobKey).armored
        let checked = try await engine.verifyDetached(signedData: body, signature: signature)
        guard case .keyNotValid(let signer)? = checked.first else { return XCTFail("\(checked)") }
        XCTAssertEqual(signer.validity, .revoked)

        let copy = try await engine.importKeys(bob.publicKey)
        XCTAssertEqual(copy.map(\.validity), [.revoked], "DEC-064: a copy does not undo it")
        try await engine.deleteKey(bobKey)
        let afterDelete = try await engine.importKeys(bob.publicKey)
        XCTAssertEqual(afterDelete.map(\.validity), [.valid])
        // An import marks a revoked key itself.
        _ = try await engine.importKeys(bob.revocation)
        let marked = try await engine.store.certificate(bobKey)
        XCTAssertEqual(marked?.revoked, true)
    }

    /// The user's own key, whose certificate alone cannot be read: its secret
    /// half still decrypts, but a signature by it is not good, since the
    /// certificate may hold a revocation (and here does, in the second case).
    func testASignatureByAKeyWithAnUnreadableCertificateIsNotGood() async throws {
        let (engine, _, passphrases, _) = try makeEngine()
        let alice = try await generatedKey("Alice <alice@example.org>", passphrase: alicePassphrase, into: engine)
        let key = alice.summary.key, body = Data("Hello\r\n".utf8)
        passphrases.set(alicePassphrase, accountId: account)
        let message = try await engine.signEncrypt(body, PGPEncryptionRequest(sender: key, recipients: [key])).armored
        for (certificate, validity) in [(alice.publicKey, PGPKeyValidity.unsupported), (alice.revocation, .maybeRevoked)] {
            // The last packet loses its end.
            let packets = PGPPackets.read(certificate)
            let bytes = packets.reduce(into: Data()) { out, packet in
                let count = UInt32(packet.body.count)
                out += Data([0xC0 | packet.tag, 255]) + withUnsafeBytes(of: count.bigEndian) { Data($0) } + packet.body
            }
            let cut = Data("-----BEGIN PGP PUBLIC KEY BLOCK-----\n\n\(bytes.dropLast(9).base64EncodedString())\n-----END PGP PUBLIC KEY BLOCK-----\n".utf8)
            for stored in [cut, Data(certificate.dropLast(36))] {
                try await engine.store.addCertificates([PGPArmoredKey(key: key, armored: stored)])
                let decrypted = try await engine.decrypt(message)
                XCTAssertEqual(decrypted.plaintext, body)
                if validity == .maybeRevoked {
                    guard case .keyNotValid(let signer)? = decrypted.signatures.first else {
                        return XCTFail("\(decrypted.signatures)")
                    }
                    XCTAssertEqual(signer.validity, .maybeRevoked)
                } else {
                    XCTAssertEqual(decrypted.signatures, [.unsupported])
                }
                let listed = try await engine.keys()
                XCTAssertEqual(listed.map(\.validity), [validity])
                XCTAssertEqual(listed.map(\.hasSecretKey), [true])
                await assertOutbound(validity == .maybeRevoked ? .keyMayBeRevoked : .malformed) {
                    _ = try await engine.signDetached(body, signer: key)
                }
            }
        }
    }

    /// A P-256 key, or its encryption subkey, revoked with SHA-1: v0.4.2 no
    /// longer counts that revocation. GnuPG does not make one, so the test
    /// builds the certificate. The key was stored by a version without the
    /// mark: it is revoked if this library still counts it, else it may be.
    @MainActor
    func testARevocationWithAShortHashStillCounts() async throws {
        for (name, revoked, sha1) in [("key, SHA-1", UInt8(0x20), true), ("subkey, SHA-1", 0x28, true),
                                      ("subkey, SHA-256", 0x28, false)] {
            let certificate = try Self.p256Certificate("Bob <bob@example.org>", revoking: revoked, sha1: sha1)
            let (engine, secrets, _, q) = try makeEngine()
            let alice = try await generatedKey("Alice <alice@example.org>", passphrase: alicePassphrase, into: engine)
            let read = try await engine.inspectKeys(certificate)
            let bobKey = try XCTUnwrap(read.first?.key, name)
            let expected: PGPKeyValidity = read[0].validity == .revoked ? .revoked : sha1 ? .maybeRevoked : .valid
            try await engine.store.addCertificates([PGPArmoredKey(key: bobKey, armored: certificate)])
            try await q.write {
                try PGPIdentityTable.set($0, accountId: self.account, address: "alice@example.org", key: alice.summary.key)
            }
            await PGPCenter.rememberRevokedKeys(database: q, secrets: secrets)
            let listed = try await engine.keys()
            XCTAssertEqual(listed.first { $0.key == bobKey }?.validity, expected, name)
            let center = PGPCenter(database: q, enabled: true, secrets: secrets,
                                   makeEngine: { RPGPEngine(bindings: LinkedRPGPBindings(), store: $0) },
                                   forgetSendPermission: { _ in })
            let readiness = await center.encryptionReadiness(accountId: account, address: "alice@example.org",
                                                             recipients: ["bob@example.org"])
            XCTAssertEqual(readiness?.recipients.map(\.state), [
                expected == .revoked ? .revoked : expected == .maybeRevoked ? .maybeRevoked : .unsupported], name)
        }
    }

    /// Copies of a key that each lack something, in any order, with the
    /// linked library: none undoes a revocation, a renewal or a name.
    func testCopiesOfAKeyMergeInAnyOrder() async throws {
        let fingerprint = try await gnupg.makeKey("Alice <alice@example.org>")
        try gnupg.setExpiry(fingerprint, "1y")
        let first = try gnupg.publicKey(fingerprint), backup = try gnupg.secretKey(fingerprint)
        try gnupg.revokeSubkey(fingerprint)
        let revoking = try gnupg.publicKey(fingerprint)
        // The same key again, from the backup: this branch lacks the revocation.
        try gnupg.run(["--yes", "--delete-secret-and-public-key", fingerprint])
        try gnupg.run(["--import"], input: backup)
        try gnupg.run(["--pinentry-mode", "loopback", "--passphrase", "", "--quick-add-uid", fingerprint, "Alice <alice@example.com>"])
        try gnupg.setExpiry(fingerprint, "3y")
        let renewed = try gnupg.publicKey(fingerprint)

        var stored: Set<Data> = []
        for order in [[first, revoking, renewed], [renewed, revoking, first], [revoking, renewed, first], [first, first + renewed + revoking]] {
            let (made, _, _, _) = try makeEngine()
            // Past the end of `first`: a stored expired key is renewed too.
            let engine = RPGPEngine(bindings: LinkedRPGPBindings(), store: made.store,
                                    now: { Date(timeIntervalSinceNow: 2 * 365 * 86_400) })
            for file in order { _ = try await engine.importKeys(file) }
            let listed = try await engine.keys()
            XCTAssertEqual(listed.map(\.validity), [.valid])
            XCTAssertEqual(listed.map { Set($0.userIDs) }, [["Alice <alice@example.org>", "Alice <alice@example.com>"]])
            XCTAssertEqual(listed.map(\.canEncryptOutbound), [false], "the subkey stays revoked")
            let again = try await engine.importKeys(first)
            XCTAssertEqual(again.map(\.certificateUnchanged), [true])
            stored.insert(try await engine.store.certificates().joined)
        }
        XCTAssertEqual(stored.count, 1)
    }

    /// An older copy, revoked too, does not take a newer subkey away from a
    /// stored key, and the key stays revoked.
    func testARevokedCopyMergesIntoTheStoredKey() async throws {
        let fingerprint = try await gnupg.makeKey("Alice <alice@example.org>")
        let backup = try gnupg.secretKey(fingerprint), revocation = try gnupg.revocation(fingerprint)
        try gnupg.run(["--import"], input: revocation)
        let older = try gnupg.publicKey(fingerprint)
        try gnupg.run(["--yes", "--delete-secret-and-public-key", fingerprint])
        try gnupg.run(["--import"], input: backup)
        try gnupg.run(["--pinentry-mode", "loopback", "--passphrase", "", "--quick-add-key", fingerprint, "cv25519", "encr", "never"])
        let valid = try gnupg.publicKey(fingerprint)
        try gnupg.run(["--import"], input: revocation)
        for newer in [valid, try gnupg.publicKey(fingerprint)] {
            let (engine, _, _, _) = try makeEngine()
            _ = try await engine.importKeys(newer)
            for _ in 1...2 {
                let imported = try await engine.importKeys(older)
                XCTAssertEqual(imported.map(\.validity), [.revoked])
            }
            let again = try await engine.importKeys(older)
            XCTAssertEqual(again.map(\.certificateUnchanged), [true])
            let stored = try await engine.store.certificate(PGPKeyReference(fingerprint: fingerprint))
            XCTAssertEqual(stored?.revoked, true)
            XCTAssertEqual(PGPPackets.read(stored?.armored ?? Data()).filter { $0.tag == 14 }.count, 2)
        }
    }

    /// The stored secret half gives way only to one that holds all its keys:
    /// whatever the certificates say, no subkey's mail becomes unreadable.
    func testNoSecretSubkeyIsLostToAnotherBackup() async throws {
        let fingerprint = try await gnupg.makeKey("Alice <alice@example.org>")
        let key = PGPKeyReference(fingerprint: fingerprint), body = Data("To the new subkey\r\n".utf8)
        let (made, secrets, passphrases, _) = try makeEngine()
        // GnuPG may date a renewal a second ahead.
        let engine = RPGPEngine(bindings: LinkedRPGPBindings(), store: made.store, now: { Date(timeIntervalSinceNow: 3600) })
        passphrases.set(alicePassphrase, accountId: account)
        let unlock = ["--pinentry-mode", "loopback", "--passphrase", ""]
        let addSubkey = unlock + ["--quick-add-key", fingerprint, "cv25519", "encr", "never"]
        func backup() async throws -> Data {
            try await engine.reprotectSecretKey(try gnupg.secretKey(fingerprint), passphrase: alicePassphrase)
        }
        try gnupg.setExpiry(fingerprint, "1y")
        let start = try gnupg.secretKey(fingerprint)
        let one = try await backup()
        try gnupg.run(addSubkey)
        let two = try await backup()
        let subkeysOnly = try gnupg.run(unlock + ["--armor", "--export-secret-subkeys", fingerprint])
        // Each "fpr" record names a key; the last is the new subkey.
        let newSubkey = String(decoding: try gnupg.run(["--with-colons", "--list-keys", fingerprint]), as: UTF8.self)
            .split(separator: "\n").last { $0.hasPrefix("fpr:") }?.split(separator: ":").last ?? ""
        let message = try gnupg.encrypt(body, to: "\(newSubkey)!", signedBy: nil)
        try gnupg.setExpiry(fingerprint, "3y")
        let certificate = try gnupg.publicKey(fingerprint)
        // Another Mac adds its own subkey to the first backup.
        try gnupg.run(["--yes", "--delete-secret-and-public-key", fingerprint])
        try gnupg.run(["--import"], input: start)
        try gnupg.run(addSubkey)
        let other = try await backup()

        _ = try await engine.importSecretKeys(one)
        _ = try await engine.importKeys(certificate)
        let expiry = try await engine.keys().first?.expires
        await assertThrows(.noSecretKey) { _ = try await engine.decrypt(message) }
        // `two` expires before the certificate, and has a subkey `one` lacks.
        for (name, file, replaced) in [("two", two, true), ("one", one, false), ("subkeys only", subkeysOnly, false),
                                       ("other", other, false), ("two again", two, true)] {
            let before = try secrets.secretKey(of: PGPSecretKeyOwner(accountId: account, key: key))
            let imported = try await engine.importSecretKeys(file)
            XCTAssertEqual(imported.map(\.hasSecretKey), [replaced], name)
            XCTAssertEqual(imported.map(\.secretHalfKept), [!replaced], name)
            if !replaced { XCTAssertEqual(try secrets.secretKey(of: PGPSecretKeyOwner(accountId: account, key: key)), before, name) }
            let listed = try await engine.keys()
            XCTAssertEqual(listed.map(\.expires), [expiry], name)
            let read = try await engine.decrypt(message)
            XCTAssertEqual(read.plaintext, body, name)
        }
    }

    /// The certificate was renewed, the secret copy says expired: signing
    /// goes by the certificate, and so does the list. An old export of the
    /// key, imported later, does not undo the renewal.
    func testARenewedCertificateSignsWithTheOldSecretCopy() async throws {
        let fingerprint = try await gnupg.makeKey("Alice <alice@example.org>")
        let (engine, _, passphrases, _) = try makeEngine()
        try gnupg.setExpiry(fingerprint, "1y")
        let old = try await engine.reprotectSecretKey(try gnupg.secretKey(fingerprint), passphrase: alicePassphrase)
        let oldExport = try gnupg.publicKey(fingerprint)
        _ = try await engine.importSecretKeys(old)
        try gnupg.setExpiry(fingerprint, "never")
        let key = PGPKeyReference(fingerprint: fingerprint), body = Data("Hello\r\n".utf8)
        let renewed = try gnupg.publicKey(fingerprint)
        try await engine.store.addCertificates([PGPArmoredKey(key: key, armored: renewed)])
        passphrases.set(alicePassphrase, accountId: account)

        let later = RPGPEngine(bindings: LinkedRPGPBindings(), store: engine.store,
                               now: { Date(timeIntervalSinceNow: 2 * 365 * 86_400) })
        let secretCopy = try await later.inspectKeys(old)
        XCTAssertEqual(secretCopy.map(\.validity), [.expired])
        let imported = try await later.importKeys(oldExport)
        XCTAssertEqual(imported.map(\.validity), [.valid])
        let listed = try await later.keys()
        XCTAssertEqual(listed.map(\.validity), [.valid])
        XCTAssertEqual(listed.map(PGPIdentityTable.canSign), [true])
        let signature = try await later.signDetached(body, signer: key)
        guard case .good? = try await later.verifyDetached(signedData: body, signature: signature.armored).first else {
            return XCTFail("the signature does not verify")
        }
    }

    /// A user ID revoked with SHA-1 makes v0.4.2 read the key as broken, with
    /// no user IDs: it still counts for its address, so no other key is
    /// chosen there. A library that counts the revocation drops the user ID.
    func testABrokenKeyStillCountsForItsAddress() async throws {
        let (engine, _, _, _) = try makeEngine()
        let first = try Self.p256Certificate("Bob <bob@example.org>", revoking: 0x30, sha1: true)
        let second = try Self.p256Certificate("Bob <bob@example.org>", revoking: 0x28, sha1: false)
        let read = try await engine.inspectKeys(first + second)
        XCTAssertEqual(read.map(\.userIDs.count), [0, 1])
        XCTAssertEqual(read.last?.validity, .valid)
        try await engine.store.addCertificates(zip(read, [first, second]).map { PGPArmoredKey(key: $0.key, armored: $1) })
        let state = PGPComposeEncryption.candidate(for: "bob@example.org", in: try await engine.keys())
        XCTAssertEqual(state, read[0].validity == .broken ? .severalKeys : .ready(read[1].key), "\(read[0].validity)")
    }

    /// A v4 certificate: P-256 primary key, one user ID, a P-256 encryption
    /// subkey, and a revocation (type 0x20, 0x28 or 0x30), all signed with SHA-256
    /// but the revocation with `sha1`.
    private static func p256Certificate(_ userID: String, revoking type: UInt8, sha1: Bool) throws -> Data {
        func big(_ value: Int, _ octets: Int) -> Data {
            Data((0..<octets).reversed().map { UInt8(truncatingIfNeeded: value >> (8 * $0)) })
        }
        func mpi(_ bytes: Data) -> Data {
            let value = Data(bytes.drop { $0 == 0 })
            return big(value.count * 8 - (value.first?.leadingZeroBitCount ?? 0), 2) + value
        }
        let signing = P256.Signing.PrivateKey(), created = Int(Date().timeIntervalSince1970) - 3600
        let curve = Data([8, 0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x03, 0x01, 0x07])
        func key(_ algorithm: UInt8, _ point: Data) -> Data {
            Data([4]) + big(created, 4) + Data([algorithm]) + curve + mpi(point)
        }
        let primary = key(19, signing.publicKey.x963Representation)
        let subkey = key(18, P256.KeyAgreement.PrivateKey().publicKey.x963Representation) + Data([3, 1, 8, 7])
        func framed(_ key: Data) -> Data { Data([0x99]) + big(key.count, 2) + key }
        let fingerprint = Data(Insecure.SHA1.hash(data: framed(primary)))
        func signature(_ type: UInt8, over signed: Data, flags: UInt8? = nil, sha1: Bool = false) throws -> Data {
            var subpackets = Data([5, 2]) + big(created, 4) + Data([22, 33, 4]) + fingerprint
            if let flags { subpackets += Data([2, 27, flags]) }
            let head = Data([4, type, 19, sha1 ? 2 : 8]) + big(subpackets.count, 2) + subpackets
            let hashed = framed(primary) + signed + head + Data([4, 0xFF]) + big(head.count, 4)
            let raw: Data, digest: Data
            if sha1 {
                let hash = Insecure.SHA1.hash(data: hashed)
                (raw, digest) = (try signing.signature(for: hash).rawRepresentation, Data(hash))
            } else {
                let hash = SHA256.hash(data: hashed)
                (raw, digest) = (try signing.signature(for: hash).rawRepresentation, Data(hash))
            }
            return head + big(0, 2) + digest.prefix(2) + mpi(raw.prefix(32)) + mpi(raw.suffix(32))
        }
        let name = Data(userID.utf8), identity = Data([0xB4]) + big(name.count, 4) + name
        var packets: [(tag: UInt8, body: Data)] = [
            (6, primary), (13, name),
            (2, try signature(0x13, over: identity, flags: 3)),
            (14, subkey), (2, try signature(0x18, over: framed(subkey), flags: 12))]
        if type == 0x20 {
            packets.insert((2, try signature(type, over: Data(), sha1: sha1)), at: 1)
        } else if type == 0x30 {
            packets.insert((2, try signature(type, over: identity, sha1: sha1)), at: 3)
        } else {
            packets.append((2, try signature(type, over: framed(subkey), sha1: sha1)))
        }
        let bytes = packets.reduce(into: Data()) { $0 += Data([0xC0 | $1.tag, 255]) + big($1.body.count, 4) + $1.body }
        let text = bytes.base64EncodedString(options: [.lineLength64Characters, .endLineWithLineFeed])
        return Data("-----BEGIN PGP PUBLIC KEY BLOCK-----\n\n\(text)\n-----END PGP PUBLIC KEY BLOCK-----\n".utf8)
    }

    /// A message signed in the app (A's key, made at run time) as each
    /// account sees it, through `PGPCenter.check` as the message view runs
    /// it: A's Sent copy is signed; B's Inbox copy, as Gmail delivers it,
    /// says "can't verify: unknown key" while B lacks A's key (with Import
    /// key), and is signed once B imports it. B has a key of its own, as in
    /// the owner's test. It takes the well-formed `protocol` path, which the
    /// code before this branch handles the same way: a regression guard, not
    /// a reproduction of the missing indicator seen on a real Inbox copy.
    @MainActor
    func testASignedMessageAsTheSenderAndTheRecipientSeeIt() async throws {
        let aliceAccount = "alice@example.org", bobAccount = "bob@example.org"
        let q = try DatabaseQueue()
        try AppDatabase.migrator.migrate(q)
        try await q.write { db in
            for id in [aliceAccount, bobAccount] {
                try Account(id: id, displayName: id, historyId: nil, lastSyncAt: nil, senderName: "").insert(db)
            }
        }
        let secrets = MemorySecretKeys()
        let center = PGPCenter(database: q, enabled: true, secrets: secrets,
                               makeEngine: { RPGPEngine(bindings: LinkedRPGPBindings(), store: $0) },
                  forgetSendPermission: { _ in })
        var publicKeys: [String: Data] = [:]
        for (account, name, passphrase) in [(aliceAccount, "Alice Example", alicePassphrase),
                                            (bobAccount, "Bob", bobPassphrase)] {
            let key = try await center.generateKey(accountId: account, name: name, address: account,
                                                   passphrase: passphrase)
            try await DatabasePGPKeyStore(accountId: account, database: q, secrets: secrets,
                                          passphrases: PGPPassphrases())
                .addGeneratedKey(key, address: account)
            publicKeys[account] = key.publicKey
        }

        let envelope = MIMEBuilder.Envelope(from: "Alice Example <alice@example.org>", to: "Bob <bob@example.org>",
                                            subject: "Signed", messageId: "<s1@example.org>")
        let content = MIMEBuilder.Content(bodyText: "Hello Bob\n", bodyHTML: "<p>Hello Bob</p>")
        let sent = try await center.signedMessage(envelope, content, accountId: aliceAccount,
                                                  address: aliceAccount, passphrase: alicePassphrase)
        let delivered = Self.asDelivered(sent)

        func message(_ account: String, label: String) -> Message {
            Message(id: "\(account):m1", accountId: account, gmailId: "m1", threadId: "\(account):t1",
                    fromHeader: "Alice Example <alice@example.org>", toHeader: "Bob <bob@example.org>",
                    ccHeader: "", subject: "Signed", date: Date(timeIntervalSince1970: 1_800_000_000),
                    snippet: "Hello Bob", bodyText: "Hello Bob\n", bodyHTML: "<p>Hello Bob</p>",
                    messageIdHeader: "<s1@example.org>", referencesHeader: "", labelIds: label,
                    isUnread: label == "INBOX", hasAttachment: true)
        }
        // The attachment row Gmail's `format=full` gives for the signature part.
        func signatureRow(_ account: String) -> [AttachmentRow] {
            [AttachmentRow(id: nil, messageId: "\(account):m1", gmailAttachmentId: "att",
                           filename: "signature.asc", mimeType: "application/pgp-signature", size: 400)]
        }

        let sentCopy = message(aliceAccount, label: "SENT")
        let inboxCopy = message(bobAccount, label: "INBOX")
        XCTAssertTrue(center.isCandidate(inboxCopy, attachments: signatureRow(bobAccount)))
        await center.check(sentCopy, attachments: signatureRow(aliceAccount), fetchRaw: { _ in sent })
        await center.check(inboxCopy, attachments: signatureRow(bobAccount), fetchRaw: { _ in delivered })

        let sender = try XCTUnwrap(center.readings[sentCopy.id], "the Sent copy is checked")
        XCTAssertEqual(sender.indicator.tone, .positive)
        XCTAssertEqual(sender.indicator.reason, .signed(address: aliceAccount))

        let recipient = try XCTUnwrap(center.readings[inboxCopy.id], "the Inbox copy is checked")
        XCTAssertFalse(center.plain.contains(inboxCopy.id))
        XCTAssertEqual(recipient.indicator.tone, .neutral)
        guard case .unknownKey = recipient.indicator.reason else {
            return XCTFail("\(recipient.indicator.reason)")
        }
        XCTAssertEqual(PGPDisplay.summary(recipient.indicator)?.title, "Can’t verify the signature: unknown key")
        XCTAssertEqual(recipient.signatures.map(\.status), [.unknownKey], "the details offer Import key")
        XCTAssertEqual(recipient.body, .original, "nothing replaces the body")

        // B imports A's public key: the Inbox copy is checked again, signed.
        _ = try await center.importKeys(try XCTUnwrap(publicKeys[aliceAccount]), accountId: bobAccount, secret: false)
        XCTAssertNil(center.readings[inboxCopy.id], "a key change drops B's verdicts")
        XCTAssertNotNil(center.readings[sentCopy.id], "and keeps A's")
        await center.check(inboxCopy, attachments: signatureRow(bobAccount), fetchRaw: { _ in delivered })
        let verified = try XCTUnwrap(center.readings[inboxCopy.id])
        XCTAssertEqual(verified.indicator.tone, .positive)
        XCTAssertEqual(verified.indicator.reason, .signed(address: aliceAccount))
        // DreaMail signs multipart/alternative: the HTML of the signed part
        // is shown, as Gmail does, with its text for plain view and replies.
        guard case .html(let html, let shown) = verified.body else { return XCTFail("\(verified.body)") }
        XCTAssertTrue(html.contains("Hello Bob"), html)
        XCTAssertTrue(shown.hasPrefix("Hello Bob"), shown)
    }

    /// `sent` as a Gmail mailbox hands out a delivered copy (`format=raw`):
    /// trace and authentication headers on top, and the long
    /// `Content-Type` folded the way an MTA folds it.
    private static func asDelivered(_ sent: Data) -> Data {
        var text = String(decoding: sent, as: UTF8.self)
        if let range = text.range(of: "Content-Type: multipart/signed; ") {
            let line = text[range.lowerBound...].prefix { $0 != "\r" }
            let folded = line.replacingOccurrences(of: "; micalg=", with: ";\r\n\tmicalg=")
                .replacingOccurrences(of: "; protocol=", with: ";\r\n\tprotocol=")
            text.replaceSubrange(range.lowerBound..<line.endIndex, with: folded)
        }
        let trace = [
            "Delivered-To: bob@example.org",
            "Received: by 2002:a05:0000:0000 with SMTP id x1csp1;",
            "        Mon, 30 Nov 2026 10:00:00 -0800 (PST)",
            "ARC-Seal: i=1; a=rsa-sha256; t=1800000000; cv=none;",
            "        d=example.org; s=arc; b=AAAA",
            "Authentication-Results: mx.example.org; dkim=pass header.i=@example.org;",
            "       dmarc=pass (p=NONE) header.from=example.org",
            "Date: Mon, 30 Nov 2026 10:00:00 -0800",
            "",
        ].joined(separator: "\r\n")
        return Data((trace + text).utf8)
    }

    /// The library's refusals reach the caller as their own cases, and none
    /// of them comes with output.
    func testOutboundErrorsFromTheLinkedLibrary() async throws {
        let (engine, _, passphrases, _) = try makeEngine()
        await assertOutbound(.passphraseRequired) {
            _ = try await engine.generateKey(PGPKeyGenerationRequest(userID: "Alice <alice@example.org>"),
                                             passphrase: Data())
        }
        await assertOutbound(.invalidOptions) {
            _ = try await engine.generateKey(PGPKeyGenerationRequest(userID: "Alice\n<alice@example.org>"),
                                             passphrase: self.alicePassphrase)
        }
        await assertOutbound(.invalidOptions) {
            _ = try await engine.generateKey(PGPKeyGenerationRequest(userID: "Alice <alice@example.org>",
                                                                     expiresInSeconds: 0),
                                             passphrase: self.alicePassphrase)
        }

        let alice = try await generatedKey("Alice Example <alice@example.org>", passphrase: alicePassphrase,
                                           into: engine)
        passphrases.set(alicePassphrase, accountId: account)
        let body = Data("secret".utf8)
        let stranger = PGPKeyReference(fingerprint: String(repeating: "AB", count: 32))
        let toStranger = PGPEncryptionRequest(sender: alice.summary.key, recipients: [stranger])
        await assertOutbound(.recipientKeyNotAccepted) { _ = try await engine.planEncryption(toStranger) }
        await assertOutbound(.recipientKeyNotAccepted) { _ = try await engine.encrypt(body, toStranger) }
        await assertOutbound(.noSecretKey) { _ = try await engine.signDetached(body, signer: stranger) }

        // A GnuPG RSA-2048 key is not encrypted to (DEC-234: RSA needs 3072
        // bits). Its public half only: no GnuPG secret key is read.
        let rita = try gnupg.makeRSAKey("Rita RSA <rita@example.org>", bits: 2048)
        _ = try await engine.importKeys(try gnupg.publicKey(rita))
        let toRita = PGPEncryptionRequest(sender: alice.summary.key, recipients: [PGPKeyReference(fingerprint: rita)])
        await assertOutbound(.policyViolation) { _ = try await engine.planEncryption(toRita) }
        await assertOutbound(.policyViolation) { _ = try await engine.encrypt(body, toRita) }

        // The revocation certificate, imported later, stops the key for
        // signing and for encryption to self.
        let toSelf = PGPEncryptionRequest(sender: alice.summary.key, recipients: [alice.summary.key])
        _ = try await engine.encrypt(body, toSelf)
        let revoked = try await engine.importKeys(alice.revocation)
        XCTAssertEqual(revoked.map(\.validity), [.revoked])
        await assertOutbound(.keyRevoked) { _ = try await engine.signDetached(body, signer: alice.summary.key) }
        await assertOutbound(.keyRevoked) { _ = try await engine.encrypt(body, toSelf) }
        await assertOutbound(.keyRevoked) { _ = try await engine.signEncrypt(body, toSelf) }
    }

    /// The owner's report end to end: a key made and kept as the
    /// generation flow does, its backup file as `PGPKeyBackup` writes it,
    /// everything deleted, then the backup imported through the path of
    /// "Import your secret key…": the key is listed as the user's own and
    /// its secret half is in the secret store. The same file through
    /// "Import public key…" is refused (it kept only the public half). A
    /// row whose Keychain item went is reported, and the import restores it.
    @MainActor
    func testTheGenerationBackupImportsAsYourKey() async throws {
        let q = try DatabaseQueue()
        try AppDatabase.migrator.migrate(q)
        try await q.write { db in
            try Account(id: self.account, displayName: self.account, historyId: nil, lastSyncAt: nil,
                        senderName: "").insert(db)
        }
        let secrets = MemorySecretKeys()
        let center = PGPCenter(database: q, enabled: true, secrets: secrets,
                               makeEngine: { RPGPEngine(bindings: LinkedRPGPBindings(), store: $0) },
                               forgetSendPermission: { _ in })
        let from = "alice@example.org"
        let alice = try await center.generateKey(accountId: account, name: "Alice Example", address: from,
                                                 passphrase: alicePassphrase)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        var backup = PGPKeyBackup()
        let secretFile = dir.appendingPathComponent(PGPKeyGeneration.backupFileName(address: from, .secretKey))
        try backup.save(.secretKey, of: alice, to: secretFile)
        try backup.save(.revocation, of: alice,
                        to: dir.appendingPathComponent(PGPKeyGeneration.backupFileName(address: from, .revocation)))
        try await center.keep(alice, backup: backup, accountId: account, address: from)
        let file = try Data(contentsOf: secretFile)
        XCTAssertEqual(file, PGPKeyBackup.contents(.secretKey, of: alice))
        let owner = PGPSecretKeyOwner(accountId: account, key: alice.summary.key)

        func assertYourKey(line: UInt = #line) async throws {
            let listed = try await center.keys(accountId: account)
            XCTAssertEqual(listed.map(\.key), [alice.summary.key], line: line)
            XCTAssertEqual(listed.map(\.hasSecretKey), [true], line: line)
            XCTAssertNotNil(secrets.stored[owner], line: line)
            let missing = try await center.missingSecretKeys(accountId: account, listed: listed)
            XCTAssertEqual(missing, [], line: line)
        }
        try await assertYourKey()

        // Deleted: nothing left, in the list or the secret store.
        try await center.delete(alice.summary.key, accountId: account)
        let emptied = try await center.keys(accountId: account)
        XCTAssertEqual(emptied, [])
        XCTAssertEqual(secrets.stored, [:])

        // The backup through "Import public key…" is refused.
        do {
            _ = try await center.importKeys(file, accountId: account, secret: false)
            XCTFail("a secret-key file must not be imported as a public key")
        } catch {
            XCTAssertEqual(error as? PGPKeyImportError, .secretKeyInPublicImport)
        }
        let stillEmpty = try await center.keys(accountId: account)
        XCTAssertEqual(stillEmpty, [])

        // Through "Import your secret key…": your key again.
        let inspected = try await center.inspect(file, accountId: account)
        XCTAssertEqual(inspected.map(\.key), [alice.summary.key])
        let imported = try await center.importKeys(file, accountId: account, secret: true)
        XCTAssertEqual(imported.map(\.key), [alice.summary.key])
        try await assertYourKey()

        // The Keychain item goes (the sweep of #168): the row is reported,
        // and importing the backup again restores it.
        try secrets.deleteSecretKey(of: owner)
        let withoutSecret = try await center.keys(accountId: account)
        XCTAssertEqual(withoutSecret.map(\.hasSecretKey), [false])
        let missing = try await center.missingSecretKeys(accountId: account, listed: withoutSecret)
        XCTAssertEqual(missing, [alice.summary.key])
        _ = try await center.importKeys(file, accountId: account, secret: true)
        try await assertYourKey()
    }

    /// Whether the linked library signs with v4 EdDSALegacy and primary
    /// keys (dreamail-openpgp's v4 signing release, DEC-230): GnuPG's
    /// default keys sign from it on, not before.
    private var signsWithGnuPGKeys: Bool {
        let json = LinkedRPGPBindings().capabilities().json
        let object = (try? JSONSerialization.jsonObject(with: json)) as? [String: Any]
        return (object?["capabilities"] as? [String: Any])?["v4_legacy_signing"] as? Bool == true
    }

    /// "Import your secret key…" with a key GnuPG made (v4: EdDSALegacy
    /// primary that signs, Cv25519 subkey, under GnuPG's own protection): it
    /// is re-protected under its passphrase before it is stored, and a
    /// wrong passphrase stores nothing. With a library that signs with
    /// GnuPG's keys it then becomes the key of a "Send mail as" alias it
    /// names, signs mail from it, and GnuPG verifies that mail (C-408);
    /// with an older one it still can't sign.
    @MainActor
    func testAGnuPGSecretKeyIsReprotectedAndSignsForAnAlias() async throws {
        let alias = "alias@example.com", phrase = "gnupg test passphrase"
        let fingerprint = try await gnupg.makeKey("Alias Example <\(alias)>", passphrase: phrase)
        let file = try gnupg.secretKey(fingerprint, passphrase: phrase)
        let q = try DatabaseQueue()
        try AppDatabase.migrator.migrate(q)
        try await q.write { db in
            try Account(id: self.account, displayName: self.account, historyId: nil, lastSyncAt: nil,
                        senderName: "").insert(db)
        }
        let center = PGPCenter(database: q, enabled: true, secrets: MemorySecretKeys(),
                               makeEngine: { RPGPEngine(bindings: LinkedRPGPBindings(), store: $0) },
                               forgetSendPermission: { _ in })
        let signs = signsWithGnuPGKeys
        let inspected = try await center.inspect(file, accountId: account)
        XCTAssertEqual(inspected.map(\.needsReprotection), [signs], "the library rates GnuPG's protection")

        do {
            _ = try await center.importKeys(file, accountId: account, secret: true,
                                            sendingAddresses: [account, alias], passphrase: Data("wrong".utf8))
            XCTFail("a wrong passphrase must not import")
        } catch {
            XCTAssertEqual(error as? PGPOutboundError, .badPassphrase)
        }
        let nothing = try await center.keys(accountId: account)
        XCTAssertEqual(nothing, [])

        let passphrase = Data(phrase.utf8)
        let imported = try await center.importKeys(file, accountId: account, secret: true,
                                                   sendingAddresses: [account, alias], passphrase: passphrase)
        XCTAssertEqual(imported.map(\.key), [PGPKeyReference(fingerprint: fingerprint)])
        let listed = try await center.keys(accountId: account)
        XCTAssertEqual(listed.map(\.hasSecretKey), [true])
        XCTAssertEqual(listed.map(\.needsReprotection), [false], "the stored copy is re-protected")
        XCTAssertEqual(listed.map(\.canSignOutbound), [signs])
        XCTAssertEqual(listed.map(\.canEncryptOutbound), [true], "GnuPG's Cv25519 subkey takes mail (DEC-234)")

        let signer = await center.signingKey(accountId: account, address: alias)
        guard signs else {
            XCTAssertNil(signer, "an older library does not sign with GnuPG's keys")
            return
        }
        XCTAssertEqual(signer, PGPKeyReference(fingerprint: fingerprint))
        let envelope = MIMEBuilder.Envelope(from: "Alias Example <\(alias)>", to: "Bob <bob@example.org>",
                                            subject: "Signed", messageId: "<v4@example.com>")
        let sent = try await center.signedMessage(envelope, MIMEBuilder.Content(bodyText: "Hi\n", bodyHTML: nil),
                                                  accountId: account, address: alias, passphrase: passphrase)
        // What a GnuPG user checks: the signed part, byte for byte, against
        // the detached signature (RFC 3156).
        let root = RawMIME.parse(sent)
        XCTAssertEqual(root.children.count, 2)
        let signedPart = RawMIME.canonicalCRLF(RawMIME.bytes(sent, root.children[0].range))
        let signature = RawMIME.decodedBody(root.children[1], in: sent)
        let data = gnupg.home.appendingPathComponent("signed"), sig = gnupg.home.appendingPathComponent("signed.asc")
        try signedPart.write(to: data)
        try signature.write(to: sig)
        try gnupg.run(["--verify", sig.path, data.path])
    }

    /// A GnuPG key without a passphrase takes the one typed at import: the
    /// stored copy is protected under it, and nothing else unlocks it.
    @MainActor
    func testAGnuPGKeyWithoutAPassphraseTakesTheOneTyped() async throws {
        let fingerprint = try await gnupg.makeKey("Plain Example <plain@example.com>")
        let (engine, _, _, q) = try makeEngine()
        let center = PGPCenter(database: q, enabled: true, secrets: MemorySecretKeys(),
                               makeEngine: { RPGPEngine(bindings: LinkedRPGPBindings(), store: $0) },
                               forgetSendPermission: { _ in })
        let typed = Data("typed at import".utf8)
        let imported = try await center.importKeys(try gnupg.secretKey(fingerprint), accountId: account,
                                                   secret: true, passphrase: typed)
        XCTAssertEqual(imported.map(\.key), [PGPKeyReference(fingerprint: fingerprint)])
        let reprotected = try await engine.reprotectSecretKey(try gnupg.secretKey(fingerprint), passphrase: typed)
        do {
            _ = try await engine.reprotectSecretKey(reprotected, passphrase: Data("something else".utf8))
            XCTFail("the copy is protected under the passphrase typed")
        } catch {
            XCTAssertEqual(error as? PGPOutboundError, .badPassphrase)
        }
    }

    /// A secret key imported (not generated here) signs from the account's
    /// own address: the import binds it to that address, so compose offers
    /// Sign and Encrypt. An address that has a key keeps it, an address that
    /// is not a sending address is not bound, and a key imported before
    /// imports bound (an earlier build) is bound by the backfill.
    @MainActor
    func testAnImportedSecretKeySignsFromItsAddress() async throws {
        let me = "alice@example.org", other = "carol@example.org", fresh = "dave@example.org"
        let q = try DatabaseQueue()
        try AppDatabase.migrator.migrate(q)
        try await q.write { db in
            for id in [me, other, fresh] {
                try Account(id: id, displayName: id, historyId: nil, lastSyncAt: nil, senderName: "").insert(db)
            }
        }
        let secrets = MemorySecretKeys()
        let center = PGPCenter(database: q, enabled: true, secrets: secrets,
                               makeEngine: { RPGPEngine(bindings: LinkedRPGPBindings(), store: $0) },
                               forgetSendPermission: { _ in })
        func backup(_ address: String) async throws -> PGPGeneratedKey {
            try await center.generateKey(accountId: me, name: "Alice", address: address,
                                         passphrase: alicePassphrase)
        }

        // Imported: bound to the account's address, and it signs.
        let imported = try await backup(me)
        _ = try await center.importKeys(PGPKeyBackup.contents(.secretKey, of: imported), accountId: me,
                                        secret: true, sendingAddresses: [me])
        let signer = await center.signingKey(accountId: me, address: me)
        XCTAssertEqual(signer, imported.summary.key)
        let envelope = MIMEBuilder.Envelope(from: "Alice <\(me)>", to: "Bob <bob@example.org>",
                                            subject: "Signed", messageId: "<i1@example.org>")
        let sent = try await center.signedMessage(envelope, MIMEBuilder.Content(bodyText: "Hi\n", bodyHTML: nil),
                                                  accountId: me, address: me, passphrase: alicePassphrase)
        XCTAssertTrue(String(decoding: sent, as: UTF8.self).contains("multipart/signed"))

        // A second key for the same address: the first stays its key.
        let second = try await backup(me)
        _ = try await center.importKeys(PGPKeyBackup.contents(.secretKey, of: second), accountId: me,
                                        secret: true, sendingAddresses: [me])
        let kept = await center.signingKey(accountId: me, address: me)
        XCTAssertEqual(kept, imported.summary.key)

        // A key for an address that is not a sending address of the account.
        let foreign = try await backup("someone@example.net")
        _ = try await center.importKeys(PGPKeyBackup.contents(.secretKey, of: foreign), accountId: other,
                                        secret: true, sendingAddresses: [other])
        let none = try await center.identities(accountId: other)
        XCTAssertEqual(none, [:])

        // Imported as an earlier build did (no binding), then backfilled;
        // never over a fictional mailbox, and idempotent.
        let earlier = try await backup(fresh)
        _ = try await center.importKeys(PGPKeyBackup.contents(.secretKey, of: earlier), accountId: fresh,
                                        secret: true)
        let unbound = await center.signingKey(accountId: fresh, address: fresh)
        XCTAssertNil(unbound)
        await center.bindImportedKeys(accountId: fresh, sendingAddresses: [fresh],
                                      environment: ["DREAMAIL_UI_TEST": "1"])
        let stillUnbound = await center.signingKey(accountId: fresh, address: fresh)
        XCTAssertNil(stillUnbound)
        let revision = center.keysRevision
        await center.bindImportedKeys(accountId: fresh, sendingAddresses: [fresh], environment: [:])
        let backfilled = await center.signingKey(accountId: fresh, address: fresh)
        XCTAssertEqual(backfilled, earlier.summary.key)
        XCTAssertEqual(center.keysRevision, revision + 1)
        await center.bindImportedKeys(accountId: fresh, sendingAddresses: [fresh], environment: [:])
        XCTAssertEqual(center.keysRevision, revision + 1, "nothing left to bind")
    }

    /// "Export public key…" of "Your key": the file is the certificate as
    /// stored at generation (user IDs and self-signatures included), one
    /// armored public block with no secret key packet. "Import public
    /// key…" takes it into another account as a correspondent's key; that
    /// account encrypts to it and the first account reads the message.
    @MainActor
    func testTheExportedPublicKeyImportsIntoAnotherAccountAndTakesMail() async throws {
        let q = try DatabaseQueue()
        try AppDatabase.migrator.migrate(q)
        let other = "b@x.com"
        try await q.write { db in
            for id in [self.account, other] {
                try Account(id: id, displayName: id, historyId: nil, lastSyncAt: nil, senderName: "").insert(db)
            }
        }
        let secrets = MemorySecretKeys()
        let center = PGPCenter(database: q, enabled: true, secrets: secrets,
                               makeEngine: { RPGPEngine(bindings: LinkedRPGPBindings(), store: $0) },
                               forgetSendPermission: { _ in })
        func kept(_ name: String, _ address: String, in accountId: String,
                  passphrase: Data) async throws -> PGPGeneratedKey {
            let key = try await center.generateKey(accountId: accountId, name: name, address: address,
                                                   passphrase: passphrase)
            try await DatabasePGPKeyStore(accountId: accountId, database: q, secrets: secrets,
                                          passphrases: PGPPassphrases())
                .addGeneratedKey(key, address: address)
            return key
        }
        let alice = try await kept("Alice Example", "alice@example.org", in: account, passphrase: alicePassphrase)
        let bob = try await kept("Bob", "bob@example.org", in: other, passphrase: bobPassphrase)

        let exported = try await center.exportPublicKey(alice.summary.key, accountId: account)
        XCTAssertEqual(exported, alice.publicKey, "the certificate as stored")
        XCTAssertTrue(String(decoding: exported, as: UTF8.self).hasPrefix("-----BEGIN PGP PUBLIC KEY BLOCK-----"))
        let tags = try Self.packetTags(gnupg.dearmor(exported))
        XCTAssertFalse(tags.contains(5) || tags.contains(7), "no secret key or secret subkey packet: \(tags)")
        XCTAssertEqual(tags.first, 6, "a public key")
        XCTAssertTrue(tags.contains(13) && tags.contains(2), "user ID and its self-signature: \(tags)")
        let read = try await center.inspect(exported, accountId: other)
        XCTAssertEqual(read.map(\.key), [alice.summary.key])
        XCTAssertEqual(read.map(\.userIDs), [alice.summary.userIDs])
        XCTAssertEqual(read.map(\.hasSecretKey), [false])

        // Into the other account: a correspondent's key, not "Your key".
        let imported = try await center.importKeys(exported, accountId: other, secret: false)
        XCTAssertEqual(imported.map(\.key), [alice.summary.key])
        let listed = try await center.keys(accountId: other)
        let row = try XCTUnwrap(listed.first { $0.key == alice.summary.key })
        XCTAssertFalse(row.hasSecretKey)
        XCTAssertEqual(row.userIDs, alice.summary.userIDs)
        XCTAssertEqual(row.validity, .valid)

        // That account encrypts to it; the key's own account reads it.
        let request = PGPEncryptionRequest(sender: bob.summary.key, recipients: [alice.summary.key])
        let body = Data("Content-Type: text/plain\r\n\r\nExported\r\n".utf8)
        let message = try await center.engine(accountId: other).encrypt(body, request)
        XCTAssertTrue(message.plan.recipients.map(\.key).contains(alice.summary.key))
        center.unlock(accountId: account, passphrase: String(decoding: alicePassphrase, as: UTF8.self))
        let opened = try await center.engine(accountId: account).decrypt(message.armored)
        XCTAssertEqual(opened.plaintext, body)
    }

    /// The tag of each OpenPGP packet in `binary` (RFC 9580 §4.2, both
    /// header formats); throws on anything it cannot walk to the end.
    private static func packetTags(_ binary: Data) throws -> [UInt8] {
        let bytes = [UInt8](binary)
        struct Malformed: Error {}
        func byte(_ i: Int) throws -> Int {
            guard i < bytes.count else { throw Malformed() }
            return Int(bytes[i])
        }
        func number(_ i: Int, _ count: Int) throws -> Int {
            try (0..<count).reduce(0) { try $0 << 8 | byte(i + $1) }
        }
        var tags: [UInt8] = [], i = 0
        while i < bytes.count {
            let header = try byte(i)
            guard header & 0x80 != 0 else { throw Malformed() }
            let length: Int
            if header & 0x40 != 0 {
                tags.append(UInt8(header & 0x3F))
                let first = try byte(i + 1)
                switch first {
                case ..<192: length = first; i += 2
                case ..<224:
                    let second = try byte(i + 2)
                    length = (first - 192) << 8 + second + 192; i += 3
                case 255: length = try number(i + 2, 4); i += 6
                default: throw Malformed() // partial lengths: not in a key
                }
            } else {
                tags.append(UInt8((header >> 2) & 0x0F))
                switch header & 0x03 {
                case 0: length = try byte(i + 1); i += 2
                case 1: length = try number(i + 1, 2); i += 3
                case 2: length = try number(i + 1, 4); i += 5
                default: throw Malformed()
                }
            }
            i += length
        }
        guard i == bytes.count else { throw Malformed() }
        return tags
    }

    func testTheLibraryRefusesJunk() async throws {
        let (engine, _, _, q) = try makeEngine()
        await assertThrows(.malformed) { _ = try await engine.importKeys(Data("not a key".utf8)) }
        await assertThrows(.malformed) { _ = try await engine.importSecretKeys(Data("not a key".utf8)) }
        let none = try await q.read { try PGPKeyRecord.fetchCount($0) }
        XCTAssertEqual(none, 0)
        let bindings = LinkedRPGPBindings()
        let reply = bindings.inspectKeys(Data(), 1_800_000_000)
        XCTAssertEqual(try? RPGPReply.decode(reply.json), nil, "an empty input is not a key")
        // A refused clock is an error, never read as 1970.
        XCTAssertThrowsError(try RPGPReply.decode(bindings.importPublic(Data("x".utf8), 0).json))
    }
}
#endif

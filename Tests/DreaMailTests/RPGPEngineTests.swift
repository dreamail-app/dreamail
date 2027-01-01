import XCTest

/// `RPGPEngine` against canned library answers: the JSON contract of
/// the dreamail-openpgp library and how it maps onto the engine types (step 4B).
/// The library itself is tested by its own Rust tests.
final class RPGPEngineTests: XCTestCase {

    private final class Canned: RPGPBindings, @unchecked Sendable {
        var reply = RPGPRawReply(json: Data(), data: Data())
        /// Per call, when one needs its own answer.
        var replies: [String: RPGPRawReply] = [:]
        private(set) var calls: [String] = []
        private(set) var lastPassphrase: Data?
        private(set) var lastNow: Int64?

        private func answer(_ name: String, _ now: Int64) -> RPGPRawReply {
            calls.append(name)
            lastNow = now
            return replies[name] ?? reply
        }
        func verifyDetached(_ data: Data, _ signature: Data, _ certs: Data, _ now: Int64) -> RPGPRawReply {
            answer("verifyDetached", now)
        }
        func verifyCleartext(_ message: Data, _ certs: Data, _ now: Int64) -> RPGPRawReply {
            answer("verifyCleartext", now)
        }
        func decrypt(_ message: Data, _ secretKeys: Data, _ passphrase: Data, _ certs: Data,
                     _ now: Int64) -> RPGPRawReply {
            lastPassphrase = passphrase
            return answer("decrypt", now)
        }
        func inspectKeys(_ data: Data, _ now: Int64) -> RPGPRawReply {
            let common = answer("inspectKeys", now)
            return inspected[data] ?? common
        }
        /// Answers of `inspectKeys` by input, before the common one.
        var inspected: [Data: RPGPRawReply] = [:]
        func importPublic(_ data: Data, _ now: Int64) -> RPGPRawReply {
            answer("importPublic", now)
        }
        func importSecret(_ data: Data, _ now: Int64) -> RPGPRawReply {
            answer("importSecret", now)
        }
        func mergeCertificates(_ stored: Data, _ update: Data, _ now: Int64) -> RPGPRawReply {
            last = ["stored": stored, "update": update]
            return answer("mergeCertificates", now)
        }

        // Outbound: the arguments of the last call, by name.
        var material = RPGPKeyMaterial(json: Data(), publicKey: Data(), secretKey: Data(), revocation: Data())
        private(set) var last: [String: Data] = [:]
        func capabilities() -> RPGPRawReply {
            answer("capabilities", 0)
        }
        func generateKey(_ options: Data, _ passphrase: Data, _ now: Int64) -> RPGPKeyMaterial {
            last = ["options": options, "passphrase": passphrase]
            _ = answer("generateKey", now)
            return material
        }
        func signDetached(_ data: Data, _ certs: Data, _ secretKey: Data, _ passphrase: Data,
                          _ options: Data, _ now: Int64) -> RPGPRawReply {
            last = ["data": data, "certs": certs, "secret": secretKey, "passphrase": passphrase,
                    "options": options]
            return answer("signDetached", now)
        }
        func planEncryption(_ certs: Data, _ options: Data, _ now: Int64) -> RPGPRawReply {
            last = ["certs": certs, "options": options]
            return answer("planEncryption", now)
        }
        func encrypt(_ data: Data, _ certs: Data, _ options: Data, _ now: Int64) -> RPGPRawReply {
            last = ["data": data, "certs": certs, "options": options]
            return answer("encrypt", now)
        }
        func signEncrypt(_ data: Data, _ certs: Data, _ options: Data, _ secretKey: Data,
                         _ passphrase: Data, _ signingOptions: Data, _ now: Int64) -> RPGPRawReply {
            last = ["data": data, "certs": certs, "options": options, "secret": secretKey,
                    "passphrase": passphrase, "signingOptions": signingOptions]
            return answer("signEncrypt", now)
        }
        func reprotectSecret(_ secretKey: Data, _ oldPassphrase: Data, _ newPassphrase: Data,
                             _ now: Int64) -> RPGPRawReply {
            last = ["secret": secretKey, "old": oldPassphrase, "new": newPassphrase]
            return answer("reprotectSecret", now)
        }
    }

    private final class MemoryStore: PGPKeyStore, @unchecked Sendable {
        var certs = Data(RPGPEngineTests.block("certs").utf8)
        var secrets = Data(RPGPEngineTests.block("sk").utf8)
        var stored: [PGPKeyReference: Data] = [:]
        var secretByKey: [PGPKeyReference: Data] = [:]
        /// Every read throws, as a locked Keychain does.
        var unreadable = false
        /// The stored keys are remembered as revoked.
        var revoked = false
        private(set) var addedCertificates: [[PGPArmoredKey]] = []
        private(set) var addedSecretKeys: [[PGPArmoredKey]] = []
        private(set) var removed: [PGPKeyReference] = []
        func certificates() async throws -> [PGPArmoredKey] { listed(certs) }
        func secretKeys() async throws -> [PGPArmoredKey] { listed(secrets) }
        private func listed(_ data: Data) -> [PGPArmoredKey] {
            data.isEmpty ? [] : [PGPArmoredKey(key: PGPKeyReference(fingerprint: "AAAA0000"), armored: data, revoked: revoked)]
        }
        func secretKey(_ key: PGPKeyReference) async throws -> Data? {
            if unreadable { throw CocoaError(.fileReadNoPermission) }
            return secretByKey[key]
        }
        func certificate(_ key: PGPKeyReference) async throws -> PGPArmoredKey? {
            if unreadable { throw CocoaError(.fileReadNoPermission) }
            return stored[key].map { PGPArmoredKey(key: key, armored: $0, revoked: revoked) }
        }
        func passphrase() async throws -> Data { Data("pw".utf8) }
        func addCertificates(_ keys: [PGPArmoredKey]) async throws { addedCertificates.append(keys) }
        func addSecretKeys(_ keys: [PGPArmoredKey]) async throws { addedSecretKeys.append(keys) }
        func remove(_ key: PGPKeyReference) async throws { removed.append(key) }
    }

    private let aliceJSON = """
        {"fingerprint":"AAAA0000","user_ids":["Alice <alice@example.org>"],"has_secret":false,
         "created":1700000000,"expires":null,"validity":"valid"}
        """

    /// Armor framing around a marker, not key material: the engine only
    /// splits the library's answer at these lines.
    fileprivate static func block(_ marker: String) -> String {
        "-----BEGIN PGP PUBLIC KEY BLOCK-----\n\n\(Data(marker.utf8).base64EncodedString())\n"
            + "-----END PGP PUBLIC KEY BLOCK-----\n"
    }
    private let reserialized = Data(block("reserialized").utf8)

    private func engine(_ json: String, data: Data = Data(), secrets: Data = Data(RPGPEngineTests.block("sk").utf8),
                        store: MemoryStore = MemoryStore()) -> (RPGPEngine, Canned) {
        let canned = Canned()
        canned.reply = RPGPRawReply(json: Data(json.utf8), data: data)
        store.secrets = secrets
        return (RPGPEngine(bindings: canned, store: store,
                           now: { Date(timeIntervalSince1970: 1_800_000_000) }), canned)
    }

    func testSignatureStatusesMap() async throws {
        let (engine, canned) = engine("""
            {"ok":true,"signatures":[
              {"status":"good","signer":\(aliceJSON)},
              {"status":"bad"},
              {"status":"unknown_key","key_id":"1234ABCD"},
              {"status":"key_not_valid","signer":\(aliceJSON)},
              {"status":"key_unusable","key_id":"BBBB0000"},
              {"status":"key_unusable","signer":\(aliceJSON)},
              {"status":"unsupported"},
              {"status":"something_new"},
              {"status":"something_new","signer":\(aliceJSON)}]}
            """)
        let results = try await engine.verifyDetached(signedData: Data("x".utf8), signature: Data("s".utf8))
        let alice = PGPKeySummary(key: PGPKeyReference(fingerprint: "AAAA0000"),
                                  userIDs: ["Alice <alice@example.org>"], hasSecretKey: false,
                                  created: Date(timeIntervalSince1970: 1_700_000_000), expires: nil,
                                  validity: .valid)
        XCTAssertEqual(results, [.good(signer: alice), .bad, .unknownKey(keyID: "1234ABCD"),
                                 .keyNotValid(signer: alice), .keyUnusable(keyID: "BBBB0000"),
                                 .keyUnusable(keyID: ""), .unsupported, .unsupported, .unsupported])
        XCTAssertEqual(canned.calls, ["verifyDetached"])
        XCTAssertEqual(canned.lastNow, 1_800_000_000)
    }

    func testAGoodSignatureWithoutASignerIsMalformed() async {
        let (engine, _) = engine(#"{"ok":true,"signatures":[{"status":"good"}]}"#)
        await assertThrows(.malformed) {
            _ = try await engine.verifyDetached(signedData: Data(), signature: Data())
        }
    }

    func testErrorsMap() async {
        for (code, error) in [("no_secret_key", PGPEngineError.noSecretKey),
                              ("passphrase_required", .passphraseRequired),
                              ("not_integrity_protected", .notIntegrityProtected),
                              ("policy_violation", .weakKeyProtection),
                              ("too_large", .tooLarge),
                              ("unsupported", .unsupported), ("malformed", .malformed),
                              ("internal", .malformed), ("unheard_of", .malformed)] {
            let (engine, _) = engine(#"{"ok":false,"error":"\#(code)"}"#)
            await assertThrows(error) { _ = try await engine.decrypt(Data("m".utf8)) }
        }
        for junk in ["", "not json", "{}", #"{"ok":"yes"}"#] {
            let (engine, _) = engine(junk)
            await assertThrows(.malformed) { _ = try await engine.importKeys(Data()) }
        }
    }

    func testDecryptReturnsPlaintextAndInnerSignatures() async throws {
        let (engine, canned) = engine(#"""
            {"ok":true,"integrity_protected":true,"signatures":[{"status":"bad"}]}
            """#, data: Data("plain".utf8))
        let result = try await engine.decrypt(Data("m".utf8))
        XCTAssertEqual(result, PGPDecryptionResult(plaintext: Data("plain".utf8), signatures: [.bad]))
        XCTAssertEqual(canned.lastPassphrase, Data("pw".utf8))
    }

    /// Engine contract: no plaintext without a verified integrity check.
    /// An answer that does not say so explicitly is discarded.
    func testPlaintextWithoutIntegrityProtectionNeverLeaves() async {
        for json in [#"{"ok":true,"signatures":[]}"#,
                     #"{"ok":true,"integrity_protected":false,"signatures":[]}"#] {
            let (engine, _) = engine(json, data: Data("tampered plaintext".utf8))
            await assertThrows(.notIntegrityProtected) { _ = try await engine.decrypt(Data("m".utf8)) }
        }
    }

    func testDecryptWithoutSecretKeysDoesNotCallTheLibrary() async {
        let (engine, canned) = engine(#"{"ok":true}"#, secrets: Data())
        await assertThrows(.noSecretKey) { _ = try await engine.decrypt(Data("m".utf8)) }
        XCTAssertEqual(canned.calls, [])
    }

    func testOutboundVerdictsPerSubkeyAreRead() async throws {
        let (engine, _) = self.engine(#"""
            {"ok":true,"keys":[
              {"fingerprint":"AAAA","user_ids":[],"has_secret":true,"created":0,"expires":null,"validity":"valid",
               "subkeys":[{"fingerprint":"A1","can_sign_outbound":true,"can_encrypt_outbound":false},
                          {"fingerprint":"A2","can_sign_outbound":false,"can_encrypt_outbound":true}]},
              {"fingerprint":"BBBB","user_ids":[],"has_secret":false,"created":0,"expires":null,"validity":"valid",
               "subkeys":[{"fingerprint":"B1","can_sign_outbound":false,"can_encrypt_outbound":false}]},
              {"fingerprint":"CCCC","user_ids":[],"has_secret":false,"created":0,"expires":null,"validity":"valid"},
              {"fingerprint":"DDDD","user_ids":[],"has_secret":false,"created":0,"expires":null,"validity":"valid",
               "subkeys":[]}]}
            """#, data: Data())
        let keys = try await engine.inspectKeys(Data("k".utf8))
        XCTAssertEqual(keys.map(\.canSignOutbound), [true, false, false, false])
        XCTAssertEqual(keys.map(\.canEncryptOutbound), [true, false, false, false])
    }

    /// The primary key's own verdict (a newer library; GnuPG's default keys
    /// sign with it) counts as signing; a key rated `needs_reprotection` on
    /// the primary or a subkey is marked. An older library says neither.
    func testPrimaryVerdictAndReprotectionAreRead() async throws {
        let (engine, _) = self.engine(#"""
            {"ok":true,"keys":[
              {"fingerprint":"AAAA","user_ids":[],"has_secret":true,"created":0,"expires":null,"validity":"valid",
               "can_sign_outbound":true,"signing_usability":"needs_reprotection",
               "subkeys":[{"fingerprint":"A1","can_sign_outbound":false,"can_encrypt_outbound":false,
                           "signing_usability":"not_eligible"}]},
              {"fingerprint":"BBBB","user_ids":[],"has_secret":true,"created":0,"expires":null,"validity":"valid",
               "subkeys":[{"fingerprint":"B1","can_sign_outbound":true,"can_encrypt_outbound":true,
                           "signing_usability":"needs_reprotection"}]},
              {"fingerprint":"CCCC","user_ids":[],"has_secret":true,"created":0,"expires":null,"validity":"valid",
               "can_sign_outbound":false,"signing_usability":"not_eligible",
               "subkeys":[{"fingerprint":"C1","can_sign_outbound":true,"can_encrypt_outbound":true,
                           "signing_usability":"usable"}]},
              {"fingerprint":"DDDD","user_ids":[],"has_secret":true,"created":0,"expires":null,"validity":"valid",
               "subkeys":[{"fingerprint":"D1","can_sign_outbound":false,"can_encrypt_outbound":false}]}]}
            """#, data: Data())
        let keys = try await engine.inspectKeys(Data("k".utf8))
        XCTAssertEqual(keys.map(\.canSignOutbound), [true, true, true, false])
        XCTAssertEqual(keys.map(\.needsReprotection), [true, true, false, false])
    }

    /// Re-protection hands the library the key and the one passphrase as
    /// both old and new, and returns only a secret key armor; a refusal is
    /// its outbound error.
    func testReprotectionPassesThePassphraseAndChecksTheArmor() async throws {
        let armor = Data(("-----BEGIN PGP " + "PRIVATE KEY BLOCK-----\nx\n").utf8)
        let (engine, canned) = self.engine(#"{"ok":true,"keys":[],"policy_version":1}"#, data: armor)
        let copy = try await engine.reprotectSecretKey(Data("key".utf8), passphrase: Data("pw".utf8))
        XCTAssertEqual(copy, armor)
        XCTAssertEqual(canned.calls, ["reprotectSecret"])
        XCTAssertEqual(canned.last, ["secret": Data("key".utf8), "old": Data("pw".utf8), "new": Data("pw".utf8)])

        let (notArmor, _) = self.engine(#"{"ok":true,"keys":[]}"#, data: Data("plain".utf8))
        await assertOutbound(.malformed) {
            _ = try await notArmor.reprotectSecretKey(Data("key".utf8), passphrase: Data("pw".utf8))
        }
        let (wrong, _) = self.engine(#"{"ok":false,"error":"bad_passphrase"}"#, data: armor)
        await assertOutbound(.badPassphrase) {
            _ = try await wrong.reprotectSecretKey(Data("key".utf8), passphrase: Data("no".utf8))
        }
    }

    /// Algorithms and version as the library states them: the primary
    /// key's first, then those of the subkeys the outbound policy would
    /// use; nothing where it says nothing. A
    /// key read from the secret store keeps them, and the outbound
    /// verdicts, when it is marked secret.
    func testAlgorithmsAndVersionAreRead() async throws {
        let (engine, _) = self.engine(#"""
            {"ok":true,"keys":[
              {"fingerprint":"AAAA0000","user_ids":[],"has_secret":false,"created":0,"expires":null,"validity":"valid",
               "algorithm":"Ed25519","version":6,
               "subkeys":[{"fingerprint":"A1","algorithm":"X25519","version":6,
                           "can_sign_outbound":true,"can_encrypt_outbound":true}]},
              {"fingerprint":"BBBB","user_ids":[],"has_secret":false,"created":0,"expires":null,"validity":"valid"},
              {"fingerprint":"CCCC","user_ids":[],"has_secret":false,"created":0,"expires":null,"validity":"valid",
               "algorithm":"RSA","version":4,
               "subkeys":[{"fingerprint":"C1","algorithm":"RSA","version":4,
                           "can_sign_outbound":false,"can_encrypt_outbound":false},
                          {"fingerprint":"C2","algorithm":"X25519","version":4,
                           "can_sign_outbound":false,"can_encrypt_outbound":false}]}]}
            """#, data: Data())
        let keys = try await engine.inspectKeys(Data("k".utf8))
        XCTAssertEqual(keys.map(\.algorithms), [["Ed25519", "X25519"], [], ["RSA"]],
                       "a subkey the policy would not use (unbound, revoked, expired, legacy) is not named")
        XCTAssertEqual(keys.map(\.version), [6, nil, 4])
        XCTAssertEqual(keys.last.flatMap { PGPKeyAlgorithms.text(for: $0) }, "RSA · v4")

        let listed = try await engine.keys()
        XCTAssertEqual(listed.first?.hasSecretKey, true, "listed from the secret store")
        XCTAssertEqual(listed.first?.algorithms, ["Ed25519", "X25519"])
        XCTAssertEqual(listed.first?.version, 6)
        XCTAssertEqual(listed.first?.canSignOutbound, true, "the library's verdicts are kept too")
        XCTAssertEqual(listed.first?.canEncryptOutbound, true)
    }

    func testCleartextAndKeys() async throws {
        let (engine, _) = engine(#"{"ok":true,"signatures":[{"status":"bad"}]}"#,
                                 data: Data("signed\r\n".utf8))
        let cleartext = try await engine.verifyCleartext(Data("m".utf8))
        XCTAssertEqual(cleartext, PGPCleartextResult(signedText: Data("signed\r\n".utf8),
                                                     signatures: [.bad]))

        let (keys, _) = self.engine(#"""
            {"ok":true,"keys":[{"fingerprint":"bbbb 1111","user_ids":[],"has_secret":true,
              "created":0,"expires":1900000000,"validity":"revoked"},
              {"fingerprint":"cccc","user_ids":[],"has_secret":false,"created":0,"expires":null,
               "validity":"something_new"}]}
            """#, data: Data((Self.block("one") + Self.block("two")).utf8))
        let imported = try await keys.importKeys(Data("k".utf8))
        XCTAssertEqual(imported.map(\.key.fingerprint), ["BBBB1111", "CCCC"])
        XCTAssertEqual(imported.first?.hasSecretKey, true)
        XCTAssertEqual(imported.map(\.validity), [.revoked, .unsupported], "an unknown state is not trusted")
        XCTAssertEqual(imported.first?.expires, Date(timeIntervalSince1970: 1_900_000_000))
    }

    func testImportListAndDelete() async throws {
        let store = MemoryStore()
        let (engine, canned) = engine(#"""
            {"ok":true,"keys":[\#(aliceJSON)]}
            """#, data: reserialized, store: store)
        let imported = try await engine.importKeys(Data("what the user pasted".utf8))
        XCTAssertEqual(imported.map(\.key.fingerprint), ["AAAA0000"])
        XCTAssertEqual(store.addedCertificates,
                       [[PGPArmoredKey(key: PGPKeyReference(fingerprint: "AAAA0000"), armored: reserialized)]],
                       "only what the library checked and re-serialized is stored")
        XCTAssertEqual(store.addedSecretKeys, [], "public import never stores secret keys")

        // The same key in both stores is listed once, with its secret half.
        let listed = try await engine.keys()
        XCTAssertEqual(listed.map(\.key.fingerprint), ["AAAA0000"])
        XCTAssertEqual(listed.first?.hasSecretKey, true)
        XCTAssertEqual(canned.calls, ["importPublic", "inspectKeys", "inspectKeys"])
        try await engine.deleteKey(PGPKeyReference(fingerprint: "aaaa 0000"))
        XCTAssertEqual(store.removed, [PGPKeyReference(fingerprint: "AAAA0000")])

        store.certs = Data()
        store.secrets = Data()
        let none = try await engine.keys()
        XCTAssertEqual(none, [])
        XCTAssertEqual(canned.calls.count, 3, "an empty store is not sent to the library")
    }

    func testAKeyThatDoesNotParseIsNotStored() async {
        let store = MemoryStore()
        let (engine, _) = engine(#"{"ok":false,"error":"malformed"}"#, store: store)
        await assertThrows(.malformed) { _ = try await engine.importKeys(Data("junk".utf8)) }
        XCTAssertEqual(store.addedCertificates, [])
    }

    func testSecretImportIsSeparateAndStoresBothHalves() async throws {
        let store = MemoryStore()
        let (engine, canned) = engine(#"""
            {"ok":true,"keys":[\#(aliceJSON)]}
            """#, data: reserialized, store: store)
        _ = try await engine.importSecretKeys(Data("secret".utf8))
        XCTAssertEqual(canned.calls, ["importSecret", "importPublic"])
        let alice = [PGPArmoredKey(key: PGPKeyReference(fingerprint: "AAAA0000"), armored: reserialized)]
        XCTAssertEqual(store.addedSecretKeys, [alice])
        XCTAssertEqual(store.addedCertificates, [alice])

        let (none, _) = self.engine(#"{"ok":false,"error":"no_secret_key"}"#, store: store)
        await assertThrows(.noSecretKey) { _ = try await none.importSecretKeys(Data("public only".utf8)) }
    }

    /// The library writes one block per key; any other count cannot say
    /// which block is which key, so nothing is stored.
    func testABlockCountThatDoesNotMatchTheKeysStoresNothing() async {
        let store = MemoryStore()
        for data in [Data(), Data("no armor".utf8), Data((Self.block("a") + Self.block("b")).utf8)] {
            let (engine, _) = engine(#"{"ok":true,"keys":[\#(aliceJSON)]}"#, data: data, store: store)
            await assertThrows(.malformed) { _ = try await engine.importKeys(Data("k".utf8)) }
            await assertThrows(.malformed) { _ = try await engine.importSecretKeys(Data("k".utf8)) }
        }
        XCTAssertEqual(store.addedCertificates, [])
        XCTAssertEqual(store.addedSecretKeys, [])
    }

    /// Input above the library's limit is refused before it is copied
    /// across or a store is read.
    func testInputAboveTheLimitNeverReachesTheLibrary() async {
        let (engine, canned) = engine(#"{"ok":true,"signatures":[]}"#)
        let big = Data(count: RPGPEngine.maxInputBytes + 1)
        await assertThrows(.tooLarge) { _ = try await engine.decrypt(big) }
        await assertThrows(.tooLarge) { _ = try await engine.verifyCleartext(big) }
        await assertThrows(.tooLarge) { _ = try await engine.verifyDetached(signedData: big, signature: Data()) }
        await assertThrows(.tooLarge) { _ = try await engine.importKeys(big) }
        XCTAssertEqual(canned.calls, [])
    }

    func testArmorBlocksSplitAtTheirFramingLines() {
        let text = "junk\r\n" + Self.block("a").replacingOccurrences(of: "\n", with: "\r\n")
            + "between\n" + Self.block("b") + "-----BEGIN PGP PUBLIC KEY BLOCK-----\nunterminated\n"
        XCTAssertEqual(PGPArmorBlocks.split(Data(text.utf8)),
                       [Data(Self.block("a").utf8), Data(Self.block("b").utf8)])
    }

    /// A cancelled task does not call the library.
    func testACancelledCallDoesNotReachTheLibrary() async {
        let (engine, canned) = engine(#"{"ok":true,"signatures":[]}"#)
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await engine.verifyCleartext(Data("m".utf8))
        }
        do {
            _ = try await task.value
            XCTFail("expected cancellation")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
        XCTAssertEqual(canned.calls, [])
    }

    /// R2: an older copy without the revocation signature must not make a
    /// stored revoked key valid again.
    func testAStoredRevocationIsNotUndoneByReimport() async throws {
        let store = MemoryStore()
        let alice = PGPKeyReference(fingerprint: "AAAA0000")
        store.stored[alice] = Data("stored revoked cert".utf8)
        let (engine, canned) = engine(#"{"ok":true,"keys":[\#(aliceJSON)]}"#, data: reserialized, store: store)
        canned.replies["inspectKeys"] = RPGPRawReply(json: Data(#"""
            {"ok":true,"keys":[{"fingerprint":"AAAA0000","user_ids":["Alice <alice@example.org>"],
              "has_secret":false,"created":1700000000,"expires":null,"validity":"revoked"}]}
            """#.utf8), data: Data())
        let imported = try await engine.importKeys(Data("older copy".utf8))
        XCTAssertEqual(imported.map(\.validity), [.revoked], "the import reports the stored, revoked key")
        XCTAssertEqual(store.addedCertificates, [[]], "the stored certificate is not replaced")

        // A stored valid key takes what the file says.
        canned.replies["inspectKeys"] = nil
        let replaced = try await engine.importKeys(Data("newer copy".utf8))
        XCTAssertEqual(replaced.map(\.validity), [.valid])
        XCTAssertEqual(store.addedCertificates.last?.map(\.key), [alice])
    }

    /// DEC-338: a key remembered as revoked stays so when the library calls
    /// it valid.
    func testARememberedRevocationPrevailsOverTheLibrary() async throws {
        let store = MemoryStore()
        store.revoked = true
        store.stored[alice] = Data(Self.block("stored cert").utf8)
        let (engine, canned) = engine(#"{"ok":true,"keys":[\#(aliceJSON)]}"#, data: reserialized, store: store)
        let listed = try await engine.keys()
        XCTAssertEqual(listed.map(\.validity), [.revoked])
        let imported = try await engine.importKeys(Data("same copy".utf8))
        XCTAssertEqual(imported.map(\.validity), [.revoked])
        XCTAssertEqual(store.addedCertificates, [[]], "the stored certificate is not replaced")

        for status in ["good", "key_not_valid"] {
            canned.reply = RPGPRawReply(json: Data(#"{"ok":true,"signatures":[{"status":"\#(status)","signer":\#(aliceJSON)}]}"#.utf8),
                                        data: Data())
            let results = try await engine.verifyDetached(signedData: Data("x".utf8), signature: Data("s".utf8))
            guard case .keyNotValid(let signer)? = results.first else { return XCTFail("\(status): \(results)") }
            XCTAssertEqual(signer.validity, .revoked, status)
        }

        let calls = canned.calls
        do {
            _ = try await engine.planEncryption(PGPEncryptionRequest(sender: alice, recipients: []))
            XCTFail("a revoked key takes no mail")
        } catch {
            XCTAssertEqual(error as? PGPOutboundError, .keyRevoked)
        }
        XCTAssertEqual(canned.calls, calls, "the library is not asked")
    }

    /// A stored key as packets: Alice's user ID, and a revocation of the key.
    private static func packets(revocation: Bool) -> Data {
        let bytes = Data([0xCD, 25]) + Data("Alice <alice@example.org>".utf8)
            + (revocation ? Data([0xC2, 4, 4, 0x20, 1, 8]) : Data())
        return Data(("-----BEGIN PGP PUBLIC KEY BLOCK-----\n\n\(bytes.base64EncodedString())\n"
            + "-----END PGP PUBLIC KEY BLOCK-----\n").utf8)
    }

    /// The library gives a broken key no user IDs: those in its packets keep
    /// it in sight, so no other key is chosen for its address, but they do
    /// not vouch for a copy that is imported.
    func testABrokenKeyStillNamesItsOwner() async throws {
        let other = PGPKeySummary(key: PGPKeyReference(fingerprint: "BBBB1111"), userIDs: ["<alice@example.org>"],
                                  hasSecretKey: false, created: nil, expires: nil, validity: .valid)
        for (revocation, validity) in [(false, PGPKeyValidity.broken), (true, .maybeRevoked)] {
            let store = MemoryStore()
            store.certs = Self.packets(revocation: revocation)
            store.stored[alice] = store.certs
            let (engine, canned) = engine(#"{"ok":true,"keys":[\#(aliceJSON)]}"#, data: reserialized,
                                          secrets: Data(), store: store)
            canned.replies["inspectKeys"] = RPGPRawReply(json: Data(#"""
                {"ok":true,"keys":[{"fingerprint":"AAAA0000","user_ids":[],"has_secret":false,
                  "created":1700000000,"expires":null,"validity":"broken"}]}
                """#.utf8), data: Data())
            let listed = try await engine.keys()
            XCTAssertEqual(listed.map(\.validity), [validity])
            XCTAssertEqual(PGPComposeEncryption.candidate(for: "alice@example.org", in: listed + [other]), .severalKeys)
            XCTAssertEqual(PGPDisplay.addressesClaimedElsewhere([other], stored: listed), [other.key: ["alice@example.org"]])

            do {
                _ = try await engine.importSecretKeys(Data("k".utf8))
                XCTFail("stored")
            } catch {
                XCTAssertEqual(error as? PGPStoredKeyUnreadable,
                               PGPStoredKeyUnreadable(validity: revocation ? .maybeRevoked : .unsupported))
            }
            canned.reply = RPGPRawReply(
                json: Data(#"{"ok":true,"keys":[\#(aliceJSON)]}"#.replacingOccurrences(of: #""valid""#, with: #""revoked""#).utf8),
                data: reserialized)
            _ = try await engine.importKeys(Data("k".utf8))
            XCTAssertEqual(store.addedCertificates.last?.map(\.addsUserIDs), [true])
        }
    }

    /// Signing and encrypting go by the certificate, and so does the list: a
    /// revocation found only in a readable secret half changes neither.
    func testTheListGoesByTheCertificateAsSigningDoes() async throws {
        let store = MemoryStore()
        let (engine, _) = engine(#"{"ok":true,"keys":[\#(aliceJSON)]}"#, secrets: Self.packets(revocation: true), store: store)
        let valid = try await engine.keys()
        XCTAssertEqual(valid.map(\.validity), [.valid])
        store.certs = Self.packets(revocation: true)
        store.secrets = Data(Self.block("sk").utf8)
        let revoked = try await engine.keys()
        XCTAssertEqual(revoked.map(\.validity), [.maybeRevoked])
        XCTAssertEqual(revoked.map(\.hasSecretKey), [true])
    }

    /// Each half read on its own: which one's word the list takes.
    func testTheListTakesEachFactFromTheRightHalf() async throws {
        func key(_ validity: String, expires: String = "null", signs: Bool, _ usability: String,
                 names: String = #""Alice <alice@example.org>""#) -> String {
            #"""
            {"fingerprint":"AAAA0000","user_ids":[\#(names)],"has_secret":false,"created":1700000000,
             "expires":\#(expires),"validity":"\#(validity)","algorithm":"Ed25519","signing_usability":"\#(usability)",
             "can_sign_outbound":\#(signs),"subkeys":[{"fingerprint":"A1","algorithm":"X25519",
              "can_sign_outbound":false,"can_encrypt_outbound":\#(signs)}]}
            """#
        }
        func listed(secret: String?, certificate: String?) async throws -> PGPKeySummary {
            let store = MemoryStore()
            let (engine, canned) = engine("{}", store: store)
            func reply(_ key: String?) -> RPGPRawReply {
                RPGPRawReply(json: Data((key.map { #"{"ok":true,"keys":[\#($0)]}"# } ?? #"{"ok":false,"error":"malformed"}"#).utf8),
                             data: Data())
            }
            canned.inspected = [store.secrets: reply(secret), store.certs: reply(certificate)]
            let keys = try await engine.keys()
            XCTAssertEqual(keys.count, 1)
            return try XCTUnwrap(keys.first)
        }
        let valid = key("valid", expires: "1900000000", signs: true, "no_secret_key")

        // A renewed certificate beside the old secret copy.
        let renewed = try await listed(secret: key("expired", expires: "1750000000", signs: false, "not_eligible"),
                                       certificate: valid)
        XCTAssertTrue(PGPIdentityTable.canSign(renewed))
        XCTAssertTrue(renewed.canEncryptOutbound)
        XCTAssertEqual(renewed.algorithms, ["Ed25519", "X25519"])
        XCTAssertEqual(renewed.expires, Date(timeIntervalSince1970: 1_900_000_000))

        // An address added in the certificate, another revoked there.
        let renamed = try await listed(
            secret: key("valid", signs: true, "usable"),
            certificate: key("valid", signs: true, "no_secret_key", names: #""Alice <alice@example.com>""#))
        XCTAssertEqual(renamed.userIDs, ["Alice <alice@example.com>"])
        XCTAssertTrue(renamed.hasSecretKey)

        // Only the certificate has an expiry, only the secret half says how
        // it is protected.
        let unprotected = try await listed(secret: key("valid", signs: true, "needs_reprotection"), certificate: valid)
        XCTAssertEqual(unprotected.expires, Date(timeIntervalSince1970: 1_900_000_000))
        XCTAssertTrue(unprotected.needsReprotection)

        let brokenSecret = try await listed(secret: key("broken", signs: false, "not_eligible"), certificate: valid)
        XCTAssertEqual(brokenSecret.validity, .broken)
        XCTAssertFalse(PGPIdentityTable.canSign(brokenSecret))

        let unreadable = try await listed(secret: key("valid", signs: true, "usable"), certificate: nil)
        XCTAssertEqual(unreadable.validity, .unsupported)
        XCTAssertEqual(unreadable.userIDs, ["Alice <alice@example.org>"], "the secret half still names the owner")
        for unknown in [brokenSecret, unreadable] { XCTAssertNil(PGPDisplay.expiryText(unknown)) }
        XCTAssertNotNil(PGPDisplay.expiryText(renewed))
    }

    /// An old backup of a revoked key: the import reports it as stored.
    func testASecretImportReportsTheStoredStanding() async throws {
        let store = MemoryStore()
        store.revoked = true
        store.stored[alice] = Data(Self.block("stored cert").utf8)
        let (engine, _) = engine(#"{"ok":true,"keys":[\#(aliceJSON)]}"#, data: reserialized, store: store)
        let imported = try await engine.importSecretKeys(Data("backup".utf8))
        XCTAssertEqual(imported.map(\.validity), [.revoked])
        XCTAssertEqual(store.addedSecretKeys.last?.map(\.key), [alice], "still needed to decrypt")
    }

    /// DEC-268: a copy that adds a user ID is flagged, so the store drops
    /// "Verified by you"; the same user IDs (a renewal) are not.
    func testAReimportWithANewUserIDIsFlagged() async throws {
        let store = MemoryStore()
        let alice = PGPKeyReference(fingerprint: "AAAA0000")
        store.stored[alice] = Data(Self.block("stored cert").utf8)
        let twoIDs = #"{"fingerprint":"AAAA0000","user_ids":["Alice <alice@example.org>","Payroll <payroll@company.example>"],"has_secret":false,"created":1700000000,"expires":null,"validity":"valid"}"#
        let (engine, canned) = engine(#"{"ok":true,"keys":[\#(twoIDs)]}"#, data: reserialized, store: store)
        canned.replies["inspectKeys"] = RPGPRawReply(json: Data(#"{"ok":true,"keys":[\#(aliceJSON)]}"#.utf8),
                                                     data: Data())
        _ = try await engine.importKeys(Data("copy with a new user ID".utf8))
        XCTAssertEqual(store.addedCertificates.last?.map(\.addsUserIDs), [true])

        // The stored copy already has both: nothing new.
        canned.replies["inspectKeys"] = RPGPRawReply(json: Data(#"{"ok":true,"keys":[\#(twoIDs)]}"#.utf8),
                                                     data: Data())
        _ = try await engine.importKeys(Data("same copy".utf8))
        XCTAssertEqual(store.addedCertificates.last?.map(\.addsUserIDs), [false])
    }

    /// The flag for one re-import: `incoming` over a stored copy that reads
    /// as `stored` (nil: the stored copy cannot be read).
    private func addsUserIDs(incoming ids: [String], _ validity: String, stored storedIDs: [String]?) async throws -> Bool? {
        func key(_ ids: [String], _ validity: String) -> String {
            let list = ids.map { "\"\($0)\"" }.joined(separator: ",")
            return #"{"fingerprint":"AAAA0000","user_ids":[\#(list)],"has_secret":false,"created":1700000000,"expires":null,"validity":"\#(validity)"}"#
        }
        let store = MemoryStore()
        // One user ID packet: the packet reader would name Alice.
        let packet = Data([0xCD, 25]) + Data("Alice <alice@example.org>".utf8)
        store.stored[alice] = Data(Self.block("").replacingOccurrences(
            of: "\n\n\n", with: "\n\n\(packet.base64EncodedString())\n").utf8)
        let (engine, canned) = engine(#"{"ok":true,"keys":[\#(key(ids, validity))]}"#, data: reserialized, store: store)
        let storedJSON = storedIDs.map { #"{"ok":true,"keys":[\#(key($0, "valid"))]}"# } ?? #"{"ok":false,"error":"malformed"}"#
        canned.replies["inspectKeys"] = RPGPRawReply(json: Data(storedJSON.utf8), data: Data())
        _ = try await engine.importKeys(Data("copy".utf8))
        return store.addedCertificates.last?.first?.addsUserIDs
    }

    func testTheUserIDComparisonOnReimport() async throws {
        let alice = "Alice <alice@example.org>", payroll = "Payroll <payroll@company.example>"
        let same = try await addsUserIDs(incoming: [alice], "valid", stored: [alice])
        let fewer = try await addsUserIDs(incoming: [alice], "valid", stored: [alice, payroll])
        let revokedSame = try await addsUserIDs(incoming: [alice], "revoked", stored: [alice])
        let revokedNew = try await addsUserIDs(incoming: [alice, payroll], "revoked", stored: [alice])
        XCTAssertEqual(same, false)
        XCTAssertEqual(fewer, false, "fewer user IDs keep the mark")
        XCTAssertEqual(revokedSame, false, "a revocation with the same user IDs keeps the mark")
        XCTAssertEqual(revokedNew, true)
    }

    /// A revocation is stored even when the stored copy cannot be read; the
    /// mark drops. Any other copy is not: the stored one may be revoked.
    func testARevocationGoesInWhenTheStoredCopyIsUnreadable() async throws {
        let alice = "Alice <alice@example.org>"
        let revoked = try await addsUserIDs(incoming: [alice], "revoked", stored: nil)
        XCTAssertEqual(revoked, true)
        do {
            _ = try await addsUserIDs(incoming: [alice], "valid", stored: nil)
            XCTFail("nothing is stored")
        } catch {
            XCTAssertEqual(error as? PGPStoredKeyUnreadable, PGPStoredKeyUnreadable(validity: .unsupported))
        }
    }

    /// The library may read a revoked key as broken: a copy without the
    /// revocation does not replace that one either.
    func testABrokenStoredCopyIsNotReplaced() async {
        let store = MemoryStore()
        store.stored[alice] = Data(Self.block("stored cert").utf8)
        let (engine, canned) = engine(#"{"ok":true,"keys":[\#(aliceJSON)]}"#, data: reserialized, store: store)
        canned.replies["inspectKeys"] = RPGPRawReply(
            json: Data(#"{"ok":true,"keys":[\#(aliceJSON)]}"#.replacingOccurrences(of: #""valid""#, with: #""broken""#).utf8),
            data: Data())
        for secret in [false, true] {
            do {
                _ = secret ? try await engine.importSecretKeys(Data("k".utf8)) : try await engine.importKeys(Data("k".utf8))
                XCTFail("replaced")
            } catch {
                XCTAssertEqual(error as? PGPStoredKeyUnreadable, PGPStoredKeyUnreadable(validity: .unsupported))
            }
        }
        XCTAssertEqual(store.addedCertificates, [])
        XCTAssertEqual(store.addedSecretKeys, [])
    }

    /// A secret key is not stored beside a certificate that cannot be read.
    func testASecretImportOverAnUnreadableCertificateStoresNothing() async {
        let store = MemoryStore()
        store.stored[alice] = Data(Self.block("stored cert").utf8)
        let (engine, canned) = engine(#"{"ok":true,"keys":[\#(aliceJSON)]}"#, data: reserialized, store: store)
        canned.replies["inspectKeys"] = RPGPRawReply(json: Data(#"{"ok":false,"error":"malformed"}"#.utf8), data: Data())
        do {
            _ = try await engine.importSecretKeys(Data("k".utf8))
            XCTFail("stored")
        } catch {
            XCTAssertEqual(error as? PGPStoredKeyUnreadable, PGPStoredKeyUnreadable(validity: .unsupported))
        }
        XCTAssertEqual(store.addedCertificates, [])
        XCTAssertEqual(store.addedSecretKeys, [])
    }

    /// A signature naming a stored key that cannot be read is not by an
    /// unknown key, whether by its fingerprint or its key ID (v4, v6).
    func testASignatureByARefusedKeyIsNotByAnUnknownOne() throws {
        let key = PGPKeyReference(fingerprint: "0123456789ABCDEF0000111122223333FEDCBA98")
        for (id, expected) in [(key.fingerprint, PGPSignatureResult.unsupported), ("22223333fedcba98", .unsupported),
                               ("0123456789ABCDEF", .unsupported), ("AAAA1111BBBB2222", .unknownKey(keyID: "AAAA1111BBBB2222")),
                               ("", .unknownKey(keyID: ""))] {
            let reply = try RPGPReply.decode(Data(
                #"{"ok":true,"signatures":[{"status":"unknown_key","key_id":"\#(id)"}]}"#.utf8))
            XCTAssertEqual(try reply.signatures(refused: [key]), [expected], id)
        }
    }

    /// A damaged message is not run again when every stored key reads.
    func testAMalformedMessageWithReadableKeysIsTriedOnce() async {
        let (engine, canned) = engine(#"{"ok":false,"error":"malformed"}"#)
        canned.replies["inspectKeys"] = RPGPRawReply(json: Data(#"{"ok":true,"keys":[\#(aliceJSON)]}"#.utf8), data: Data())
        await assertThrows(.malformed) {
            _ = try await engine.verifyDetached(signedData: Data("x".utf8), signature: Data("s".utf8))
        }
        XCTAssertEqual(canned.calls, ["verifyDetached", "inspectKeys"])
    }

    /// Both header formats and every length form; anything not whole ends
    /// the reading, never past the data.
    func testPacketsAreReadWithinTheirBounds() {
        func read(_ bytes: [UInt8]) -> [Int] {
            PGPPackets.read(Data("-----BEGIN PGP PUBLIC KEY BLOCK-----\n\n\(Data(bytes).base64EncodedString())\n-----END PGP PUBLIC KEY BLOCK-----\n".utf8))
                .map { Int($0.tag) * 100_000 + $0.body.count }
        }
        func body(_ count: Int) -> [UInt8] { [UInt8](repeating: 0x41, count: count) }
        XCTAssertEqual(read([0xCD, 3] + body(3) + [0xC2, 192, 0] + body(192) + [0xCD, 255, 0, 0, 1, 0] + body(256)),
                       [1_300_003, 200_192, 1_300_256], "new format: one, two and five octets")
        XCTAssertEqual(read([0xB4, 3] + body(3) + [0x89, 1, 0] + body(256) + [0xB6, 0, 0, 0, 2] + body(2)),
                       [1_300_003, 200_256, 1_300_002], "old format: one, two and four octets")
        for cut: [UInt8] in [[0xCD], [0xCD, 9, 1], [0xCD, 192], [0xCD, 255, 0, 0], [0xCD, 224, 1], [0xB7, 1], [0x41]] {
            XCTAssertEqual(read([0xCD, 1, 0x41] + cut), [1_300_001], "\(cut)")
        }
        XCTAssertEqual(PGPPackets.read(Data("not armor".utf8)).count, 0)
        for (body, holds) in [([4, 0x20, 1, 8], true), ([6, 0x20, 27, 8], true), ([3, 5, 0x20, 0], true),
                              ([4, 0x13, 1, 8], false), ([4, 0x28, 1, 2], false), ([4, 0x20], false)] as [([UInt8], Bool)] {
            let packet = Data([0xC2, UInt8(body.count)] + body)
            XCTAssertEqual(PGPPackets.holdsRevocation(Data("-----BEGIN PGP PUBLIC KEY BLOCK-----\n\n\(packet.base64EncodedString())\n".utf8)),
                           holds, "\(body)")
        }
        // A P-256 key (a 515-bit point) with bytes after the point, as a
        // secret key has: only a subkey revocation with a short hash counts.
        for (hash, holds) in [(UInt8(2), true), (8, false)] {
            let key: [UInt8] = [4, 0, 0, 0, 0, 19, 1, 0xAA, 0x02, 0x03] + body(100)
            let packets = Data([0xC5, UInt8(key.count)] + key + [0xC2, 4, 4, 0x28, 19, hash])
            XCTAssertEqual(PGPPackets.holdsRevocation(Data("-----BEGIN PGP PUBLIC KEY BLOCK-----\n\n\(packets.base64EncodedString())\n".utf8)), holds)
        }
    }

    private func armor(_ packets: Data) -> Data {
        Data("-----BEGIN PGP PUBLIC KEY BLOCK-----\n\n\(packets.base64EncodedString())\n-----END PGP PUBLIC KEY BLOCK-----\n".utf8)
    }

    /// Over a valid or expired certificate goes the library's union, never
    /// the file's copy, and the import reports what that union is.
    func testAReimportStoresTheMergedCertificate() async throws {
        func reply(_ validity: String) -> Data {
            Data(#"{"ok":true,"keys":[\#(aliceJSON)]}"#.replacingOccurrences(of: #""valid""#, with: "\"\(validity)\"").utf8)
        }
        let stored = armor(Data([0xCE, 1, 1, 0xCE, 1, 2])), file = armor(Data([0xCE, 1, 3]))
        let union = armor(Data([0xCE, 1, 1, 0xCE, 1, 2, 0xCE, 1, 3])), sorted = armor(Data([0xCE, 1, 2, 0xCE, 1, 1]))
        // `fileIs` is what the file’s copy is: only a revoked one goes into a
        // stored key that is or may be revoked, which stays revoked.
        for (was, fileIs, becomes, merged) in [
            ("valid", "valid", PGPKeyValidity.valid, union), ("valid", "valid", .valid, sorted), ("expired", "valid", .valid, union),
            ("expired", "valid", .expired, sorted), ("valid", "revoked", .revoked, union), ("revoked", "revoked", .revoked, union),
            ("revoked", "revoked", .revoked, sorted),
        ] {
            for secret in [false, true] {
                let store = MemoryStore()
                store.stored[alice] = stored
                let (engine, canned) = engine("{}", data: file, store: store)
                canned.reply = RPGPRawReply(json: reply(fileIs), data: file)
                canned.replies["inspectKeys"] = RPGPRawReply(json: reply(was), data: Data())
                canned.replies["mergeCertificates"] = RPGPRawReply(json: reply(becomes.rawValue), data: merged)
                let imported = secret ? try await engine.importSecretKeys(Data("k".utf8)) : try await engine.importKeys(Data("k".utf8))
                XCTAssertEqual(canned.last, ["stored": stored, "update": file])
                XCTAssertEqual(store.addedCertificates, [[PGPArmoredKey(key: alice, armored: merged, revoked: becomes == .revoked)]])
                XCTAssertEqual(imported.map(\.validity), [becomes])
                XCTAssertEqual(imported.map(\.certificateUnchanged), [merged == sorted])
                XCTAssertEqual(imported.map(\.hasSecretKey), [secret])
            }
        }
    }

    /// Nothing is stored where the library cannot merge, or answers with
    /// another key.
    func testAnImportThatCannotBeMergedStoresNothing() async throws {
        for json in [#"{"ok":false,"error":"too_large"}"#,
                     #"{"ok":true,"keys":[\#(aliceJSON.replacingOccurrences(of: "AAAA0000", with: "BBBB1111"))]}"#] {
            let store = MemoryStore()
            store.stored[alice] = reserialized
            let (engine, canned) = engine(#"{"ok":true,"keys":[\#(aliceJSON)]}"#, data: reserialized, store: store)
            canned.replies["mergeCertificates"] = RPGPRawReply(json: Data(json.utf8), data: reserialized)
            for secret in [false, true] {
                let imported = secret ? try await engine.importSecretKeys(Data("k".utf8)) : try await engine.importKeys(Data("k".utf8))
                XCTAssertEqual(imported.map(\.notUpdated), [true])
            }
            XCTAssertEqual(store.addedCertificates.flatMap { $0 }, [])
            XCTAssertEqual(store.addedSecretKeys.flatMap { $0 }, [])
        }
    }

    /// A key that cannot be merged stays as stored, both halves, and does not
    /// stop the others; a revocation in the file is remembered all the same.
    func testAKeyThatCannotBeMergedDoesNotStopTheOthers() async throws {
        let bob = PGPKeyReference(fingerprint: "BBBB1111")
        for (fileIs, secret) in [("valid", false), ("valid", true), ("revoked", false)] {
            let store = MemoryStore()
            store.stored[alice] = reserialized
            let file = Data(Self.block("alice").utf8), other = Data(Self.block("bob").utf8)
            let (engine, canned) = engine("{}", store: store)
            let copy = aliceJSON.replacingOccurrences(of: #""valid""#, with: "\"\(fileIs)\"")
            let bobJSON = aliceJSON.replacingOccurrences(of: "AAAA0000", with: "BBBB1111")
            canned.reply = RPGPRawReply(json: Data(#"{"ok":true,"keys":[\#(copy),\#(bobJSON)]}"#.utf8), data: file + other)
            canned.replies["inspectKeys"] = RPGPRawReply(json: Data(#"{"ok":true,"keys":[\#(aliceJSON)]}"#.utf8), data: Data())
            canned.replies["mergeCertificates"] = RPGPRawReply(json: Data(#"{"ok":false,"error":"too_large"}"#.utf8), data: Data())
            let imported = secret ? try await engine.importSecretKeys(Data("k".utf8)) : try await engine.importKeys(Data("k".utf8))
            XCTAssertEqual(imported.map(\.notUpdated), [true, false])
            XCTAssertEqual(imported.map(\.secretHalfKept), [false, false])
            XCTAssertEqual(imported.map(\.validity.rawValue), [fileIs, "valid"])
            let marked = PGPArmoredKey(key: alice, armored: reserialized, revoked: true)
            XCTAssertEqual(store.addedCertificates, [(fileIs == "revoked" ? [marked] : []) + [PGPArmoredKey(key: bob, armored: other)]])
            XCTAssertEqual(store.addedSecretKeys, secret ? [[PGPArmoredKey(key: bob, armored: other)]] : [])
            XCTAssertTrue(PGPErrorText.imported(imported).contains("stored copy: AAAA 0000 (Alice <alice@example.org>)."))
        }
    }

    /// The second copy in a file is merged into what the first one made.
    func testAKeyTwiceInAFileIsMergedOnce() async throws {
        let first = Data(Self.block("first").utf8), second = Data(Self.block("second").utf8)
        let store = MemoryStore()
        let (engine, canned) = engine(#"{"ok":true,"keys":[\#(aliceJSON),\#(aliceJSON)]}"#, data: first + second, store: store)
        canned.replies["inspectKeys"] = RPGPRawReply(json: Data(#"{"ok":true,"keys":[\#(aliceJSON)]}"#.utf8), data: Data())
        canned.replies["mergeCertificates"] = RPGPRawReply(json: Data(#"{"ok":true,"keys":[\#(aliceJSON)]}"#.utf8), data: reserialized)
        let imported = try await engine.importKeys(Data("k".utf8))
        XCTAssertEqual(canned.last, ["stored": first, "update": second])
        XCTAssertEqual(store.addedCertificates, [[PGPArmoredKey(key: alice, armored: reserialized)]])
        XCTAssertEqual(imported.map(\.certificateUnchanged), [false])
    }

    /// The stored secret half stays where the file's lacks a part of it (a
    /// GnuPG stub holds none), unless the stored one cannot be used.
    func testAnOlderBackupKeepsTheStoredSecretHalf() async throws {
        func secret(_ parts: [UInt8], stubs: [UInt8] = [], protection: UInt8 = 9) -> Data {
            armor(parts.reduce(into: Data()) { out, part in
                let half = [part == 0 ? 0xC5 : 0xC7, 80, 4] + [UInt8](repeating: part, count: 35)
                out += half + (stubs.contains(part) ? [UInt8](repeating: 0, count: 34) + [255, 0, 101, 0, 0x47, 0x4E, 0x55, 1]
                                   : [UInt8](repeating: protection, count: 44))
                    + (stubs.contains(part) ? [0, 0] : [])
            })
        }
        let cases: [(name: String, stored: Data?, usable: Bool, file: Data, replaced: Bool)] = [
            ("none", nil, true, secret([0]), true),
            ("same parts, protected again", secret([0, 1]), true, secret([0, 1], protection: 8), true),
            ("newer subkey in the file", secret([0, 1]), true, secret([0, 1, 2]), true),
            ("newer subkey stored", secret([0, 1, 2]), true, secret([0, 1]), false),
            ("one each", secret([0, 1]), true, secret([0, 2]), false),
            ("a stub in the file", secret([0, 1]), true, secret([0, 1], stubs: [0]), false),
            ("a stub stored", secret([0, 1], stubs: [0]), true, secret([0, 1]), true),
            ("unusable", secret([0, 1, 2]), false, secret([0, 1]), true),
        ]
        for (name, stored, usable, file, replaced) in cases {
            let store = MemoryStore()
            store.stored[alice] = reserialized
            store.secretByKey[alice] = stored
            let (engine, canned) = engine(#"{"ok":true,"keys":[\#(aliceJSON)]}"#, data: file, store: store)
            if !usable, let stored {
                canned.inspected[stored] = RPGPRawReply(json: Data(#"{"ok":false,"error":"malformed"}"#.utf8), data: Data())
            }
            let imported = try await engine.importSecretKeys(Data("backup".utf8))
            XCTAssertEqual(imported.map(\.hasSecretKey), [replaced], name)
            XCTAssertEqual(imported.map(\.secretHalfKept), [!replaced], name)
            XCTAssertEqual(store.addedSecretKeys, [replaced ? [PGPArmoredKey(key: alice, armored: file)] : []], name)
        }
    }

    func testInspectStoresNothing() async throws {
        let store = MemoryStore()
        let (engine, canned) = engine(#"{"ok":true,"keys":[\#(aliceJSON)]}"#, store: store)
        let keys = try await engine.inspectKeys(Data("k".utf8))
        XCTAssertEqual(keys.map(\.key.fingerprint), ["AAAA0000"])
        XCTAssertEqual(canned.calls, ["inspectKeys"])
        XCTAssertEqual(store.addedCertificates, [])
    }

    /// The whole pipeline: a raw message, the engine over canned bindings,
    /// and the display rules.
    func testPipelineWithTheRPGPEngine() async throws {
        let (engine, _) = engine(#"{"ok":true,"signatures":[{"status":"good","signer":\#(aliceJSON)}]}"#)
        let security = await PGPInspection.security(
            ofRaw: PGPCorpus.crlf(PGPCorpus.signedSimple()), engine: engine, enabled: true)
        XCTAssertEqual(PGPSecurityRules.indicator(for: try XCTUnwrap(security)).reason,
                       .signed(address: "alice@example.org"))
    }

    // MARK: - Outbound (scope C)

    private let alice = PGPKeyReference(fingerprint: "AAAA0000")
    private let bob = PGPKeyReference(fingerprint: "BBBB1111")
    private let signatureArmor = Data("-----BEGIN PGP SIGNATURE-----\n\nc2ln\n-----END PGP SIGNATURE-----\n".utf8)
    private let messageArmor = Data("-----BEGIN PGP MESSAGE-----\n\nbXNn\n-----END PGP MESSAGE-----\n".utf8)

    private func outboundStore() -> MemoryStore {
        let store = MemoryStore()
        store.stored = [alice: Data(Self.block("alice cert").utf8), bob: Data(Self.block("bob cert").utf8)]
        store.secretByKey = [alice: Data("alice secret".utf8)]
        return store
    }

    private func planJSON(_ fingerprints: [String], cipher: String = "aes256", seipd: Int = 2,
                          aead: String? = nil) -> String {
        let recipients = fingerprints.map { #"{"fingerprint":"\#($0)","encryption_key_fingerprint":"\#($0)EE"}"# }
        let aead = aead ?? (seipd == 2 ? "gcm" : "none")
        return #"{"policy_version":1,"cipher":"\#(cipher)","aead":"\#(aead)","seipd_version":\#(seipd),"recipients":[\#(recipients.joined(separator: ","))]}"#
    }

    private func json(_ data: Data?) -> NSDictionary? {
        data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? NSDictionary }
    }

    func testCapabilitiesDecode() async throws {
        let (engine, canned) = engine(#"""
            {"ok":true,"capabilities":{"schema_version":1,"policy_version":1,
             "profiles":["modern","nist_curves","v4_compatible","future"],"default_profile":"modern","key_version":6,
             "hash":"sha256","ciphers":["aes256","aes128"],"aead":"gcm","seipd_version":2,"compression":false,
             "default_expiry_secs":63072000,"max_recipients":32,"max_key_input":1048576,
             "max_payload":33554432,"max_signed_payload":50331648,
             "client_defaults":{"sign":false,"encrypt":false,"sign_when_encrypting":true,
               "encrypt_to_self":true,"attach_public_key":false,"publish_public_key":false,
               "format":"pgp_mime","passphrase_cache_secs":300},
             "operations":["generate_key","sign_detached","plan_encryption","encrypt","sign_encrypt"]}}
            """#)
        let capabilities = try await engine.capabilities()
        XCTAssertEqual(capabilities, PGPCapabilities(
            policyVersion: 1, profiles: [.modern, .nistCurves, .v4Compatible],
            operations: ["generate_key", "sign_detached", "plan_encryption", "encrypt", "sign_encrypt"],
            maxRecipients: 32, maxPayloadBytes: 32 * 1024 * 1024, maxSignedPayloadBytes: 48 * 1024 * 1024,
            defaultExpirySeconds: 63_072_000,
            defaults: .init(sign: false, encrypt: false, signWhenEncrypting: true, encryptToSelf: true,
                            passphraseCacheSeconds: 300)))
        XCTAssertEqual(canned.calls, ["capabilities"])

        let (missing, _) = self.engine(#"{"ok":true}"#)
        await assertOutbound(.malformed) { _ = try await missing.capabilities() }
    }

    /// The options carry the request and nothing secret; the passphrase
    /// goes in its own argument.
    func testGenerateKeyReturnsTheMaterialAndStoresNothing() async throws {
        let store = MemoryStore()
        let (engine, canned) = engine("", store: store)
        canned.material = RPGPKeyMaterial(
            json: Data(#"{"ok":true,"key":\#(aliceJSON),"profile":"modern","policy_version":1}"#.utf8),
            publicKey: Data("pub".utf8), secretKey: Data("sec".utf8), revocation: Data("rev".utf8))
        let passphrase = Data("correct horse".utf8)
        let key = try await engine.generateKey(PGPKeyGenerationRequest(userID: "Alice <alice@example.org>"),
                                               passphrase: passphrase)
        XCTAssertEqual(key.summary.key, alice)
        XCTAssertEqual(key.profile, .modern)
        XCTAssertEqual([key.publicKey, key.secretKey, key.revocation],
                       [Data("pub".utf8), Data("sec".utf8), Data("rev".utf8)])
        XCTAssertEqual(canned.last["passphrase"], passphrase)
        XCTAssertEqual(json(canned.last["options"]),
                       ["schema_version": 1, "user_id": "Alice <alice@example.org>", "profile": "modern"])
        XCTAssertEqual(store.addedCertificates, [])
        XCTAssertEqual(store.addedSecretKeys, [])

        _ = try? await engine.generateKey(PGPKeyGenerationRequest(userID: "A <a@example.org>", profile: .nistCurves,
                                                                  expiresInSeconds: 86_400), passphrase: passphrase)
        XCTAssertEqual(json(canned.last["options"]), ["schema_version": 1, "user_id": "A <a@example.org>",
                                                      "profile": "nist_curves", "expires_in_secs": 86_400])

        // Missing material, or another profile than asked: nothing usable.
        let good = canned.material
        for broken in [RPGPKeyMaterial(json: good.json, publicKey: good.publicKey, secretKey: good.secretKey,
                                       revocation: Data()),
                       RPGPKeyMaterial(json: good.json, publicKey: good.publicKey, secretKey: Data(),
                                       revocation: good.revocation),
                       RPGPKeyMaterial(json: Data(#"{"ok":true,"key":\#(aliceJSON),"profile":"nist_curves"}"#.utf8),
                                       publicKey: good.publicKey, secretKey: good.secretKey,
                                       revocation: good.revocation)] {
            canned.material = broken
            await assertOutbound(.malformed) {
                _ = try await engine.generateKey(PGPKeyGenerationRequest(userID: "A <a@example.org>"),
                                                 passphrase: passphrase)
            }
        }
        canned.material = RPGPKeyMaterial(json: Data(#"{"ok":false,"error":"passphrase_required"}"#.utf8),
                                          publicKey: Data(), secretKey: Data(), revocation: Data())
        await assertOutbound(.passphraseRequired) {
            _ = try await engine.generateKey(PGPKeyGenerationRequest(userID: "A <a@example.org>"), passphrase: Data())
        }
    }

    /// Only the signer's own secret key and certificate reach the library.
    func testSignDetachedSendsOnlyTheSignersKey() async throws {
        let (engine, canned) = engine(#"{"ok":true,"hash":"sha256","policy_version":1}"#,
                                      data: signatureArmor, store: outboundStore())
        let signature = try await engine.signDetached(Data("entity".utf8), signer: alice)
        XCTAssertEqual(signature, PGPDetachedSignature(armored: signatureArmor, hash: .sha256))
        XCTAssertEqual(signature.hash.micalg, "pgp-sha256")

        // A hash this build does not know, or none: no signature to send.
        for json in [#"{"ok":true,"hash":"sha1"}"#, #"{"ok":true}"#] {
            canned.reply = RPGPRawReply(json: Data(json.utf8), data: signatureArmor)
            await assertOutbound(.malformed) { _ = try await engine.signDetached(Data("entity".utf8), signer: self.alice) }
        }
        canned.reply = RPGPRawReply(json: Data(#"{"ok":true,"hash":"sha256","policy_version":1}"#.utf8),
                                    data: signatureArmor)
        _ = try await engine.signDetached(Data("entity".utf8), signer: alice)
        XCTAssertEqual(canned.calls, Array(repeating: "signDetached", count: 4))
        XCTAssertEqual(canned.last, ["data": Data("entity".utf8), "certs": Data(Self.block("alice cert").utf8),
                                     "secret": Data("alice secret".utf8), "passphrase": Data("pw".utf8),
                                     "options": Data("{}".utf8)])
        XCTAssertEqual(canned.lastNow, 1_800_000_000)
    }

    func testSigningWithoutASecretKeyDoesNotCallTheLibrary() async {
        let (engine, canned) = engine(#"{"ok":true,"hash":"sha256"}"#, data: signatureArmor, store: outboundStore())
        await assertOutbound(.noSecretKey) { _ = try await engine.signDetached(Data("x".utf8), signer: self.bob) }
        let request = PGPEncryptionRequest(sender: bob, recipients: [alice])
        await assertOutbound(.noSecretKey) { _ = try await engine.signEncrypt(Data("x".utf8), request) }
        XCTAssertEqual(canned.calls, [])
    }

    /// A store that cannot be read is not a verdict on a key.
    func testAnUnreadableStoreIsKeysUnavailable() async {
        let store = outboundStore()
        store.unreadable = true
        let (engine, canned) = engine(#"{"ok":true}"#, store: store)
        let request = PGPEncryptionRequest(sender: alice, recipients: [bob])
        await assertOutbound(.keysUnavailable) { _ = try await engine.signDetached(Data("x".utf8), signer: self.alice) }
        await assertOutbound(.keysUnavailable) { _ = try await engine.planEncryption(request) }
        await assertOutbound(.keysUnavailable) { _ = try await engine.encrypt(Data("x".utf8), request) }
        XCTAssertEqual(canned.calls, [])
    }

    func testOutboundErrorsMap() async {
        let codes: [(String, PGPOutboundError)] = [
            ("invalid_options", .invalidOptions), ("policy_violation", .policyViolation),
            ("key_expired", .keyExpired), ("key_revoked", .keyRevoked),
            ("no_signing_key", .noSigningKey), ("no_encryption_key", .noEncryptionKey),
            ("bad_passphrase", .badPassphrase), ("passphrase_required", .passphraseRequired),
            ("recipient_key_not_accepted", .recipientKeyNotAccepted),
            ("no_common_algorithm", .noCommonAlgorithm), ("randomness_unavailable", .randomnessUnavailable),
            ("too_large", .tooLarge), ("malformed", .malformed), ("no_secret_key", .noSecretKey),
            ("internal", .internalFailure), ("not_integrity_protected", .internalFailure),
            ("unheard_of", .internalFailure),
        ]
        let request = PGPEncryptionRequest(sender: alice, recipients: [bob])
        for (code, error) in codes {
            // Output beside an error is never handed on.
            let (engine, _) = engine(#"{"ok":false,"error":"\#(code)"}"#, data: messageArmor, store: outboundStore())
            await assertOutbound(error) { _ = try await engine.signDetached(Data("x".utf8), signer: self.alice) }
            await assertOutbound(error) { _ = try await engine.planEncryption(request) }
            await assertOutbound(error) { _ = try await engine.encrypt(Data("x".utf8), request) }
            await assertOutbound(error) { _ = try await engine.signEncrypt(Data("x".utf8), request) }
        }
        for junk in ["", "not json", "{}", #"{"ok":"yes"}"#] {
            let (engine, _) = engine(junk, data: messageArmor, store: outboundStore())
            await assertOutbound(.malformed) { _ = try await engine.encrypt(Data("x".utf8), request) }
        }
    }

    /// Each key once, the sender first; the options name exactly the keys
    /// asked for.
    func testEncryptionSendsTheChosenCertificatesOnce() async throws {
        let store = outboundStore()
        store.stored[PGPKeyReference(fingerprint: "CCCC2222")] = Data("not chosen\n".utf8)
        let (engine, canned) = engine(#"{"ok":true,"plan":\#(planJSON(["AAAA0000", "BBBB1111"]))}"#,
                                      data: messageArmor, store: store)
        let request = PGPEncryptionRequest(sender: alice, recipients: [bob, alice, bob])
        let plan = try await engine.planEncryption(request)
        XCTAssertEqual(plan, PGPEncryptionPlan(cipher: .aes256, recipients: [
            .init(key: alice, encryptionKey: PGPKeyReference(fingerprint: "AAAA0000EE")),
            .init(key: bob, encryptionKey: PGPKeyReference(fingerprint: "BBBB1111EE"))]))
        XCTAssertEqual(canned.last["certs"], Data((Self.block("alice cert") + Self.block("bob cert")).utf8))
        XCTAssertEqual(json(canned.last["options"]), ["schema_version": 1, "sender_fingerprint": "AAAA0000",
                                                      "recipient_fingerprints": ["BBBB1111"]],
                       "each recipient once, the sender only as sender")

        let message = try await engine.encrypt(Data("entity".utf8), request)
        XCTAssertEqual(message, PGPEncryptedMessage(armored: messageArmor, plan: plan))
        XCTAssertEqual(canned.last["data"], Data("entity".utf8))
        XCTAssertNil(canned.last["passphrase"], "encrypting alone needs no secret")

        canned.reply = RPGPRawReply(json: Data(#"{"ok":true,"hash":"sha256","plan":\#(planJSON(["AAAA0000", "BBBB1111"]))}"#.utf8),
                                    data: messageArmor)
        let signed = try await engine.signEncrypt(Data("entity".utf8), request)
        XCTAssertEqual(signed.armored, messageArmor)
        XCTAssertEqual(canned.last["secret"], Data("alice secret".utf8))
        XCTAssertEqual(canned.last["passphrase"], Data("pw".utf8))
        XCTAssertEqual(canned.last["signingOptions"], Data("{}".utf8))
        XCTAssertEqual(canned.calls, ["planEncryption", "encrypt", "signEncrypt"])

        // Only to the sender: the library needs one recipient, the sender.
        canned.reply = RPGPRawReply(json: Data(#"{"ok":true,"plan":\#(planJSON(["AAAA0000"]))}"#.utf8), data: Data())
        _ = try await engine.planEncryption(PGPEncryptionRequest(sender: alice, recipients: [alice]))
        XCTAssertEqual(json(canned.last["options"]), ["schema_version": 1, "sender_fingerprint": "AAAA0000",
                                                      "recipient_fingerprints": ["AAAA0000"]])
    }

    /// A key without SEIPD v2 (GnuPG's) makes the whole message SEIPD v1
    /// with an MDC (DEC-234): accepted, and the plan says so.
    func testASEIPDv1PlanIsAcceptedAndReported() async throws {
        let (engine, _) = engine(#"{"ok":true,"plan":\#(planJSON(["AAAA0000", "BBBB1111"], seipd: 1))}"#,
                                 data: messageArmor, store: outboundStore())
        let request = PGPEncryptionRequest(sender: alice, recipients: [bob])
        let plan = try await engine.planEncryption(request)
        XCTAssertEqual(plan.seipdVersion, 1)
        XCTAssertEqual(plan.cipher, .aes256)
        let message = try await engine.encrypt(Data("entity".utf8), request)
        XCTAssertEqual(message.plan.seipdVersion, 1)
    }

    /// A plan that is not exactly what was asked, or an output that is not
    /// an armored message, is refused: nothing is handed on to be sent.
    func testAnAnswerOtherThanTheRequestIsRefused() async {
        let request = PGPEncryptionRequest(sender: alice, recipients: [bob])
        let plans = [planJSON(["BBBB1111"]), planJSON(["AAAA0000", "BBBB1111", "CCCC2222"]),
                     planJSON(["AAAA0000", "BBBB1111", "BBBB1111"]), planJSON(["AAAA0000"]),
                     planJSON(["AAAA0000", "BBBB1111"], cipher: "aes192"),
                     planJSON(["AAAA0000", "BBBB1111"], seipd: 1, aead: "gcm"),
                     planJSON(["AAAA0000", "BBBB1111"], seipd: 2, aead: "none"),
                     planJSON(["AAAA0000", "BBBB1111"], seipd: 3),
                     planJSON(["AAAA0000", "BBBB1111"]).replacingOccurrences(of: "gcm", with: "ocb")]
        for plan in plans {
            let (engine, _) = engine(#"{"ok":true,"hash":"sha256","plan":\#(plan)}"#, data: messageArmor,
                                     store: outboundStore())
            await assertOutbound(.malformed) { _ = try await engine.planEncryption(request) }
            await assertOutbound(.malformed) { _ = try await engine.encrypt(Data("x".utf8), request) }
        }
        let good = #"{"ok":true,"plan":\#(planJSON(["AAAA0000", "BBBB1111"]))}"#
        for data in [Data(), Data("the plaintext itself".utf8), signatureArmor] {
            let (engine, _) = engine(good, data: data, store: outboundStore())
            await assertOutbound(.malformed) { _ = try await engine.encrypt(Data("x".utf8), request) }
        }
        // Signed and encrypted, but without the library's word on the hash.
        let (unsigned, _) = engine(good, data: messageArmor, store: outboundStore())
        await assertOutbound(.malformed) { _ = try await unsigned.signEncrypt(Data("x".utf8), request) }
        let (notSignature, _) = engine(#"{"ok":true,"hash":"sha256"}"#, data: messageArmor, store: outboundStore())
        await assertOutbound(.malformed) { _ = try await notSignature.signDetached(Data("x".utf8), signer: self.alice) }
    }

    func testOutboundInputAboveTheLimitNeverReachesTheLibrary() async {
        let (engine, canned) = engine(#"{"ok":true}"#, store: outboundStore())
        let request = PGPEncryptionRequest(sender: alice, recipients: [bob])
        let big = Data(count: RPGPEngine.maxEncryptPayloadBytes + 1)
        await assertOutbound(.tooLarge) { _ = try await engine.encrypt(big, request) }
        await assertOutbound(.tooLarge) { _ = try await engine.signEncrypt(big, request) }
        await assertOutbound(.tooLarge) {
            _ = try await engine.signDetached(Data(count: RPGPEngine.maxInputBytes + 1), signer: self.alice)
        }
        XCTAssertEqual(canned.calls, [])
    }

    func testABuildWithoutTheLibraryRefusesOutbound() async {
        let engine = UnavailableOpenPGPEngine()
        let request = PGPEncryptionRequest(sender: alice, recipients: [bob])
        await assertOutbound(.unavailable) { _ = try await engine.capabilities() }
        await assertOutbound(.unavailable) {
            _ = try await engine.generateKey(PGPKeyGenerationRequest(userID: "A <a@example.org>"), passphrase: Data("p".utf8))
        }
        await assertOutbound(.unavailable) { _ = try await engine.signDetached(Data(), signer: self.alice) }
        await assertOutbound(.unavailable) { _ = try await engine.planEncryption(request) }
        await assertOutbound(.unavailable) { _ = try await engine.encrypt(Data(), request) }
        await assertOutbound(.unavailable) { _ = try await engine.signEncrypt(Data(), request) }
    }

    private func assertOutbound(_ expected: PGPOutboundError, file: StaticString = #filePath,
                                line: UInt = #line, _ body: () async throws -> Void) async {
        do {
            try await body()
            XCTFail("expected \(expected)", file: file, line: line)
        } catch {
            XCTAssertEqual(error as? PGPOutboundError, expected, file: file, line: line)
        }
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
}

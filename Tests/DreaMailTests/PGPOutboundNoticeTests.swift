import XCTest
import GRDB

/// Notices for keys DreaMail cannot sign with or encrypt to (DEC-097). The
/// verdicts are the library's (`canSignOutbound`, `canEncryptOutbound`, and
/// a dry-run `planEncryption` for stored keys); these tests check the
/// wording, the gating and what is asked of the engine.
@MainActor
final class PGPOutboundNoticeTests: XCTestCase {

    private func key(_ fingerprint: String, secret: Bool, signs: Bool = false, encrypts: Bool = false,
                     validity: PGPKeyValidity = .valid) -> PGPKeySummary {
        PGPKeySummary(key: PGPKeyReference(fingerprint: fingerprint), userIDs: ["Alice <alice@example.com>"],
                      hasSecretKey: secret, created: nil, expires: nil, validity: validity,
                      canSignOutbound: signs, canEncryptOutbound: encrypts)
    }

    private let capabilities = PGPCapabilities(
        policyVersion: 1, profiles: [.modern, .nistCurves], operations: ["sign_detached"],
        maxRecipients: 32, maxPayloadBytes: 1, maxSignedPayloadBytes: 1, defaultExpirySeconds: 1,
        defaults: .init(sign: false, encrypt: false, signWhenEncrypting: true, encryptToSelf: true,
                        passphraseCacheSeconds: 300))

    private func makeCenter(enabled: Bool = true, offersOutbound: Bool = true,
                            engine: FakeOpenPGPEngine = FakeOpenPGPEngine()) throws -> PGPCenter {
        if offersOutbound { engine.capabilitiesResult = .success(capabilities) }
        let queue = try DatabaseQueue()
        try AppDatabase.migrator.migrate(queue)
        return PGPCenter(database: queue, enabled: enabled, secrets: MemorySecretKeys(),
                         makeEngine: { _ in engine },
                  forgetSendPermission: { _ in })
    }

    func testWording() {
        let own = key("AA", secret: true)
        XCTAssertTrue(PGPOutboundNotice.text(for: own, canEncrypt: false)?
            .contains("can’t sign with it (it needs an Ed25519 or P-256 signing key) or encrypt") == true)
        XCTAssertTrue(PGPOutboundNotice.text(for: own, canEncrypt: true)?.contains("can’t sign") == true)
        let signsOnly = key("AA", secret: true, signs: true)
        XCTAssertTrue(PGPOutboundNotice.text(for: signsOnly, canEncrypt: false)?.contains("can’t encrypt") == true)
        XCTAssertNil(PGPOutboundNotice.text(for: signsOnly, canEncrypt: true))
        var unprotected = key("AA", secret: true, signs: true, encrypts: true)
        unprotected.needsReprotection = true
        XCTAssertTrue(PGPOutboundNotice.text(for: unprotected, canEncrypt: true)?.contains("import it again") == true,
                      "a key stored before re-protection (DEC-230) is imported again")
        // A correspondent's key: signing is not asked of it.
        let theirs = key("BB", secret: false)
        XCTAssertTrue(PGPOutboundNotice.text(for: theirs, canEncrypt: false)?.contains("can’t send encrypted mail") == true)
        XCTAssertNil(PGPOutboundNotice.text(for: theirs, canEncrypt: true))
        // An expired or revoked key shows its own state instead.
        XCTAssertNil(PGPOutboundNotice.text(for: key("CC", secret: true, validity: .expired), canEncrypt: false))
    }

    /// A refused key names the rule its primary algorithm breaks, not "an
    /// older format" (DEC-234: v4 keys are fine).
    func testWordingNamesTheReason() {
        func text(_ algorithms: [String], secret: Bool = false) -> String? {
            var refused = key("DD", secret: secret)
            refused.algorithms = algorithms
            return PGPOutboundNotice.text(for: refused, canEncrypt: false)
        }
        XCTAssertTrue(text(["RSA"])?.contains("RSA keys need 3072 bits or more") == true)
        XCTAssertTrue(text(["RSA"], secret: true)?.contains("RSA keys need 3072 bits or more") == true)
        XCTAssertTrue(text(["DSA"])?.contains("DSA and ElGamal") == true)
        XCTAssertTrue(text(["ECDSA"])?.contains("no encryption subkey DreaMail can use") == true)
        XCTAssertTrue(text([])?.contains("no encryption subkey DreaMail can use") == true)
        XCTAssertFalse(text(["RSA"])?.contains("older format") ?? true)
    }

    func testImportNoticesFollowTheLibrariesFlags() async throws {
        let center = try makeCenter()
        let notices = await center.outboundNotices(for: [
            key("AA", secret: true),                                  // RSA or legacy: neither
            key("BB", secret: true, signs: true, encrypts: true),     // modern
            key("CC", secret: false),                                 // old public key
            key("DD", secret: false, encrypts: true),
        ], accountId: "a@x.com")
        XCTAssertEqual(Set(notices.keys.map(\.fingerprint)), ["AA", "CC"])
    }

    func testSwitchedOffOrWithoutOutboundNothingIsShown() async throws {
        let old = [key("AA", secret: true)]
        let off = try makeCenter(enabled: false)
        let importNotices = await off.outboundNotices(for: old, accountId: "a@x.com")
        let storedNotices = await off.outboundNotices(stored: old, accountId: "a@x.com")
        XCTAssertTrue(importNotices.isEmpty)
        XCTAssertTrue(storedNotices.isEmpty)

        let bare = try makeCenter(offersOutbound: false)
        let bareNotices = await bare.outboundNotices(for: old, accountId: "a@x.com")
        XCTAssertTrue(bareNotices.isEmpty)
    }

    func testStoredKeysAreAskedByADryRunToThemselvesAlone() async throws {
        let engine = FakeOpenPGPEngine()
        engine.plan = .failure(.noCommonAlgorithm)
        let center = try makeCenter(engine: engine)
        let old = key("AA", secret: false)
        let notices = await center.outboundNotices(stored: [old], accountId: "a@x.com")
        XCTAssertEqual(Set(notices.keys), [old.key])
        XCTAssertTrue(engine.calls.contains(.planEncryption(PGPEncryptionRequest(sender: old.key, recipients: []))))
    }

    func testStoredKeyThatEncryptsGetsNoEncryptNotice() async throws {
        let engine = FakeOpenPGPEngine()
        let fine = key("AA", secret: false)
        engine.plan = .success(PGPEncryptionPlan(cipher: .aes256, recipients: [
            .init(key: fine.key, encryptionKey: PGPKeyReference(fingerprint: "A1"))]))
        let center = try makeCenter(engine: engine)
        let notices = await center.outboundNotices(stored: [fine], accountId: "a@x.com")
        XCTAssertTrue(notices.isEmpty)
    }

    func testStoredKeyWhoseStoreCannotBeReadGetsNoNotice() async throws {
        let engine = FakeOpenPGPEngine()
        engine.plan = .failure(.keysUnavailable)
        let center = try makeCenter(engine: engine)
        let notices = await center.outboundNotices(stored: [key("AA", secret: false)], accountId: "a@x.com")
        XCTAssertTrue(notices.isEmpty)
    }
}

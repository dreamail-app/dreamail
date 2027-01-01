import XCTest
import GRDB

/// Which secret key signs for a sending address (`pgpIdentity`): only a key
/// that can sign is bound, and a bound key that can no longer sign is
/// replaced by one that can; a usable binding is never replaced.
@MainActor
final class PGPIdentityBindingTests: XCTestCase {
    private let account = "a@x.com"
    private let old = PGPKeyReference(fingerprint: "AAAA1111"), new = PGPKeyReference(fingerprint: "BBBB2222")

    private func summary(_ key: PGPKeyReference, _ validity: PGPKeyValidity = .valid,
                         signs: Bool = true) -> PGPKeySummary {
        var summary = PGPKeySummary(key: key, userIDs: ["Ann <A@x.com>"], hasSecretKey: true, created: nil,
                                    expires: nil, validity: validity)
        summary.canSignOutbound = signs
        return summary
    }

    /// Two secret keys of the account (markers, no key material); `old`
    /// bound to the account's address when `boundOld`.
    private func makeCenter(_ engine: FakeOpenPGPEngine, boundOld: Bool) throws -> (PGPCenter, DatabaseQueue) {
        engine.listed = engine.importable
        let q = try DatabaseQueue()
        try AppDatabase.migrator.migrate(q)
        let account = self.account, old = self.old, new = self.new
        try q.write { db in
            try Account(id: account, displayName: account, historyId: nil, lastSyncAt: nil,
                        senderName: "").insert(db)
            for (index, key) in [old, new].enumerated() {
                try PGPKeyRecord(accountId: account, fingerprint: key.fingerprint,
                                 certificate: Data("CERT \(key.fingerprint)".utf8), hasSecretKey: true,
                                 addedAt: Date(timeIntervalSince1970: Double(index))).insert(db)
            }
            if boundOld { try PGPIdentityTable.set(db, accountId: account, address: account, key: old) }
        }
        let center = PGPCenter(database: q, enabled: true, secrets: MemorySecretKeys(),
                               makeEngine: { _ in engine }, forgetSendPermission: { _ in })
        return (center, q)
    }

    private func bound(_ q: DatabaseQueue) throws -> PGPKeyReference? {
        let account = self.account
        return try q.read { try PGPIdentityTable.identities($0, accountId: account)[account] }
    }

    func testAKeyThatCannotSignIsNotBound() async throws {
        let engine = FakeOpenPGPEngine()
        engine.importable = [summary(old, signs: false), summary(new, .expired)]
        let (center, q) = try makeCenter(engine, boundOld: false)
        await center.bindImportedKeys(accountId: account, sendingAddresses: [account], environment: [:])
        XCTAssertNil(try bound(q))
        XCTAssertEqual(PGPIdentityTable.bindableAddresses(summary(new, signs: false), sending: [account]), [])
    }

    /// A key imported before DreaMail re-protected keys made elsewhere
    /// (DEC-230) can't sign yet: it is not bound, and a binding to it is
    /// taken over by a key that can sign.
    func testAKeyStillToReprotectIsNotBoundAndIsReplaced() async throws {
        var unprotected = summary(old)
        unprotected.needsReprotection = true
        let engine = FakeOpenPGPEngine()
        engine.importable = [unprotected]
        let (center, q) = try makeCenter(engine, boundOld: false)
        await center.bindImportedKeys(accountId: account, sendingAddresses: [account], environment: [:])
        XCTAssertNil(try bound(q))

        let other = FakeOpenPGPEngine()
        other.importable = [unprotected, summary(new)]
        let (replacing, boundQ) = try makeCenter(other, boundOld: true)
        await replacing.bindImportedKeys(accountId: account, sendingAddresses: [account], environment: [:])
        XCTAssertEqual(try bound(boundQ), new)
    }

    func testAnUnusableBindingIsTakenOverAndAUsableOneKept() async throws {
        for (oldState, expected) in [((PGPKeyValidity.expired, true), new), ((.valid, false), new),
                                     ((.revoked, true), new),
                                     // Not known to be unusable: the user decides.
                                     ((.unsupported, false), old), ((.broken, false), old),
                                     ((.maybeRevoked, true), old),
                                     ((.valid, true), old)] {
            let engine = FakeOpenPGPEngine()
            engine.importable = [summary(old, oldState.0, signs: oldState.1), summary(new)]
            let (center, q) = try makeCenter(engine, boundOld: true)
            await center.bindImportedKeys(accountId: account, sendingAddresses: [account], environment: [:])
            XCTAssertEqual(try bound(q), expected, "old key \(oldState)")
        }
    }

    /// The file says valid, the stored copy, which stays, does not.
    func testAKeyStoredAsNotValidIsNotBoundByAnImport() async throws {
        for (validity, binds) in [(PGPKeyValidity.expired, false), (.revoked, false), (.maybeRevoked, false), (.valid, true)] {
            let engine = FakeOpenPGPEngine()
            engine.importable = [summary(new, validity)]
            let (center, _) = try makeCenter(engine, boundOld: false)
            let plan = await center.plannedBindings(for: [summary(new)], accountId: account, sendingAddresses: [account])
            XCTAssertEqual(plan?.bindings.map(\.key), binds ? [new] : [], "\(validity)")
        }
    }

    /// A name the stored certificate does not have, e.g. revoked since the
    /// file was made, binds no address.
    func testANameTheStoredCertificateLacksIsNotBound() async throws {
        let engine = FakeOpenPGPEngine()
        var stored = summary(new)
        stored.userIDs = ["Ann <other@x.com>"]
        engine.importable = [stored]
        let (center, _) = try makeCenter(engine, boundOld: false)
        for (key, binds) in [(new, false), (PGPKeyReference(fingerprint: "CCCC3333"), true)] {
            let plan = await center.plannedBindings(for: [summary(key)], accountId: account, sendingAddresses: [account])
            XCTAssertEqual(plan?.bindings.map(\.key), binds ? [key] : [])
        }
    }

    func testTheImportReplacesOnlyTheKeysItWasToldCannotSign() async throws {
        let q = try DatabaseQueue()
        try AppDatabase.migrator.migrate(q)
        let account = self.account, old = self.old
        try await q.write { db in
            try Account(id: account, displayName: account, historyId: nil, lastSyncAt: nil,
                        senderName: "").insert(db)
        }
        var store = DatabasePGPKeyStore(accountId: account, database: q, secrets: MemorySecretKeys(),
                                        passphrases: PGPPassphrases())
        try await store.addCertificates([PGPArmoredKey(key: old, armored: Data("CERT old\n".utf8)),
                                         PGPArmoredKey(key: new, armored: Data("CERT new\n".utf8))])
        try await store.addSecretKeys([PGPArmoredKey(key: old, armored: Data("SECRET old\n".utf8))])
        try await q.write { try PGPIdentityTable.set($0, accountId: account, address: account, key: old) }
        store.identityBindings = [new: [account]]
        store.replaceableKeys = [old.fingerprint]
        try await store.addSecretKeys([PGPArmoredKey(key: new, armored: Data("SECRET new\n".utf8))])
        XCTAssertEqual(try bound(q), new)
    }
}

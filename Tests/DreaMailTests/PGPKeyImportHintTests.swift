import XCTest

/// A secret-key import the engine calls malformed carries the GnuPG hint
/// (rpgp/rpgp#901); a public-key import does not.
final class PGPKeyImportHintTests: XCTestCase {

    func testMalformedSecretImportShowsTheHintAfterTheGenericLine() {
        for error in [PGPEngineError.malformed as Error, PGPOutboundError.malformed] {
            let text = PGPErrorText.message(error, secretImport: true)
            XCTAssertTrue(text.hasPrefix("That file holds no key DreaMail can use.\n"))
            XCTAssertTrue(text.contains("gpg --passwd"))
            XCTAssertTrue(text.contains("gpg --armor --export-secret-keys"))
        }
    }

    func testMalformedPublicImportHasNoHint() {
        for error in [PGPEngineError.malformed as Error, PGPOutboundError.malformed] {
            XCTAssertEqual(PGPErrorText.message(error), "That file holds no key DreaMail can use.")
        }
    }

    func testOtherSecretImportErrorsHaveNoHint() {
        XCTAssertFalse(PGPErrorText.message(PGPEngineError.tooLarge, secretImport: true).contains("gpg"))
    }

    /// The stored copy is at fault, not the file; and what deleting a
    /// revoked key loses is said before.
    func testAnUnreadableStoredKeySaysWhatToDo() {
        for (validity, says) in [(PGPKeyValidity.valid, nil), (.expired, nil), (.revoked, "It is revoked:"),
                                 (.maybeRevoked, "It may be revoked:"), (.unsupported, "can’t tell whether it was revoked"),
                                 (.broken, "can’t tell whether it was revoked")] as [(PGPKeyValidity, String?)] {
            let stored = PGPErrorText.message(PGPStoredKeyUnreadable(validity: validity), secretImport: true)
            XCTAssertTrue(stored.contains("stored copy") && stored.contains("Delete the key"), stored)
            XCTAssertFalse(stored.contains("file"), stored)
            let key = PGPKeySummary(key: PGPKeyReference(fingerprint: "AAAA"), userIDs: [], hasSecretKey: false,
                                    created: nil, expires: nil, validity: validity)
            for text in [stored, PGPErrorText.deletion(of: key)] {
                XCTAssertEqual(text.contains("revoked"), says != nil, text)
                if let says { XCTAssertTrue(text.contains(says), text) }
            }
        }
    }

    /// Keys kept over an older copy are not said to be imported, unless
    /// their secret half was.
    func testAnImportSaysWhatItKept() {
        func key(_ validity: PGPKeyValidity = .valid, kept: Bool = false, secret: Bool = false) -> PGPKeySummary {
            var key = PGPKeySummary(key: PGPKeyReference(fingerprint: "AAAA"), userIDs: [], hasSecretKey: secret,
                                    created: nil, expires: nil, validity: validity)
            key.keptOverOlderCopy = kept
            return key
        }
        let older = "The copy in the file is older than the one DreaMail has, so the stored one was kept. "
            + "If the owner retired or changed the key, delete it first, then import the file again."
        XCTAssertEqual(PGPErrorText.imported([key()]), "Imported 1 key.")
        XCTAssertEqual(PGPErrorText.imported([key(kept: true)]), older)
        XCTAssertEqual(PGPErrorText.imported([key(kept: true, secret: true)]), "Imported 1 key. " + older)
        let mixed = PGPErrorText.imported([key(), key(), key(.revoked), key(kept: true)])
        XCTAssertTrue(mixed.hasPrefix("Imported 3 keys. Revoked, expired or unsupported: 1."), mixed)
        XCTAssertTrue(mixed.contains("Older in the file than in DreaMail: 1."), mixed)
    }
}

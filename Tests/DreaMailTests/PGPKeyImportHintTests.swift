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
}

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
        let plain = PGPErrorText.message(PGPStoredKeyUnreadable(mayBeRevoked: false), secretImport: true)
        XCTAssertTrue(plain.contains("stored copy") && plain.contains("Delete the key"), plain)
        XCTAssertFalse(plain.contains("file") || plain.contains("revoked"), plain)
        XCTAssertTrue(PGPErrorText.message(PGPStoredKeyUnreadable(mayBeRevoked: true)).contains("may be revoked"))
        for (validity, warns) in [(PGPKeyValidity.valid, false), (.revoked, true), (.maybeRevoked, true)] {
            let key = PGPKeySummary(key: PGPKeyReference(fingerprint: "AAAA"), userIDs: [], hasSecretKey: false,
                                    created: nil, expires: nil, validity: validity)
            XCTAssertEqual(PGPErrorText.deletion(of: key).contains("revoked"), warns, "\(validity)")
        }
    }
}

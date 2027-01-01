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

    /// A key is said to be imported only where the file changed something.
    func testAnImportSaysWhatItDid() {
        func key(_ validity: PGPKeyValidity = .valid, unchanged: Bool = false, secret: Bool = false,
                 secretKept: Bool = false) -> PGPKeySummary {
            var key = PGPKeySummary(key: PGPKeyReference(fingerprint: "AAAA"), userIDs: [], hasSecretKey: secret,
                                    created: nil, expires: nil, validity: validity)
            key.certificateUnchanged = unchanged
            key.secretHalfKept = secretKept
            return key
        }
        let kept = "The secret key in the file lacks a part of the one on this Mac, so the stored one was kept. "
            + "Keep the file if it holds a part this Mac doesn’t have."
        XCTAssertEqual(PGPErrorText.imported([key()]), "Imported 1 key.")
        XCTAssertEqual(PGPErrorText.imported([key(unchanged: true)]), "DreaMail already has everything in that file.")
        XCTAssertEqual(PGPErrorText.imported([key(unchanged: true, secret: true)]), "Imported 1 key.")
        XCTAssertEqual(PGPErrorText.imported([key(unchanged: true, secretKept: true)]), kept)
        XCTAssertEqual(PGPErrorText.imported([key(secretKept: true)]), "Imported 1 key. " + kept)
        var refused = key()
        refused.notUpdated = true
        XCTAssertTrue(PGPErrorText.imported([key(), refused]).hasPrefix("Imported 1 key. Not updated,"))
        XCTAssertTrue(PGPErrorText.imported([key(.revoked, unchanged: true)]).hasPrefix("Revoked, expired or unsupported: 1."))
        let mixed = PGPErrorText.imported([key(), key(), key(.revoked), key(unchanged: true), key(unchanged: true, secretKept: true)])
        XCTAssertTrue(mixed.hasPrefix("Imported 3 keys. Revoked, expired or unsupported: 1."), mixed)
        XCTAssertTrue(mixed.contains("nothing new in the file: 1.") && mixed.contains("on this Mac: 1."), mixed)
        XCTAssertTrue(PGPErrorText.imported([refused]).contains("also deletes its secret key"))
        XCTAssertTrue(PGPErrorText.imported([refused]).contains(": AAAA. "), "no name: the fingerprint alone")
        // The owner of a key chooses its names: they cannot forge the text.
        refused.userIDs = ["Bob\n\u{202E}Imported"]
        XCTAssertTrue(PGPErrorText.imported([refused]).contains(": AAAA (Bob⟨U+000A⟩⟨U+202E⟩Imported). "))
    }
}

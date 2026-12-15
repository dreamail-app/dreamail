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
}

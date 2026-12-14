import XCTest

/// Settings → OpenPGP keys: the key type offered in "Generate key…" and
/// the algorithm line in each key's details.
final class PGPKeyAlgorithmTests: XCTestCase {

    private func key(_ algorithms: [String], version: Int?) -> PGPKeySummary {
        var key = PGPKeySummary(key: PGPKeyReference(fingerprint: "AAAA"), userIDs: [], hasSecretKey: false,
                                created: nil, expires: nil, validity: .valid)
        key.algorithms = algorithms
        key.version = version
        return key
    }

    func testAlgorithmLine() {
        XCTAssertEqual(PGPKeyAlgorithms.text(for: key(["Ed25519", "X25519"], version: 6)), "Ed25519 / X25519 · v6")
        XCTAssertEqual(PGPKeyAlgorithms.text(for: key(["Ed25519", "Ed25519", "X25519"], version: 6)),
                       "Ed25519 / X25519 · v6", "each algorithm once")
        XCTAssertEqual(PGPKeyAlgorithms.text(for: key(["ECDSA", "ECDH"], version: 6)), "ECDSA / ECDH · v6")
        XCTAssertEqual(PGPKeyAlgorithms.text(for: key(["RSA", "RSA"], version: 4)), "RSA · v4")
        XCTAssertEqual(PGPKeyAlgorithms.text(for: key(["EdDSALegacy", "unknown_99"], version: 4)),
                       "EdDSALegacy / Unknown algorithm · v4")
        XCTAssertEqual(PGPKeyAlgorithms.text(for: key(["Ed25519"], version: nil)), "Ed25519")
        XCTAssertNil(PGPKeyAlgorithms.text(for: key([], version: 6)), "nothing stated, nothing shown")
    }

    func testKeyTypeChoices() {
        XCTAssertEqual(PGPKeyProfile.modern.title, "Ed25519 / X25519 (recommended)")
        XCTAssertEqual(PGPKeyProfile.nistCurves.title, "NIST P-256")
        XCTAssertEqual(PGPKeyProfile.v4Compatible.title, "Ed25519 / Cv25519")
        XCTAssertEqual(PGPKeyProfile.initialChoice(in: [.nistCurves, .modern]), .modern)
        XCTAssertEqual(PGPKeyProfile.initialChoice(in: [.v4Compatible, .nistCurves, .modern]), .modern,
                       "v6 stays the default when v4 is offered")
        XCTAssertEqual(PGPKeyProfile.initialChoice(in: [.nistCurves]), .nistCurves)
        XCTAssertNil(PGPKeyProfile.initialChoice(in: []))
        // The library's names for the profiles, as sent in the options.
        XCTAssertEqual(PGPKeyProfile.modern.rawValue, "modern")
        XCTAssertEqual(PGPKeyProfile.nistCurves.rawValue, "nist_curves")
        XCTAssertEqual(PGPKeyProfile.v4Compatible.rawValue, "v4_compatible")
    }

    func testVersionChoices() {
        XCTAssertEqual([PGPKeyProfile.modern, .nistCurves, .v4Compatible].map(\.keyVersion), [6, 6, 4])
        XCTAssertEqual(PGPKeyProfile.versionTitle(6), "v6 (recommended)")
        XCTAssertEqual(PGPKeyProfile.versionTitle(4), "v4 (for GnuPG users)")
    }
}

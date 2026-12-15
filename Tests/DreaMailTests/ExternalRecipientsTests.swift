import XCTest

final class ExternalRecipientsTests: XCTestCase {
    private let internalSet = ExternalRecipients.internalDomains(
        account: "Me@Example.com", aliases: ["me@alias.example", "x@münchen.de"])!

    func testPersonalAccountsHaveNoInternalDomains() {
        XCTAssertNil(ExternalRecipients.internalDomains(account: "a@gmail.com", aliases: []))
        XCTAssertNil(ExternalRecipients.internalDomains(account: "a@GoogleMail.com", aliases: []))
        XCTAssertNil(ExternalRecipients.internalDomains(account: "nonsense", aliases: []))
    }

    func testOwnAndAliasDomainsAreInternalCaseInsensitively() {
        let ext = ExternalRecipients.external(
            ["a@EXAMPLE.com", "Bo <b@alias.example>", "c@other.org"], internalDomains: internalSet)
        XCTAssertEqual(ext, ["c@other.org"])
    }

    func testSubdomainIsExternal() {
        XCTAssertEqual(ExternalRecipients.external(["a@sub.example.com"], internalDomains: internalSet),
                       ["a@sub.example.com"])
    }

    func testIDNSpellingsMatch() {
        XCTAssertTrue(ExternalRecipients.external(
            ["a@xn--mnchen-3ya.de", "b@MÜNCHEN.de"], internalDomains: internalSet).isEmpty)
    }

    func testTrailingDotIsTheSameDomain() {
        XCTAssertTrue(ExternalRecipients.external(["a@example.com."], internalDomains: internalSet).isEmpty)
    }

    func testMalformedAddressesAreNotMarked() {
        XCTAssertTrue(ExternalRecipients.external(
            ["nope", "a@", "@x.org", "a b@x.org"], internalDomains: internalSet).isEmpty)
    }

    func testBannerWording() {
        XCTAssertNil(ExternalRecipients.banner([]))
        XCTAssertEqual(ExternalRecipients.banner(["Ann <a@x.org>", "A@X.org"]),
                       "a@x.org is outside your organization")
        XCTAssertEqual(ExternalRecipients.banner(["a@x.org", "b@x.org"]),
                       "2 recipients are outside your organization")
    }
}

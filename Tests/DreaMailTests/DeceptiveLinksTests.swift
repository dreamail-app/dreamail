import XCTest

/// DEC-219: deceptive links and sender impersonation, as Gmail web warns.
final class DeceptiveLinksTests: XCTestCase {
    // MARK: Deceptive links

    func testTextNamingAnotherSiteIsDeceptive() {
        XCTAssertTrue(DeceptiveLink.isDeceptive(text: "paypal.com/login", href: "https://evil.example/x"))
        XCTAssertTrue(DeceptiveLink.isDeceptive(text: "https://www.paypal.com", href: "https://paypal.com.evil.example/"))
        // An IP-literal destination is another site too.
        XCTAssertTrue(DeceptiveLink.isDeceptive(text: "www.bank.co.uk", href: "http://192.0.2.1/"))
        // `co.uk` is one suffix: two different sites under it differ.
        XCTAssertTrue(DeceptiveLink.isDeceptive(text: "bank.co.uk", href: "https://other.co.uk/"))
    }

    func testSameSiteSubdomainsAreFine() {
        XCTAssertFalse(DeceptiveLink.isDeceptive(text: "paypal.com", href: "https://www.paypal.com/signin"))
        XCTAssertFalse(DeceptiveLink.isDeceptive(text: "www.bank.co.uk/help", href: "https://secure.bank.co.uk/"))
        // Credentials and ports do not change the host.
        XCTAssertFalse(DeceptiveLink.isDeceptive(text: "example.com", href: "https://user@example.com:8443/"))
    }

    func testSchemeDoesNotMatter() {
        XCTAssertFalse(DeceptiveLink.isDeceptive(text: "https://example.com", href: "http://example.com/"))
        XCTAssertFalse(DeceptiveLink.isDeceptive(text: "http://example.com", href: "https://example.com/"))
        XCTAssertTrue(DeceptiveLink.isDeceptive(text: "http://example.com", href: "http://example.org/"))
    }

    func testTrailingPunctuationAndCase() {
        XCTAssertEqual(DeceptiveLink.claimedHost("PayPal.com."), "paypal.com")
        XCTAssertEqual(DeceptiveLink.claimedHost("(www.example.com/a)"), "www.example.com")
        XCTAssertEqual(DeceptiveLink.claimedHost("<b>example.com</b>!"), "example.com")
        XCTAssertFalse(DeceptiveLink.isDeceptive(text: "example.com.", href: "https://example.com./"))
    }

    func testIDNAndPunycode() {
        // Unicode text and its punycode destination are the same site.
        XCTAssertFalse(DeceptiveLink.isDeceptive(text: "münchen.de", href: "https://xn--mnchen-3ya.de/"))
        // A Cyrillic "а" in the destination is another site than the text.
        XCTAssertTrue(DeceptiveLink.isDeceptive(text: "apple.com", href: "https://\u{0430}pple.com/"))
        XCTAssertEqual(DeceptiveLink.host(ofURL: "https://\u{0430}pple.com/"), "xn--pple-43d.com")
        // A percent-encoded host is decoded before comparing.
        XCTAssertTrue(DeceptiveLink.isDeceptive(text: "example.com", href: "https://%65vil.example/"))
    }

    func testTextWithoutAnAddressIsNotDeceptive() {
        for text in ["Click here", "Sign in", "", "unsubscribe", "report.pdf", "v1.2",
                     "support@example.com", "see example.com today"] {
            XCTAssertNil(DeceptiveLink.claimedHost(text), text)
            XCTAssertFalse(DeceptiveLink.isDeceptive(text: text, href: "https://evil.example/"), text)
        }
        // Only web links: a mailto destination is not judged.
        XCTAssertFalse(DeceptiveLink.isDeceptive(text: "example.com", href: "mailto:a@evil.example"))
    }

    func testDeceptiveHostsInHTML() {
        let html = """
            <p><a href="https://evil.example/a">paypal.com</a>
            <a href="https://evil.example/b">Click here</a>
            <a href="https://www.example.com/">example.com</a>
            <a href="other.example/x">www.bank.com</a>
            <a href="https://x.test/?a=1&amp;b=2"><span>shop.example.org</span></a>
            <a href="//relative.example/x">www.bank.com</a>
            <a href="https://spl&#10;it.example/">www.bank.com</a></p>
            """
        XCTAssertEqual(DeceptiveLink.deceptiveHosts(inHTML: html), [
            "evil.example": "paypal.com",
            "other.example": "www.bank.com",
            "x.test": "shop.example.org",
            "relative.example": "www.bank.com",
            "split.example": "www.bank.com",
        ])
    }

    func testHoverLabelMarksDeceptiveLink() {
        XCTAssertEqual(LinkHoverLabel.parse("https://evil.example/", text: "paypal.com")?.deceptive, true)
        XCTAssertEqual(LinkHoverLabel.parse("https://evil.example/", text: "Click here")?.deceptive, false)
        XCTAssertEqual(LinkHoverLabel.parse("https://evil.example/")?.deceptive, false)
    }

    // MARK: Sender impersonation

    private func signal(_ from: String, replyTo: String? = nil, auth: Bool? = nil,
                        own: Set<String> = ["me@example.com"]) -> SenderImpersonation.Signal? {
        SenderImpersonation.signal(fromHeader: from, replyToHeader: replyTo,
                                   senderAuth: auth, ownAddresses: own)
    }

    func testDisplayNameWithOtherDomainAddress() {
        XCTAssertEqual(signal("\"support@bank.com\" <x@evil.example>"),
                       .nameHasOtherAddress("support@bank.com"))
        XCTAssertEqual(signal("Bank (Support@Bank.com) <x@evil.example>", auth: true),
                       .nameHasOtherAddress("support@bank.com"),
                       "shown for an authenticated sender too")
        // Same site, a bare address, or a plain name: no warning.
        XCTAssertNil(signal("\"help@bank.com\" <noreply@mail.bank.com>"))
        XCTAssertNil(signal("x@evil.example"))
        XCTAssertNil(signal("Jane Doe <jane@example.com>"))
        // Two angle addresses: no mailbox, the whole header is read.
        XCTAssertEqual(signal("Boss <boss@trusted.com> <attacker@evil.example>"),
                       .nameHasOtherAddress("boss@trusted.com"))
        XCTAssertEqual(signal("<attacker@evil.example> <boss@trusted.com>"),
                       .nameHasOtherAddress("attacker@evil.example"))
        // The real address may be one the pattern cannot read: still a warning.
        XCTAssertEqual(signal(#"<"x y"@evil.example> <boss@trusted.com>"#),
                       .nameHasOtherAddress("boss@trusted.com"))
        XCTAssertEqual(signal("<a@évil.example> <boss@trusted.com>"),
                       .nameHasOtherAddress("boss@trusted.com"))
        // A match cut short at a character the pattern cannot read hides
        // the real address: still a warning.
        XCTAssertNotNil(signal("<a@trusted.com.évil.example> <boss@trusted.com>"))
        XCTAssertNotNil(signal("<a@trusted.com_x.evil.example> <boss@trusted.com>"))
        // Every `@` readable and one site: no false alarm (DEC-219), for a
        // carrier address that is no valid mailbox and for an author list.
        XCTAssertNil(signal(#""jane..doe@docomo.ne.jp" <jane..doe@docomo.ne.jp>"#))
        XCTAssertNil(signal("Ann <ann@x-corp.example>, Bob <bob@x-corp.example>"))
        // A broken From with one address warns of nothing.
        XCTAssertNil(signal("Jane (Acme <jane@example.com>"))
    }

    func testReplyToOtherDomainOnlyWhenDMARCFails() {
        let from = "Bank <support@bank.com>"
        XCTAssertEqual(signal(from, replyTo: "Help <help@evil.example>", auth: false),
                       .replyToOtherDomain("help@evil.example"))
        XCTAssertNil(signal(from, replyTo: "help@evil.example", auth: true), "authenticated")
        XCTAssertNil(signal(from, replyTo: "help@evil.example", auth: nil), "no verdict")
        XCTAssertNil(signal(from, replyTo: "help@news.bank.com", auth: false), "same site")
        XCTAssertNil(signal(from, replyTo: "", auth: false))
        XCTAssertEqual(signal(from, replyTo: "a@bank.com, b@evil.example", auth: false),
                       .replyToOtherDomain("b@evil.example"))
    }

    func testNeverForOwnAddresses() {
        XCTAssertNil(signal("\"boss@other.example\" <me@example.com>", replyTo: "x@evil.example",
                            auth: false, own: ["me@example.com"]))
    }

    func testLooksSafeIsPerSender() {
        var stored = ""
        stored = SenderImpersonation.markingSafe("\"a@b.com\" <X@Evil.example>", stored: stored)
        stored = SenderImpersonation.markingSafe("x@evil.example", stored: stored)
        XCTAssertEqual(stored, "x@evil.example")
        XCTAssertTrue(SenderImpersonation.isMarkedSafe("Other <x@evil.example>", stored: stored))
        XCTAssertFalse(SenderImpersonation.isMarkedSafe("y@evil.example", stored: stored))
    }

    /// Quadratic before: 20,000 letters took five seconds, for one From.
    func testALongWordInTheNameIsCheapAndHidesNothing() {
        let start = Date()
        XCTAssertNil(signal("\"\(String(repeating: "a", count: 20_000))\" <a@b.com>"))
        let elapsed = Date().timeIntervalSince(start)
        // Stop here when slow: the longer name would take half an hour.
        guard elapsed < 1.5 else { return XCTFail("\(elapsed) s") }
        XCTAssertEqual(signal("\"\(String(repeating: "a", count: 400_000)) boss@bank.com\" <a@b.com>"),
                       .nameHasOtherAddress("boss@bank.com"))
    }

    func testAnAddressIsFoundWhereverItStandsInTheName() {
        for name in ["Жboss@bank.com", "“boss@bank.com”", "'BOSS@Bank.com", "(x)boss@bank.com",
                     "x@evil.example, boss@bank.com", "x@evil.example@boss@bank.com"] {
            XCTAssertEqual(signal("\"\(name)\" <x@evil.example>"), .nameHasOtherAddress("boss@bank.com"), name)
        }
        // Glued to the address before it.
        XCTAssertEqual(signal("\"x@evil.example_boss@bank.com\" <x@evil.example>"),
                       .nameHasOtherAddress("_boss@bank.com"))
    }
}

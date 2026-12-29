import XCTest

final class LinkHoverTests: XCTestCase {
    func testAnEmptyUrlIsNoLink() {
        XCTAssertNil(LinkHoverLabel.parse(""))
    }

    func testAHttpsLinkShowsHostAndRest() {
        let label = LinkHoverLabel.parse("https://www.example.com/a/b?x=1#top")
        XCTAssertEqual(label?.prefix, "")
        XCTAssertEqual(label?.host, "www.example.com")
        XCTAssertEqual(label?.rest, "/a/b?x=1#top")
    }

    func testPlainHttpKeepsItsSchemeAndPort() {
        let label = LinkHoverLabel.parse("http://Example.com:8080/x")
        XCTAssertEqual(label?.prefix, "http://")
        XCTAssertEqual(label?.host, "example.com")
        XCTAssertEqual(label?.rest, ":8080/x")
    }

    func testUserInfoTrickShowsTheRealHost() {
        let label = LinkHoverLabel.parse("https://yourbank.com@evil.test/login")
        XCTAssertEqual(label?.host, "evil.test")
        XCTAssertEqual(label?.rest, "/login")
        XCTAssertFalse(label?.rest.contains("yourbank") ?? true)
    }

    func testMixedScriptHostIsPunycode() {
        // Cyrillic "а" then Latin "pple".
        XCTAssertEqual(LinkHoverLabel.displayHost("\u{0430}pple.com"), "xn--pple-43d.com")
        // Already punycode (what WebKit reports) stays as is.
        XCTAssertEqual(LinkHoverLabel.parse("https://xn--pple-43d.com/")?.host, "xn--pple-43d.com")
    }

    func testSingleScriptIdnStaysReadable() {
        XCTAssertEqual(LinkHoverLabel.displayHost("m\u{00FC}nchen.de"), "m\u{00FC}nchen.de")
        XCTAssertEqual(LinkHoverLabel.displayHost("\u{043F}\u{0440}\u{0438}\u{043C}\u{0435}\u{0440}.\u{0440}\u{0444}"),
                       "\u{043F}\u{0440}\u{0438}\u{043C}\u{0435}\u{0440}.\u{0440}\u{0444}")
    }

    func testMailtoShowsTheAddress() {
        let label = LinkHoverLabel.parse("mailto:jane.doe@example.com?subject=Hi")
        XCTAssertEqual(label?.host, "jane.doe@example.com")
        XCTAssertEqual(label?.rest, "")
    }

    func testALongPathIsTruncatedInTheMiddle() {
        let path = "/" + String(repeating: "a", count: 300) + "END"
        let label = LinkHoverLabel.parse("https://example.com" + path)
        XCTAssertEqual(label?.host, "example.com")
        XCTAssertEqual(label?.rest.count, LinkHoverLabel.maxRest)
        XCTAssertTrue(label?.rest.contains("…") ?? false)
        XCTAssertTrue(label?.rest.hasSuffix("END") ?? false)
        XCTAssertTrue(label?.rest.hasPrefix("/aaa") ?? false)
    }

    func testALongHostKeepsItsEnd() {
        let host = "paypal.com." + String(repeating: "x", count: 100) + ".example-evil.com"
        let label = LinkHoverLabel.parse("https://\(host)/p")
        XCTAssertEqual(label?.host.count, LinkHoverLabel.maxHost + 1)
        XCTAssertTrue(label?.host.hasPrefix("…") ?? false)
        XCTAssertTrue(label?.host.hasSuffix(".example-evil.com") ?? false)
    }

    func testOtherSchemesAreShownAsWrittenWithNoHost() {
        for raw in ["javascript:alert(1)", "data:text/html,<b>x</b>", "file:///etc/hosts"] {
            let label = LinkHoverLabel.parse(raw)
            XCTAssertEqual(label?.host, "", raw)
            XCTAssertEqual(label?.prefix, "", raw)
            XCTAssertEqual(label?.rest, raw, raw)
        }
    }

    func testControlAndBidiCharactersAreDropped() {
        let label = LinkHoverLabel.parse("https://example.com/a\u{202E}b\u{0007}c")
        XCTAssertEqual(label?.rest, "/abc")
    }

    // MARK: - Look-alike domains in addresses (DEC-323)

    private let paypal = "p\u{0430}ypal.com" // Cyrillic "а".
    private let paypalASCII = "xn--pypal-4ve.com"
    private let apple = "\u{0430}\u{0440}\u{0440}\u{04CF}\u{0435}.com" // All Cyrillic.
    private let appleASCII = "xn--80ak6aa92e.com"

    private func shown(_ text: String) -> String { LinkHoverLabel.displayAddress(text) }

    func testAMixedAlphabetDomainIsShownInPunycode() {
        XCTAssertEqual(shown("service@\(paypal)"), "service@\(paypalASCII)")
        XCTAssertEqual(shown("service@mail.\(paypal.uppercased())"), "service@mail.\(paypalASCII)")
        XCTAssertEqual(LinkHoverLabel.parse("mailto:service@\(paypal)")?.host, "service@\(paypalASCII)")
    }

    func testAWholeLabelOfLookalikesUnderALatinTLDIsShownInPunycode() {
        XCTAssertEqual(shown("id@\(apple)"), "id@\(appleASCII)")
        XCTAssertEqual(LinkHoverLabel.displayHost(apple), appleASCII, "links share the rule")
        XCTAssertEqual(LinkHoverLabel.displayHost("\(apple)."), "\(appleASCII).")
        // Greek "ορυχ", Armenian "օոս".
        XCTAssertTrue(shown("a@\u{3BF}\u{3C1}\u{3C5}\u{3C7}.com").hasPrefix("a@xn--"))
        XCTAssertTrue(shown("a@\u{585}\u{578}\u{57D}.com").hasPrefix("a@xn--"))
        // "apple.со": a Cyrillic top-level domain that imitates "co".
        XCTAssertTrue(shown("a@apple.\u{441}\u{43E}").hasPrefix("a@apple.xn--"))
        // Under a Cyrillic one, either spelling, the word is an honest one.
        for tld in ["\u{440}\u{444}", "xn--p1ai"] {
            let host = "\u{441}\u{43E}\u{440}.\(tld)"
            XCTAssertEqual(shown("a@\(host)"), "a@\(host)")
        }
    }

    func testHonestInternationalDomainsStayReadable() {
        for host in ["m\u{FC}nchen.de", "mu\u{308}nchen.de", "пример.рф", "пример.com", "παράδειγμα.gr",
                     "中国政府.cn", "日本語テスト.jp", "ラーメン.jp", "한국어.kr", "ไทยน้ำ.com", "مثال.com",
                     "उदाहरण.com", "ישראל.co.il", "paral\u{B7}lel.cat", "łódź.pl", "ışık.com.tr", "አማርኛፍ.com"] {
            XCTAssertEqual(shown("info@\(host)"), "info@\(host)", host)
        }
    }

    func testAsciiTextIsUnchanged() {
        for text in ["Jane <Jane@Example.COM>", "a@paypa1.com", "a@\(appleASCII)", "", "@", "Bob"] {
            XCTAssertEqual(shown(text), text)
        }
    }

    func testAddressesInsideANameOrAHeaderAreShownToo() {
        XCTAssertEqual(shown("me .. x@\(paypal) .. Жанна"), "me .. x@\(paypalASCII) .. Жанна")
        XCTAssertEqual(shown("Жанна <x@\(paypal)>, y@Example.com"), "Жанна <x@\(paypalASCII)>, y@Example.com")
        XCTAssertEqual(shown("Жанна · Zoë"), "Жанна · Zoë")
    }

    func testInvisibleAndCompatibilityCharactersCannotImitateALatinDomain() {
        for host in ["pay\u{200B}pal.com", "pay\u{AD}pal.com", "pay\u{34F}pal.com", "pay\u{202E}pal.com",
                     "paypal.com\u{2215}x.evil.example", "paypal\u{3002}com",
                     "\u{FF50}\u{FF41}\u{FF59}.com", "\u{1D429}\u{1D41A}\u{1D432}.com",
                     "m\u{69}\u{307}crosoft.com", "\u{308}\(paypal)"] {
            let out = shown("a@\(host)")
            XCTAssertTrue(out.unicodeScalars.allSatisfy(\.isASCII) && out.contains("xn--"), out)
        }
    }

    func testHostileInputNeverShowsTheImitation() {
        // Bidirectional controls around the address are dropped.
        XCTAssertEqual(shown("\u{202E}moc\u{2066} <a@b.example> \u{202B}é"), "moc <a@b.example> é")
        // No ASCII form (label or host too long, a character no host has): marked, not shown.
        for host in [String(repeating: "x", count: 64) + ".\(paypal)",
                     String(repeating: "a.", count: 200) + paypal, "x/\(paypal)", "x%\(paypal)"] {
            let out = shown("a@\(host)")
            XCTAssertFalse(out.contains("\u{430}"), host)
            XCTAssertTrue(out.contains("p\u{FFFD}ypal.com"), out)
        }
        XCTAssertEqual(shown("a@@\(paypal)@"), "a@@\(paypalASCII)@")
        _ = shown(String(decoding: [0x61, 0x40, 0xFF, 0xFE, 0x2E, 0x63], as: UTF8.self))
        // Linear in a huge header.
        let start = Date()
        _ = shown(String(repeating: "@\u{430}x.", count: 50_000))
        _ = shown("a@" + String(repeating: "\u{430}x", count: 200_000))
        XCTAssertLessThan(Date().timeIntervalSince(start), 10)
    }

    /// Titles and labels show the ASCII form; what they act on is real.
    func testOnlyTheShownTextChanges() throws {
        let header = "Support <Service@\(paypal)>", real = "service@\(paypal)"
        let action = try XCTUnwrap(ParticipantMenuVIP.action(email: "Service@\(paypal)", vipEmails: [], ownEmails: []))
        XCTAssertEqual(action, .add(email: real))
        XCTAssertEqual(ParticipantMenuVIP.title(for: action), "Add service@\(paypalASCII) to VIPs")
        XCTAssertEqual(ReplyRecipients.compute(from: "a@b.example", replyTo: header, to: "", cc: "",
                                               ownAddresses: [], replyAll: false).to, ["Service@\(paypal)"])
        XCTAssertEqual(MessageParser.emailAddress(header), "Service@\(paypal)")
        XCTAssertEqual(SenderSearch.query(real), "from:\"\(real)\"")

        let item = NotificationContent.MailItem(accountId: "me@example.com", threadId: "t", sender: real, subject: "Hi")
        XCTAssertEqual(NotificationContent.newMail([item], detailAccounts: ["me@example.com"]).first?.title,
                       "service@\(paypalASCII)")
        XCTAssertEqual(NotchPill.mail(item, preview: "", detailed: true, accountTitle: "Me").title,
                       "service@\(paypalASCII)")
        let warning = SenderImpersonation.detail(.replyToOtherDomain(real), fromHeader: "x@\(apple)")
        XCTAssertTrue(warning.contains("came from \(appleASCII), and replies would go to service@\(paypalASCII)."), warning)
        XCTAssertEqual(ListUnsubscribe.confirmationTitle(fromHeader: real),
                       "Unsubscribe from emails from service@\(paypalASCII)?")
    }

    // MARK: - Review of DEC-323

    private func isMarked(_ host: String) -> Bool {
        let out = shown("a@\(host)")
        return out.contains("xn--") && LinkHoverLabel.displayHost(host)?.contains("xn--") == true
    }

    /// Normalizing is quadratic in a run of marks: 200,000 took 35 seconds.
    func testALongRunOfCombiningMarksIsCheap() {
        let marks = String(repeating: "\u{301}\u{323}", count: 200_000)
        let start = Date()
        XCTAssertLessThan(shown("a@x\(marks).com").utf8.count, 1000)
        // After a comment too, where the shown text is compared.
        XCTAssertLessThan(shown("a@(x)x.\(marks)").utf8.count, 1000)
        XCTAssertNil(LinkHoverLabel.displayHost("x\(marks).com"))
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)
    }

    func testDigitsOfAnotherAlphabetAreNotLatin() {
        for host in ["g\u{9E6}\u{9E6}gle.com", "paypal\u{660}com.evil.example", "g\u{ED0}\u{ED0}gle.com"] {
            XCTAssertTrue(isMarked(host), host)
        }
        for host in ["नमस्ते१.com", "ไทย๑.com", "مثال٢.com", "二〇二四.cn"] {
            XCTAssertEqual(shown("a@\(host)"), "a@\(host)")
        }
    }

    func testAKatakanaDotNeedsJapaneseText() {
        for host in ["paypal\u{30FB}com", "paypal\u{30FB}com.evil.example", "1\u{30FB}2.com"] {
            XCTAssertTrue(isMarked(host), host)
        }
        XCTAssertEqual(shown("a@日本・東京.jp"), "a@日本・東京.jp")
        // Latin with Japanese stays marked: `ノ` reads as a slash.
        XCTAssertTrue(isMarked("paypal.com\u{30CE}x.evil.example"))
    }

    func testATopLevelDomainWithAccentsCountsAsLatin() {
        let label = String(apple.dropLast(4))
        for top in ["co\u{1E43}", "c\u{F3}m", "com\u{323}", "com.\u{301}"] {
            XCTAssertTrue(isMarked("\(label).\(top)"), top)
        }
    }

    func testAlphabetsDrawnAsLatinCapitalsAndClickLettersAreMarked() {
        for host in ["paypa\u{1C0}.com", "paypal\u{1C3}.com", "\u{A4D0}\u{A4EE}\u{A4E0}.com",
                     "\u{13A2}\u{13DA}\u{13DE}.com", "\u{2C9F}\u{2CA3}.com", "\u{10404}\u{10413}.com"] {
            XCTAssertTrue(isMarked(host), host)
        }
        for host in ["рука.com", "русь.com"] { XCTAssertFalse(isMarked(host), host) }
    }

    func testTheTextAroundAnAddressIsKept() {
        for text in ["“info@example.com” Support", "«info@example.com» Поддержка", "担当（info@example.com）",
                     "担当（info@example.com）様", "sales@Example.com…", "“john@example.com” via Zoë",
                     "“info@пример.рф”", "'info@пример.рф'", "info@example.com。", "Zoë <a@b.example> (Müller.Büro)",
                     // No dot after the `@`: no address.
                     "Jürgen@Büro", "Mario @Caffè Roma", "Bob@Home🏠"] {
            XCTAssertEqual(shown(text), text)
        }
        XCTAssertEqual(shown("“x@\(paypal)”"), "“x@\(paypalASCII)”")
        for host in ["paypal.com\u{2215}x.evil.example", "x.com”\(paypal)", "x'\(paypal)", "paypal.com\u{200B}”"] {
            XCTAssertTrue(shown("a@\(host)").contains("xn--"), host)
        }
    }

    func testACommentOrSpaceBeforeTheDomainIsSkipped() {
        for gap in ["(x)", " ", "((x)y) ", "(a@b.example)", "\r\n\t"] {
            XCTAssertEqual(shown("service@\(gap)\(paypal)"), "service@\(gap)\(paypalASCII)")
        }
    }

    func testTheUnsubscribeAddressAndTheUnblockOfferShowTheASCIIForm() throws {
        let mailto = ListUnsubscribe.Mailto(address: "out@\(paypal)", subject: "", body: "")
        XCTAssertTrue(ListUnsubscribe.confirmationDetail(for: .mailto(mailto)).contains("out@\(paypalASCII)"))
        let thread = MailThread(
            id: "me@example.com:t", accountId: "me@example.com", gmailThreadId: "t", subject: "", snippet: "",
            fromDisplay: "", lastDate: .distantPast, isUnread: false, isStarred: false, inInbox: true,
            inTrash: false, labelIds: "INBOX", snoozeUntil: nil, participants: "", messageCount: 1,
            hasAttachment: false, reminderAt: nil, inSent: false, fromEmail: "x@\(paypal)", allFromEmails: "")
        let offer = try XCTUnwrap(UnblockOffer([thread], own: { _ in [] }, isBlocked: { _ in true }))
        XCTAssertEqual(offer.senders, ["x@\(paypal)"])
        XCTAssertTrue(offer.text.hasPrefix("x@\(paypalASCII) is still blocked"))
    }

    func testALookalikeWithoutARealDotIsStillMarked() {
        for dot in ["\u{2219}", "\u{A78F}", "\u{2E31}", "\u{2E33}", "\u{2D9}", "\u{1427}", "\u{16EB}", "\u{701}",
                    "\u{2CF9}", "\u{203B}", ""] {
            let out = shown("a@p\u{430}ypal\(dot)com")
            XCTAssertTrue(out.hasPrefix("a@xn--"), out)
        }
        // Punctuation alone, with no other alphabet.
        XCTAssertTrue(shown("a@paypal\u{203B}com").hasPrefix("a@xn--"))
        XCTAssertEqual(shown("a@p\u{430}ypal"), "a@xn--pypal-4ve")
        // After a comment, or other text, only a dot makes a domain.
        XCTAssertTrue(shown("a@(x)p\u{430}ypal\u{A78F}com").contains("xn--"))
        XCTAssertEqual(shown("a@b.example (Zoë) ABCотдел"), "a@b.example (Zoë) ABCотдел")
    }

    func testAnEmojiAfterAnAddressIsKept() {
        for tail in ["🎉", "🎉🎉", "❤️", "👍🏽", "🏳️‍🌈", "™", "→"] {
            XCTAssertEqual(shown("info@example.com\(tail)"), "info@example.com\(tail)")
            XCTAssertEqual(shown("x@\(paypal)\(tail)"), "x@\(paypalASCII)\(tail)")
        }
        // An invisible character with no emoji, or a symbol inside, is the domain's.
        for host in ["paypal.com\u{200D}", "pay\u{200D}pal.com🎉", "paypal.com\u{200D}🎉", "paypal.com\u{2215}x.evil.example"] {
            XCTAssertTrue(shown("a@\(host)").contains("xn--"), host)
        }
    }

    func testACombiningSlashIsMarked() {
        for slash in ["\u{337}", "\u{338}"] { XCTAssertTrue(isMarked("paypal.com\(slash)evil.example")) }
    }
}

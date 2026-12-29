import XCTest

/// "Couldn't upload an offline draft: Gmail API error 400 (invalidArgument):
/// Invalid To header". Compose chips are free text and went into the To
/// header as they were; Gmail refuses the whole draft (or send) for one
/// malformed mailbox. Each case below once produced a header Gmail refuses.
final class AddressHeaderTests: XCTestCase {
    private func to(_ list: String) -> String? { AddressHeader.line("To", list) }

    // MARK: - Incomplete or malformed addresses (a chip while typing)

    func testIncompleteAddressesAreNotMailboxes() {
        for text in ["mario@", "mario", "@example.com", "mario@example", "mario@.com",
                     "mario@example.", "mario@@example.com", "mario rossi@example.com",
                     "a..b@example.com", ".a@example.com", "a.@example.com",
                     "m@-example.com", "m@example-.com", "m@1.2.3.4", "m@exa mple.com",
                     "<mario@>", "Mario <mario@>", "Mario <m@example.com> trailing"] {
            XCTAssertFalse(AddressHeader.isValidMailbox(text), text)
        }
    }

    func testValidAddresses() {
        for text in ["mario@example.com", "mario.rossi+tag@mail.example.com",
                     "o'brien@example.com", "\"john doe\"@example.com", "x@example.co.uk",
                     "Mario Rossi <mario@example.com>", "mario@example.com (Mario Rossi)"] {
            XCTAssertTrue(AddressHeader.isValidMailbox(text), text)
        }
    }

    /// The reported error: a half-typed chip next to a real one.
    func testInvalidEntryIsLeftOutAndTheRestStays() {
        XCTAssertEqual(to("mario@, anna@example.com"), "To: anna@example.com")
        XCTAssertEqual(AddressHeader.invalid("mario@, anna@example.com"), ["mario@"])
    }

    /// Nothing valid: no `To:` line at all rather than an empty or broken one.
    func testOnlyInvalidEntriesGiveNoLine() {
        XCTAssertNil(to("mario@"))
        XCTAssertNil(to(""))
        XCTAssertNil(to(" , ; "))
    }

    // MARK: - Display names

    func testNameWithCommaIsQuoted() {
        XCTAssertEqual(to("\"Rossi, Mario\" <mario@example.com>"),
                       "To: \"Rossi, Mario\" <mario@example.com>")
    }

    func testNameWithSpecialsIsQuotedAndEscaped() {
        XCTAssertEqual(AddressHeader.render(.init(name: "Ann \"Lab\" (R&D); Team", address: "a@example.com")),
                       "\"Ann \\\"Lab\\\" (R&D); Team\" <a@example.com>")
        XCTAssertEqual(AddressHeader.render(.init(name: "Back\\slash", address: "b@example.com")),
                       "\"Back\\\\slash\" <b@example.com>")
        XCTAssertEqual(to("Dr. A. Lee <a@example.com>"), "To: \"Dr. A. Lee\" <a@example.com>")
    }

    func testPlainNameStaysPlain() {
        XCTAssertEqual(to("Mario Rossi <mario@example.com>"), "To: Mario Rossi <mario@example.com>")
    }

    func testNonASCIINameIsRFC2047Encoded() throws {
        let line = try XCTUnwrap(to("José Pérez <jose@example.com>"))
        XCTAssertEqual(line, "To: =?UTF-8?B?\(Data("José Pérez".utf8).base64EncodedString())?= <jose@example.com>")
        XCTAssertTrue(line.unicodeScalars.allSatisfy(\.isASCII))
    }

    /// Long non-ASCII names: several encoded words of at most 75 characters,
    /// split between characters, never inside one.
    func testLongNonASCIINameSplitsIntoShortEncodedWords() throws {
        let name = String(repeating: "Ζαχαρίας Παπαδόπουλος ", count: 4)
            .trimmingCharacters(in: .whitespaces)
        let words = AddressHeader.encodedWords(name).split(separator: " ")
        XCTAssertGreaterThan(words.count, 1)
        var decoded = ""
        for word in words {
            XCTAssertLessThanOrEqual(word.count, 75)
            XCTAssertTrue(word.hasPrefix("=?UTF-8?B?") && word.hasSuffix("?="))
            let b64 = word.dropFirst(10).dropLast(2)
            decoded += try XCTUnwrap(Data(base64Encoded: String(b64)).flatMap { String(data: $0, encoding: .utf8) })
        }
        XCTAssertEqual(decoded, name)
    }

    func testNameSameAsAddressIsDropped() {
        XCTAssertEqual(to("mario@example.com <mario@example.com>"), "To: mario@example.com")
    }

    func testFromWithUnquotedCommaStaysOneMailbox() {
        XCTAssertEqual(AddressHeader.fromLine("Rossi, Mario <mario@example.com>"),
                       "From: \"Rossi, Mario\" <mario@example.com>")
    }

    /// `\"` inside a quoted name does not end it: one mailbox, not three.
    func testEscapedQuoteInNameKeepsOneMailbox() {
        let list = #""<a@example.com>\", hidden@example.net, \"y" <good@example.com>"#
        XCTAssertEqual(AddressHeader.entries(list).compactMap(\.mailbox).map(\.address),
                       ["good@example.com"])
    }

    /// A name with an unterminated quote does not swallow the entries after
    /// it, and is itself no mailbox (Gmail refuses it).
    func testUnterminatedQuoteDoesNotSwallowTheList() {
        XCTAssertEqual(to("\"Mario <mario@example.com>, anna@example.com"), "To: anna@example.com")
        XCTAssertEqual(AddressHeader.invalid("\"Mario <mario@example.com>, anna@example.com"),
                       ["\"Mario <mario@example.com>"])
    }

    // MARK: - Quotes and comments that do not balance (security review 2026-12-19)

    /// The reported case: `<a@example.com> (()` left a comment open in the
    /// joined To list and swallowed the next chip, which was then not sent
    /// to, and Send's check missed it.
    func testOpenCommentChipIsInvalidAndDoesNotSwallowTheNext() {
        XCTAssertFalse(AddressHeader.isValidMailbox("<a@example.com> (()"))
        XCTAssertTrue(AddressHeader.isValidMailbox("b@example.com (b)"))
        let joined = "<a@example.com> ((), b@example.com (b)"
        XCTAssertEqual(AddressHeader.entries(joined).map(\.text), ["<a@example.com> (()", "b@example.com (b)"])
        XCTAssertEqual(AddressHeader.invalid(joined), ["<a@example.com> (()"])
        XCTAssertEqual(RecipientCheck.firstInvalid(to: joined, cc: "", bcc: "")?.text, "<a@example.com> (()")
        XCTAssertEqual(to(joined), "To: b <b@example.com>")
    }

    func testUnbalancedChipsAreInvalid() {
        for text in ["\"Ann <a@example.com>", "Ann\" <a@example.com>", "a@example.com (b",
                     "a@example.com (b))", "a@example.com )", "<a@example.com> (x", "Ann) <a@example.com>",
                     "\"Ann\\\" <a@example.com>", "a@example.com (x \\)", "<a@example.com> (x) (y)",
                     "a@example.com (x) y", "x < y <a@example.com>", "Ann <a@example.com> >"] {
            XCTAssertFalse(AddressHeader.isValidMailbox(text), text)
        }
    }

    func testBalancedNestedAndEscapedChipsStayValid() {
        XCTAssertEqual(AddressHeader.mailbox("a@example.com (x (y) z)")?.address, "a@example.com")
        XCTAssertEqual(AddressHeader.mailbox("<a@example.com> (x \\) y)")?.address, "a@example.com")
        XCTAssertEqual(AddressHeader.mailbox(#""Ann \" (" <a@example.com>"#),
                       .init(name: "Ann \" (", address: "a@example.com"))
        XCTAssertEqual(AddressHeader.mailbox(#""a(b"@example.com (N)"#)?.address, #""a(b"@example.com"#)
    }

    /// Two invalid chips that balance each other once joined (`(` in one,
    /// `)` in the next) read as one valid mailbox: the compose check reads
    /// each chip alone, so Send still refuses.
    func testChipCheckReadsEachChipAlone() {
        let chips = ["a@example.com (", "b@example.com )"]
        XCTAssertEqual(RecipientCheck.firstInvalid(chips: chips, cc: [], bcc: [])?.text, "a@example.com (")
        XCTAssertNil(RecipientCheck.firstInvalid(chips: ["a@example.com"], cc: ["B <b@example.com>"], bcc: []))
        XCTAssertEqual(RecipientCheck.firstInvalid(chips: [], cc: [], bcc: ["x"])?.field, "Bcc")
    }

    /// Valid chips joined parse back to exactly their addresses.
    func testValidChipsJoinedGiveExactlyTheirAddresses() {
        let chips = ["\"Last, First\" <a@example.com>", "b@example.com (B; c@example.com)",
                     "Odd <\"x<y>,z\"@example.com>", "<d@example.com> (d (e) \\) f)", "e@example.com"]
        for chip in chips { XCTAssertTrue(AddressHeader.isValidMailbox(chip), chip) }
        XCTAssertEqual(AddressHeader.entries(chips.joined(separator: ", ")).compactMap(\.mailbox?.address),
                       ["a@example.com", "b@example.com", "\"x<y>,z\"@example.com", "d@example.com", "e@example.com"])
    }

    /// An undone send's chips come back as they went in (`splitAddresses`
    /// once toggled at an escaped quote and split inside a comment).
    func testSplitAddressesReadsTheListAsTheSendPathDoes() {
        let chips = [#""Ann \", B" <a@example.com>"#, "b@example.com (x, y)", "c@example.com"]
        XCTAssertEqual(MessageParser.splitAddresses(chips.joined(separator: ", ")), chips)
    }

    /// The chip, the reading pane and the send path read the same address.
    func testMessageParserAgreesWithTheSendParser() {
        for text in ["Ann <a@example.com>", "a@example.com (Ann)", "\"B <b@x.example>\" <a@example.com>",
                     "<a@example.com> (<b@x.example>)", "Odd <\"a<b>c\"@example.com>"] {
            XCTAssertEqual(MessageParser.emailAddress(text), AddressHeader.mailbox(text)?.address, text)
            XCTAssertEqual(TokenAddressEditing.chipAddress(text), AddressHeader.mailbox(text)?.address, text)
        }
    }

    // MARK: - Line breaks and control characters

    func testLineBreaksSeparateEntriesAndCannotInjectHeaders() {
        let line = to("c@example.com\r\nX-Injected: 1")
        XCTAssertEqual(line, "To: c@example.com")
    }

    func testControlCharactersInNameBecomeSpaces() {
        XCTAssertEqual(to("Ann\u{0007}\tLee <a@example.com>"), "To: Ann Lee <a@example.com>")
        XCTAssertFalse(AddressHeader.isValidMailbox("a\u{0007}b@example.com"))
    }

    // MARK: - Separators

    func testEmptyEntriesAndTrailingSeparatorsAreDropped() {
        XCTAssertEqual(to("a@example.com,, b@example.com, ;"), "To: a@example.com, b@example.com")
        XCTAssertEqual(AddressHeader.invalid("a@example.com,, b@example.com,"), [])
    }

    func testSemicolonSeparatesAndCommaInsideQuotesDoesNot() {
        XCTAssertEqual(to("a@example.com; \"B, C\" <b@example.com>"),
                       "To: a@example.com, \"B, C\" <b@example.com>")
    }

    /// An empty group (`undisclosed-recipients:;`) is no mailbox.
    func testEmptyGroupIsLeftOut() {
        XCTAssertNil(to("undisclosed-recipients:;"))
        XCTAssertEqual(to("undisclosed-recipients:;, a@example.com"), "To: a@example.com")
    }

    // MARK: - Folding

    func testLongListIsFoldedBetweenMailboxes() throws {
        let list = (1...8).map { "Person \($0) <person.number\($0)@example.com>" }
            .joined(separator: ", ")
        let line = try XCTUnwrap(to(list))
        let physical = line.components(separatedBy: "\r\n")
        XCTAssertGreaterThan(physical.count, 1)
        for (i, part) in physical.enumerated() {
            XCTAssertLessThanOrEqual(part.utf8.count, 78, part)
            if i > 0 { XCTAssertTrue(part.hasPrefix(" "), "a folded line starts with white space") }
            XCTAssertEqual(part.components(separatedBy: "<").count,
                           part.components(separatedBy: ">").count, "never folded inside <…>")
        }
        // Unfolding gives the list back.
        XCTAssertEqual(line.replacingOccurrences(of: "\r\n", with: ""),
                       "To: " + (1...8).map { "Person \($0) <person.number\($0)@example.com>" }
                           .joined(separator: ", "))
    }

    /// A quoted name longer than a line stays whole on one physical line.
    func testFoldNeverBreaksAQuotedName() {
        let line = "To: \"" + String(repeating: "a b ", count: 30) + "\" <a@example.com>"
        let folded = AddressHeader.fold(line)
        XCTAssertEqual(folded.replacingOccurrences(of: "\r\n", with: ""), line)
        for part in folded.components(separatedBy: "\r\n") {
            XCTAssertEqual(part.filter { $0 == "\"" }.count % 2, 0, part)
        }
    }

    // MARK: - International addresses

    func testIDNDomainGoesOutAsPunycode() {
        XCTAssertEqual(to("anna@bücher.example"), "To: anna@xn--bcher-kva.example")
        XCTAssertEqual(AddressHeader.asciiDomain("münchen.example"), "xn--mnchen-3ya.example")
        XCTAssertEqual(AddressHeader.asciiDomain("例え.example"), "xn--r8jz45g.example")
        XCTAssertEqual(AddressHeader.asciiDomain("Example.COM"), "Example.COM")
    }

    /// RFC 6531/6532: a Unicode local part is an address; it goes out as
    /// UTF-8 (no ASCII form exists).
    func testUnicodeLocalPartIsValid() {
        XCTAssertTrue(AddressHeader.isValidMailbox("José <josé@example.com>"))
        XCTAssertEqual(to("josé@example.com"), "To: josé@example.com")
    }

    func testPunycodeVectorsFromRFC3492() {
        // RFC 3492 §7.1 (A) Arabic (Egyptian) and (L) 3年B組金八先生.
        XCTAssertEqual(Punycode.encode("ليهمابتكلموشعربي؟"), "egbpdaj6bu4bxfgehfvwxn")
        XCTAssertEqual(Punycode.encode("3年b組金八先生"), "3b-ww4c5e180e575a65lsy2b")
    }

    // MARK: - The message as a whole

    func testMessageLeavesInvalidRecipientsOutOfEveryAddressHeader() {
        let raw = MIMEBuilder.build(from: "Ann <ann@example.com>", to: "mario@, b@example.com",
                                    cc: "mario", bcc: "@example.com", subject: "s", bodyText: "b")
        let text = String(decoding: raw, as: UTF8.self)
        let lines = text.components(separatedBy: "\r\n")
        XCTAssertTrue(lines.contains("To: b@example.com"))
        XCTAssertFalse(lines.contains { $0.hasPrefix("Cc:") })
        XCTAssertFalse(lines.contains { $0.hasPrefix("Bcc:") })
        XCTAssertFalse(text.contains("mario@,"))
    }

    // MARK: - Send check (Gmail's message)

    func testSendCheckNamesTheFirstInvalidEntryAndField() {
        XCTAssertNil(RecipientCheck.firstInvalid(to: "a@example.com", cc: "", bcc: ""))
        let bad = RecipientCheck.firstInvalid(to: "a@example.com", cc: "mario@", bcc: "x")
        XCTAssertEqual(bad, RecipientCheck.Invalid(field: "Cc", text: "mario@"))
        XCTAssertEqual(bad?.errorDescription,
                       "The address “mario@” in the “Cc” field was not recognized. "
                       + "Please make sure that all addresses are properly formed.")
    }

    /// Comparing text is quadratic in a run of combining marks: 40,000 took
    /// four seconds in each parser. Honest text of any length is untouched.
    func testALongRunOfCombiningMarksIsBounded() {
        let marks = String(repeating: "\u{301}\u{323}", count: 100_000)
        let start = Date()
        XCTAssertEqual(MessageParser.emailAddress("Zoe\(marks) <zoe@example.com>"), "zoe@example.com")
        XCTAssertLessThan(MessageParser.displayName(fromHeader: "Zoe\(marks) <zoe@example.com>").utf8.count, 1000)
        _ = MessageParser.emailAddress("a@x\(marks).com")
        _ = AddressHeader.entries("a@x\(marks).com, b@example.com")
        _ = SenderImpersonation.signal(fromHeader: "a@x\(marks).com", replyToHeader: "b@x\(marks).com",
                                       senderAuth: false, ownAddresses: [])
        XCTAssertLessThan(Date().timeIntervalSince(start), 5)

        let name = String(repeating: "Việt Ngữ नमस्ते שָׁלוֹם 👨‍👩‍👧 e\u{301}\u{323} ", count: 100)
        XCTAssertEqual(AddressHeader.bounded(name).unicodeScalars.map(\.value), name.unicodeScalars.map(\.value))
    }
}

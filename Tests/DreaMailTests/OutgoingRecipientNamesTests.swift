import XCTest

/// Gmail writes the name its chip shows in To, Cc and Bcc
/// (`First Last <addr>`). Names come from contacts and from headers of
/// incoming mail, which a sender writes: no name may add, change or drop a
/// recipient, or break the header.
final class OutgoingRecipientNamesTests: XCTestCase {
    private let names = ["a@example.com": "Ann Lee", "b@example.com": "Lee, Bob",
                         "c@example.com": "José Pérez"]

    private func naming(_ list: String, _ table: [String: String]? = nil) -> String {
        AddressHeader.naming(list) { (table ?? names)[$0] }
    }

    /// The addresses `line` writes for `list`, read back from the header.
    private func sent(_ list: String) -> [String] {
        guard let line = AddressHeader.line("To", list) else { return [] }
        return AddressHeader.entries(String(line.dropFirst(4)).replacingOccurrences(of: "\r\n", with: ""))
            .compactMap(\.mailbox?.address)
    }

    func testChipsGetTheNameTheyShowEncodedAsNeeded() throws {
        let list = naming("a@example.com, b@example.com, c@example.com")
        let line = try XCTUnwrap(AddressHeader.line("To", list))
        XCTAssertEqual(line.replacingOccurrences(of: "\r\n", with: ""),
                       "To: Ann Lee <a@example.com>, \"Lee, Bob\" <b@example.com>, "
                       + "=?UTF-8?B?\(Data("José Pérez".utf8).base64EncodedString())?= <c@example.com>")
        XCTAssertEqual(sent(list), ["a@example.com", "b@example.com", "c@example.com"])
    }

    func testNoNameKnownIsTheBareAddress() {
        XCTAssertEqual(naming("z@example.com"), "z@example.com")
        XCTAssertEqual(naming("a@example.com", ["a@example.com": "  "]), "a@example.com")
        XCTAssertEqual(naming("a@example.com", ["a@example.com": "A@Example.com"]), "a@example.com")
    }

    /// A chip with a name of its own (pasted) keeps it; an entry that is no
    /// mailbox stays as typed (Send refuses it, the draft keeps it red).
    func testOwnNamesAndInvalidEntriesStay() {
        XCTAssertEqual(naming("Pasted Name <a@example.com>, a@example.com (Mine), mario@"),
                       "Pasted Name <a@example.com>, a@example.com (Mine), mario@")
    }

    /// A draft keeps red chips: a stray quote or bracket next to a named
    /// mailbox must not cut that mailbox apart (`"Anna, "Rossi, Mario"
    /// <rossi@…>` read as three invalid pieces). Such a list stays unnamed;
    /// the draft keeps every valid recipient and Send refuses the red chip.
    func testStrayQuoteOrBracketNextToANamedMailboxKeepsIt() {
        let table = ["rossi@example.com": "Rossi, Mario", "b@example.com": "Lee, Bob"]
        for chips in [["\"Anna", "rossi@example.com"], ["\"Anna", "b@example.com"],
                      ["a@example.com (", "b@example.com"], ["Ann) <a@example.com>", "rossi@example.com"]] {
            let list = naming(chips.joined(separator: ", "), table)
            let valid = chips[1]
            // Draft path: the header keeps the valid recipient, the red
            // chip travels in its own header (`DraftRecipients`).
            XCTAssertEqual(sent(list), [valid], chips.description)
            XCTAssertEqual(AddressHeader.entries(list).compactMap(\.mailbox?.address), [valid], chips.description)
            XCTAssertEqual(AddressHeader.invalid(list), [chips[0]], chips.description)
            // Send path: refused before anything is built.
            XCTAssertEqual(RecipientCheck.firstInvalid(chips: chips, cc: [], bcc: [])?.text, chips[0])
            XCTAssertEqual(RecipientCheck.firstInvalid(to: list, cc: "", bcc: "")?.text, chips[0])
        }
        // A list that balances is named, red chips and all.
        XCTAssertEqual(naming("mario@, b@example.com", table), "mario@, \"Lee, Bob\" <b@example.com>")
    }

    /// Every hostile name gives a header that reads back as exactly the one
    /// intended address, also after RFC 2047; a name that cannot be written
    /// safely is left out.
    func testHostileNamesNeverChangeTheRecipients() {
        let hostile = ["Eve <eve@evil.example>", "Eve, eve@evil.example", "Eve; eve@evil.example",
                       "\"Eve\" <eve@evil.example>", "Eve\\", "Eve\\\" <eve@evil.example>", "eve@evil.example",
                       "Eve (x", "Eve ) <eve@evil.example>", "=?UTF-8?B?PGV2ZUBldmlsLmV4YW1wbGU+?=",
                       "Évè <eve@evil.example>, \"x\\", "Eve\r\nBcc: eve@evil.example", "Eve\nX: y",
                       "Eve\0", "Eve\u{7}", "Eve\u{202E}lave", "Eve\u{2028}Bcc: eve@evil.example",
                       String(repeating: "Ä", count: 300), String(repeating: "\"", count: 100)]
        for name in hostile {
            let list = naming("a@example.com, b@example.com", ["a@example.com": name])
            XCTAssertEqual(sent(list), ["a@example.com", "b@example.com"], name)
            let line = AddressHeader.line("To", list) ?? ""
            XCTAssertFalse(line.unicodeScalars.contains {
                CharacterSet.controlCharacters.contains($0) && $0 != "\r" && $0 != "\n"
            }, name)
            // Folds only: every line break is CRLF followed by white space.
            XCTAssertFalse(line.replacingOccurrences(of: "\r\n ", with: "").contains { $0 == "\r" || $0 == "\n" }, name)
        }
    }

    func testUnsafeNamesAreLeftOut() {
        for name in ["Eve\r\nBcc: eve@evil.example", "Eve\0", "Eve\u{202E}", "Eve\t",
                     String(repeating: "a", count: AddressHeader.maxNameBytes + 1)] {
            XCTAssertNil(AddressHeader.safeName(name, for: "a@example.com"), name)
            XCTAssertEqual(naming("a@example.com", ["a@example.com": name]), "a@example.com", name)
        }
        XCTAssertEqual(AddressHeader.safeName("  Ann   Lee ", for: "a@example.com"), "Ann Lee")
    }

    /// Specials are quoted, never written bare: `<`, `>`, `,`, `;`, `"`,
    /// `\`, `@` stay inside the display name.
    func testSpecialsStayInsideTheName() throws {
        let name = "Eve <e@x.example>, \"q\" \\ ; @"
        let list = naming("a@example.com", ["a@example.com": name])
        let mailbox = try XCTUnwrap(AddressHeader.entries(list).first?.mailbox)
        XCTAssertEqual(mailbox, .init(name: name, address: "a@example.com"))
        let line = try XCTUnwrap(AddressHeader.line("To", list))
        XCTAssertEqual(line, #"To: "Eve <e@x.example>, \"q\" \\ ; @" <a@example.com>"#)
    }

    /// An ASCII name that looks like an encoded word is quoted, so a
    /// reader does not decode it into something else.
    func testEncodedWordLookalikeIsQuoted() {
        XCTAssertEqual(AddressHeader.phrase("=?UTF-8?B?QQ==?="), "\"=?UTF-8?B?QQ==?=\"")
    }

    /// The name goes only into the header: the SMTP envelope reads the
    /// addresses of the built message.
    func testSMTPEnvelopeHasAddressesOnly() throws {
        let raw = MIMEBuilder.build(from: "Me <me@example.com>",
                                    to: naming("a@example.com, b@example.com"), cc: naming("c@example.com"),
                                    bcc: "", subject: "s", bodyText: "b")
        let envelope = try GmailSMTP.envelope(of: raw)
        XCTAssertEqual(envelope.recipients, ["a@example.com", "b@example.com", "c@example.com"])
    }

    /// Reopening a draft written with names gives the same chips as before:
    /// the addresses, the names shown from the contacts.
    func testDraftReopensWithTheSameChips() {
        let header = AddressHeader.line("To", naming("a@example.com, b@example.com, c@example.com"))!
        XCTAssertEqual(DraftRecipients.chips(String(header.dropFirst(4))),
                       ["a@example.com", "b@example.com", "c@example.com"])
    }

    /// Both envelopes the store builds (send, scheduled, undo, signed,
    /// alias SMTP; Gmail drafts and the Outbox) name the recipients.
    func testEveryOutgoingEnvelopeNamesTheRecipients() throws {
        let compose = try ForkIdentityTests.repoFile("Sources/DreaMail/App/MailStore+Compose.swift")
        XCTAssertEqual(compose.components(separatedBy: "MIMEBuilder.Envelope(").count - 1, 2)
        XCTAssertEqual(compose.components(separatedBy: "to: namedRecipients(to, accountId: accountId), "
                                          + "cc: namedRecipients(cc, accountId: accountId),").count - 1, 2)
        XCTAssertEqual(compose.components(separatedBy: "bcc: namedRecipients(bcc, accountId: accountId)").count - 1, 2)
    }

    /// The chip and the header take a mined name only when the address gave
    /// it itself or the user wrote it (`nameFromSelf`), never a stranger's.
    func testRecipientNameTakesOnlyAVouchedMinedName() throws {
        let compose = try ForkIdentityTests.repoFile("Sources/DreaMail/App/MailStore+Compose.swift")
        let start = try XCTUnwrap(compose.range(of: "func recipientName(_ chip: String, accountId: String?) -> String? {"))
        let body = compose[start.upperBound...].prefix(400)
        XCTAssertTrue(body.contains("$0.nameFromSelf && $0.email.caseInsensitiveCompare(address) == .orderedSame"))
        XCTAssertEqual(compose.components(separatedBy: "contacts.first").count - 1, 1)
    }
}

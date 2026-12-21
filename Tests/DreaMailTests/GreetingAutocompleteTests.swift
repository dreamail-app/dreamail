import XCTest

final class GreetingAutocompleteTests: XCTestCase {

    // MARK: - firstName

    func testFirstNameSplitsOnWhitespace() {
        XCTAssertEqual(GreetingAutocomplete.firstName(of: "Alice Smith"), "Alice")
        XCTAssertEqual(GreetingAutocomplete.firstName(of: "  Bob  "), "Bob")
        XCTAssertEqual(GreetingAutocomplete.firstName(of: ""), "")
        XCTAssertEqual(GreetingAutocomplete.firstName(of: "   "), "")
        // Tabs / non-breaking-ish whitespace, not only literal space.
        XCTAssertEqual(GreetingAutocomplete.firstName(of: "Ann\tLee"), "Ann")
    }

    // MARK: - "Last, First" display names

    func testLastFirstDisplayNameGreetsFirstName() {
        func check(_ header: String, _ first: String, _ full: String,
                   line: UInt = #line) {
            XCTAssertEqual(GreetingAutocomplete.recipientFirstName(
                token: "m@example.com", contactName: nil, headerName: header), first, line: line)
            XCTAssertEqual(GreetingAutocomplete.recipientFullName(
                token: "m@example.com", contactName: nil, headerName: header), full, line: line)
        }
        check("Rossi, Mario", "Mario", "Mario Rossi")
        check("Rossi, Mario Luigi", "Mario", "Mario Luigi Rossi")
        // Suffixes and titles are dropped, in both languages.
        check("Mario Rossi, PhD", "Mario", "Mario Rossi")
        check("John Smith, Jr.", "John", "John Smith")
        check("Mario Rossi, Ph.D.", "Mario", "Mario Rossi")
        check("Rossi, Dott.", "Rossi", "Rossi")
        check("Rossi, Mario, PhD", "Mario", "Mario Rossi")
        // Company forms too.
        check("Acme, Inc.", "Acme", "Acme")
        // Two commas without a suffix stay as they are; no trailing comma.
        check("Rossi, Mario, Luigi", "Rossi", "Rossi, Mario, Luigi")
        XCTAssertEqual(GreetingAutocomplete.firstName(of: "Rossi, Mario"), "Rossi")
        XCTAssertEqual(GreetingAutocomplete.firstName(of: "Rossi;"), "Rossi")
        // Through the token's own display name.
        XCTAssertEqual(GreetingAutocomplete.recipientFirstName(
            token: "\"Rossi, Mario\" <m@example.com>", contactName: nil), "Mario")
        // A lone comma gives no name at all.
        XCTAssertEqual(GreetingAutocomplete.recipientFirstName(
            token: "m@example.com", contactName: nil, headerName: ",", guessFromAddress: false), "")
    }

    // MARK: - usable names / recipient resolution

    func testUsablePersonNameRejectsEmailShaped() {
        XCTAssertTrue(GreetingAutocomplete.isUsablePersonName("Alice"))
        XCTAssertTrue(GreetingAutocomplete.isUsablePersonName("John Doe"))
        XCTAssertFalse(GreetingAutocomplete.isUsablePersonName(""))
        XCTAssertFalse(GreetingAutocomplete.isUsablePersonName("   "))
        XCTAssertFalse(GreetingAutocomplete.isUsablePersonName("John@ormoni.bio"))
        XCTAssertFalse(GreetingAutocomplete.isUsablePersonName("john@x.com"))
    }

    func testUsablePersonNameRejectsRoleMailboxes() {
        XCTAssertFalse(GreetingAutocomplete.isUsablePersonName("Backoffice"))
        XCTAssertFalse(GreetingAutocomplete.isUsablePersonName("backoffice"))
        XCTAssertFalse(GreetingAutocomplete.isUsablePersonName("Customer Support"))
        XCTAssertFalse(GreetingAutocomplete.isUsablePersonName("Support Team"))
        XCTAssertFalse(GreetingAutocomplete.isUsablePersonName("no-reply"))
        XCTAssertFalse(GreetingAutocomplete.isUsablePersonName("Notifications"))
        // Real people still pass.
        XCTAssertTrue(GreetingAutocomplete.isUsablePersonName("Jordan"))
        XCTAssertTrue(GreetingAutocomplete.isUsablePersonName("Supportive Sue"))
    }

    func testRecipientFirstNamePrefersContactOverLocalPart() {
        XCTAssertEqual(
            GreetingAutocomplete.recipientFirstName(
                token: "john@ormoni.bio", contactName: "John Casey"),
            "John")
    }

    func testRecipientFirstNamePrefersLastSenderHeader() {
        // Reply To is bare email; From header on the message being replied to
        // carries the real name — prefer that over a contact local-part guess.
        XCTAssertEqual(
            GreetingAutocomplete.recipientFirstName(
                token: "john@ormoni.bio",
                contactName: nil,
                headerName: "John Casey"),
            "John")
        // Header wins over a weaker contact when both usable.
        XCTAssertEqual(
            GreetingAutocomplete.recipientFirstName(
                token: "j@x.com",
                contactName: "J",
                headerName: "Jordan Lee"),
            "Jordan")
    }

    func testRecipientFirstNameFallsBackWhenHeaderIsRole() {
        // Shared-mailbox From, but contact has the real person.
        XCTAssertEqual(
            GreetingAutocomplete.recipientFirstName(
                token: "ops@company.com",
                contactName: "Priya Sharma",
                headerName: "Support"),
            "Priya")
    }

    func testUsablePersonNameRejectsRFC2047EncodedWords() {
        XCTAssertFalse(GreetingAutocomplete.isUsablePersonName(
            "=?UTF-8?B?Sm9obiBDYXNleQ==?="))
    }

    func testRecipientFirstNameRejectsEmailShapedContact() {
        // contact.name was the bare address (MessageParser.displayName on a
        // From without angle brackets). Email-shaped contact is unusable, and
        // a single-word local part gives no guess (see nameFromLocalPart).
        XCTAssertEqual(
            GreetingAutocomplete.recipientFirstName(
                token: "John@ormoni.bio", contactName: "John@ormoni.bio"),
            "")
        XCTAssertEqual(
            GreetingAutocomplete.recipientFirstName(
                token: "john@ormoni.bio", contactName: "john@ormoni.bio"),
            "")
    }

    func testRecipientFirstNameSuppressesBackoffice() {
        // Shared mailbox From: "Backoffice <ops@company.com>" — no ghost.
        XCTAssertEqual(
            GreetingAutocomplete.recipientFirstName(
                token: "ops@company.com",
                contactName: "Backoffice",
                headerName: "Backoffice"),
            "")
        // Bare role local-part also yields no greeting (no fabricated name).
        XCTAssertEqual(
            GreetingAutocomplete.recipientFirstName(
                token: "backoffice@company.com", contactName: nil),
            "")
    }

    func testRecipientFirstNameFromAngleBracketToken() {
        XCTAssertEqual(
            GreetingAutocomplete.recipientFirstName(
                token: "Alice Smith <alice@x.com>", contactName: nil),
            "Alice")
        XCTAssertEqual(
            GreetingAutocomplete.recipientFirstName(
                token: "Alice <alice@x.com>", contactName: nil),
            "Alice")
    }

    func testRecipientFirstNameIgnoresBareAddressLocalPart() {
        // Bare address not in contacts must not invent "Hi Tomconerly," /
        // "Hi John," from a single-word local-part (first.last is covered below).
        XCTAssertEqual(
            GreetingAutocomplete.recipientFirstName(
                token: "tomconerly@gmail.com", contactName: nil, headerName: nil),
            "")
        XCTAssertEqual(
            GreetingAutocomplete.recipientFirstName(
                token: "jdoe@x.com", contactName: nil, headerName: nil),
            "")
    }

    func testLocalPartFirstLastGivesName() {
        func first(_ t: String) -> String {
            GreetingAutocomplete.recipientFirstName(token: t, contactName: nil)
        }
        func full(_ t: String) -> String {
            GreetingAutocomplete.recipientFullName(token: t, contactName: nil)
        }
        XCTAssertEqual(first("giulia.verdi@university.example"), "Giulia")
        XCTAssertEqual(full("giulia.verdi@university.example"), "Giulia Verdi")
        XCTAssertEqual(first("tom_conerly@example.com"), "Tom")
        XCTAssertEqual(first("Anna.Rossi+news@example.com"), "Anna")
        XCTAssertEqual(first("anna-maria.rossi@example.com"), "Anna")
        XCTAssertEqual(full("anna-maria.rossi@example.com"), "Anna Maria Rossi")
        XCTAssertEqual(first("José.García@example.com"), "José")
        XCTAssertEqual(full("José.García@example.com"), "José García")
        XCTAssertEqual(first("<anna.rossi@example.com>"), "Anna")
        // Surname first: the given name leads. Both or none known: first token.
        XCTAssertEqual(first("rossi.anna@example.com"), "Anna")
        XCTAssertEqual(full("rossi.anna@example.com"), "Anna Rossi")
        XCTAssertEqual(first("verdi.giulia@example.com"), "Giulia")
        XCTAssertEqual(first("maria.de.luca@example.com"), "Maria")
        XCTAssertEqual(full("maria.de.luca@example.com"), "Maria De Luca")
        XCTAssertEqual(first("zanzibar.quux@example.com"), "Zanzibar")
        XCTAssertEqual(first("marco.luca@example.com"), "Marco")
        // A surname that is not a listed given name must not lead.
        XCTAssertEqual(first("rossi.luca@example.com"), "Luca")
        XCTAssertEqual(first("luca.rossi@example.com"), "Luca")
        XCTAssertEqual(first("ahmed.lee@example.com"), "Ahmed")
        XCTAssertEqual(first("rossi.anna@example.com"), "Anna")
        XCTAssertEqual(full("rossi.anna.maria@example.com"), "Anna Maria Rossi")
        XCTAssertEqual(first("rossi.anna.maria@example.com"), "Anna")
        // Names that look like role labels stay usable in a display name.
        XCTAssertEqual(first("Steve Jobs <sj@example.com>"), "Steve")
        XCTAssertEqual(first("Anna Care <ac@example.com>"), "Anna")
    }

    func testIsCompleteAddress() {
        XCTAssertTrue(GreetingAutocomplete.isCompleteAddress("anna.rossi@un.example"))
        for t in ["anna.rossi@un.", "anna.rossi@un", "anna.rossi", "a.b@"] {
            XCTAssertFalse(GreetingAutocomplete.isCompleteAddress(t), t)
        }
        // A dotless domain still matches a contact name, but is never guessed from.
        XCTAssertEqual(GreetingAutocomplete.recipientFirstName(
            token: "bob.lane@localhost", contactName: "Robert Lane", guessFromAddress: false), "Robert")
        XCTAssertEqual(GreetingAutocomplete.recipientFirstName(
            token: "giulia.verdi@un", contactName: nil, guessFromAddress: false), "")
    }

    func testLocalPartRefusals() {
        for t in ["tomconerly@example.com", "j.doe@example.com", "jdoe@example.com",
                  "info.office@example.com", "no-reply@example.com",
                  "mario2.rossi@example.com", "123.456@example.com",
                  "@example.com", "elena.rossi2@example.com", "anna.2024@example.com",
                  "web.1@example.com", "no.reply@example.com", "do.not.reply@example.com",
                  "segreteria.didattica@example.com", "customer.care@example.com",
                  "anna+rossi@example.com", "steve.jobs@example.com", "anna.care@example.com", "de.luca@example.com", "di.maria@example.com", "\"anna.rossi\"@example.com", "Support <anna.rossi@example.com>"] {
            XCTAssertEqual(GreetingAutocomplete.recipientFirstName(token: t, contactName: nil),
                           "", t)
        }
    }

    func testLocalPartLosesToRealNames() {
        let t = "anna.rossi@example.com"
        XCTAssertEqual(GreetingAutocomplete.recipientFirstName(
            token: t, contactName: "Annalisa Verdi"), "Annalisa")
        XCTAssertEqual(GreetingAutocomplete.recipientFirstName(
            token: t, contactName: "Annalisa Verdi", headerName: "Anny Bianchi"), "Anny")
        XCTAssertEqual(GreetingAutocomplete.recipientFirstName(
            token: "Anny <anna.rossi@example.com>", contactName: nil), "Anny")
    }

    func testGhostAfterCiaoForBareFirstLastAddress() {
        let token = "giulia.verdi@university.example"
        let s = GreetingAutocomplete.suggestion(
            authoredBody: "Ciao ", caretUTF16: 5,
            firstName: GreetingAutocomplete.recipientFirstName(token: token, contactName: nil),
            fullName: GreetingAutocomplete.recipientFullName(token: token, contactName: nil),
            language: .italian)
        XCTAssertEqual(s?.full, "Ciao Giulia, ")
    }

    func testRecipientFirstNameEmptyWhenNothingUsable() {
        // Local part is empty-ish after parse? Bare "@host" is junk.
        XCTAssertEqual(
            GreetingAutocomplete.recipientFirstName(
                token: "@x.com", contactName: nil),
            "")
    }

    func testPersonFromBareLocalPartTitleCases() {
        // person(from:) still fabricates for non-greeting callers; greetings
        // must not use that path (see testRecipientFirstNameIgnoresBare…).
        let p = GreetingAutocomplete.person(from: "john.doe@x.com")
        XCTAssertEqual(p.name, "John Doe")
        XCTAssertEqual(p.email, "john.doe@x.com")
        XCTAssertNil(GreetingAutocomplete.explicitDisplayName(from: "john.doe@x.com"))
        XCTAssertEqual(
            GreetingAutocomplete.explicitDisplayName(from: "Alice <alice@x.com>"),
            "Alice")
    }

    // MARK: - person(from:nameByEmail:) for snippet expansion

    func testPersonFromMapResolvesBareAddress() {
        // Reply To/Bcc tokens are bare after MessageParser.emailAddress strips
        // display names; map recovers the real name for {bcc_first_name}.
        let map = ["jrsykes@berkeley.edu": "Jeffrey Sykes"]
        let p = GreetingAutocomplete.person(
            from: "jrsykes@berkeley.edu", nameByEmail: map)
        XCTAssertEqual(p.name, "Jeffrey Sykes")
        XCTAssertEqual(p.email, "jrsykes@berkeley.edu")
        XCTAssertEqual(GreetingAutocomplete.firstName(of: p.name), "Jeffrey")
    }

    func testPersonFromMapFallsBackToLocalPartWhenMissing() {
        let p = GreetingAutocomplete.person(
            from: "jrsykes@berkeley.edu", nameByEmail: [:])
        XCTAssertEqual(p.name, "Jrsykes")
        XCTAssertEqual(p.email, "jrsykes@berkeley.edu")
    }

    func testPersonFromMapKeepsAngleBracketDisplayName() {
        // Explicit token display name wins even when the map disagrees.
        let map = ["alice@x.com": "Map Name"]
        let p = GreetingAutocomplete.person(
            from: "Alice Smith <alice@x.com>", nameByEmail: map)
        XCTAssertEqual(p.name, "Alice Smith")
        XCTAssertEqual(p.email, "alice@x.com")
    }

    func testPersonFromMapRejectsRoleLabel() {
        let map = ["ops@company.com": "Support"]
        let p = GreetingAutocomplete.person(
            from: "ops@company.com", nameByEmail: map)
        XCTAssertEqual(p.name, "Ops")
        XCTAssertEqual(p.email, "ops@company.com")
    }

    func testPersonFromMapIsCaseInsensitiveOnEmail() {
        let map = ["jrsykes@berkeley.edu": "Jeffrey Sykes"]
        let p = GreetingAutocomplete.person(
            from: "JRSykes@Berkeley.EDU", nameByEmail: map)
        XCTAssertEqual(p.name, "Jeffrey Sykes")
        XCTAssertEqual(p.email, "JRSykes@Berkeley.EDU")
    }

    func testNameByEmailHeadersWinOverContacts() {
        let contacts = ["jrsykes@berkeley.edu": "Contact Name"]
        let tokens = ["Jeffrey Sykes <jrsykes@berkeley.edu>"]
        let map = GreetingAutocomplete.nameByEmail(
            headerTokens: tokens, contactEmailToName: contacts)
        XCTAssertEqual(map["jrsykes@berkeley.edu"], "Jeffrey Sykes")
    }

    func testNameByEmailUsesContactsWhenNoHeaderName() {
        let contacts = ["alice@x.com": "Alice Smith"]
        let map = GreetingAutocomplete.nameByEmail(
            headerTokens: ["alice@x.com"], contactEmailToName: contacts)
        XCTAssertEqual(map["alice@x.com"], "Alice Smith")
    }

    // MARK: - tone

    func testToneCasualFromHeyOpener() {
        XCTAssertEqual(
            GreetingAutocomplete.tone(ofPreviousBody: "Hey Ron,\n\nQuick question."),
            .casual)
        XCTAssertEqual(
            GreetingAutocomplete.tone(ofPreviousBody: "yo — are you free?"),
            .casual)
    }

    func testToneFormalFromDearOrHello() {
        XCTAssertEqual(
            GreetingAutocomplete.tone(ofPreviousBody: "Dear Ron,\n\nPlease find attached."),
            .formal)
        XCTAssertEqual(
            GreetingAutocomplete.tone(ofPreviousBody: "Hello Ron,\n\nI hope this finds you well."),
            .formal)
        XCTAssertEqual(
            GreetingAutocomplete.tone(ofPreviousBody: "Hello"),
            .formal)
        XCTAssertEqual(
            GreetingAutocomplete.tone(ofPreviousBody: "Hello!"),
            .formal)
        XCTAssertEqual(
            GreetingAutocomplete.tone(ofPreviousBody: "Thanks.\n\nBest regards,\nAlice"),
            .formal)
    }

    func testToneDoesNotTreatPartyAsCasualTy() {
        // Dropped the "ty!" marker so "party!" / "warranty!" stay neutral.
        XCTAssertEqual(
            GreetingAutocomplete.tone(ofPreviousBody: "The warranty! expires soon."),
            .neutral)
    }

    func testToneNeutralDefaultAndHi() {
        XCTAssertEqual(GreetingAutocomplete.tone(ofPreviousBody: ""), .neutral)
        XCTAssertEqual(
            GreetingAutocomplete.tone(ofPreviousBody: "Hi Ron,\n\nFollowing up on the deck."),
            .neutral)
        XCTAssertEqual(
            GreetingAutocomplete.tone(ofPreviousBody: "Can we move the meeting to 3pm?"),
            .neutral)
    }

    func testToneCasualFromBodySignals() {
        XCTAssertEqual(
            GreetingAutocomplete.tone(ofPreviousBody: "Hi!\n\nlol that was funny haha"),
            .casual)
    }

    // MARK: - empty body → tone-aware default

    func testEmptyBodySuggestsHiName() {
        let s = GreetingAutocomplete.suggestion(
            authoredBody: "", caretUTF16: 0, firstName: "Alice")
        XCTAssertEqual(s?.full, "Hi Alice, ")
        XCTAssertEqual(s?.ghost, "Hi Alice, ")
    }

    func testEmptyBodyCasualSuggestsHey() {
        let s = GreetingAutocomplete.suggestion(
            authoredBody: "", caretUTF16: 0, firstName: "Alice", tone: .casual)
        XCTAssertEqual(s?.full, "Hey Alice, ")
        XCTAssertEqual(s?.ghost, "Hey Alice, ")
    }

    func testEmptyBodyFormalSuggestsHello() {
        let s = GreetingAutocomplete.suggestion(
            authoredBody: "", caretUTF16: 0, firstName: "Alice", tone: .formal)
        XCTAssertEqual(s?.full, "Hello Alice, ")
    }

    func testEmptyFirstNameYieldsNil() {
        XCTAssertNil(GreetingAutocomplete.suggestion(
            authoredBody: "", caretUTF16: 0, firstName: ""))
        XCTAssertNil(GreetingAutocomplete.suggestion(
            authoredBody: "H", caretUTF16: 1, firstName: "  "))
    }

    func testEmailShapedFirstNameYieldsNil() {
        // Defense in depth: even if a caller passes a bad first name, no ghost.
        XCTAssertNil(GreetingAutocomplete.suggestion(
            authoredBody: "", caretUTF16: 0, firstName: "John@ormoni.bio"))
    }

    // MARK: - prefix matching

    func testPartialHiOpener() {
        let s = GreetingAutocomplete.suggestion(
            authoredBody: "H", caretUTF16: 1, firstName: "Alice")
        XCTAssertEqual(s?.full, "Hi Alice, ")
        XCTAssertEqual(s?.ghost, "i Alice, ")
    }

    func testAmbiguousHPrefersHeyWhenCasual() {
        let s = GreetingAutocomplete.suggestion(
            authoredBody: "H", caretUTF16: 1, firstName: "Ron", tone: .casual)
        XCTAssertEqual(s?.full, "Hey Ron, ")
    }

    func testHiWithSpaceSuggestsName() {
        let s = GreetingAutocomplete.suggestion(
            authoredBody: "Hi ", caretUTF16: 3, firstName: "Alice")
        XCTAssertEqual(s?.full, "Hi Alice, ")
        XCTAssertEqual(s?.ghost, "Alice, ")
    }

    func testPartialName() {
        let s = GreetingAutocomplete.suggestion(
            authoredBody: "Hi Al", caretUTF16: 5, firstName: "Alice")
        XCTAssertEqual(s?.full, "Hi Alice, ")
        XCTAssertEqual(s?.ghost, "ice, ")
    }

    func testHeyOpener() {
        let s = GreetingAutocomplete.suggestion(
            authoredBody: "Hey", caretUTF16: 3, firstName: "Alice")
        XCTAssertEqual(s?.full, "Hey Alice, ")
        XCTAssertEqual(s?.ghost, " Alice, ")
    }

    func testHelloOpener() {
        let s = GreetingAutocomplete.suggestion(
            authoredBody: "Hel", caretUTF16: 3, firstName: "Alice")
        XCTAssertEqual(s?.full, "Hello Alice, ")
        XCTAssertEqual(s?.ghost, "lo Alice, ")
    }

    func testCaseInsensitivePrefix() {
        let s = GreetingAutocomplete.suggestion(
            authoredBody: "hi", caretUTF16: 2, firstName: "Alice")
        XCTAssertEqual(s?.full, "Hi Alice, ")
        // Ghost is the template remainder from UTF-16 length 2.
        XCTAssertEqual(s?.ghost, " Alice, ")
    }

    func testCompleteGreetingHidesGhost() {
        XCTAssertNil(GreetingAutocomplete.suggestion(
            authoredBody: "Hi Alice, ", caretUTF16: 10, firstName: "Alice"))
        // Case-insensitive complete also hides.
        XCTAssertNil(GreetingAutocomplete.suggestion(
            authoredBody: "hi alice, ", caretUTF16: 10, firstName: "Alice"))
    }

    // MARK: - gating

    func testCaretNotAtEndHidesGhost() {
        XCTAssertNil(GreetingAutocomplete.suggestion(
            authoredBody: "Hi", caretUTF16: 0, firstName: "Alice"))
        XCTAssertNil(GreetingAutocomplete.suggestion(
            authoredBody: "Hi", caretUTF16: 1, firstName: "Alice"))
    }

    func testCaretPastHeadDoesNotClampIntoGreeting() {
        // Empty authored head + caret inside the quoted tail (UTF-16 offset
        // past head length). Must not clamp to end-of-head and offer Hi Name.
        XCTAssertNil(GreetingAutocomplete.suggestion(
            authoredBody: "", caretUTF16: 5, firstName: "Alice"))
        XCTAssertNil(GreetingAutocomplete.suggestion(
            authoredBody: "Hi", caretUTF16: 40, firstName: "Alice"))
        // Negative caret is also not "at end".
        XCTAssertNil(GreetingAutocomplete.suggestion(
            authoredBody: "", caretUTF16: -1, firstName: "Alice"))
    }

    func testMultilineHeadHidesGhost() {
        XCTAssertNil(GreetingAutocomplete.suggestion(
            authoredBody: "Hi\n", caretUTF16: 3, firstName: "Alice"))
        XCTAssertNil(GreetingAutocomplete.suggestion(
            authoredBody: "Hi Alice, \nMore", caretUTF16: 16, firstName: "Alice"))
    }

    func testNonGreetingPrefixHidesGhost() {
        XCTAssertNil(GreetingAutocomplete.suggestion(
            authoredBody: "Thanks", caretUTF16: 6, firstName: "Alice"))
        XCTAssertNil(GreetingAutocomplete.suggestion(
            authoredBody: "Hi Bob", caretUTF16: 6, firstName: "Alice"))
    }

    func testAmbiguousHPrefersHi() {
        // "H" is a prefix of Hi, Hey, and Hello — Hi wins (opener order).
        let s = GreetingAutocomplete.suggestion(
            authoredBody: "H", caretUTF16: 1, firstName: "Ron")
        XCTAssertEqual(s?.full, "Hi Ron, ")
    }

    func testHePrefersHeyOverHello() {
        let s = GreetingAutocomplete.suggestion(
            authoredBody: "He", caretUTF16: 2, firstName: "Ron")
        XCTAssertEqual(s?.full, "Hey Ron, ")
    }

    // MARK: - apply

    func testApplyingReplacesHeadKeepsTail() {
        let s = GreetingAutocomplete.Suggestion(full: "Hi Alice, ", ghost: "i Alice, ")
        let result = GreetingAutocomplete.applying(
            s, toBody: "H\n\nOn Mon wrote:\nhey", authoredHeadEndUTF16: 1)
        XCTAssertEqual(result.body, "Hi Alice, \n\nOn Mon wrote:\nhey")
        XCTAssertEqual(result.caretUTF16, ("Hi Alice, " as NSString).length)
    }

    func testApplyingOnEmptyBody() {
        let s = GreetingAutocomplete.Suggestion(full: "Hi Alice, ", ghost: "Hi Alice, ")
        let result = GreetingAutocomplete.applying(
            s, toBody: "", authoredHeadEndUTF16: 0)
        XCTAssertEqual(result.body, "Hi Alice, ")
        XCTAssertEqual(result.caretUTF16, 10)
    }

    // MARK: - Italian

    func testLanguageDetectsItalianAndDefaultsToEnglish() {
        XCTAssertEqual(GreetingAutocomplete.language(ofPreviousBody:
            "Ciao Marco, ci vediamo domani alle tre in ufficio per parlare del contratto."), .italian)
        XCTAssertEqual(GreetingAutocomplete.language(ofPreviousBody:
            "Hi Marco, see you tomorrow at three in the office to talk about the contract."), .english)
        XCTAssertEqual(GreetingAutocomplete.language(ofPreviousBody: ""), .english)
    }

    func testItalianToneMarkers() {
        XCTAssertEqual(GreetingAutocomplete.tone(ofPreviousBody: "Gentile Dott. Rossi,\n\nLa contatto per il preventivo."), .formal)
        XCTAssertEqual(GreetingAutocomplete.tone(ofPreviousBody: "Egregio Avvocato,\n\nin allegato."), .formal)
        XCTAssertEqual(GreetingAutocomplete.tone(ofPreviousBody: "Spett.le Ditta,\n\nsegue ordine."), .formal)
        XCTAssertEqual(GreetingAutocomplete.tone(ofPreviousBody: "Buongiorno Marco,\n\nti scrivo per l'ordine."), .formal)
        XCTAssertEqual(GreetingAutocomplete.tone(ofPreviousBody: "Va bene.\n\nLa ringrazio.\nCordiali saluti,\nAnna"), .formal)
        XCTAssertEqual(GreetingAutocomplete.tone(ofPreviousBody: "Ciao Marco,\n\nci sei domani?"), .casual)
        XCTAssertEqual(GreetingAutocomplete.tone(ofPreviousBody: "Il giorno 3 dic 2026 Anna ha scritto:\nCiao!"), .casual)
    }

    func testItalianTemplatesByTone() {
        func full(_ tone: GreetingAutocomplete.Tone) -> [String] {
            GreetingAutocomplete.templates(
                firstName: "Anna", fullName: "Anna Bianchi", tone: tone, language: .italian).prefix(3).map { $0 }
        }
        XCTAssertEqual(full(.casual), ["Ciao Anna, ", "Buongiorno Anna, ", "Gentile Anna Bianchi, "])
        XCTAssertEqual(full(.neutral).first, "Ciao Anna, ")
        XCTAssertEqual(full(.formal), ["Gentile Anna Bianchi, ", "Buongiorno Anna Bianchi, ", "Ciao Anna, "])
        // Full name unknown: first name alone.
        XCTAssertEqual(GreetingAutocomplete.templates(
            firstName: "Anna", tone: .formal, language: .italian).first, "Gentile Anna, ")
    }

    func testItalianPrefixMatching() {
        func s(_ typed: String, _ tone: GreetingAutocomplete.Tone = .neutral) -> GreetingAutocomplete.Suggestion? {
            GreetingAutocomplete.suggestion(
                authoredBody: typed, caretUTF16: (typed as NSString).length,
                firstName: "Anna", fullName: "Anna Bianchi", tone: tone, language: .italian)
        }
        XCTAssertEqual(s("Ge")?.full, "Gentile Anna Bianchi, ")
        XCTAssertEqual(s("Ge")?.ghost, "ntile Anna Bianchi, ")
        XCTAssertEqual(s("Ci")?.full, "Ciao Anna, ")
        XCTAssertEqual(s("bu")?.full, "Buongiorno Anna, ")
        XCTAssertEqual(s("")?.full, "Ciao Anna, ")
        XCTAssertEqual(s("", .formal)?.full, "Gentile Anna Bianchi, ")
        XCTAssertNil(s("Hi"))
    }

    func testRecipientFullNameKeepsWholeName() {
        XCTAssertEqual(GreetingAutocomplete.recipientFullName(
            token: "a@example.com", contactName: nil, headerName: "Anna Bianchi"), "Anna Bianchi")
        XCTAssertEqual(GreetingAutocomplete.recipientFullName(
            token: "a@example.com", contactName: nil, headerName: "Support"), "")
    }

    func testNewMessageLanguageFallbackOrder() {
        let it = "Ciao, ti scrivo per confermare la riunione di domani mattina in ufficio."
        let en = "Hello, I am writing to confirm tomorrow's meeting at the office."
        func lang(_ mail: String?, _ subject: String, _ prefs: [String]) -> GreetingAutocomplete.Language {
            GreetingAutocomplete.language(
                newMessageRecentMail: mail, subject: subject, preferredLanguages: prefs)
        }
        // 1. Recent mail wins over subject and Mac language, both ways.
        XCTAssertEqual(lang(it, "Meeting tomorrow at the office", ["en-US"]), .italian)
        XCTAssertEqual(lang(en, "Riunione di domani in ufficio", ["it-IT"]), .english)
        // 2. No (or too short) recent mail: the subject.
        XCTAssertEqual(lang(nil, "Riunione di domani in ufficio", ["en-US"]), .italian)
        XCTAssertEqual(lang("Ok", "Riunione di domani in ufficio", ["en-US"]), .italian)
        // 3. Subject too short: the Mac's language, English when unsupported or empty.
        XCTAssertEqual(lang(nil, "Ciao", ["it-IT", "en-US"]), .italian)
        XCTAssertEqual(lang(nil, "", ["en-US"]), .english)
        XCTAssertEqual(lang(nil, "", ["de-DE"]), .english)
        XCTAssertEqual(lang(nil, "", []), .english)
    }

    // MARK: - typed opener word + habit default

    private func it(_ typed: String, _ name: String = "Giovanna") -> GreetingAutocomplete.Suggestion? {
        GreetingAutocomplete.suggestion(
            authoredBody: typed, caretUTF16: (typed as NSString).length,
            firstName: name, language: .italian)
    }

    func testTypedItalianWordCompletesWithName() {
        XCTAssertEqual(it("Cara ")?.full, "Cara Giovanna, ")
        XCTAssertEqual(it("Cara ")?.ghost, "Giovanna, ")
        XCTAssertEqual(it("Caro ")?.full, "Caro Giovanna, ")
        XCTAssertEqual(it("Salve ")?.full, "Salve Giovanna, ")
        XCTAssertEqual(it("Cara Gio")?.ghost, "vanna, ")
    }

    func testTypedEnglishWordCompletesWithName() {
        let s = GreetingAutocomplete.suggestion(
            authoredBody: "Dear ", caretUTF16: 5, firstName: "Alice")
        XCTAssertEqual(s?.full, "Dear Alice, ")
        let g = GreetingAutocomplete.suggestion(
            authoredBody: "Good m", caretUTF16: 6, firstName: "Alice")
        XCTAssertEqual(g?.full, "Good morning Alice, ")
    }

    func testPrefixCompletesOnlyWhenUnambiguous() {
        XCTAssertEqual(it("Cara")?.full, "Cara Giovanna, ")
        XCTAssertNil(it("Car"))  // Cara/Caro/Care/Cari: gender is never guessed
        XCTAssertEqual(it("Carissimo")?.full, "Carissimo Giovanna, ")
    }

    func testTypedWordKeepsGenderAndRoleMailboxGetsNoName() {
        XCTAssertEqual(it("Caro ")?.full, "Caro Giovanna, ")
        XCTAssertNil(it("Cara ", "Backoffice"))
    }

    func testHabitGreetingKeepsTheNameAsWritten() {
        func h(_ t: String?) -> String? {
            GreetingAutocomplete.habitGreeting(
                ofSentMail: t, firstName: "Giovanna", fullName: "Giovanna Castellano")
        }
        XCTAssertEqual(h("Cara Giovanna, ti scrivo per"), "Cara Giovanna")
        XCTAssertEqual(h("Gentile Giovanna, ti scrivo"), "Gentile Giovanna")
        XCTAssertEqual(h("Buongiorno Giovanna Castellano, ti"), "Buongiorno Giovanna Castellano")
        XCTAssertEqual(h("Hello Giovanna,"), "Hello Giovanna")
        XCTAssertNil(h("Ciao Marco, ti scrivo"))
        XCTAssertNil(h("Cara Giovannaa, x"))
        XCTAssertNil(h(nil))
    }

    func testEmptyBodyUsesHabitGreetingElseTone() {
        let habit = GreetingAutocomplete.suggestion(
            authoredBody: "", caretUTF16: 0, firstName: "Giovanna",
            language: .italian, habitGreeting: "Gentile Giovanna")
        XCTAssertEqual(habit?.full, "Gentile Giovanna, ")
        let plain = GreetingAutocomplete.suggestion(
            authoredBody: "", caretUTF16: 0, firstName: "Giovanna",
            language: .italian, habitGreeting: nil)
        XCTAssertEqual(plain?.full, "Ciao Giovanna, ")
    }

    func testAbbreviatedAndEgregioOpeners() {
        for w in ["Gent.mo", "Gent.ma", "Gent.mi", "Gent.me", "Egregio", "Egregia"] {
            XCTAssertEqual(it(w + " ")?.full, "\(w) Giovanna, ", w)
            XCTAssertEqual(GreetingAutocomplete.habitGreeting(
                ofSentMail: "\(w) Giovanna, la scrivo", firstName: "Giovanna"), "\(w) Giovanna")
        }
        XCTAssertEqual(it("Gent.ma")?.full, "Gent.ma Giovanna, ")
        XCTAssertNil(it("Gent."))  // gender unknown: wait for the rest
        XCTAssertEqual(it("Gent")?.full, "Gentile Giovanna, ")
    }
}

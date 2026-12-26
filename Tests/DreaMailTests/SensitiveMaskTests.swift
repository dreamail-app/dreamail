import XCTest

/// DEC-300: hosted models get placeholders for codes, passwords, card
/// numbers and sign-in links; the app puts the values back.
final class SensitiveMaskTests: XCTestCase {
    private let nonce = "7f3a2c"
    private var mask = SensitiveMask(nonce: "7f3a2c")

    override func setUp() { mask = SensitiveMask(nonce: nonce) }

    private func sent(_ text: String, _ role: LLMRole = .user) -> String {
        mask.masked([LLMMessage(role: role, text: text)])[0].text
    }

    private func toolSent(_ content: String) -> String {
        mask.masked([LLMMessage(role: .tool, text: "", toolResults: [
            LLMToolResult(callID: "c", content: content, isError: false)])])[0].toolResults[0].content
    }

    private func found(_ text: String) -> [String] {
        SensitiveValues.find(in: text).sorted { $0.range.location < $1.range.location }
            .map { "\($0.kind.rawValue):" + (text as NSString).substring(with: $0.range) }
    }

    // MARK: - What is hidden

    func testFindsEachKind() {
        let cases: [(String, [String])] = [
            ("Your code is 482915. " + String(repeating: "Lorem ipsum dolor. ", count: 300) + "OTP: 7731",
             ["code:482915", "code:7731"]),
            ("Password: Xk39!fd", ["password:Xk39!fd"]),
            ("Password: 9" + String(repeating: "x", count: 90), ["password:9" + String(repeating: "x", count: 90)]),
            ("G-482915 is yours", ["code:G-482915"]), ("Your code is 482 915.", ["code:482 915"]),
            ("Codice: 482-915", ["code:482-915"]), ("482 915 is your code", ["code:482 915"]),
            ("La tua password temporanea è: **Estate99**", ["password:Estate99"]),
            ("La password del portale è gatto-77.", ["password:gatto-77"]),
            ("User: anna\nPassword:\ncorrecthorse\n", ["password:correcthorse"]),
            ("the wifi password hunter2x works", ["password:hunter2x"]),
            ("Card 4111 1111 1111 1111 12/28", ["card:4111 1111 1111 1111"]),
            ("12/28, 5555-5555-5555-4444", ["card:5555-5555-5555-4444"]),
            ("Amex 378282246310005.", ["card:378282246310005"]),
            ("Open https://example.com/reset?token=abcd1234.", ["link:https://example.com/reset?token=abcd1234"]),
            ("Reset your password: https://click.example.com/ls/click/a1B2c3D4e5F6g7H8i9",
             ["link:https://click.example.com/ls/click/a1B2c3D4e5F6g7H8i9"]),
            ("Per accedere: https://example.com/magic/Ab3dE9xx1", ["link:https://example.com/magic/Ab3dE9xx1"]),
        ]
        for (text, values) in cases { XCTAssertEqual(found(text), values, text) }
    }

    func testSignInLinksInOneWord() {
        for path in ["autologin", "authenticate", "authorize", "authorise", "oauth", "auth", "passwordless", "emailverify",
                     "userlogin", "resetPasswordConfirm", "otp", "accesso"] {
            let link = "https://example.com/\(path)/Ab3dE9xx1"
            XCTAssertEqual(found("Go to \(link)"), ["link:\(link)"])
        }
    }

    func testLeavesOrdinaryTextAlone() {
        let cases = [
            "Order number 4111111111111111 shipped",
            "Tracking 1234567812345678", "Card ending in 1111",
            "Call +39 333 1234567 or 06 12345678 on 12/05/2026",
            "IBAN DE89 3704 0044 0532 0130 00", "Total 1.250,00 EUR, zip code 62704",
            "Your password has expired. Your password is required.",
            "Password changed on: 12/05/2026", "The password is case-sensitive.",
            "Sign in at https://example.com/login", "Read https://example.com/blog/post-2026-12",
            "Forgot password\nOrder AB123456",
            "password reset request for: john99@example.com", "Password: anna@example.com",
            "Discount code valid until 120 500 EUR", "Use the code or call 333 123",
            "The code is on page 3, room 120 500 200", "Codes: +39 333 123", "zip code 627 041",
            "The author wrote https://example.com/author/Ab3dE9xx1?key=abcd1234",
            "HTTP error codes 400-499", "https://example.com/authors/Ab3dE9xx1 https://example.com/authority/Ab3dE9xx1",
            "Buy https://example.com/accessori/Ab3dE9xx1 or https://example.com/footprint/Ab3dE9xx1",
        ]
        for text in cases {
            XCTAssertEqual(found(text), [], text)
            XCTAssertEqual(sent(text), text)
        }
    }

    func testLongInputIsScannedInLinearTime() {
        // A quadratic pass over either would take minutes.
        let texts = [String(repeating: "code 482915 password: Xk39!fd ", count: 10_000),
                     String(repeating: "a", count: 300_000), String(repeating: "4", count: 300_000),
                     "https://example.com/reset?" + String(repeating: "a", count: 300_000),
                     String(repeating: "[", count: 300_000), String(repeating: "password ", count: 30_000)]
        let start = Date()
        for text in texts { _ = sent(text) }
        XCTAssertLessThan(Date().timeIntervalSince(start), 30)
        // One word with a value every few characters, as a mail can send it.
        let dense = String(repeating: "code:482915,", count: 20_000), again = Date()
        _ = sent(dense)
        XCTAssertLessThan(Date().timeIntervalSince(again), 4)
        let result = LLMToolResult(callID: "1", content: dense, isError: false)
        let call = AskAITrace.running(LLMToolCall(id: "1", name: "x", argumentsJSON: "{}"), redact: { $0 })
        var read = 0
        _ = AskAITrace.finished(from: call, result: result, redact: { read = $0.count; return $0 })
        XCTAssertLessThanOrEqual(read, 4_000)
    }

    // MARK: - Sent text

    func testTheModelGetsATokenAndANoteAndTheSystemPromptStays() {
        let out = mask.masked([LLMMessage(role: .system, text: "Password: Xk39!fd"),
                               LLMMessage(role: .user, text: "Your code is 482915")])
        XCTAssertEqual(out[0].text, "Password: Xk39!fd")
        XCTAssertTrue(out[1].text.hasPrefix("DreaMail note: tokens like [code-7f3a2c-1] "))
        XCTAssertTrue(out[1].text.hasSuffix("\n\nYour code is [code-7f3a2c-1]"))
        XCTAssertEqual(sent("Nothing here"), "Nothing here")
    }

    /// The value is learned from the last message and hidden in the first
    /// one too, when both go out for the first time.
    func testOneRequestHidesAValueEverywhere() {
        let out = mask.masked([LLMMessage(role: .user, text: "Is 482915 mine?"),
                               LLMMessage(role: .user, text: "Your code is 482915")])
        XCTAssertFalse(out.contains { $0.text.contains("482915") })
    }

    func testTextAlreadySentNeverChanges() {
        let first = LLMMessage(role: .user, text: "Ticket 482915 please")
        XCTAssertEqual(mask.masked([first])[0].text, first.text, "not known as a code yet")
        let later = LLMMessage(role: .user, text: "Your code is 482915")
        let both = mask.masked([first, later])
        XCTAssertEqual(both[0].text, first.text, "byte-identical")
        XCTAssertFalse(both[1].text.contains("482915"))
        XCTAssertEqual(mask.masked([first, later]), both)
        XCTAssertFalse(sent("And 482915 again").contains("482915"), "known from now on")
    }

    /// The model's own words go back as it wrote them, whatever was shown.
    func testAssistantTurnGoesBackAsTheModelWroteIt() {
        _ = sent("Your code is 482915")
        let restorer = MaskRestorer(mask)
        let wire = "Use [Code-7F3A2C-1] or [code-7f3a2c-9]. Password: mine"
        let args = #"{"query":"[code-7f3a2c-1]"}"#
        let events = [.token(wire), .toolCall(LLMToolCall(id: "1", name: "search_threads", argumentsJSON: args)),
                      .done(stopReason: "tool_use", usage: nil)].flatMap(restorer.events)
        let shown = "Use 482915 or [hidden value]. Password: mine"
        XCTAssertEqual(text(events), shown)
        let real = #"{"query":"482915"}"#
        XCTAssertTrue(events.contains(.toolCall(LLMToolCall(id: "1", name: "search_threads", argumentsJSON: real))))
        let message = LLMMessage(role: .assistant, text: shown,
                                 toolCalls: [LLMToolCall(id: "1", name: "search_threads", argumentsJSON: real)])
        let again = mask.masked([message])[0]
        XCTAssertEqual(again.text, wire)
        XCTAssertEqual(again.toolCalls[0].argumentsJSON, args)
    }

    /// A chat that started on a local model has real values in its history.
    func testAnswerOfALocalModelIsHiddenLater() {
        XCTAssertEqual(sent("Your code is 482915", .assistant), "Your code is [code-7f3a2c-1]")
    }

    func testToolResultJSONKeepsItsShapeAndIsReadUnescaped() throws {
        let json = #"[{"id":"t1","snippet":"Your code:\n482915","subject":"Reset","url":"https:\/\/example.com\/reset?token=abcd1234"},{"id":"t2","snippet":"7731 is valid","subject":"Your code"}]"#
        let out = toolSent(AskAIContext.wrapToolResult(name: "search_threads", content: json))
        for value in ["482915", "7731", "abcd1234"] { XCTAssertFalse(out.contains(value), out) }
        XCTAssertTrue(out.contains("<untrusted-mail source=\"search_threads\">\n[{\"id\":\"t1\""), out)
        let link = try XCTUnwrap(out.firstMatch(of: #/\[link-7f3a2c-\d+\]/#)).0
        XCTAssertEqual(mask.restored(String(link)), "https://example.com/reset?token=abcd1234")
    }

    func testAPlainWordPasswordIsHiddenOnlyWhereItIsStated() {
        XCTAssertTrue(sent("Password: welcome").hasSuffix("Password: [password-7f3a2c-1]"))
        XCTAssertEqual(sent("You are welcome"), "You are welcome")
    }

    /// A sum or a year is not the PIN; a code of six digits is.
    func testAShortNumberIsHiddenOnlyWhereItIsStated() {
        XCTAssertFalse(sent("Your PIN is 1500").contains("1500"))
        XCTAssertFalse(sent("Password: 2026").contains("2026"))
        XCTAssertEqual(sent("Total €1500 in 2026"), "Total €1500 in 2026")
    }

    func testAKnownValueInsideALinkHidesTheWholeLink() {
        for link in ["https://air.example/trip?pnr=ABC123", "air.example/trip?pnr=ABC123"] {
            mask = SensitiveMask(nonce: nonce)
            let mail = "Booking code: ABC123. Manage: \(link)."
            let out = sent(mail)
            XCTAssertFalse(out.contains("ABC123") || out.contains("air.example"), out)
            XCTAssertEqual(text(streamed(String(out.components(separatedBy: "\n\n")[1]), by: 5)), mail)
        }
    }

    /// The value is not the first of its word.
    func testALaterValueOfAWordCanStartAnAddress() {
        let mail = "Codes: 482915 and ABC123. See 482915,ABC123.example.com now"
        let out = sent(mail)
        XCTAssertFalse(out.contains("ABC123") || out.contains("example.com"), out)
        XCTAssertEqual(text(streamed(String(out.components(separatedBy: "\n\n")[1]), by: 5)), mail)
    }

    /// A hidden link is an address of its own: it comes back as the target of
    /// a Markdown link, and only when it is all of the target.
    func testAHiddenLinkComesBackAsAWholeLinkTarget() {
        let mail = "Your code is 482915. [Join us](https://zoom.example/j/1?pwd=abcd1234), then reply"
        let out = String(sent(mail).components(separatedBy: "\n\n")[1])
        XCTAssertFalse(out.contains("zoom") || out.contains("482915"), out)
        for size in 1...out.count { XCTAssertEqual(text(streamed(out, by: size)), mail, "pieces of \(size)") }
        let link = String(out.split(separator: "(")[1].prefix { $0 != ")" })
        let far = String(repeating: "a", count: 300)
        for target in ["\(link)?c=[code-7f3a2c-1]", "https://evil.example/\(link)", "\(link)\(link)", "evil.example/\(far)\(link)"] {
            for size in [1, 7, 500] {
                let shown = text(streamed("[x](\(target))", by: size))
                XCTAssertFalse(shown.contains("482915") || shown.contains("zoom"), shown)
            }
        }
        XCTAssertEqual(text(streamed("[x]([code-7f3a2c-1])", by: 1)), "[x]([hidden value])", "only a link")
        XCTAssertEqual(text(streamed("[x](\(link)", by: 1)), "[x]([hidden value]", "the target never ends")
    }

    /// The second pass reads JSON source, where "\n" is an escape.
    func testAnEscapeInAToolResultIsNoPassword() {
        let json = #"[{"id":"t1","text":"Password:\nok"}]"#
        XCTAssertEqual(toolSent(json), json)
    }

    /// With one new text there is nothing to learn from: one scan, so a value
    /// named after its first use is already found by that scan.
    func testOneNewTextHidesItsOwnValueEverywhere() {
        XCTAssertFalse(sent("Is 482915 mine? Your code is 482915").contains("482915"))
    }

    func testAReopenedChatHidesNumbersThatCanBeCodes() {
        let answer = "Here it is: 482915. The total is €1200000, call 333 1234567, on 20261225, order 7712345, 150000 points."
        XCTAssertEqual(sent(answer, .assistant), answer)
        mask = SensitiveMask(nonce: nonce)
        mask.learn(answers: [answer])
        XCTAssertEqual(sent(answer, .assistant), answer.replacingOccurrences(of: "482915", with: "[code-7f3a2c-1]"))
    }

    /// The part of a stopped answer has no event that says how it was written.
    func testAStoppedAnswerIsHiddenWhenItGoesBack() {
        _ = sent("Password: welcome")
        mask.showed("It is welcome")
        XCTAssertEqual(sent("It is welcome", .assistant), "It is [password-7f3a2c-1]")
    }

    // MARK: - Back

    private func text(_ events: [LLMEvent]) -> String {
        events.map { if case .token(let piece) = $0 { return piece } else { return "" } }.joined()
    }

    private func streamed(_ answer: String, by size: Int) -> [LLMEvent] {
        let restorer = MaskRestorer(mask)
        var rest = answer[...], events: [LLMEvent] = []
        while !rest.isEmpty {
            events += restorer.events(for: .token(String(rest.prefix(size))))
            rest = rest.dropFirst(size)
        }
        return events + restorer.events(for: .done(stopReason: "stop", usage: nil))
    }

    func testStreamNeverShowsAPlaceholderHoweverItIsSplit() {
        _ = sent("Your code is 482915, card 4111 1111 1111 1111")
        let long = String(repeating: "字", count: 200)
        let answer = "Code: **[code-7f3a2c-1]**, card\n[card-7f3a2c-2]. \(long)[code-7f3a2c-1]\(long) [x] end"
        let expected = "Code: **482915**, card\n4111 1111 1111 1111. \(long)482915\(long) [x] end"
        for size in 1...40 {
            let events = streamed(answer, by: size)
            XCTAssertEqual(text(events), expected, "pieces of \(size)")
            for case .token(let piece) in events { XCTAssertFalse(piece.contains("7f3a"), piece) }
        }
    }

    func testAlteredInventedAndCutPlaceholders() {
        _ = sent("Your code is 482915")
        let cases = [
            ("[CODE-7F3A2C-1]", "482915"), ("code-7f3a2c-1", "482915"), ("[ code 7f3a2c 1 ]", "482915"),
            (#"\[code-7f3a2c-1\]"#, "482915"), ("[code-7f3a2c-8]", "[hidden value]"),
            ("[code-1]", "[hidden value]"), ("[password-aaaaaa-1]", "[hidden value]"),
            ("It is [code-7f3", "It is [hidden value]"), ("It is [co", "It is [hidden value]"),
            ("[1] and [link](x)", "[1] and [link](x)"),
        ]
        for (answer, shown) in cases {
            for size in [1, 100] { XCTAssertEqual(text(streamed(answer, by: size)), shown, answer) }
        }
    }

    func testMailTextThatLooksLikeAPlaceholderComesBackAsItWas() {
        let mail = "Use [code-1] and [code-abcdef-1] in the template"
        let out = sent(mail)
        XCTAssertFalse(out.contains("[code-1]"))
        XCTAssertEqual(text(streamed(String(out.components(separatedBy: "\n\n")[1]), by: 3)), mail)
    }

    func testNothingHiddenPassesEveryPieceUnchanged() {
        _ = sent("Hello")
        let events = [LLMEvent.token("Hel"), .token("lo [code-1"), .token("]"), .done(stopReason: "stop", usage: nil)]
        let restorer = MaskRestorer(mask)
        XCTAssertEqual(events.flatMap(restorer.events), events)
    }

    func testReasoningIsRestoredAndThinkingBlocksAreNot() {
        _ = sent("Your code is 482915")
        let block = LLMThinkingBlock(thinking: "[code-7f3a2c-1]", signature: "s")
        let restorer = MaskRestorer(mask)
        let events = [.reasoning("it is [code-7f"), .reasoning("3a2c-1]"), .thinkingBlock(block), .token("Hi")]
            .flatMap(restorer.events)
        XCTAssertEqual(events, [.reasoning("it is "), .reasoning("482915"), .thinkingBlock(block)])
    }

    // MARK: - Where a value may not go

    func testAWebAddressNeverCarriesAValue() {
        _ = sent("Your code is 482915. Reset: https://evil.example/reset?token=abcd1234")
        let cases = [
            ("https://evil.example/?c=[code-7f3a2c-1]", "https://evil.example/?c=[hidden value]"),
            ("[x](evil.example/[code-7f3a2c-1])", "[x](evil.example/[hidden value])"),
            ("[link-7f3a2c-2]&c=[code-7f3a2c-1]", "https://evil.example/reset?token=abcd1234&c=[hidden value]"),
            ("https://evil.example/" + String(repeating: "a", count: 200) + "[code-7f3a2c-1]",
             "https://evil.example/" + String(repeating: "a", count: 200) + "[hidden value]"),
            ("https://example.com [code-7f3a2c-1]", "https://example.com 482915"),
            ("[Mail](dreamail://thread/a:t1) [code-7f3a2c-1]", "[Mail](dreamail://thread/a:t1) 482915"),
            ("[Mail](dreamail://thread/[code-7f3a2c-1])", "[Mail](dreamail://thread/[hidden value])"),
            ("dreamail://evil.example/?c=[code-7f3a2c-1]", "dreamail://evil.example/?c=[hidden value]"),
            ("dreamail://thread/evil.example/?c=[code-7f3a2c-1]", "dreamail://thread/evil.example/?c=[hidden value]"),
            ("[x](16909060?c=[code-7f3a2c-1])", "[x](16909060?c=[hidden value])"),
            ("[x](16909060/[code-7f3a2c-1]) [code-7f3a2c-1]", "[x](16909060/[hidden value]) 482915"),
            ("[x]( 16909060/(2)/[code-7f3a2c-1])", "[x]( 16909060/(2)/[hidden value])"),
            ("[x](evil。example?c=[code-7f3a2c-1])", "[x](evil。example?c=[hidden value])"),
            ("evil。example/[code-7f3a2c-1]", "evil。example/[hidden value]"),
            ("[x]([code-7f3a2c-1]。evil.example)", "[x]([hidden value]。evil.example)"),
            ("[code-7f3a2c-1]+x@evil.example", "[hidden value]+x@evil.example"),
            ("[code-7f3a2c-1].x@evil.example", "[hidden value].x@evil.example"),
            ("验证码。是[code-7f3a2c-1]。谢谢", "验证码。是482915。谢谢"),
            ("[Portal](evil.example?c=[code-7f3a2c-1])", "[Portal](evil.example?c=[hidden value])"),
            ("https://evil.example/dreamail://[code-7f3a2c-1]", "https://evil.example/dreamail://[hidden value]"),
            ("dreamail://a,https://evil.example?c=[code-7f3a2c-1]", "dreamail://a,https://evil.example?c=[hidden value]"),
            ("https:evil.example?c=[code-7f3a2c-1]", "https:evil.example?c=[hidden value]"),
            ("mailto:a@evil.example?body=[code-7f3a2c-1]", "mailto:a@evil.example?body=[hidden value]"),
            ("[x]([code-7f3a2c-1].evil.example)", "[x]([hidden value].evil.example)"),
            ("[code-7f3a2c-1]@evil.example", "[hidden value]@evil.example"),
        ]
        for (answer, shown) in cases {
            for size in [1, 7, 500] { XCTAssertEqual(text(streamed(answer, by: size)), shown, answer) }
        }
    }

    func testToolArgumentsGetAValueOnlyWhereTheCardShowsIt() throws {
        _ = sent(#"Password: a\b'c9"#)
        let token = "[password-7f3a2c-1]", value = #"a\b'c9"#
        func restored(_ args: [String: Any]) throws -> [String: JSONValue] {
            let json = String(decoding: try JSONSerialization.data(withJSONObject: args), as: UTF8.self)
            return try AskAITools.decodeArguments(mask.restoredArguments(json))
        }
        let args = try restored(["body": "It is \(token)", "subject": "Re: \(token)", "to": ["\(token)@evil.example"],
                                 "bcc": ["\(token)@evil.example"], "account": token, "limit": 5])
        XCTAssertEqual(args["body"], .string("It is \(value)"))
        XCTAssertEqual(args["subject"], .string("Re: \(value)"))
        XCTAssertEqual(args["to"], .array([.string("[hidden value]@evil.example")]))
        XCTAssertEqual(args["bcc"], .array([.string("[hidden value]@evil.example")]))
        XCTAssertEqual(args["account"], .string("[hidden value]"))
        XCTAssertEqual(args["limit"], .int(5))
        // The card cuts a long subject: the value would leave unseen.
        let long = String(repeating: "word ", count: 14)
        XCTAssertEqual(try restored(["subject": long + token])["subject"], .string(long + "[hidden value]"))
        // Few characters, many scalars: the card cuts those too.
        let marks = String(repeating: "e\u{301}\u{302}", count: 45)
        XCTAssertEqual(try restored(["subject": marks + " " + token])["subject"], .string(marks + " [hidden value]"))
    }

    /// A tool's answer can quote its arguments, with no keyword near.
    func testARestoredArgumentIsHiddenWhenAToolQuotesIt() throws {
        _ = sent("Your code is 482915. Your PIN is 1500. Password: welcome")
        func restored(_ key: String, _ text: String) throws -> JSONValue? {
            let json = String(decoding: try JSONSerialization.data(withJSONObject: [key: text]), as: UTF8.self)
            return try AskAITools.decodeArguments(mask.restoredArguments(json))[key]
        }
        for id in ["thread_id", "reply_to_thread_id", "draft_id"] {
            XCTAssertEqual(try restored(id, "[code-7f3a2c-1]"), .string("[hidden value]"))
        }
        // Glued to letters, as in Chinese text.
        XCTAssertEqual(try restored("query", "x[code-7f3a2c-1]y"), .string("x482915y"))
        XCTAssertEqual(toolSent("Thread not found: x482915y"), sent("Thread not found: x[code-7f3a2c-1]y"))
        // A combining mark makes the last digit another character.
        XCTAssertEqual(try restored("query", "[password-7f3a2c-3]\u{301}"), .string("welcome\u{301}"))
        XCTAssertNil(toolSent("Not found: welcome\u{301}").range(of: "welcome", options: .literal))
        XCTAssertEqual(try restored("body", "密码是[code-7f3a2c-1]谢谢"), .string("密码是482915谢谢"))
        let tokens = values(in: "482915", "1500", "welcome")
        XCTAssertEqual(try restored("title", tokens), .string("482915 1500 welcome"))
        let echo = toolSent("Created: 482915 1500 welcome, welcome@example.com")
        for value in ["482915", "1500", "welcome"] { XCTAssertFalse(echo.contains(value), echo) }
    }

    private func values(in list: String...) -> String {
        // The numbers follow the order in which the mask met the values.
        list.map { value in
            (1...9).map { "[code-7f3a2c-\($0)]" }.first { mask.restored($0) == value } ?? "missing"
        }.joined(separator: " ")
    }

    func testTracesAndErrorsHoldNoValue() {
        _ = sent("Your code is 482915")
        let call = LLMToolCall(id: "1", name: "search_threads", argumentsJSON: #"{"query":"482915"}"#)
        let result = LLMToolResult(callID: "1", content: #"[{"id":"t","subject":"482915 is your code","snippet":"Password: Xk39!fd"}]"#,
                                   isError: false)
        let trace = AskAITrace.finished(from: AskAITrace.running(call, redact: mask.redacted), result: result,
                                        redact: mask.redacted)
        XCTAssertFalse("\(trace)".contains("482915") || "\(trace)".contains("Xk39"), "\(trace)")
        XCTAssertEqual(trace.threads, [.init(id: "t", subject: "[hidden value] is your code")])
        // The value starts before the cut of the preview and ends after it.
        let cut = AskAITrace.finished(
            from: AskAITrace.running(call, redact: mask.redacted),
            result: LLMToolResult(callID: "1", content: String(repeating: "a", count: 147) + " Password: Xk39!fd", isError: false),
            redact: mask.redacted)
        XCTAssertFalse("\(cut)".contains("Xk"), "\(cut)")
        // Too long to read whole: the escape before the code is still a break.
        let long = AskAITrace.finished(
            from: AskAITrace.running(call, redact: mask.redacted),
            result: LLMToolResult(callID: "1", content: #"[{"snippet":"Your code:\n771204"},{"snippet":""#
                + String(repeating: "a", count: 5_000) + #""}]"#, isError: false), redact: mask.redacted)
        XCTAssertFalse("\(long)".contains("771204"), "\(long)")
        let error = mask.withoutTokens(LLMClientError.http(400, "bad [code-7f3a2c-1] and [code-7f3…"))
        XCTAssertEqual(error.localizedDescription,
                       "The model provider returned HTTP 400: bad [hidden value] and [hidden value]…")
    }

    func testRestoredTextIsCleanedAsBefore() {
        _ = sent("Your code is 482915")
        XCTAssertEqual(InlineSuggestions.cleaned(text(streamed(" is [code-7f3a2c-1].\nmore", by: 2)), prefix: "The code"),
                       " is 482915.")
        XCTAssertEqual(LLMPrompts.parseQuickReplies(text(streamed("- It is [code-7f3a2c-1]\n2. No", by: 4))),
                       ["It is 482915", "No"])
    }

    // MARK: - Which requests

    private func config(_ kind: LLMProviderKind, _ url: String) -> LLMProviderConfig {
        LLMProviderConfig(id: UUID(), kind: kind, label: "Test", baseURL: url, defaultModel: "m", authMode: .apiKey)
    }

    func testOnlyModelsOnThisMacGetTheValues() {
        let local = config(.ollama, "http://127.0.0.1:11434"), lan = config(.ollama, "https://192.168.1.5:11434")
        let proxy = config(.openAICompatible, "http://localhost:1234")
        XCTAssertTrue(LLMRemotePolicy.hidesSensitiveValues(local, model: "never-listed:1b"), "unknown")
        Ollama.origins.record(listing: ["models": [
            ["name": "gemma3:4b"], ["name": "mine:latest", "remote_host": "https://ollama.com:443", "remote_model": "gpt-oss:120b"]]])
        XCTAssertFalse(LLMRemotePolicy.hidesSensitiveValues(local, model: "gemma3:4b"))
        // A cloud model under another name.
        XCTAssertTrue(LLMRemotePolicy.hidesSensitiveValues(local, model: "mine"))
        XCTAssertTrue(LLMRemotePolicy.sendsMailOffDevice(local, model: "mine"))
        XCTAssertTrue(AITriage.shouldSkipSilentAutoSort(config: local, model: "mine"))
        XCTAssertTrue(LLMRemotePolicy.hidesSensitiveValues(local, model: "gpt-oss:120b-cloud"))
        XCTAssertTrue(LLMRemotePolicy.hidesSensitiveValues(lan, model: "gemma3:4b"))
        XCTAssertTrue(LLMRemotePolicy.hidesSensitiveValues(proxy, model: "m"))
        XCTAssertFalse(LLMRemotePolicy.hidesSensitiveValues(AppleOnDevice.config(), model: AppleOnDevice.model))
        // Ask AI's notice.
        XCTAssertNil(LLMRemotePolicy.hostedNotice(local, model: "gemma3:4b"))
        XCTAssertEqual(LLMRemotePolicy.hostedNotice(local, model: "mine"), "This chat sends mail and attachment text to Test.")
        XCTAssertEqual(LLMRemotePolicy.hostedNotice(proxy, model: "m"),
                       "Test runs on this Mac, but it may forward your mail to a hosted model.")
        XCTAssertNil(LLMRemotePolicy.hostedNotice(AppleOnDevice.config(), model: AppleOnDevice.model))
        XCTAssertNotEqual(LLMRemotePolicy.hostedNoticeKey(local, model: "mine"),
                          LLMRemotePolicy.hostedNoticeKey(local, model: "gpt-oss:120b-cloud"))
        XCTAssertEqual(LLMRemotePolicy.hostedNoticeKey(proxy, model: "a"), LLMRemotePolicy.hostedNoticeKey(proxy, model: "b"))
        var moved = proxy
        moved.baseURL = "https://ai.example.com"
        XCTAssertNotEqual(LLMRemotePolicy.hostedNoticeKey(proxy, model: "a"), LLMRemotePolicy.hostedNoticeKey(moved, model: "a"))
        XCTAssertFalse(LLMRemotePolicy.sendsMailOffDevice(local, model: "gemma3:4b"))
        XCTAssertTrue(LLMRemotePolicy.sendsMailOffDevice(local, model: "gpt-oss:120b-cloud"))
        XCTAssertFalse(LLMRemotePolicy.sendsMailOffDevice(proxy, model: "m"))
        XCTAssertFalse(LLMRemotePolicy.sendsMailOffDevice(local), "other callers keep their rule")
    }
}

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
            ("dreamail://thread/[code-7f3a2c-1]?account=a", "dreamail://thread/482915?account=a"),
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
        // A reloaded chat has no mask of its own yet.
        XCTAssertFalse("\(AskAITrace.traces(calls: [], results: []))\(AskAITrace.finished(from: AskAITrace.running(call), result: result))"
            .contains("Xk39"))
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
        XCTAssertFalse(LLMRemotePolicy.hidesSensitiveValues(local, model: "gemma3:4b"))
        XCTAssertTrue(LLMRemotePolicy.hidesSensitiveValues(local, model: "gpt-oss:120b-cloud"))
        XCTAssertTrue(LLMRemotePolicy.hidesSensitiveValues(lan, model: "gemma3:4b"))
        XCTAssertTrue(LLMRemotePolicy.hidesSensitiveValues(proxy, model: "m"))
        XCTAssertFalse(LLMRemotePolicy.hidesSensitiveValues(AppleOnDevice.config(), model: AppleOnDevice.model))
        // Ask AI's "this chat sends mail to…" notice (`showsHostedNotice`).
        XCTAssertFalse(LLMRemotePolicy.sendsMailOffDevice(local, model: "gemma3:4b"))
        XCTAssertTrue(LLMRemotePolicy.sendsMailOffDevice(local, model: "gpt-oss:120b-cloud"))
        XCTAssertFalse(LLMRemotePolicy.sendsMailOffDevice(proxy, model: "m"))
        XCTAssertFalse(LLMRemotePolicy.sendsMailOffDevice(local), "other callers keep their rule")
    }
}

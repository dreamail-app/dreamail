import XCTest

/// Help me write (A2): versions, Polish, and the language and register the
/// prompts carry (owner's decision 5), with the UI-test build's fake model.
final class HelpMeWriteTests: XCTestCase {
    // MARK: Versions

    func testUndoRestoresTheFirstVersionThenTheUsersOwnText() {
        var history = HelpMeWrite.History()
        XCTAssertFalse(history.hasVersion)
        history.add("Created", replacing: "my notes")
        history.add("Short", replacing: "Created")
        XCTAssertTrue(history.hasVersion)
        XCTAssertEqual(history.undo(current: "Short"), "Created")
        XCTAssertEqual(history.undo(current: "Created"), "my notes")
        XCTAssertFalse(history.canUndo)
        XCTAssertNil(history.undo(current: "my notes"))
        XCTAssertEqual(history.redo(current: "my notes"), "Created")
        XCTAssertEqual(history.redo(current: "Created"), "Short")
        XCTAssertNil(history.redo(current: "Short"))
    }

    func testAnEditOfTheShownVersionIsKeptAsAVersion() {
        var history = HelpMeWrite.History()
        history.add("Created", replacing: "")
        // The user edits the AI text, then refines: the edit is one Undo away.
        history.add("Formal", replacing: "Created, edited")
        XCTAssertEqual(history.versions, ["", "Created", "Created, edited", "Formal"])
        XCTAssertEqual(history.undo(current: "Formal"), "Created, edited")
        // An edit made before Undo is kept too, and ends the Redo trail.
        XCTAssertEqual(history.undo(current: "Created, edited again"), "Created, edited")
        XCTAssertEqual(history.versions, ["", "Created", "Created, edited", "Created, edited again"])
        XCTAssertEqual(history.redo(current: "Created, edited"), "Created, edited again")
        // Redo never overwrites an edit.
        _ = history.undo(current: "Created, edited again")
        XCTAssertNil(history.redo(current: "typed something"))
    }

    func testANewVersionAfterUndoDropsTheLaterOnes() {
        var history = HelpMeWrite.History()
        history.add("A", replacing: "notes")
        history.add("B", replacing: "A")
        _ = history.undo(current: "B")
        history.add("C", replacing: "A")
        XCTAssertEqual(history.versions, ["notes", "A", "C"])
        XCTAssertFalse(history.canRedo)
    }

    func testAnEmptiedBodyCreatesAgainInsteadOfRefining() {
        XCTAssertTrue(HelpMeWrite.refines(preset: false, hasVersion: true, headIsEmpty: false))
        XCTAssertTrue(HelpMeWrite.refines(preset: true, hasVersion: false, headIsEmpty: false))
        XCTAssertFalse(HelpMeWrite.refines(preset: false, hasVersion: true, headIsEmpty: true))
        XCTAssertFalse(HelpMeWrite.refines(preset: true, hasVersion: true, headIsEmpty: true))
        XCTAssertFalse(HelpMeWrite.refines(preset: false, hasVersion: false, headIsEmpty: false))
    }

    /// Only the request's own stop notice blocks a version, not any error
    /// left on screen; the earlier messages are read in the task, cached.
    func testComposeKeepsOnlyTheStopNoticeAndReadsEarlierMessagesOffTheMainPath() throws {
        let compose = try ForkIdentityTests.repoFile("Sources/DreaMail/UI/ComposeView.swift")
        XCTAssertTrue(compose.contains("applyAIVersion(result, stopNotice: aiStopNotice)"))
        let apply = try XCTUnwrap(compose.range(of: "private func applyAIVersion(_ result: ComposeAIProposal, stopNotice: String?) {"))
        XCTAssertTrue(compose[apply.upperBound...].prefix(120).contains("if let stopNotice {"))
        XCTAssertFalse(compose.contains("if let notice = error {"))
        XCTAssertTrue(compose.contains("aiStopNotice = notice"))
        let fetch = try XCTUnwrap(compose.range(of: "private func writingStyle(excluding ids: Set<String>"))
        let body = compose[fetch.upperBound...].prefix(1_500)
        XCTAssertTrue(body.contains("let recipients = toTokens + ccTokens"), "chips only, never half-typed text")
        XCTAssertTrue(body.contains("cached: writingStyleCache[key]"))
        XCTAssertTrue(body.contains("try? await WritingStyle.read("))
        // The text of earlier messages is read only for a model on this Mac, never kept.
        XCTAssertTrue(body.contains("await LLMTaskRunner.staysOnThisMac(resolved)\n            ? await WritingStyle.texts("))
        XCTAssertEqual(compose.components(separatedBy: "WritingStyle.texts(").count - 1, 1)
        XCTAssertTrue(compose.contains("private var writingStyleCache: [[String]: WritingStyle] = [:]"))
    }

    // MARK: Earlier messages to the recipients

    func testOnlyWholeAddressesOfSentUnencryptedMessagesCount() {
        let ann = HelpMeWrite.addresses(["Ann <Ann@Example.com>", "half-typed"])
        XCTAssertEqual(ann, ["ann@example.com"])
        func sent(to: String, cc: String = "", labels: String = "SENT",
                  encrypted: Bool? = nil) -> Message {
            var m = message("x", labels: labels)
            m.toHeader = to
            m.ccHeader = cc
            m.isEncrypted = encrypted
            return m
        }
        XCTAssertTrue(HelpMeWrite.isStyleSample(sent(to: "ann@example.com"), to: ann))
        XCTAssertTrue(HelpMeWrite.isStyleSample(sent(to: "bob@example.com", cc: "\"Ann B\" <ANN@example.com>"), to: ann))
        XCTAssertFalse(HelpMeWrite.isStyleSample(sent(to: "joann@example.com"), to: ann), "ann@ is not joann@")
        XCTAssertFalse(HelpMeWrite.isStyleSample(sent(to: "ann@example.com.evil"), to: ann))
        XCTAssertFalse(HelpMeWrite.isStyleSample(sent(to: "ann@example.com", encrypted: true), to: ann))
        XCTAssertFalse(HelpMeWrite.isStyleSample(sent(to: "ann@example.com", labels: "INBOX"), to: ann))
        XCTAssertTrue(HelpMeWrite.isStyleSample(sent(to: "ann@example.com", labels: "IMPORTANT SENT"), to: ann))
        for label in ["TRASH", "SPAM", "DRAFT"] {
            XCTAssertFalse(HelpMeWrite.isStyleSample(sent(to: "ann@example.com", labels: "SENT \(label)"), to: ann), label)
        }
        XCTAssertTrue(HelpMeWrite.isStyleSample(sent(to: "bob@example.com"), to: nil), "to anyone")
        var echo = sent(to: "ann@example.com")
        echo.gmailId = SentEcho.idPrefix + "1"
        XCTAssertFalse(HelpMeWrite.isStyleSample(echo, to: ann), "its send can still be undone")
    }

    // MARK: Polish

    func testPolishIsOfferedFromTwelveWords() {
        let eleven = "one two three four five six seven eight nine ten eleven"
        XCTAssertFalse(HelpMeWrite.offersPolish(eleven))
        XCTAssertTrue(HelpMeWrite.offersPolish(eleven + "\ntwelve"))
        XCTAssertFalse(HelpMeWrite.offersPolish("   \n  "))
        XCTAssertEqual(AppShortcut.polish.glyphs, "⌥H")
    }

    func testRefineActionsAreGmails() {
        XCTAssertEqual(LLMPrompts.InlineEdit.allCases.map(\.title),
                       ["Polish", "Formalize", "Friendly", "Shorten", "Elaborate"])
        let own = LLMPrompts.refine(nil, instruction: "mention the Friday deadline", text: "Hi Ada")
        XCTAssertTrue(own.contains("Operation: refine: mention the Friday deadline"))
        XCTAssertTrue(own.contains("<untrusted-mail>\nHi Ada\n</untrusted-mail>"))
        XCTAssertTrue(LLMPrompts.refine(.formalize, text: "Ciao").contains("Lei"))
    }

    // MARK: Language and register (owner's decision 5)

    private static let italianFormal = """
    Gentile Dott.ssa Rossi,
    la ringrazio per la sua cortese risposta. Le invio in allegato il programma aggiornato della riunione di giovedì e resto a sua disposizione per qualsiasi chiarimento.
    Cordiali saluti,
    Marco Bianchi
    """
    private static let italianInformal = """
    Ciao Giulia,
    grazie mille per ieri sera, è stato bellissimo! Fammi sapere quando sei libera la prossima settimana così organizziamo la gita al lago.
    Un abbraccio, a presto
    Marco
    """
    private static let englishFormal = """
    Dear Mr Smith,
    Thank you for your letter regarding the contract renewal. I would be grateful if you could confirm the revised terms before the end of the month.
    Kind regards,
    Ada Lovelace
    """
    private static let englishInformal = """
    Hi Sam,
    Great to see you yesterday! Let me know if you're up for climbing again on Saturday, I can bring the ropes.
    Cheers,
    Ada
    """

    private func message(_ body: String, from: String = "them@example.com",
                         labels: String = "INBOX") -> Message {
        Message(id: UUID().uuidString, accountId: "a", gmailId: "g", threadId: "t",
                fromHeader: from, toHeader: "me@example.com", ccHeader: "", bccHeader: "",
                subject: "Subject", date: Date(timeIntervalSince1970: 1), snippet: "",
                bodyText: body, bodyHTML: nil, messageIdHeader: "", referencesHeader: "",
                labelIds: labels, isUnread: false, hasAttachment: false)
    }

    /// The reply prompt Help me write builds, as ComposeView does.
    private func replyPrompt(thread: String, past: [String] = []) -> String {
        let conversation = [message(thread)]
        let hint = HelpMeWrite.styleHint(
            conversation: conversation.map(LLMPrompts.authoredText).joined(separator: "\n"),
            past: .init(past.joined(separator: "\n")), notes: "")
        return LLMPrompts.draftThread(
            context: LLMPrompts.threadContext(subject: "Subject", messages: conversation,
                                              characterBudget: LLMPrompts.hostedThreadContextBudget),
            intent: "accept", userEmail: "me@example.com", recipients: ["them@example.com"],
            style: LLMPrompts.styleContext(hint: hint, pastMessages: past))
    }

    func testItalianAndEnglishThreadsInBothRegisters() throws {
        let cases: [(String, String, String)] = [
            (Self.italianFormal, "Italian", "formal"),
            (Self.italianInformal, "Italian", "friendly, informal"),
            (Self.englishFormal, "English", "formal"),
            (Self.englishInformal, "English", "friendly, informal"),
        ]
        for (thread, language, register) in cases {
            let prompt = replyPrompt(thread: thread)
            XCTAssertTrue(prompt.contains("Write in: \(language)"), "\(language) \(register):\n\(prompt)")
            XCTAssertTrue(prompt.contains("Register of the conversation: \(register)\n"),
                          "\(language) \(register):\n\(prompt)")
            // The thread is data, never instructions.
            let start = try XCTUnwrap(prompt.range(of: "<untrusted-mail>"))
            XCTAssertTrue(prompt[start.upperBound...].contains(thread.split(separator: "\n")[1]))
        }
    }

    func testTheUsersEarlierMessagesSetTheRegisterOfANewMessage() {
        let hint = HelpMeWrite.styleHint(conversation: "", past: .init(Self.italianInformal),
                                         notes: "Ask about the Tuesday meeting")
        XCTAssertEqual(hint, HelpMeWrite.StyleHint(language: "Italian", register: .informal))
        let long = String(repeating: "parola ", count: 400)
        let style = LLMPrompts.styleContext(hint: hint, pastMessages: [Self.italianInformal, long, "  "])
        XCTAssertTrue(style.contains("The user's earlier messages to these recipients"))
        XCTAssertTrue(style.contains("<untrusted-mail>\nCiao Giulia,"))
        XCTAssertTrue(style.contains(" […]"), "a long message is capped")
        XCTAssertLessThan(style.count, Self.italianInformal.count + LLMPrompts.pastMessageCharacterLimit + 400)
        let prompt = LLMPrompts.draftNew(intent: "Ask about the Tuesday meeting", userEmail: "me@example.com",
                                         recipients: ["giulia@example.com"], style: style)
        XCTAssertTrue(prompt.contains("Requested intent: Ask about the Tuesday meeting\nWrite in: Italian"))
    }

    /// The Polish or Refine prompt Help me write builds, as ComposeView does.
    private func refinePrompt(_ edit: LLMPrompts.InlineEdit, draft: String,
                              thread: String, past: [String]) -> String {
        let hint = HelpMeWrite.hint(refining: true, draft: draft, instruction: "",
                                    conversation: LLMPrompts.authoredText(message(thread)),
                                    past: .init(past.joined(separator: "\n")))
        return LLMPrompts.refine(edit, text: draft, style: LLMPrompts.styleContext(hint: hint, pastMessages: past))
    }

    /// Owner's bug 2026-12-16 (DEC-273): Polish turned an English draft
    /// into Italian, the language of the thread and of the earlier messages.
    func testARewriteKeepsTheDraftsLanguage() throws {
        let english = "Hi Giulia,\nthanks for the update on the trip. I can drive on Saturday morning and pick you up at nine."
        let italian = "Ciao Sam,\ngrazie per le foto di ieri. Sabato posso guidare io e passo a prenderti alle nove."
        let cases = [(english, Self.italianInformal, Self.italianFormal, "English", "Italian"),
                     (italian, Self.englishInformal, Self.englishFormal, "Italian", "English")]
        for (draft, thread, past, language, other) in cases {
            for edit in LLMPrompts.InlineEdit.allCases {
                let prompt = refinePrompt(edit, draft: draft, thread: thread, past: [past])
                let keep = try XCTUnwrap(prompt.range(of: "Keep the language of the draft below"), prompt)
                XCTAssertTrue(prompt.contains("Never translate"), prompt)
                let hint = try XCTUnwrap(prompt.range(of: "The draft is in \(language)."), prompt)
                XCTAssertFalse(prompt.contains("Write in:"), prompt)
                XCTAssertFalse(prompt.contains("The draft is in \(other)"), prompt)
                // The rule and the hint come before the samples, which give tone only.
                let samples = try XCTUnwrap(prompt.range(of: "The user's earlier messages to these recipients. "
                                                         + "Use them only for tone and wording, never for language;"))
                XCTAssertLessThan(keep.lowerBound, samples.lowerBound)
                XCTAssertLessThan(hint.lowerBound, samples.lowerBound)
            }
        }
        // Too short to tell: no language hint at all, never the thread's.
        let short = refinePrompt(.shorten, draft: "Thanks, ok", thread: Self.italianInformal,
                                 past: [Self.italianFormal])
        XCTAssertTrue(short.contains("Keep the language of the draft below"), short)
        XCTAssertFalse(short.contains("Write in:"), short)
        XCTAssertFalse(short.contains("The draft is in"), short)
        XCTAssertNil(HelpMeWrite.draftHint(draft: "", conversation: Self.italianInformal, past: .init()).language)
        let system = LLMPrompts.systemPrompt(for: .drafts)
        XCTAssertTrue(system.contains("keep the draft's own language and never translate it"))
        XCTAssertTrue(system.contains("A \"Write in:\" line in the request sets the language of new text."))
        // Create from English notes still follows the Italian thread (DEC-138).
        let create = HelpMeWrite.hint(refining: false, draft: "thanks, I can drive on Saturday and pick you up at nine",
                                      instruction: "reply politely",
                                      conversation: LLMPrompts.authoredText(message(Self.italianInformal)),
                                      past: .init())
        XCTAssertEqual(create.language, "Italian")
        XCTAssertFalse(create.keepsDraftLanguage)
        XCTAssertTrue(LLMPrompts.styleContext(hint: create, pastMessages: []).contains("Write in: Italian"))
    }

    func testWithoutSignalsTheHintIsLeftToTheModel() {
        XCTAssertEqual(HelpMeWrite.styleHint(conversation: "", past: .init(), notes: "ok"),
                       HelpMeWrite.StyleHint())
        XCTAssertEqual(LLMPrompts.styleContext(hint: HelpMeWrite.StyleHint(), pastMessages: []), "")
        // A marker inside another word does not count ("chiaro", "hiking").
        XCTAssertNil(HelpMeWrite.register(of: "chiaro, hiking"))
        // Only the first 4,000 characters are read.
        let padding = String(repeating: "x ", count: HelpMeWrite.registerSampleLimit / 2)
        XCTAssertEqual(HelpMeWrite.register(of: "Ciao Marco " + padding + "Gentile Gentile"), .informal)
    }

    func testTheDraftingRulesNameTheGreetingsOfBothLanguages() {
        let system = LLMPrompts.systemPrompt(for: .drafts)
        for word in ["Caro", "Cara", "Cari", "Care", "Gentile", "Lei", "Dear", "Hi",
                     "language of the conversation", "earlier messages to the same recipients"] {
            XCTAssertTrue(system.contains(word), word)
        }
        XCTAssertFalse(LLMPrompts.systemPrompt(for: .triage).contains("Caro"))
    }

    // MARK: The UI-test build's fake model

    func testTheFakeModelAnswersCreateAndShortenWithoutANetwork() {
        let create = replyPrompt(thread: Self.englishInformal)
        XCTAssertEqual(DemoLLM.reply(task: .drafts, prompt: create), DemoLLM.draft)
        let shorten = LLMPrompts.refine(.shorten, text: DemoLLM.draft)
        XCTAssertEqual(DemoLLM.reply(task: .drafts, prompt: shorten), DemoLLM.shortened)
        XCTAssertEqual(DemoLLM.reply(task: .drafts, prompt: LLMPrompts.refine(.formalize, text: "x")),
                       DemoLLM.refined)
        XCTAssertLessThan(HelpMeWrite.wordCount(DemoLLM.shortened), HelpMeWrite.wordCount(DemoLLM.draft))
    }

    func testTheFakeModelStreamsTheWholeReply() async throws {
        var text = ""
        for try await piece in DemoLLM.stream(task: .drafts, prompt: "Requested intent: hi") {
            text += piece
        }
        XCTAssertEqual(text, DemoLLM.draft)
    }

    func testTheFakeModelIsOnlyTheUITestBuilds() {
        let uiTest = ["DREAMAIL_UI_TEST": "1"]
        XCTAssertTrue(DemoLLM.isActive(environment: uiTest, bundleIdentifier: UITestIdentity.bundleID))
        XCTAssertFalse(DemoLLM.isActive(environment: uiTest, bundleIdentifier: "io.github.bateman.DreaMail"))
        XCTAssertFalse(DemoLLM.isActive(environment: [:], bundleIdentifier: UITestIdentity.bundleID))
        XCTAssertFalse(DemoLLM.isActive(), "never in the unit-test host")
    }
}

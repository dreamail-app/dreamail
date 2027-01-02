import XCTest

final class ComposeKeyOwnershipTests: XCTestCase {

    func testExpandedComposeClaimsTyping() {
        XCTAssertTrue(ComposeKeyOwnership.claimsTyping(
            hasRequest: true, minimized: false, finishing: false))
        XCTAssertFalse(ComposeKeyOwnership.allowsMailboxKeys(
            hasRequest: true, minimized: false, finishing: false))
    }

    func testMinimizedYieldsMailboxKeys() {
        XCTAssertFalse(ComposeKeyOwnership.claimsTyping(
            hasRequest: true, minimized: true, finishing: false))
        XCTAssertTrue(ComposeKeyOwnership.allowsMailboxKeys(
            hasRequest: true, minimized: true, finishing: false))
    }

    /// After Send, the card stays mounted briefly while persist finishes —
    /// `g i` must reach goTo, not type into the body or no-op.
    func testFinishingYieldsMailboxKeys() {
        XCTAssertFalse(ComposeKeyOwnership.claimsTyping(
            hasRequest: true, minimized: false, finishing: true))
        XCTAssertTrue(ComposeKeyOwnership.allowsMailboxKeys(
            hasRequest: true, minimized: false, finishing: true))
    }

    func testNoComposeAllowsMailboxKeys() {
        XCTAssertFalse(ComposeKeyOwnership.claimsTyping(
            hasRequest: false, minimized: false, finishing: false))
        XCTAssertTrue(ComposeKeyOwnership.allowsMailboxKeys(
            hasRequest: false, minimized: false, finishing: false))
    }

    func testFinishingEvenWhenMinimizedStillYields() {
        // Both flags true is unusual but must not claim typing.
        XCTAssertFalse(ComposeKeyOwnership.claimsTyping(
            hasRequest: true, minimized: true, finishing: true))
    }

    /// Post-Send `e` must not wait on AppKit resigning the body: a lagging
    /// re-focus leaves isEditing true while composeFinishing is set.
    func testFinishingBypassesTextFocusGate() {
        XCTAssertFalse(ComposeKeyOwnership.textFocusBlocksMailboxKeys(
            finishing: true))
        XCTAssertTrue(ComposeKeyOwnership.textFocusBlocksMailboxKeys(
            finishing: false))
    }

    /// Expanded typing still requires the text-focus gate (otherwise j/k
    /// would fire mid-sentence).
    func testExpandedStillBlockedByTextFocusPolicy() {
        XCTAssertTrue(ComposeKeyOwnership.claimsTyping(
            hasRequest: true, minimized: false, finishing: false))
        XCTAssertTrue(ComposeKeyOwnership.textFocusBlocksMailboxKeys(
            finishing: false))
    }

    /// Post-Send lagging NSText first responder must not swallow ⌘Z while
    /// the undo-send window is open and compose no longer claims typing.
    func testPendingSendBypassesTextFocusForUndoChord() {
        XCTAssertTrue(ComposeKeyOwnership.undoChordBypassesTextFocus(
            pendingSend: true, composeClaimsTyping: false))
    }

    /// Expanded compose still owns ⌘Z for text undo even if a pending send
    /// somehow coexists (should not cancel-send while typing).
    func testExpandedComposeBlocksUndoChordBypassDespitePendingSend() {
        XCTAssertFalse(ComposeKeyOwnership.undoChordBypassesTextFocus(
            pendingSend: true, composeClaimsTyping: true))
    }

    /// Without a pending send, orphan text focus must still block ⌘Z so we
    /// do not steal text undo for archive/trash toasts.
    func testNoPendingSendDoesNotBypassTextFocusForUndoChord() {
        XCTAssertFalse(ComposeKeyOwnership.undoChordBypassesTextFocus(
            pendingSend: false, composeClaimsTyping: false))
        XCTAssertFalse(ComposeKeyOwnership.undoChordBypassesTextFocus(
            pendingSend: false, composeClaimsTyping: true))
    }

    /// The body is asked for the caret at once and once more after a beat:
    /// the second time only if the first was dropped and no other field has
    /// the caret since.
    func testTheSecondRequestForTheBodyTakesTheCaretFromNobody() {
        let body = NSObject(), to = NSObject(), search = NSObject()
        func again(pending: Bool = true, edited: NSObject?, whenAsked: NSObject? = nil) -> Bool {
            ComposeKeyOwnership.asksAgainForBody(pending: pending, edited: edited, whenAsked: whenAsked, body: body)
        }
        XCTAssertTrue(again(edited: nil), "dropped: nothing is being edited")
        XCTAssertTrue(again(edited: search, whenAsked: search), "dropped: still where it was")
        XCTAssertFalse(again(edited: body), "the body has it: the caret stays where it is")
        XCTAssertFalse(again(edited: to), "To was clicked meanwhile")
        XCTAssertFalse(again(edited: to, whenAsked: search), "Tab or a click moved on")
        // The body had it and gave it up: even back to the first field.
        XCTAssertFalse(again(pending: false, edited: search, whenAsked: search))
        XCTAssertFalse(again(pending: false, edited: nil))
    }

    /// An answer that arrives by itself never takes the caret from the field
    /// being typed into; a click or a key that asks for the body does.
    func testALateAnswerLeavesTheCaretInTheEditedField() {
        let body = NSObject(), passphrase = NSObject()
        func may(late: Bool, edited: NSObject?) -> Bool {
            ComposeKeyOwnership.bodyMayTakeCaret(late: late, edited: edited, body: body)
        }
        XCTAssertFalse(may(late: true, edited: passphrase))
        XCTAssertTrue(may(late: true, edited: nil), "nothing is being edited")
        XCTAssertTrue(may(late: true, edited: body))
        XCTAssertTrue(may(late: false, edited: passphrase), "Reply, clicked while a field has the caret")
    }

    /// What arrives after a wait asks as `late`: an AI answer, a Drive
    /// upload, a pasted image once read, a save or send that failed.
    func testWhatArrivesAfterAWaitAsksForTheCaretAsLate() throws {
        let view = try ForkIdentityTests.repoFile("Sources/DreaMail/UI/ComposeView.swift")
        for name in ["abortFinish", "applyAIVersion", "insertInlineImages"] {
            let function = try Self.function(name, in: view)
            XCTAssertTrue(function.contains("focusBody(late: true)"), name)
            XCTAssertFalse(function.contains("focusBody()"), name)
        }
        XCTAssertTrue(try Self.function("runDrive", in: view).contains(".link, late: true)"))
        let insert = try Self.function("insertFromDrive", in: view)
        XCTAssertTrue(insert.contains("focusBody(late: late)"))
        XCTAssertFalse(insert.contains("bodyFocused = true"))
        let editor = try ForkIdentityTests.repoFile("Sources/DreaMail/UI/ComposeBodyEditor.swift")
        let start = try XCTUnwrap(editor.range(of: "func insertImages("))
        let end = try XCTUnwrap(editor.range(of: "\n        }\n", range: start.lowerBound..<editor.endIndex))
        XCTAssertFalse(editor[start.lowerBound..<end.lowerBound].contains("makeFirstResponder"))
        // The drop itself is the user's own act: the body takes the caret then.
        let drop = try XCTUnwrap(editor.range(of: "override func performDragOperation("))
        let dropped = try XCTUnwrap(editor.range(of: "onFilesDropped?(urls)", range: drop.lowerBound..<editor.endIndex))
        XCTAssertTrue(editor[drop.lowerBound..<dropped.lowerBound].contains("window?.makeFirstResponder(self)"))
    }

    /// A card that opens by itself (a failed send, a message or a link that
    /// waited for another card) asks as late, in the body and in To. Undo,
    /// Edit in Compose and a link just clicked take the caret.
    func testOnlyACardThatOpensByItselfAsksAsLate() throws {
        let store = try ForkIdentityTests.repoFile("Sources/DreaMail/App/MailStore.swift")
        let compose = try ForkIdentityTests.repoFile("Sources/DreaMail/App/MailStore+Compose.swift")
        XCTAssertTrue(try Self.function("restoreFailedSend", in: compose).contains("p.restoredCompose.byItself"))
        for name in ["cancelPendingSend", "editScheduledSend"] {
            XCTAssertFalse(try Self.function(name, in: compose).contains("byItself"), name)
        }
        XCTAssertTrue(try Self.function("clearComposeRequest", in: store).contains(".restoredCompose.byItself"))
        XCTAssertTrue(try Self.function("openPendingMailto", in: store).contains("openMailtoCompose(mail, byItself: true)"))
        XCTAssertFalse(try Self.function("handleOpenURL", in: store).contains("byItself"))
        XCTAssertTrue(try Self.function("presentMailtoCompose", in: store).contains("opensByItself: byItself"))

        let view = try ForkIdentityTests.repoFile("Sources/DreaMail/UI/ComposeView.swift")
        XCTAssertEqual(try Self.function("prefill", in: view)
            .components(separatedBy: "focusBody(late: request.opensByItself)").count - 1, 2, "restored, prefilled")
        XCTAssertTrue(view.contains("autoFocusYields: request.opensByItself)"), "To, for an empty mailto:")
        let field = try ForkIdentityTests.repoFile("Sources/DreaMail/UI/AddressField.swift")
        XCTAssertTrue(field.contains("if autoFocusYields, TextFocus.isEditing(NSApp.keyWindow?.firstResponder) { return }"))
    }

    /// The caret comes on the next turn, not only after the 150 ms of the
    /// second request: keys typed in between would be mailbox shortcuts.
    func testTheBodyAsksForTheCaretOnTheNextTurn() throws {
        let view = try ForkIdentityTests.repoFile("Sources/DreaMail/UI/ComposeView.swift")
        let focus = try Self.function("focusBody", in: view)
        let first = try XCTUnwrap(focus.range(of: "DispatchQueue.main.async {"), "asked on the next turn")
        XCTAssertTrue(focus.contains("guard isOnScreen(), ComposeKeyOwnership.bodyMayTakeCaret("),
                      "never from a field being edited, when late")
        let request = try XCTUnwrap(focus.range(of: "bodyFocused = true"))
        let fallback = try XCTUnwrap(focus.range(of: "DispatchQueue.main.asyncAfter("), "and once more after a beat")
        XCTAssertLessThan(first.lowerBound, request.lowerBound)
        XCTAssertLessThan(request.lowerBound, fallback.lowerBound, "not only after the delay")
    }

    /// A message with a recipient or text already in it (a `mailto:` link)
    /// starts in the body: To must not take the caret back 100 ms later.
    func testToDoesNotTakeTheCaretOfAPrefilledMessage() throws {
        let view = try ForkIdentityTests.repoFile("Sources/DreaMail/UI/ComposeView.swift")
        let to = try XCTUnwrap(view.range(of: #"TokenAddressField\(label: "To"[\s\S]*?autoFocus:[\s\S]*?\)\)"#,
                                       options: .regularExpression))
        XCTAssertTrue(view[to].hasSuffix("&& !request.isPrefilled))"), String(view[to]))
    }

    /// The source of one method of a type, up to its closing brace.
    private static func function(_ name: String, in source: String) throws -> Substring {
        let start = try XCTUnwrap(source.range(of: "    (private )?func \(name)\\(", options: .regularExpression), name)
        let end = try XCTUnwrap(source.range(of: "\n    }\n", range: start.lowerBound..<source.endIndex), name)
        return source[start.lowerBound..<end.upperBound]
    }
}

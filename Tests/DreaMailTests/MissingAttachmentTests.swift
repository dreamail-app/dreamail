import XCTest

/// Files of a draft or a forward that did not load (DEC-310): no save to
/// Gmail and no send without them until they load or the user removes them.
@MainActor
final class MissingAttachmentTests: XCTestCase {
    private struct Offline: LocalizedError { var errorDescription: String? { "No network" } }

    private let first = MissingAttachment(messageId: "a@example.com:m1", name: "plan.pdf")
    private let second = MissingAttachment(messageId: "a@example.com:m2", name: "notes.txt")

    private func file(_ name: String) -> MIMEBuilder.Attachment {
        .init(filename: name, mimeType: "text/plain", data: Data(name.utf8))
    }

    func testNothingGoesToGmailOrIsSentWhileFilesAreMissing() {
        XCTAssertFalse(DraftSavePolicy.uploads(isOffline: false, missing: [first]))
        XCTAssertNotNil(MissingAttachment.sendRefusal([first]))
        // Loaded or removed: as before.
        XCTAssertTrue(DraftSavePolicy.uploads(isOffline: false, missing: []))
        XCTAssertTrue(DraftSavePolicy.uploads(isOffline: false, missing: nil), "an Outbox row from before v110")
        XCTAssertFalse(DraftSavePolicy.uploads(isOffline: true, missing: []))
        XCTAssertNil(MissingAttachment.sendRefusal([]))
    }

    /// Forward all with one failure: Retry asks for that message only.
    func testRetryLoadsOnlyWhatIsMissing() async {
        let opened = await MissingAttachment.load([first, second]) { source in
            guard source == self.first else { throw Offline() }
            return [self.file(source.name)]
        }
        XCTAssertEqual(opened.files.map(\.filename), ["plan.pdf"])
        XCTAssertEqual(opened.missing, [second])
        XCTAssertEqual(opened.error, "No network")

        var asked: [MissingAttachment] = []
        let retried = await MissingAttachment.load(opened.missing) { source in
            asked.append(source)
            return [self.file(source.name)]
        }
        XCTAssertEqual(asked, [second])
        XCTAssertEqual((opened.files + retried.files).map(\.filename), ["plan.pdf", "notes.txt"])
        XCTAssertTrue(retried.missing.isEmpty)
        XCTAssertNil(retried.error)
    }

    /// Encrypt went off while the files loaded: a decrypted file does not
    /// come in, and its Gmail draft is still not replaced.
    func testDecryptedFilesStayMissingWithEncryptOff() async {
        let load = await MissingAttachment.load([first, second]) { source in
            var file = self.file(source.name)
            if source == self.first { file.fromEncryptedOriginal = true }
            return [file]
        }
        var off = load
        off.withholdDecrypted(wanted: [first, second])
        XCTAssertEqual(off.files.map(\.filename), ["notes.txt"])
        XCTAssertEqual(off.missing, [first])
        XCTAssertFalse(DraftSavePolicy.uploads(isOffline: false, missing: off.missing))
        XCTAssertNotNil(off.error)
        // Removed on purpose meanwhile: gone, with nothing to say.
        var removed = load
        removed.withholdDecrypted(wanted: [second])
        XCTAssertEqual(removed.files.map(\.filename), ["notes.txt"])
        XCTAssertTrue(removed.missing.isEmpty)
        XCTAssertNil(removed.error)
    }

    /// What a card saves, as `ComposeView.contentFingerprint` joins it.
    private struct Card {
        var text = "Hello", files: [String] = [], missing = ["m1"]
        var saved = ""
        var content: String { ([text] + files + ["/"] + missing).joined(separator: "|") }
        var isUnsaved: Bool { content != saved }
        init() { saved = content }
        mutating func filesArrive(savedCopyHasThem: Bool = true) {
            let before = content
            files.append("plan.pdf")
            missing = []
            saved = ComposeDrafts.savedFingerprint(saved, before: before, after: content,
                                                   savedCopyHasIt: savedCopyHasThem)
        }
    }

    /// Opening a Gmail draft with a file changes nothing; what the user
    /// changes before or after the file arrives is still saved.
    func testADraftsOwnFilesAreNoChangeButEditsAre() {
        var opened = Card()
        opened.filesArrive()
        XCTAssertFalse(opened.isUnsaved, "opened and left alone")
        opened.files = []
        XCTAssertTrue(opened.isUnsaved, "file removed after the download")

        var typed = Card()
        typed.text = "Hello there"
        typed.filesArrive()
        XCTAssertTrue(typed.isUnsaved, "typed during the download")

        var added = Card()
        added.files = ["notes.txt"]
        added.filesArrive()
        XCTAssertTrue(added.isUnsaved, "file added during the download")
    }

    /// A forward as attachment is new, and a copy kept on this Mac was saved
    /// without the files: both are saved once the files are in.
    func testFilesTheSavedCopyLacksAreAChange() throws {
        var card = Card()
        card.filesArrive(savedCopyHasThem: false)
        XCTAssertTrue(card.isUnsaved)
        let compose = try ForkIdentityTests.repoFile("Sources/DreaMail/UI/ComposeView.swift")
        let start = try XCTUnwrap(compose.range(
            of: "keepingSavedState(if: editingDraft != nil && localDraft == nil && encryptedDraft == nil) {\n"))
        let end = try XCTUnwrap(compose.range(of: "\n            }\n", range: start.upperBound..<compose.endIndex))
        let block = compose[start.upperBound..<end.lowerBound]
        // All that the fingerprint holds of the files changes inside it.
        for change in ["inlineImages += split.images", "restoredAttachments.append(contentsOf: split.files)",
                       "setBody(fixed.body, caretUTF16: fixed.caret)",
                       "missingAttachments.removeAll { !load.missing.contains($0) }"] {
            XCTAssertTrue(block.contains(change), change)
        }
    }

    /// A file removed and another of the same name put in before the
    /// autosave: the names are as they were, the draft is not.
    func testAFileReplacedUnderTheSameNameIsAChange() throws {
        let compose = try ForkIdentityTests.repoFile("Sources/DreaMail/UI/ComposeView.swift")
        let start = try XCTUnwrap(compose.range(of: "private var contentFingerprint: String {"))
        XCTAssertTrue(compose[start.upperBound...].prefix(900).contains("\"\\(removedFiles)\","))
        // Nor is a forward whose file was replaced an untouched one.
        let content = try XCTUnwrap(compose.range(of: "private var hasContent: Bool {"))
        XCTAssertTrue(compose[content.upperBound..<start.lowerBound]
            .contains("|| (removedFiles > 0 && !restoredAttachments.isEmpty)"))
        for removal in ["restoredAttachments.remove(at: idx)", "attachmentURLs.removeAll { $0 == url }"] {
            XCTAssertEqual(compose.components(separatedBy: removal).count, 2, removal)
            XCTAssertTrue(compose.contains("\(removal)\n                    removedFiles += 1\n"), removal)
        }
    }

    /// Only a reopened draft leaves one on Gmail; a forward's files are in
    /// the original.
    func testAnEncryptedDraftSaysWhenItsGmailDraftIsKept() {
        var draft = EncryptedDraft(
            id: nil, accountId: "a@example.com", fromEmail: "", toHeader: "", ccHeader: "", bccHeader: "",
            subject: "", body: "", replyToMessageId: nil, forward: false, forwardAll: false,
            attachmentsJSON: Data("[]".utf8), signatureStyle: nil, signed: true, createdAt: Date(), updatedAt: Date())
        XCTAssertFalse(draft.keepsGmailDraft)
        draft.missingAttachments = [first]
        XCTAssertTrue(draft.keepsGmailDraft)
        draft.forward = true
        XCTAssertFalse(draft.keepsGmailDraft)
        draft.forward = false
        draft.missingAttachments = [MissingAttachment(messageId: "a@example.com:m1", name: "a.eml", asMessage: true)]
        XCTAssertFalse(draft.keepsGmailDraft)
    }

    /// Every way out goes through the rule: the autosave and close, the
    /// Outbox upload, Send, Schedule, and the Gmail draft that Encrypt retires.
    func testEveryPathAsksTheRule() throws {
        let store = try ForkIdentityTests.repoFile("Sources/DreaMail/App/MailStore+Compose.swift")
        XCTAssertTrue(store.contains("if DraftSavePolicy.uploads(isOffline: isOffline, missing: missingAttachments) {"))
        XCTAssertTrue(store.contains("&& DraftSavePolicy.uploads(isOffline: false, missing: $0.missingAttachments)"))
        let compose = try ForkIdentityTests.repoFile("Sources/DreaMail/UI/ComposeView.swift")
        XCTAssertTrue(compose.contains("attachments: atts, missingAttachments: missing,"))
        XCTAssertTrue(compose.contains("let server = missing.isEmpty ? gmailDraft : nil"))
        for ask in ["if asksBeforeSending(.send) { return }", "if asksBeforeSending(.schedule(date)) { return }"] {
            XCTAssertTrue(compose.contains("if refusesForMissingAttachments() { return }\n        \(ask)"), ask)
        }
        // Every way in fills it: a Gmail draft, an Outbox or encrypted draft.
        XCTAssertTrue(compose.contains("missingAttachments = missingFiles(of: [draft])\n            loadMissingAttachments()"))
        XCTAssertTrue(compose.contains("missingAttachments = request.localDraft?.missingAttachments\n                ?? request.encryptedDraft?.missingAttachments ?? []\n            loadMissingAttachments()"))
        // Discard in Drafts takes the kept Gmail draft along.
        let discard = try XCTUnwrap(store.range(of: "func discardEncryptedDraft("))
        XCTAssertTrue(store[discard.upperBound...].prefix(700).contains("try PGPLocalDrafts.discard(db, id: id, retiring: gmailDraft)"))
        let drafts = try ForkIdentityTests.repoFile("Sources/DreaMail/UI/EncryptedDraftsSection.swift")
        XCTAssertFalse(drafts.contains("deleteEncryptedDraft("))
        XCTAssertFalse(compose.contains("try? await store.loadAttachments("), "a failed load is never ignored")
    }
}

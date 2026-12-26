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

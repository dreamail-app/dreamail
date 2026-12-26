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
        XCTAssertFalse(compose.contains("try? await store.loadAttachments("), "a failed load is never ignored")
    }
}

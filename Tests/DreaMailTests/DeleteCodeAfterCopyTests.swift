import XCTest

/// DEC-248, DEC-294: "Delete code mails after copying". Off by default; on,
/// only the message the code was copied from goes to Trash, and only when its
/// own text yields that same code.
final class DeleteCodeAfterCopyTests: XCTestCase {
    /// The owner's rule (DEC-285): Trash, never a permanent delete.
    /// `trashCodeMail` goes through `MailStore.trashMessage`: a TRASH label
    /// on that message, or `MailStore.trash` for the conversation's last
    /// live message, whose Gmail side is this change (`threads.trash`);
    /// `RemoteThreadChange` has no delete.
    func testTheActionIsATrashNotADelete() {
        XCTAssertEqual(ThreadUndo.remote(.trash), .trash)
    }

    func testOffByDefaultAndOffTrashesNothing() {
        let defaults = UserDefaults(suiteName: "DeleteCodeAfterCopyTests-\(UUID())")!
        XCTAssertFalse(defaults.bool(forKey: NotificationActions.deleteAfterCopyKey), "off by default")
        XCTAssertNil(trashed("482193", [codeMail("m1", "482193", hour: 1)], enabled: false))
    }

    func testOnTrashesTheSingleCodeMail() {
        XCTAssertEqual(trashed("482193", [codeMail("m1", "482193", hour: 1)])?.id, "m1")
    }

    /// Gmail threads a sender's repeat code mails: only the newest goes.
    func testARepeatSenderLosesOnlyTheNewestCodeMail() {
        let thread = [codeMail("m1", "111111", hour: 1), codeMail("m2", "222222", hour: 2),
                      codeMail("m3", "333333", hour: 3)]
        XCTAssertEqual(trashed("333333", thread)?.id, "m3")
    }

    func testACodeThatCameAsAReplyTakesOnlyItsMessage() {
        let thread = [
            message("m1", from: "Ada <ada@example.com>", text: "Lunch on Friday?", hour: 1),
            message("m2", from: "Me <\(account)>", text: "See you at noon", hour: 2, labels: "SENT"),
            codeMail("m3", "482193", hour: 3),
            message("m4", from: "Ada <ada@example.com>", text: "Great, see you", hour: 4),
        ]
        XCTAssertEqual(trashed("482193", thread)?.id, "m3")
    }

    func testNeverTrashesAMailWithoutTheCode() {
        XCTAssertNil(trashed("482193", [message("m1", from: "Ada <ada@example.com>",
                                                text: "Lunch on Friday?", hour: 1)]), "not a code mail")
        XCTAssertNil(trashed("482193", [codeMail("m1", "777111", hour: 1)]),
                     "another code mail, such as the next one in the queue")
        XCTAssertNil(trashed("482193", [message("m1", from: "Me <\(account)>",
                                                text: "Your verification code is 482193.", hour: 1,
                                                labels: "SENT")]), "the user's own message")
        XCTAssertNil(trashed("", [], enabled: true))
    }

    private let account = "me@example.org"

    private func trashed(_ code: String, _ messages: [Message], enabled: Bool = true) -> Message? {
        NotificationActions.messageToTrash(after: code, in: messages, accountId: account, enabled: enabled)
    }

    private func codeMail(_ id: String, _ code: String, hour: Double) -> Message {
        message(id, from: "ExampleNet <no-reply@example.com>",
                text: "Your verification code is \(code).", hour: hour)
    }

    private func message(_ id: String, from: String, text: String, hour: Double,
                         labels: String = "INBOX") -> Message {
        Message(id: id, accountId: account, gmailId: id, threadId: "t",
                fromHeader: from, toHeader: account, ccHeader: "",
                subject: "Your sign-in code", date: Date(timeIntervalSince1970: hour * 3600),
                snippet: text, bodyText: "", bodyHTML: nil, messageIdHeader: "<\(id)@example.com>",
                referencesHeader: "", labelIds: labels, isUnread: true, hasAttachment: false)
    }

    func testTheKeyIsBackedUp() {
        XCTAssertEqual(SettingsBackup.preferences[NotificationActions.deleteAfterCopyKey], .bool)
        XCTAssertNotNil(SettingsBackup.notable[NotificationActions.deleteAfterCopyKey])
    }
}

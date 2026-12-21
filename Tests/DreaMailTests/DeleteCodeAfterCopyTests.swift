import XCTest

/// DEC-248: "Delete code mails after copying". Off by default; on, only the
/// thread the code was copied from goes to Trash, and only when its own text
/// yields that same code.
final class DeleteCodeAfterCopyTests: XCTestCase {
    private let codeMail = "Your sign-in code\nYour verification code is 482193."

    /// The owner's rule (DEC-285): Trash, never a permanent delete.
    /// `trashCodeMail` goes through `MailStore.trash`, whose Gmail side is
    /// this change (`threads.trash`); `RemoteThreadChange` has no delete.
    func testTheActionIsATrashNotADelete() {
        XCTAssertEqual(ThreadUndo.remote(.trash), .trash)
    }

    func testOffByDefaultAndOffTrashesNothing() {
        let defaults = UserDefaults(suiteName: "DeleteCodeAfterCopyTests-\(UUID())")!
        XCTAssertFalse(defaults.bool(forKey: NotificationActions.deleteAfterCopyKey), "off by default")
        XCTAssertFalse(NotificationActions.trashesAfterCopy("482193", threadText: codeMail, enabled: false))
    }

    func testOnTrashesTheThreadTheCodeCameFrom() {
        XCTAssertTrue(NotificationActions.trashesAfterCopy("482193", threadText: codeMail, enabled: true))
    }

    func testNeverTrashesAMailWithoutTheCode() {
        XCTAssertFalse(NotificationActions.trashesAfterCopy(
            "482193", threadText: "Lunch on Friday?\nSee you at noon.", enabled: true),
            "not a code mail")
        XCTAssertFalse(NotificationActions.trashesAfterCopy(
            "482193", threadText: "Your sign-in code\nYour verification code is 777111.", enabled: true),
            "another code mail, such as the next one in the queue")
        XCTAssertFalse(NotificationActions.trashesAfterCopy("", threadText: "", enabled: true))
    }

    func testNeverTrashesAConversationOfSeveralMessages() {
        XCTAssertFalse(NotificationActions.trashesAfterCopy(
            "482193", threadText: codeMail, enabled: true, messageCount: 2),
            "a code that came as a reply in an existing conversation")
    }

    func testTheKeyIsBackedUp() {
        XCTAssertEqual(SettingsBackup.preferences[NotificationActions.deleteAfterCopyKey], .bool)
        XCTAssertNotNil(SettingsBackup.notable[NotificationActions.deleteAfterCopyKey])
    }
}

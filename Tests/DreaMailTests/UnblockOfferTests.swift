import XCTest

final class UnblockOfferTests: XCTestCase {
    private let blocked: Set<String> = ["bad@example.com", "worse@example.com", "b@y.com"]

    private func thread(_ id: String, account: String = "a@x.com", from: String, all: String = "") -> MailThread {
        var t = MailThread(
            id: "\(account):\(id)", accountId: account, gmailThreadId: id, subject: "S", snippet: "",
            fromDisplay: "F", lastDate: Date(), isUnread: false, isStarred: false,
            inInbox: false, inTrash: false, labelIds: "SPAM", snoozeUntil: nil, participants: "F",
            messageCount: 1, hasAttachment: false, reminderAt: nil)
        t.fromEmail = from
        t.allFromEmails = all
        return t
    }

    private func offer(_ threads: [MailThread]) -> UnblockOffer? {
        UnblockOffer(threads, own: { [$0] }, isBlocked: { blocked.contains($0.lowercased()) })
    }

    func testNoOfferWithoutABlockedSender() {
        XCTAssertNil(offer([]))
        XCTAssertNil(offer([thread("1", from: "ok@example.com", all: "ok@example.com")]))
        XCTAssertNil(offer([thread("1", account: "b@y.com", from: "b@y.com", all: "b@y.com")]),
                     "the account's own address never counts, as in the sweep")
    }

    func testNamesTheBlockedSenderWhoeverWroteLast() {
        let found = offer([thread("1", from: "ok@example.com", all: "Bad@example.com ok@example.com"),
                           thread("2", from: "bad@example.com", all: "bad@example.com"),
                           thread("3", from: "ok@example.com")])
        XCTAssertEqual(found?.senders, ["bad@example.com"])
        XCTAssertEqual(found?.threadIds, ["a@x.com:1", "a@x.com:2"])
        XCTAssertEqual(found?.text, "bad@example.com is blocked: their mail will go back to Spam")
    }

    func testCountsSeveralBlockedSenders() {
        let found = offer([thread("1", from: "bad@example.com"), thread("2", from: "worse@example.com")])
        XCTAssertEqual(found?.senders, ["bad@example.com", "worse@example.com"])
        XCTAssertEqual(found?.text, "2 senders are blocked: their mail will go back to Spam")
    }
}

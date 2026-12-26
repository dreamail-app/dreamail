import UserNotifications
import XCTest

/// DEC-217: the actions on a new-mail notification, which ones a generic
/// notification offers, how an action finds its conversation without any
/// mail detail in the notification, and the reply it sends.
final class NotificationActionsTests: XCTestCase {
    private let salt = "test-salt"
    private let account = "you@example.com"

    private func item(code: String? = nil, account: String? = nil) -> NotificationContent.MailItem {
        let account = account ?? self.account
        return .init(accountId: account, threadId: "\(account):t1", sender: "Ada",
                     subject: "Your sign-in code", code: code)
    }

    func testGenericNotificationsOfferNoReply() {
        let plain = NotificationContent.newMail([item()], detailAccounts: [], salt: salt)
        XCTAssertEqual(plain.map(\.category), [.generic])
        XCTAssertEqual(NotificationActions.Category.generic.actions, [.archive, .trash, .markRead])
        // Owner's choice: Copy code also on a generic notification, whose
        // text still names nothing.
        let coded = NotificationContent.newMail([item(code: "482193")], detailAccounts: [], salt: salt)
        XCTAssertEqual(coded.map(\.category), [.genericCode])
        XCTAssertEqual(coded.first?.title, "New mail")
        XCTAssertEqual(coded.first?.body, "")
        XCTAssertFalse(NotificationActions.Category.genericCode.actions.contains(.reply))
        XCTAssertTrue(NotificationActions.Category.genericCode.actions.contains(.copyCode))
    }

    func testDetailedNotificationsOfferReplyAndCopyCodeOnlyWithACode() {
        let plain = NotificationContent.newMail([item()], detailAccounts: [account], salt: salt)
        XCTAssertEqual(plain.map(\.category), [.detailed])
        XCTAssertEqual(NotificationActions.Category.detailed.actions,
                       [.reply, .archive, .trash, .markRead])
        let coded = NotificationContent.newMail([item(code: "1234")], detailAccounts: [account],
                                                salt: salt)
        XCTAssertEqual(coded.map(\.category), [.detailedCode])
        XCTAssertFalse(coded[0].title.contains("1234") || coded[0].body.contains("1234"),
                       "the code itself never goes into the notification")
    }

    func testACountHasNoActions() {
        let items = (1...2).map { n in
            NotificationContent.MailItem(accountId: account, threadId: "\(account):t\(n)",
                                         sender: "", subject: "")
        }
        let requests = NotificationContent.newMail(items, detailAccounts: [], salt: salt)
        XCTAssertEqual(requests.count, 1)
        XCTAssertNil(requests[0].category)
    }

    func testRegisteredCategoriesNeverBringTheAppForward() {
        let categories = NotificationActions.categories
        XCTAssertEqual(Set(categories.map(\.identifier)),
                       Set(NotificationActions.Category.allCases.map(\.rawValue)))
        for category in categories {
            for action in category.actions {
                XCTAssertFalse(action.options.contains(.foreground), action.identifier)
                XCTAssertTrue(action.options.contains(.authenticationRequired), action.identifier)
            }
        }
        let reply = categories.first { $0.identifier == "mail.detailed" }?.actions.first
        XCTAssertTrue(reply is UNTextInputNotificationAction)
        let delete = categories.first { $0.identifier == "mail.generic" }?.actions
            .first { $0.identifier == NotificationActions.ActionID.trash.rawValue }
        XCTAssertEqual(delete?.title, "Delete")
    }

    func testActionIdentifiers() {
        XCTAssertEqual(NotificationActions.action(identifier: UNNotificationDefaultActionIdentifier,
                                                  text: nil), .open)
        XCTAssertNil(NotificationActions.action(identifier: UNNotificationDismissActionIdentifier,
                                                text: nil))
        XCTAssertEqual(NotificationActions.action(identifier: "mail.reply", text: "Thanks"),
                       .reply("Thanks"))
        XCTAssertEqual(NotificationActions.action(identifier: "mail.trash", text: nil), .trash)
        XCTAssertNil(NotificationActions.action(identifier: "other", text: nil))
        XCTAssertEqual(NotificationActions.action(identifier: "mail.reply", text: "Ok", message: "k"),
                       .reply("Ok", message: "k"))
    }

    func testTargetIsFoundFromTheHashedIdentifier() {
        let id = NotificationContent.newMail([item()], detailAccounts: [], salt: salt)[0].id
        let other = "other@example.com"
        let target = NotificationActions.target(
            of: id, accounts: [other, account],
            threadIds: { $0 == self.account ? ["\(self.account):t0", "\(self.account):t1"] : [] },
            salt: salt)
        XCTAssertEqual(target?.accountId, account)
        XCTAssertEqual(target?.threadId, "\(account):t1")
        // A removed account is not a candidate; a deleted thread is not found.
        XCTAssertNil(NotificationActions.target(of: id, accounts: [other],
                                                threadIds: { _ in ["\(self.account):t1"] }, salt: salt))
        XCTAssertNil(NotificationActions.target(of: id, accounts: [account],
                                                threadIds: { _ in [] }, salt: salt))
        XCTAssertNil(NotificationActions.target(of: "mail.batch", accounts: [account],
                                                threadIds: { _ in [] }, salt: salt))
    }

    // MARK: Reply

    /// Alice's alert, then Bob writes: the reply still answers Alice.
    func testAReplyAnswersTheMessageTheAlertShowed() throws {
        let alice = original()
        var bob = original(from: "Bob <bob@example.com>")
        bob.id = "\(account):m2"
        bob.date = alice.date.addingTimeInterval(60)
        var mine = original(from: account)
        mine.id = "\(account):m3"
        mine.date = alice.date.addingTimeInterval(120)
        mine.labelIds = "SENT"
        XCTAssertEqual(NotificationActions.newestFromOthers([alice, bob, mine], accountId: account)?.id, bob.id)
        let item = NotificationContent.MailItem(accountId: account, threadId: "\(account):t1",
                                                sender: "Ann", subject: "Planning", messageId: alice.id)
        let key = try XCTUnwrap(NotificationContent.newMail([item], detailAccounts: [account]).first?.message)
        XCTAssertFalse(key.contains(account), "a hash, never the address")
        XCTAssertEqual(NotificationActions.shownMessage(key, in: [alice, bob])?.id, alice.id)
        XCTAssertNil(NotificationActions.shownMessage(key, in: [bob]), "gone")
        XCTAssertNil(NotificationActions.shownMessage(nil, in: [alice, bob]), "unknown")
        XCTAssertEqual(NotchPill.mail(item, preview: "", detailed: true, accountTitle: "").messageKey,
                       NotificationContent.hashed(alice.id, salt: NotificationContent.identifierSalt))
    }

    private func original(from: String = "Ann Example <ann@example.com>",
                          replyTo: String? = nil) -> Message {
        var m = Message(id: "\(account):m1", accountId: account, gmailId: "m1",
                        threadId: "\(account):t1", fromHeader: from,
                        toHeader: "you@example.com, bo@example.com", ccHeader: "carol@example.com",
                        bccHeader: "", subject: "Planning", date: Date(), snippet: "",
                        bodyText: "See you Friday.", bodyHTML: nil,
                        messageIdHeader: "<m1@example.com>", referencesHeader: "",
                        labelIds: "INBOX", isUnread: true, hasAttachment: false)
        m.replyToHeader = replyTo
        return m
    }

    private func signature(_ body: String) -> SignatureRecord {
        SignatureRecord(id: 7, accountId: account, name: "Main", body: body, createdAt: Date())
    }

    func testReplyIsAPlainReplyWithSignatureAndQuote() throws {
        var asked: [String] = []
        let reply = try XCTUnwrap(NotificationActions.reply(
            text: "  Sounds good.\n", to: original(), ownAddresses: [account],
            accountAddresses: [account],
            signature: { asked.append($0); return self.signature("Alex") }))
        XCTAssertEqual(reply.to, "ann@example.com", "Reply, not Reply All")
        XCTAssertEqual(reply.subject, "Re: Planning")
        XCTAssertTrue(reply.body.hasPrefix("Sounds good.\n\n-- \nAlex"), reply.body)
        XCTAssertTrue(reply.body.contains("> See you Friday."), "quote kept")
        XCTAssertEqual(reply.signatureStyle, .plain)
        XCTAssertEqual(asked.count, 1)
    }

    func testReplyFollowsReplyToAndNeedsText() {
        let reply = NotificationActions.reply(
            text: "Ok", to: original(replyTo: "list@example.com"), ownAddresses: [account],
            accountAddresses: [account], signature: { _ in nil })
        XCTAssertEqual(reply?.to, "list@example.com")
        XCTAssertEqual(reply?.body.hasPrefix("Ok\n\n"), true)
        XCTAssertNil(NotificationActions.reply(text: " \n", to: original(), ownAddresses: [account],
                                               accountAddresses: [account], signature: { _ in nil }))
    }
}

import GRDB
import XCTest

/// Optional Chat notifications (DEC-348): what notifies, what it says, and
/// when it is taken back. Nothing is posted: `post` and `withdraw` record.
@MainActor
final class ChatNotificationsTests: XCTestCase {
    private typealias Chat = ChatSyncTests
    private typealias Item = NotificationContent.ChatItem
    private let account = ChatConnectTests.account
    private let salt = "salt"

    private final class Log { var posted: [[NotificationContent.ChatItem]] = []; var withdrawn: [String] = []
        var accounts: [String] = [] }

    // MARK: The rule

    private func space(_ id: String, _ kind: ChatSpaceKind, unread: Bool = true, mentioned: Bool = false,
                       account: String? = nil) -> ChatSpaceItem {
        ChatSpaceItem(accountId: account ?? self.account, name: "spaces/\(id)", kind: kind,
                      displayName: kind == .directMessage ? "Ada Example" : "Garden club",
                      unread: unread, mentioned: mentioned)
    }

    private func message(_ space: String, _ id: String = "1", mention: Bool = false, at: TimeInterval = 0)
        -> ChatMessageRecord {
        ChatMessageRecord(accountId: account, spaceName: "spaces/\(space)", name: "spaces/\(space)/messages/\(id)",
                          senderName: "users/2", senderDisplayName: nil,
                          created: ChatConnectTests.clock.addingTimeInterval(at), updated: nil, text: "the secret text",
                          placeholder: nil, threadReply: false, mentionsMe: mention)
    }

    private func items(_ spaces: [ChatSpaceItem], _ messages: [ChatMessageRecord], on: Bool = true,
                       viewing: String? = nil, quiet: Bool = false) -> [Item] {
        let rule = ChatNotifications(enabled: { _ in on }, viewing: { $0.space == viewing }, quiet: { quiet })
        let fresh = Dictionary(grouping: messages) { ChatSpaceItem.Key(accountId: $0.accountId, space: $0.spaceName) }
        return rule.items(fresh: fresh, spaces: spaces, names: ["users/2": "Ada Example"])
    }

    func testDirectMessagesGroupChatsAndMentionsNotifyOtherSpaceMessagesDoNot() {
        XCTAssertEqual(items([space("D", .directMessage)], [message("D")]),
                       [Item(accountId: account, space: "spaces/D", sender: "Ada Example",
                             spaceName: "Direct message", message: "spaces/D/messages/1")])
        XCTAssertEqual(items([space("G", .groupChat)], [message("G")]).map(\.spaceName), ["Garden club"])
        XCTAssertEqual(items([space("S", .space)], [message("S")]), [])
        XCTAssertEqual(items([space("S", .space, mentioned: true)], [message("S", mention: true)]).count, 1)
        // An earlier mention still unread does not let an ordinary message through.
        XCTAssertEqual(items([space("S", .space, mentioned: true)], [message("S")]), [])
    }

    func testSilentCases() {
        let dm = [space("D", .directMessage)], news = [message("D")]
        XCTAssertEqual(items(dm, news, on: false), [], "off for the account")
        XCTAssertEqual(items(dm, news, viewing: "spaces/D"), [], "open and in view")
        XCTAssertEqual(items(dm, news, viewing: "spaces/X").count, 1)
        XCTAssertEqual(items(dm, news, quiet: true), [], "locked or presenting")
        XCTAssertEqual(items([space("D", .directMessage, unread: false)], news), [], "read elsewhere")
        XCTAssertEqual(items([], news), [], "the conversation is gone")
    }

    func testSeveralMessagesOfAConversationAreOneItemWithTheNewest() {
        let found = items([space("D", .directMessage), space("G", .groupChat)],
                          [message("D", "1"), message("D", "2", at: 5), message("G", "3", at: 9)])
        XCTAssertEqual(found.map(\.message), ["spaces/G/messages/3", "spaces/D/messages/2"])
        XCTAssertEqual(found.map(\.count), [1, 2])
    }

    func testAskedAgainRightBeforePosting() {
        let d = space("D", .directMessage), item = Item(accountId: account, space: "spaces/D", sender: "", spaceName: "", message: "")
        func due(_ spaces: [ChatSpaceItem], on: Bool = true, viewing: Bool = false, quiet: Bool = false, connected: Bool = true) -> Int {
            ChatNotifications(enabled: { _ in on }, viewing: { _ in viewing }, quiet: { quiet })
                .stillDue([item], spaces: spaces) { _ in connected }.count
        }
        XCTAssertEqual(due([d]), 1)
        XCTAssertEqual(due([space("D", .directMessage, unread: false)]), 0, "read")
        XCTAssertEqual(due([d], on: false), 0)
        XCTAssertEqual(due([d], viewing: true), 0)
        XCTAssertEqual(due([d], quiet: true), 0, "locked or presenting meanwhile")
        XCTAssertEqual(due([d], connected: false), 0)
    }

    // MARK: The words

    private func item(_ n: Int, count: Int = 1) -> Item {
        Item(accountId: account, space: "spaces/\(n)", sender: "Ada Example", spaceName: "Garden club",
             message: "spaces/\(n)/messages/1", count: count)
    }

    func testGenericUnlessTheAccountShowsSenders() {
        let generic = NotificationContent.newChat([item(1, count: 4)], detailed: false, salt: salt)
        XCTAssertEqual(generic.map(\.title), ["New chat message"])
        XCTAssertEqual(generic.map(\.body), [""])
        let detailed = NotificationContent.newChat([item(1)], detailed: true, salt: salt)
        XCTAssertEqual(detailed.map(\.title), ["Ada Example"])
        XCTAssertEqual(detailed.map(\.body), ["Chat · Garden club"])
        // One sound per message, Chat's own; no mail action; nothing but hashes outside the text.
        for request in generic + detailed {
            XCTAssertFalse(request.sound)
            XCTAssertNil(request.category)
            let content = Notifier.content(for: request)
            XCTAssertNil(content.sound)
            XCTAssertTrue(content.userInfo.isEmpty)
            XCTAssertFalse(request.id.contains("spaces") || request.id.contains("@"), request.id)
        }
        XCTAssertEqual(generic[0].id, detailed[0].id, "a later one replaces it")
    }

    func testManyConversationsAtOnceAreACount() {
        let requests = NotificationContent.newChat((1...4).map { item($0, count: $0) }, detailed: true, salt: salt)
        XCTAssertEqual(requests.map(\.title), ["10 new chat messages"])
        XCTAssertEqual(requests.map(\.body), [""])
        XCTAssertEqual(NotificationContent.newChat((1...3).map { item($0) }, detailed: true, salt: salt).count, 3)
    }

    func testThePillSaysTheSameAndHasNoReply() {
        let detailed = NotificationContent.newChat([item(1)], detailed: true, salt: salt)
        let pill = NotchPill.chat(detailed[0], item: item(1), accountTitle: "Personal")
        XCTAssertEqual([pill.id, pill.title, pill.detail], [detailed[0].id, "Ada Example", "Chat · Garden club"])
        XCTAssertTrue(pill.opensOnly && pill.showsSender)
        XCTAssertFalse(pill.canReply)
        let generic = NotificationContent.newChat([item(1)], detailed: false, salt: salt)
        XCTAssertFalse(NotchPill.chat(generic[0], item: item(1), accountTitle: "Personal").showsSender)
    }

    /// A mail sync, or "Important mail only", takes off mail pills alone.
    func testMailPassesLeaveAChatPill() {
        let request = NotificationContent.newChat([item(1)], detailed: false, salt: salt)[0]
        var queue = NotchQueue()
        queue.push([.chat(request, item: item(1), accountTitle: ""), NotchPill(id: "mail/1", title: "New mail")], now: Date())
        queue.remove(now: Date()) { $0.isNewMail }
        XCTAssertEqual(queue.current?.id, request.id)
        XCTAssertEqual(queue.moreCount, 0)
    }

    /// A busy conversation does not hold the notch while others wait, and
    /// its later message is not lost: it comes after them.
    func testALaterMessageWaitsBehindTheOthers() {
        let start = Date(timeIntervalSince1970: 0), request = NotificationContent.newChat([item(1)], detailed: false, salt: salt)[0]
        func pill(_ message: String) -> NotchPill {
            var pill = NotchPill.chat(request, item: item(1), accountTitle: "")
            pill.messageId = message
            return pill
        }
        var queue = NotchQueue()
        queue.push(pill("1"), now: start)
        let first = queue.deadline
        queue.push(pill("2"), now: start.addingTimeInterval(2))
        XCTAssertEqual(queue.current?.messageId, "2")
        XCTAssertEqual(queue.deadline, first?.addingTimeInterval(2), "alone: its full time again")
        queue.push(NotchPill(id: "mail/1", title: "New mail"), now: start.addingTimeInterval(3))
        queue.push(pill("3"), now: start.addingTimeInterval(4))
        queue.push(pill("4"), now: start.addingTimeInterval(5))
        XCTAssertEqual(queue.current?.messageId, "2", "the one on screen stays as it is")
        XCTAssertEqual(queue.deadline, first?.addingTimeInterval(2))
        XCTAssertEqual(queue.waiting.map(\.messageId), [nil, "4"], "the mail first, then the newest message")

        var read = queue
        read.remove(now: start) { $0.id == request.id }
        XCTAssertEqual(read.current?.id, "mail/1", "reading the conversation takes both off")
        XCTAssertTrue(read.waiting.isEmpty)

        queue.close(now: start.addingTimeInterval(6))
        XCTAssertEqual(queue.current?.id, "mail/1")
        queue.close(now: start.addingTimeInterval(7))
        XCTAssertEqual(queue.current?.messageId, "4")
    }

    func testOffWithdrawsOnlyChatAndAClickFindsTheConversation() throws {
        let chat = NotificationContent.chatIdentifier(accountId: account, space: "spaces/D", salt: salt)
        let count = NotificationContent.chatIdentifier(accountId: account, space: nil, salt: salt)
        let mail = NotificationContent.identifier(kind: .mail, accounts: [account], key: "k", salt: salt)
        let gone = { (kinds: Set<NotificationContent.Kind>?) in
            [chat, count, mail].filter {
                NotificationContent.belongs($0, toAccount: self.account, kinds: kinds, salt: self.salt)
            }
        }
        XCTAssertEqual(gone([.chat]), [chat, count])
        XCTAssertEqual(gone([.mail]), [mail], "mail's Off leaves Chat")
        XCTAssertEqual(gone(nil), [chat, count, mail], "a removed account")

        let spaces = [space("X", .space), space("D", .directMessage, account: "other@gmail.com"),
                      space("D", .directMessage)]
        let target = { (id: String, accounts: [String]) in
            ChatNotifications.target(of: id, accounts: accounts, spaces: spaces, salt: self.salt)
        }
        XCTAssertEqual(target(chat, ["other@gmail.com", account])?.space?.id, account + "|spaces/D")
        XCTAssertEqual(target(count, [account])?.accountId, account)
        XCTAssertNil(target(count, [account])?.space)
        XCTAssertNil(target(chat, ["other@gmail.com"]), "the account is gone")
        XCTAssertTrue(NotificationContent.isChat(chat))
        XCTAssertFalse(NotificationContent.isChat(mail))
    }

    // MARK: Taking them back

    func testReadOrGoneConversationsAreWithdrawn() {
        let id = { (space: String?) in
            NotificationContent.chatIdentifier(accountId: self.account, space: space.map { "spaces/\($0)" }, salt: self.salt)
        }
        let settled = { (old: [ChatSpaceItem], new: [ChatSpaceItem]) in
            Set(ChatNotifications.settled(from: old, to: new, salt: self.salt))
        }
        let d = space("D", .directMessage), g = space("G", .groupChat)
        let dRead = space("D", .directMessage, unread: false), gRead = space("G", .groupChat, unread: false)
        XCTAssertEqual(settled([d, g], [dRead, g]), [id("D")], "the count stays while one waits")
        XCTAssertEqual(settled([dRead, g], [dRead, gRead]), [id("G"), id(nil)])
        XCTAssertEqual(settled([d], []), [id("D"), id(nil)], "left, or Chat disconnected")
        XCTAssertEqual(settled([], [dRead, g]), [id("D")], "at launch: read while DreaMail was closed")
        XCTAssertEqual(settled([dRead], [d]), [])
        XCTAssertEqual(settled([dRead], [dRead]), [])
    }

    // MARK: Through the polling

    private func harness(_ fake: Chat.FakeChat, _ log: Log, viewing: Bool = false) throws -> ChatConnectTests.Harness {
        let h = try ChatConnectTests.Harness()
        h.net.respond = { request, _ in fake.answer(request) }
        try h.connectedAccount()
        h.chat.notifications = ChatNotifications(
            enabled: { _ in true }, viewing: { _ in viewing },
            post: { log.posted.append($0) }, withdraw: { log.withdrawn += $0 },
            withdrawAccount: { log.accounts.append($0) })
        return h
    }

    private func dm() -> Chat.FakeChat {
        let fake = Chat.FakeChat()
        fake.spaces = [Chat.space("D", type: "DIRECT_MESSAGE")]
        fake.members = ["spaces/D": #"{"member":{"name":"users/1","displayName":"Me","type":"HUMAN"}},{"member":{"name":"users/2","displayName":"Ada Example","type":"HUMAN"}}"#]
        fake.messages = ["spaces/D": [Chat.message("D", "1", from: "users/2", at: "2026-12-01T10:00:00Z", text: "old")]]
        return fake
    }

    /// New messages arrive in the DM, the newest first.
    private func arrive(_ fake: Chat.FakeChat, _ messages: [(String, String)]) {
        let active = "2026-12-01T10:0\(messages.count):00Z"
        fake.spaces = [Chat.space("D", type: "DIRECT_MESSAGE", active: active)]
        for (i, message) in messages.enumerated() {
            fake.messages["spaces/D"]?.insert(Chat.message("D", message.0, from: message.1,
                                                           at: "2026-12-01T10:0\(i + 1):00Z", text: "the secret text"), at: 0)
        }
    }

    func testTheFirstReadIsSilentThenOneItemAndReadingItOnThePhoneWithdrawsIt() async throws {
        let fake = dm(), log = Log()
        let h = try harness(fake, log)
        await h.chat.refresh(accountId: account)
        XCTAssertTrue(log.posted.isEmpty, "the first read after launch")
        arrive(fake, [("2", "users/2"), ("3", "users/2"), ("4", "users/1")])
        await h.chat.refresh(accountId: account)
        XCTAssertEqual(log.posted, [[Item(accountId: account, space: "spaces/D", sender: "Ada Example",
                                          spaceName: "Direct message", message: "spaces/D/messages/3", count: 2)]],
                       "one for the conversation, own messages apart")
        await h.chat.refresh(accountId: account)
        XCTAssertEqual(log.posted.count, 1, "never twice")
        log.withdrawn = []
        fake.readStates = ["spaces/D": "2026-12-01T10:30:00Z"]
        await h.chat.refresh(accountId: account)
        XCTAssertTrue(log.withdrawn.contains(NotificationContent.chatIdentifier(accountId: account, space: "spaces/D")))
    }

    func testOwnMessagesAndMessagesReadElsewhereDoNotNotify() async throws {
        let fake = dm(), log = Log()
        let h = try harness(fake, log)
        await h.chat.refresh(accountId: account)
        arrive(fake, [("2", "users/1")])
        await h.chat.refresh(accountId: account)
        fake.readStates = ["spaces/D": "2026-12-01T10:30:00Z"]
        arrive(fake, [("3", "users/1"), ("4", "users/2")])
        await h.chat.refresh(accountId: account)
        XCTAssertTrue(log.posted.isEmpty)
    }

    /// The open conversation's own reads notify too, unless it is in view.
    func testTheOpenConversationNotifiesOnlyWhenNotInView() async throws {
        for (viewing, readOnPhone) in [(true, false), (false, true), (false, false)] {
            let fake = dm(), log = Log()
            let h = try harness(fake, log, viewing: viewing)
            await h.chat.refresh(accountId: account)
            arrive(fake, [("2", "users/2")])
            if readOnPhone { fake.readStates = ["spaces/D": "2026-12-01T10:30:00Z"] }
            await h.chat.refreshOpen(ChatSpaceItem.Key(accountId: account, space: "spaces/D"))
            XCTAssertEqual(log.posted.count, viewing || readOnPhone ? 0 : 1, "viewing \(viewing), read \(readOnPhone)")
        }
    }

    func testLosingAccessWithdrawsTheNotifications() async throws {
        let log = Log()
        let h = try harness(dm(), log)
        await h.chat.refresh(accountId: account)
        let id = NotificationContent.chatIdentifier(accountId: account, space: "spaces/D")
        XCTAssertEqual(h.chat.spaces.filter(\.notifies).count, 1)
        log.withdrawn = []
        try await h.chat.disconnect(accountId: account)
        XCTAssertTrue(log.withdrawn.contains(id), "disconnected, or the account removed")

        // Before the first list load: an earlier run's notification goes too.
        let early = Log()
        try await harness(dm(), early).chat.disconnect(accountId: account)
        XCTAssertEqual(early.accounts, [account])

        let refused = Log()
        let r = try harness(dm(), refused)
        await r.chat.refresh(accountId: account)
        refused.withdrawn = []
        await r.chat.noteFailure(ChatError.http(403, reason: "PERMISSION_DENIED"), accountId: account)
        XCTAssertTrue(refused.withdrawn.contains(id), "Google refuses the account")
        XCTAssertEqual(refused.accounts, [account], "at once, before the reload")

        let lost = Log()
        try await harness(dm(), lost).chat.noteFailure(ChatError.notGranted, accountId: account)
        XCTAssertEqual(lost.accounts, [account], "the grant is gone, the cache stays")

        let narrow = Log()
        let n = try harness(dm(), narrow)
        n.grantedScope = ChatScope.connect.joined(separator: " ")
        await n.chat.refresh(accountId: account)
        XCTAssertEqual(n.chat.status(for: account), .needsUpgrade)
        XCTAssertEqual(narrow.accounts, [account], "a narrower token")
    }

    /// A launch with no token for the account: a disconnect cut short.
    func testALaunchWithNoTokenWithdraws() async throws {
        let log = Log()
        let h = try harness(dm(), log)
        h.keychain.value = .notFound
        h.chat.startSync { [account] in
            ChatPollContext(accountIds: [account], panelShown: false, appActive: false, lowPower: false, offline: true)
        }
        for _ in 0..<200 where log.accounts.isEmpty { try await Task.sleep(nanoseconds: 10_000_000) }
        await h.chat.stopSync()?.value
        XCTAssertEqual(log.accounts, [account])
    }

    /// @all notifies everyone in the space; a message the user wrote from
    /// another of their accounts notifies nobody.
    func testAtAllNotifiesAndTheUsersOtherAccountDoesNot() async throws {
        for (sender, count) in [("users/2", 1), ("users/9", 0)] {
            let fake = dm(), log = Log()
            fake.spaces = [Chat.space("S", type: "SPACE")]
            fake.messages = ["spaces/S": [Chat.message("S", "1", from: "users/2", at: "2026-12-01T10:00:00Z", text: "old")]]
            let h = try harness(fake, log)
            try await h.db.write { db in
                try Account(id: "other@gmail.com", displayName: "", historyId: nil, lastSyncAt: nil, senderName: "").insert(db)
                try ChatAccountRecord(accountId: "other@gmail.com", userName: "users/9", polledAt: nil, lostAt: nil).insert(db)
            }
            await h.chat.refresh(accountId: account)
            fake.spaces = [Chat.space("S", type: "SPACE", active: "2026-12-01T10:05:00Z")]
            fake.messages["spaces/S"]?.insert(Chat.message(
                "S", "2", from: sender, at: "2026-12-01T10:05:00Z", text: "hello",
                extra: #","annotations":[{"type":"USER_MENTION","userMention":{"user":{"name":"users/all"}}}]"#), at: 0)
            await h.chat.refresh(accountId: account)
            XCTAssertEqual(log.posted.count, count, sender)
        }
    }

    // MARK: The setting

    func testOffByDefaultAndOffWithdraws() throws {
        let q = try DatabaseQueue()
        try AppDatabase.migrator.migrate(q, upTo: "v114")
        try q.write { try $0.execute(sql: "INSERT INTO account (id, displayName, senderName) VALUES ('a@x.com', 'A', '')") }
        try AppDatabase.migrator.migrate(q)
        XCTAssertEqual(try q.read { try Account.fetchOne($0)?.chatNotifications }, false)
        var withdrawn: [String] = []
        try q.write { try ChatNotificationSetting.set($0, accountId: "a@x.com", on: true) { withdrawn.append($0) } }
        XCTAssertEqual(try q.read { try Account.fetchOne($0)?.chatNotifications }, true)
        XCTAssertEqual(withdrawn, [])
        try q.write { try ChatNotificationSetting.set($0, accountId: "a@x.com", on: false) { withdrawn.append($0) } }
        XCTAssertEqual(withdrawn, ["a@x.com"])
    }
}

import Foundation

/// Optional notifications for new Chat messages (DEC-348), off by default,
/// per account, shown by the mail's own path (`NotificationContent`,
/// `Notifier`, the notch). Never the text of a message, and no log
/// (DEC-121). What notifies is decided here; the settings, the Mac's state
/// and the posting are injected.
@MainActor
struct ChatNotifications {
    /// The account's "Chat notifications".
    var enabled: (String) -> Bool = { _ in false }
    /// The conversation is open and visible, with DreaMail active.
    var viewing: (ChatSpaceItem.Key) -> Bool = { _ in false }
    /// Screen locked, or the user presenting.
    var quiet: () -> Bool = { false }
    var post: ([NotificationContent.ChatItem]) async -> Void = { _ in }
    var withdraw: ([String]) -> Void = { _ in }
    var withdrawAccount: (String) -> Void = { _ in }

    /// What to notify of what one read stored (`fresh`: new messages from
    /// others, by conversation): one item per conversation, newest first.
    /// Every message of a direct message or a group chat, and the @mentions
    /// of the user in a space, as Gmail (DEC-120). Nothing for a conversation
    /// in view or read elsewhere meanwhile (`spaces`, as just stored), or while
    /// the Mac is `quiet`. `names`: the senders' names by `users/{id}`.
    func items(fresh: [ChatSpaceItem.Key: [ChatMessageRecord]], spaces: [ChatSpaceItem],
               names: [String: String]) -> [NotificationContent.ChatItem] {
        let news = spaces.compactMap { space -> (ChatSpaceItem, ChatMessageRecord, Int)? in
            guard space.notifies, enabled(space.accountId), !viewing(space.key) else { return nil }
            let messages = (fresh[space.key] ?? []).filter { space.kind != .space || $0.mentionsMe }
            return messages.max { $0.created < $1.created }.map { (space, $0, messages.count) }
        }
        guard !news.isEmpty, !quiet() else { return [] }
        return news.sorted { $0.1.created > $1.1.created }.map { space, message, count in
            NotificationContent.ChatItem(
                accountId: space.accountId, space: space.name,
                sender: message.senderName.flatMap { names[$0] } ?? "Someone",
                spaceName: space.notificationName, message: message.name, count: count)
        }
    }

    /// What of `items` may still show, asked right before posting: the
    /// settings and the Mac can have changed since.
    func stillDue(_ items: [NotificationContent.ChatItem], spaces: [ChatSpaceItem],
                  connected: (String) -> Bool) -> [NotificationContent.ChatItem] {
        guard !items.isEmpty, !quiet() else { return [] }
        let waiting = Set(spaces.filter(\.notifies).map(\.key))
        return items.filter {
            let key = ChatSpaceItem.Key(accountId: $0.accountId, space: $0.space)
            return waiting.contains(key) && enabled($0.accountId) && connected($0.accountId) && !viewing(key)
        }
    }

    /// The notifications to take back when the list goes from `old` to
    /// `new`: conversations read (here or elsewhere), left or deleted, and an
    /// account's count once none of its conversations waits. A conversation
    /// not in `old` counts as waiting before: at launch, what an earlier run
    /// left in Notification Center goes too.
    static func settled(from old: [ChatSpaceItem], to new: [ChatSpaceItem],
                        salt: String = NotificationContent.identifierSalt) -> [String] {
        let quietBefore = Set(old.filter { !$0.notifies }.map(\.key))
        let waiting = Set(new.filter(\.notifies).map(\.key))
        let all = Set((old + new).map(\.key))
        let done = all.subtracting(waiting).subtracting(quietBefore)
        let accounts = Set(done.map(\.accountId)).subtracting(waiting.map(\.accountId))
        return done.map { NotificationContent.chatIdentifier(accountId: $0.accountId, space: $0.space, salt: salt) }
            + accounts.map { NotificationContent.chatIdentifier(accountId: $0, space: nil, salt: salt) }
    }

    /// What a notification is about: its account, and its conversation (nil
    /// for a count, or one that is gone). Nil for an account not in
    /// `accounts`: removed, or with no Chat any more.
    static func target(of identifier: String, accounts: [String], spaces: [ChatSpaceItem],
                       salt: String = NotificationContent.identifierSalt)
        -> (accountId: String, space: ChatSpaceItem?)? {
        guard let account = accounts.first(where: {
            NotificationContent.belongs(identifier, toAccount: $0, kinds: [.chat], salt: salt)
        }) else { return nil }
        return (account, spaces.first {
            $0.accountId == account && identifier
                == NotificationContent.chatIdentifier(accountId: account, space: $0.name, salt: salt)
        })
    }
}

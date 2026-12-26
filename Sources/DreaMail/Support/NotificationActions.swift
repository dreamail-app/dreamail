import AppKit
import Foundation
import GRDB
import UserNotifications

/// The actions on a new-mail notification (DEC-217): Reply, Archive,
/// Delete, Mark as read, and Copy code when the mail holds a sign-in or
/// verification code (`VerificationCode`). Each runs in the background;
/// only a click on the notification itself opens the conversation.
///
/// Privacy (DEC-014, DEC-056, DEC-217): Reply puts the conversation's
/// content one keystroke away, so it is offered only for accounts that show
/// sender and subject. Archive, Delete, Mark as read and, by the owner's
/// choice, Copy code are offered for generic notifications too; the
/// notification text itself stays "New mail".
///
/// Of the mail, the notification's `userInfo` holds only the salted hash of
/// the message shown, for Reply: an action finds its conversation again from the identifier, whose account and
/// thread are salted hashes (`target`), and Copy code reads the code again
/// from the stored mail.
enum NotificationActions {
    /// The category a notification is posted with. Its name says only which
    /// buttons it has, never anything about the mail.
    enum Category: String, CaseIterable {
        case generic = "mail.generic"
        case genericCode = "mail.generic.code"
        case detailed = "mail.detailed"
        case detailedCode = "mail.detailed.code"

        init(detailed: Bool, hasCode: Bool) {
            switch (detailed, hasCode) {
            case (false, false): self = .generic
            case (false, true): self = .genericCode
            case (true, false): self = .detailed
            case (true, true): self = .detailedCode
            }
        }

        var actions: [ActionID] {
            switch self {
            case .generic: [.archive, .trash, .markRead]
            case .genericCode: [.copyCode, .archive, .trash, .markRead]
            case .detailed: [.reply, .archive, .trash, .markRead]
            case .detailedCode: [.copyCode, .reply, .archive, .trash, .markRead]
            }
        }
    }

    enum ActionID: String, CaseIterable {
        case reply = "mail.reply"
        case archive = "mail.archive"
        case trash = "mail.trash"
        case markRead = "mail.markRead"
        case copyCode = "mail.copyCode"

        var title: String {
            switch self {
            case .reply: "Reply"
            case .archive: "Archive"
            // Gmail's notification "Delete" moves to Trash, never deletes.
            case .trash: "Delete"
            case .markRead: "Mark as read"
            case .copyCode: "Copy code"
            }
        }
    }

    /// What the user picked.
    enum Action: Equatable {
        /// A click on the notification: open the conversation.
        case open
        /// `message`: the hashed id of the message the alert showed.
        case reply(String, message: String? = nil)
        case archive, trash, markRead, copyCode
    }

    /// The categories registered at launch. No action brings DreaMail
    /// forward (no `.foreground`); each needs the Mac unlocked.
    static var categories: Set<UNNotificationCategory> {
        Set(Category.allCases.map { category in
            UNNotificationCategory(identifier: category.rawValue,
                                   actions: category.actions.map(unAction),
                                   intentIdentifiers: [])
        })
    }

    private static func unAction(_ id: ActionID) -> UNNotificationAction {
        var options: UNNotificationActionOptions = [.authenticationRequired]
        if id == .trash { options.insert(.destructive) }
        guard id == .reply else {
            return UNNotificationAction(identifier: id.rawValue, title: id.title, options: options)
        }
        return UNTextInputNotificationAction(identifier: id.rawValue, title: id.title,
                                             options: options, textInputButtonTitle: "Send",
                                             textInputPlaceholder: "Reply")
    }

    /// The response's action; nil for a dismissal or an unknown action.
    static func action(identifier: String, text: String?, message: String? = nil) -> Action? {
        if identifier == UNNotificationDefaultActionIdentifier { return .open }
        switch ActionID(rawValue: identifier) {
        case .reply: return .reply(text ?? "", message: message)
        case .archive: return .archive
        case .trash: return .trash
        case .markRead: return .markRead
        case .copyCode: return .copyCode
        case nil: return nil
        }
    }

    /// Settings ▸ General ▸ "Copy sign-in codes as they arrive" (DEC-222),
    /// on by default (DEC-285).
    static let autoCopyKey = "autoCopyCodes"
    static let autoCopyDefault = true

    /// Settings ▸ Notifications ▸ "Delete code mails after copying"
    /// (DEC-248), off by default.
    static let deleteAfterCopyKey = "deleteCodeMailsAfterCopy"

    static func autoCopyOn(_ defaults: UserDefaults = .standard) -> Bool {
        // `object(forKey:)` is a string for a `-autoCopyCodes NO` launch argument.
        defaults.object(forKey: autoCopyKey) == nil ? autoCopyDefault : defaults.bool(forKey: autoCopyKey)
    }

    /// The message that copying `code` moves to Trash (DEC-248, DEC-294):
    /// with the setting on, the newest of `messages` not sent by the user
    /// and not in Trash whose own subject and snippet yield that same code.
    /// Only that message, never the rest of its conversation: earlier codes
    /// from the same sender, replies from others and the user's own
    /// messages stay. Nil when none matches, so a mail without the code is
    /// never touched.
    static func messageToTrash(after code: String, in messages: [Message], accountId: String,
                               enabled: Bool) -> Message? {
        guard enabled else { return nil }
        return messages.sorted { $0.date > $1.date }.first { m in
            !SyncEngine.isOwnOutbound(m, accountEmail: accountId.lowercased())
                && !SyncEngine.labelIdsContain(m.labelIds, "TRASH")
                && VerificationCode.find(in: m.subject + "\n" + m.snippet) == code
        }
    }

    /// With the setting on, the code of the newest item that holds one
    /// (`items` come newest first), marked `codeCopied` so its alert says
    /// so. Nil, and nothing marked, when off or no item has a code. Only
    /// new mail reaches here: first syncs and backlog never do
    /// (`NewMailNotifications.fresh`).
    static func autoCopy(_ items: inout [NotificationContent.MailItem], enabled: Bool) -> String? {
        guard enabled, let i = items.firstIndex(where: { $0.code != nil }) else { return nil }
        items[i].codeCopied = true
        return items[i].code
    }

    /// On the pasteboard marked concealed and transient, so clipboard
    /// managers that honour the nspasteboard.org markers do not keep it.
    /// This Mac only: Universal Clipboard does not carry it to other devices.
    /// Never cleared later (#455).
    static func copyConcealed(_ code: String, to board: NSPasteboard = .general) {
        board.prepareForNewContents(with: .currentHostOnly)
        board.setString(code, forType: .string)
        board.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"))
        board.setString("", forType: NSPasteboard.PasteboardType("org.nspasteboard.TransientType"))
    }

    /// The message each conversation's alert shows (`newestFromOthers`).
    static func shownMessageIds(_ db: Database, threads: [MailThread]) throws -> [String: String] {
        var ids: [String: String] = [:]
        for thread in threads {
            let messages = try Message.filter(Column("threadId") == thread.id).fetchAll(db)
            ids[thread.id] = newestFromOthers(messages, accountId: thread.accountId)?.id
        }
        return ids
    }

    static func newestFromOthers(_ messages: [Message], accountId: String) -> Message? {
        messages.sorted { $0.date > $1.date }.first { m in
            !SyncEngine.isOwnOutbound(m, accountEmail: accountId.lowercased())
                && !SyncEngine.labelIdsContain(m.labelIds, "TRASH")
                && !SyncEngine.labelIdsContain(m.labelIds, "SPAM")
                && !SyncEngine.labelIdsContain(m.labelIds, "DRAFT")
        }
    }

    /// The message an alert's Reply answers: the one it showed, never a later
    /// one. Nil when unknown or gone: nothing may then be sent unseen.
    static func shownMessage(_ key: String?, in messages: [Message],
                             salt: String = NotificationContent.identifierSalt) -> Message? {
        messages.first { NotificationContent.hashed($0.id, salt: salt) == key }
    }

    /// The account and conversation a per-thread notification is about,
    /// found by hashing the candidates as `NotificationContent` did; nil
    /// for a count ("3 new messages"), another kind, or a conversation no
    /// longer stored. `threadIds` gives an account's stored thread ids.
    static func target(of identifier: String, accounts: [String],
                       threadIds: (String) -> [String],
                       salt: String = NotificationContent.identifierSalt)
        -> (accountId: String, threadId: String)? {
        let parts = identifier.split(separator: "/", maxSplits: 2,
                                     omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3,
              let kind = NotificationContent.Kind(rawValue: parts[0]),
              kind == .mail || kind == .reminder,
              !parts[1].contains(","),
              let account = accounts.first(where: {
                  NotificationContent.hashed($0, salt: salt) == parts[1]
              }),
              let thread = threadIds(account).first(where: {
                  NotificationContent.hashed($0, salt: salt) == parts[2]
              })
        else { return nil }
        return (account, thread)
    }

    /// A reply typed in a notification, as compose would make it: Reply
    /// (never Reply All) to the newest message, from the address it reached,
    /// "Re: " subject, the account's reply signature and the quote below.
    struct Reply: Equatable {
        var to: String
        var fromEmail: String
        var subject: String
        var body: String
        var signatureStyle: ComposeSignatureStyle
    }

    /// Nil when there is nothing to send: empty text, or no one to reply to.
    /// `ownAddresses`: every account's addresses (Reply's own-mail rule);
    /// `accountAddresses`: the receiving account's own and send-as ones.
    /// `signature`: the reply default of the From address ("" for the
    /// account's primary one).
    static func reply(text: String, to original: Message, ownAddresses: Set<String>,
                      accountAddresses: Set<String>,
                      signature: (String) -> SignatureRecord?) -> Reply? {
        let typed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !typed.isEmpty else { return nil }
        let to = ReplyRecipients.compute(for: original, ownAddresses: ownAddresses,
                                         replyAll: false).to
        guard !to.isEmpty else { return nil }
        let subject = original.subject.lowercased().hasPrefix("re:")
            ? original.subject : "Re: \(original.subject)"
        // Joined as compose joins the editor and the collapsed quote, so the
        // send path still recognises the quote and sends Gmail's HTML one.
        let from = DeliveredAddress.replyFromEmail(for: original, ownEmails: accountAddresses) ?? ""
        let chosen = signature(from)
        var body = typed + "\n\n" + ReplyComposer.plainQuote(of: original)
        if let chosen { body = ComposeSignature.assembled(body: body, signature: chosen) }
        let style: ComposeSignatureStyle = ComposeSignature.richId(of: chosen).map { .rich($0) } ?? .plain
        return Reply(to: to.joined(separator: ", "), fromEmail: from,
                     subject: subject, body: body, signatureStyle: style)
    }
}

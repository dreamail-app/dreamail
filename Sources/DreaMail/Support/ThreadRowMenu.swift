import Foundation

/// One conversation action as the menus and toolbars show it: Gmail's
/// wording for the list row's context menu, and one SF Symbol per action,
/// read by the row menu, the conversation toolbar and the command palette,
/// so one action has one glyph across the app (the row's hover buttons keep
/// their own table, `ThreadRowHoverAction`; a test holds the two together).
/// Monochrome (DEC-021).
enum ThreadRowMenuItem: String, CaseIterable, Hashable {
    // Gmail's groups.
    case reply, replyAll, forward, forwardAsAttachment
    case moveToInbox, archive, delete, markUnread, markRead, snooze
    case moveTo, labelAs, mute, unmute
    case findFromSender, filterLikeThis
    // The app's own items, kept after Gmail's groups. Gmail's row menu has
    // no spam or block: the owner's deliberate difference (DEC-267).
    case blockSender, reportSpam, notSpam
    case star, unstar, remindMe, addVIP, removeVIP, copyLink

    /// Gmail's wording. `sender`: the row's sender display name, already
    /// cleaned (`SenderSearch.displayName`). Move to and Label as open the
    /// app's pickers (Gmail shows submenus), hence the ellipsis. The VIP
    /// titles carry the address and come from `ParticipantMenuVIP`.
    func title(sender: String = "") -> String {
        switch self {
        case .reply: return "Reply"
        case .replyAll: return "Reply all"
        case .forward: return "Forward"
        case .forwardAsAttachment: return MessageActions.title(.forwardAsAttachment, senderName: "")
        case .moveToInbox: return InboxMove.title
        case .archive: return "Archive"
        case .delete: return "Delete"
        case .markUnread: return "Mark as unread"
        case .markRead: return "Mark as read"
        case .snooze: return "Snooze"
        case .moveTo: return "Move to…"
        case .labelAs: return "Label as…"
        case .mute: return "Mute"
        case .unmute: return "Unmute"
        case .findFromSender: return "Find emails from \(sender)"
        case .filterLikeThis: return MessageActions.title(.filterLikeThis, senderName: "")
        case .blockSender: return MessageActions.title(.blockSender, senderName: sender)
        case .reportSpam: return SelectionBarAction.reportSpam.title(flag: false)
        case .notSpam: return SelectionBarAction.notSpam.title(flag: false)
        case .star: return "Star"
        case .unstar: return "Unstar"
        case .remindMe: return "Remind me"
        case .addVIP: return "Add to VIPs"
        case .removeVIP: return "Remove from VIPs"
        case .copyLink: return "Copy Gmail link"
        }
    }

    var symbol: String {
        switch self {
        case .reply: return "arrowshape.turn.up.left"
        case .replyAll: return "arrowshape.turn.up.left.2"
        case .forward: return "arrowshape.turn.up.right"
        case .forwardAsAttachment: return MessageActions.symbol(.forwardAsAttachment)
        case .moveToInbox: return InboxMove.symbol
        case .archive: return "archivebox"
        case .delete: return "trash"
        case .markUnread: return "envelope.badge"
        case .markRead: return "envelope.open"
        case .snooze: return "clock"
        case .moveTo: return "folder"
        case .labelAs: return "tag"
        case .mute: return "bell.slash"
        case .unmute: return "bell"
        case .findFromSender: return "magnifyingglass"
        case .filterLikeThis: return MessageActions.symbol(.filterLikeThis)
        case .blockSender: return MessageActions.symbol(.blockSender)
        case .reportSpam: return SelectionBarAction.reportSpamSymbol
        case .notSpam: return SelectionBarAction.notSpamSymbol
        case .star: return "star"
        case .unstar: return "star.fill"
        // No reminder action elsewhere has a glyph (the row's indicator is
        // `bell.fill`, too close to Unmute's `bell`).
        case .remindMe: return "alarm"
        case .addVIP: return "star.circle"
        case .removeVIP: return "star.circle.fill"
        case .copyLink: return "link"
        }
    }
}

/// A sender the user asked to block, from one account, or from all of them
/// when typed in Settings (`accountId` nil): confirmed first
/// (`blockSenderConfirmation`), then `MailStore.blockSender`, or
/// `blockTypedSender` for a typed one.
struct BlockTarget: Equatable {
    let email: String
    let accountId: String?
}

/// Which items the row's menu shows, in which groups (a divider between
/// groups), and which are disabled. Pure; `ThreadRowMenuItems`
/// builds the menu from it. A live draft's Edit / Delete Draft group stays
/// on top, as before.
///
/// Right-clicking one of several checked rows acts on the checked set, as
/// Gmail does: only the items with a bulk form are shown (Reply, Forward,
/// Find emails from, Remind me, VIP and the link need one conversation;
/// Label as works on the set, `BulkLabel`), and their titles follow the
/// bulk rules of the keys.
enum ThreadRowMenu {
    struct State: Equatable {
        var offersMoveToInbox = false
        var isUnread = false
        var isMuted = false
        var isStarred = false
        /// Every target is spam: "Not spam" in place of "Report spam".
        var inSpam = false
        /// Some target is more than a lone draft: spam has mail to act on.
        var hasMail = true
        var inTrash = false
        /// A Trash copy of an otherwise live conversation
        /// (`MailStore.isPartlyTrashedRow`).
        var partlyTrashed = false
        /// The only message is the user's draft: nothing to reply to.
        var draftOnly = false
        /// The sender's strict address (`SenderSearch.strictAddress`).
        var hasSenderAddress = false
        /// nil: no VIP item (own address, or none).
        var senderIsVIP: Bool? = nil
        /// The menu acts on several checked conversations.
        var bulk = false

        /// The state of a menu over `threads`: one row, or the checked set
        /// it belongs to. Bulk titles follow the keys: mark read if any is
        /// unread, unmute only if all are muted, star if any is unstarred.
        /// The guards hold when they hold for every target (the store
        /// leaves the others out and says so).
        init(threads: [MailThread], isPartlyTrashed: (MailThread) -> Bool,
             isSpam: (MailThread) -> Bool = \.inSpam,
             senderAddress: String?, senderIsVIP: Bool?) {
            let one = threads.count == 1
            offersMoveToInbox = InboxMove.offered(for: threads)
            isUnread = threads.contains { $0.isUnread }
            isMuted = !threads.isEmpty && threads.allSatisfy(\.isMuted)
            isStarred = !threads.isEmpty && threads.allSatisfy(\.isStarred)
            inSpam = !threads.isEmpty && threads.allSatisfy(isSpam)
            hasMail = threads.contains { !InboxMove.isDraftOnly($0) }
            inTrash = !threads.isEmpty && threads.allSatisfy(\.inTrash)
            partlyTrashed = !threads.isEmpty && threads.allSatisfy(isPartlyTrashed)
            draftOnly = one && threads.allSatisfy(InboxMove.isDraftOnly)
            hasSenderAddress = one && senderAddress != nil
            self.senderIsVIP = one ? senderIsVIP : nil
            bulk = !one
        }

        init(offersMoveToInbox: Bool = false, isUnread: Bool = false, isMuted: Bool = false,
             isStarred: Bool = false, inSpam: Bool = false, hasMail: Bool = true,
             inTrash: Bool = false, partlyTrashed: Bool = false,
             draftOnly: Bool = false, hasSenderAddress: Bool = false,
             senderIsVIP: Bool? = nil, bulk: Bool = false) {
            self.offersMoveToInbox = offersMoveToInbox
            self.isUnread = isUnread
            self.isMuted = isMuted
            self.isStarred = isStarred
            self.inSpam = inSpam
            self.hasMail = hasMail
            self.inTrash = inTrash
            self.partlyTrashed = partlyTrashed
            self.draftOnly = draftOnly
            self.hasSenderAddress = hasSenderAddress
            self.senderIsVIP = senderIsVIP
            self.bulk = bulk
        }
    }

    /// The menu's targets: one row, or the checked set when the row is one
    /// of several checked ones. `checked`: the checked rows still in the
    /// list, in list order. View and state both read this one answer.
    static func targets(row: MailThread, checked: [MailThread]) -> [MailThread] {
        checked.count > 1 && checked.contains(where: { $0.id == row.id }) ? checked : [row]
    }

    /// The conversations an action picked from the menu acts on: the ids the
    /// menu was built for, still in the list. Never another conversation:
    /// a list reload that dropped them leaves nothing to act on.
    static func liveTargets(ids: [String], in threads: [MailThread]) -> [MailThread] {
        let byId = Dictionary(threads.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        return ids.compactMap { byId[$0] }
    }

    /// Block's sender: the newest From that is not the conversation's own
    /// account or one of its aliases (another of the user's accounts may be
    /// blocked). `fromHeaders`: newest first. nil: nobody to block.
    static func blockSender(fromHeaders: [String], own: Set<String>) -> String? {
        fromHeaders.first {
            let email = normalized(MessageParser.emailAddress($0))
            return email.contains("@") && !own.contains(email)
        }
    }

    /// How an address is compared with the own set and the blocklist: the
    /// sender controls the header, so `< me@x.com >` must still read as me.
    static func normalized(_ email: String) -> String {
        email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    static func groups(_ s: State) -> [[ThreadRowMenuItem]] {
        var out: [[ThreadRowMenuItem]] = []
        // Forward as attachment also over a checked set, as Gmail.
        if s.bulk { out.append([.forwardAsAttachment]) }
        if !s.bulk && !s.draftOnly { out.append([.reply, .replyAll, .forward, .forwardAsAttachment]) }
        out.append([s.offersMoveToInbox ? .moveToInbox : .archive, .delete,
                    s.isUnread ? .markRead : .markUnread, .snooze])
        out.append([.moveTo, .labelAs, s.isMuted ? .unmute : .mute])
        // "Filter messages like this" is the app's addition to Gmail's list menu (C-292).
        if !s.bulk && s.hasSenderAddress {
            // A lone draft has no received message to filter on.
            out.append(s.draftOnly ? [.findFromSender] : [.findFromSender, .filterLikeThis])
        }
        // The app's own spam and block (DEC-267), before star, remind and VIP.
        // Block is one conversation's: its row resolves the sender, and shows
        // Unblock or nothing (`RowBlockMenuItem`).
        var spam: [ThreadRowMenuItem] = []
        if !s.bulk && !s.draftOnly { spam.append(.blockSender) }
        if s.hasMail { spam.append(s.inSpam ? .notSpam : .reportSpam) }
        if !spam.isEmpty { out.append(spam) }
        var own: [ThreadRowMenuItem] = [s.isStarred ? .unstar : .star]
        if !s.bulk {
            own.append(.remindMe)
            if let vip = s.senderIsVIP { own.append(vip ? .removeVIP : .addVIP) }
            own.append(.copyLink)
        }
        out.append(own)
        return out
    }

    /// The guards: a Trash copy of a live conversation takes no thread-wide
    /// action and no reply or forward (it would answer a live message the
    /// row does not show, DEC-081); Move to restores its trashed messages,
    /// search and the link still work. A conversation in the Trash is not
    /// trashed again, nor reported or blocked from there (as the message menu).
    static func isDisabled(_ item: ThreadRowMenuItem, _ s: State) -> Bool {
        switch item {
        case .archive, .moveToInbox, .markRead, .markUnread, .snooze, .star, .unstar,
             .mute, .unmute, .labelAs, .reply, .replyAll, .forward, .forwardAsAttachment:
            return s.partlyTrashed
        case .delete, .reportSpam, .notSpam, .blockSender:
            return s.inTrash || s.partlyTrashed
        default:
            return false
        }
    }
}

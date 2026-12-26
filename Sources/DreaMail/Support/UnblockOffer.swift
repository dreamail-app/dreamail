import Foundation

/// "Not spam" on mail from a blocked sender: the block stays, as in Gmail,
/// so the next sync moves the mail back to Spam (`MailStore.applyBlocklist`).
/// The notice says so and offers "Unblock". Nil when no sender is blocked,
/// by that sweep's own test.
struct UnblockOffer: Equatable {
    /// Blocked addresses, each once.
    let senders: [String]
    /// Their conversations: Undo on one of them withdraws the offer. The
    /// sweep waits while the notice is up, so "Unblock" finds them in the Inbox.
    let threadIds: Set<String>

    init?(_ threads: [MailThread], own: (_ accountId: String) -> Set<String>,
          isBlocked: (String) -> Bool) {
        var senders = Set<String>()
        var ids = Set<String>()
        for thread in threads {
            let blocked = NewMailNotifications.blockedSenders(
                fromEmail: thread.fromEmail, allFromEmails: thread.allFromEmails,
                own: own(thread.accountId), isBlocked: isBlocked)
            guard !blocked.isEmpty else { continue }
            senders.formUnion(blocked)
            ids.insert(thread.id)
        }
        guard !ids.isEmpty else { return nil }
        self.senders = senders.sorted()
        threadIds = ids
    }

    var text: String {
        let who = senders.count == 1 ? "\(senders[0]) is blocked" : "\(senders.count) senders are blocked"
        return "\(who): their mail will go back to Spam"
    }
}

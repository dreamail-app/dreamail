import Foundation

/// "Not spam" on mail from a blocked sender: that mail stays in the Inbox and
/// the block stays too, as in Gmail, so the sender's new mail goes to Spam
/// (`BlockedArrivals`). The notice says so and offers "Unblock". Nil when no
/// sender is blocked.
struct UnblockOffer: Equatable {
    /// Blocked addresses, each once.
    let senders: [String]
    /// Their conversations: Undo on one of them withdraws the offer.
    let threadIds: Set<String>

    init?(_ threads: [MailThread], own: (_ accountId: String) -> Set<String>,
          isBlocked: (String) -> Bool) {
        var senders = Set<String>()
        var ids = Set<String>()
        for thread in threads {
            // An account's own address is never blocked there.
            let own = own(thread.accountId)
            let blocked = ([thread.fromEmail] + thread.allFromEmails.split(separator: " ").map(String.init))
                .map(ThreadRowMenu.normalized).filter { !own.contains($0) && isBlocked($0) }
            guard !blocked.isEmpty else { continue }
            senders.formUnion(blocked)
            ids.insert(thread.id)
        }
        guard !ids.isEmpty else { return nil }
        self.senders = senders.sorted()
        threadIds = ids
    }

    var text: String {
        let who = senders.count == 1 ? "\(LinkHoverLabel.displayAddress(senders[0])) is still blocked" : "\(senders.count) senders are still blocked"
        return "\(who): new mail goes to Spam"
    }
}

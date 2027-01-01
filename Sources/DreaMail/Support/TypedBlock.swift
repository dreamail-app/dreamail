import Foundation
import GRDB

/// An address typed in Settings → Blocked senders.
enum TypedBlock {
    enum Refusal: String, Error {
        case invalid = "Enter one valid email address."
        case own = "This is one of your own addresses."
        case duplicate = "This address is already blocked."
    }

    /// The address to store, or why it cannot be blocked. `own`: the user's
    /// addresses in memory. The stored ones count too: started offline, the
    /// app has the aliases only there.
    static func check(_ db: Database, _ typed: String, own: Set<String>) throws -> Result<String, Refusal> {
        // `entries` splits a list: `mailbox` alone reads `a@x.com, B <b@x.com>` as b.
        let entries = AddressHeader.entries(typed)
        guard entries.count == 1, let mailbox = entries[0].mailbox else { return .failure(.invalid) }
        // The domain as mail carries it (`xn--`), or a typed `ü` never matches.
        func key(_ address: String) -> String { AddressHeader.renderAddress(ThreadRowMenu.normalized(address)) }
        let email = key(mailbox.address)
        let stored = try String.fetchSet(db, sql: "SELECT id FROM account UNION SELECT email FROM ownAddress")
        guard !own.union(stored).contains(where: { key($0) == email }) else { return .failure(.own) }
        // As stored: a block kept in Unicode form does not act on `xn--` mail.
        return try BlockedSender.exists(db, key: email) ? .failure(.duplicate) : .success(email)
    }
}

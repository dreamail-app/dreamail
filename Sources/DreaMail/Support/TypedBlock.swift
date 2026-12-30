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
        guard let mailbox = AddressHeader.mailbox(typed) else { return .failure(.invalid) }
        // The domain as mail carries it (`xn--`), or a typed `ü` never matches.
        func key(_ address: String) -> String { AddressHeader.renderAddress(ThreadRowMenu.normalized(address)) }
        let email = key(mailbox.address)
        let stored = try String.fetchSet(db, sql: "SELECT id FROM account UNION SELECT email FROM ownAddress")
        guard !own.union(stored).contains(where: { key($0) == email }) else { return .failure(.own) }
        guard try !BlockedSender.fetchAll(db).contains(where: { key($0.email) == email }) else {
            return .failure(.duplicate)
        }
        return .success(email)
    }
}

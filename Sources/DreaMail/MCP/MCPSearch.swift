import Foundation
import GRDB

/// The two passes of `search_threads`, without `MailStore`, so they are
/// testable (`MCPBridge` is app-only).
enum MCPSearch {

    /// Local FTS5 (subject/from/…) with LIKE fallback. Does not hit the
    /// network. `account` nil searches every account.
    static func local(_ db: Database, query: String, limit: Int, offset: Int,
                      account: String?) throws -> [MailThread] {
        if let pattern = FTS5Pattern(matchingAllPrefixesIn: query) {
            do {
                return try MailThread.fetchAll(db, sql: """
                    SELECT DISTINCT thread.*
                    FROM message_fts
                    JOIN message ON message.rowid = message_fts.rowid
                    JOIN thread ON thread.id = message.threadId
                    WHERE message_fts MATCH ?
                      AND thread.inTrash = 0
                      AND (? IS NULL OR thread.accountId = ?)
                      AND \(TrashedMessages.shownSQL())
                    ORDER BY thread.lastDate DESC
                    LIMIT ? OFFSET ?
                    """, arguments: [pattern, account, account, limit, offset])
            } catch {
                // FTS query syntax error → LIKE fallback below.
            }
        }
        let like = "%\(query)%"
        return try MailThread.fetchAll(db, sql: """
            SELECT * FROM thread
            WHERE inTrash = 0
              AND (? IS NULL OR accountId = ?)
              AND (subject LIKE ? OR fromDisplay LIKE ?)
            ORDER BY lastDate DESC
            LIMIT ? OFFSET ?
            """, arguments: [account, account, like, like, limit, offset])
    }

    /// Asks Gmail account by account. Each account may fill `limit`, so the
    /// first one cannot push the others out; the merged hits are then newest
    /// first, like the local pass. One account keeps Gmail's rank. An account
    /// that fails gives no hits (`pullServerSearchMatches`).
    static func server(accounts: [String], limit: Int,
                       hits: (_ account: String) async throws -> [MailThread]) async rethrows
        -> [MailThread] {
        var found: [MailThread] = []
        for account in accounts { found += try await hits(account) }
        if accounts.count > 1 { found.sort { $0.lastDate > $1.lastDate } }
        return Array(found.prefix(limit))
    }
}

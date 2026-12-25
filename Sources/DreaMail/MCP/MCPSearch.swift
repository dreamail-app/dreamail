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

    /// The local pass of an MCP search, and the accounts Gmail is asked for:
    /// on the first page, the searched ones with no local match, so a hit in
    /// one account never hides older mail in another. `named` limits both to
    /// one account (any case, spaces around it ignored).
    static func plan(_ db: Database, query: String, limit: Int, offset: Int,
                     named: String?) throws -> (local: [MailThread], askGmail: [String]) {
        var accounts = try Account.fetchAll(db).map(\.id)
        var account: String?
        if let named = named?.trimmingCharacters(in: .whitespacesAndNewlines), !named.isEmpty {
            account = accounts.first { $0.caseInsensitiveCompare(named) == .orderedSame }
            guard let account else { throw MCPToolError("Unknown account: \(named)") }
            accounts = [account]
        }
        let rows = try local(db, query: query, limit: limit, offset: offset, account: account)
        guard offset == 0 else { return (rows, []) }
        let askGmail = try accounts.filter {
            try local(db, query: query, limit: 1, offset: 0, account: $0).isEmpty
        }
        return (rows, askGmail)
    }

    /// Asks Gmail for `accounts` at once, so a slow one costs only its own
    /// time, and adds the hits to the `local` rows, newest first. Each account
    /// may fill `limit`, so none pushes the others out before the cut. One
    /// account alone keeps Gmail's rank.
    static func addingServerHits(
        to local: [MailThread], accounts: [String], limit: Int,
        hits: @escaping @Sendable (_ account: String) async throws -> [MailThread]
    ) async throws -> [MailThread] {
        var threads = try await withThrowingTaskGroup(of: [MailThread].self) { group in
            for account in accounts { group.addTask { try await hits(account) } }
            return try await group.reduce(into: local) { $0 += $1 }
        }
        if !local.isEmpty || accounts.count > 1 {
            // The id breaks ties: the replies arrive in any order.
            threads.sort { ($0.lastDate, $1.id) > ($1.lastDate, $0.id) }
        }
        return Array(threads.prefix(limit))
    }
}

import Foundation
import GRDB

/// The two passes of `search_threads`, without `MailStore`, so they are
/// testable (`MCPBridge` is app-only).
enum MCPSearch {

    /// Local FTS5 (subject/from/…) with LIKE fallback. Does not hit the
    /// network. `account` nil searches every account. Trash and spam are left
    /// out as in the app's default search (`SearchThreadQuery.locationSQL`).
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
                      AND thread.inTrash = 0 AND thread.inSpam = 0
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
            WHERE inTrash = 0 AND inSpam = 0
              AND (? IS NULL OR accountId = ?)
              AND (subject LIKE ? OR fromDisplay LIKE ?)
            ORDER BY lastDate DESC
            LIMIT ? OFFSET ?
            """, arguments: [account, account, like, like, limit, offset])
    }

    /// The threads Gmail listed for `query`, in its order (rank). Skips ids
    /// that never landed in the DB (partial download / deleted). Hides trash
    /// and spam as `local`, but spam the query asks for (`in:spam`).
    static func byIds(_ db: Database, _ ids: [String], query: String) throws -> [MailThread] {
        let parsed = SearchQuery.parse(query)
        let found = try MailThread.filter(ids.contains(Column("id")))
            .filter(Column("inTrash") == false).fetchAll(db)
            .filter { !$0.inSpam || parsed.includesLocation(inTrash: false, inSpam: true) }
        let byId = Dictionary(uniqueKeysWithValues: found.map { ($0.id, $0) })
        return ids.compactMap { byId[$0] }
    }

    /// The local pass of an MCP search, and the accounts Gmail is asked for:
    /// on the first page, the searched ones with no local match, so a hit in
    /// one account never hides older mail in another. A named account is asked
    /// whenever its rows leave room: an earlier search may have indexed some of
    /// its hits, and must not hide the rest. `named` limits both to one account
    /// (any case, spaces around it ignored), returned as `account`.
    static func plan(_ db: Database, query: String, limit: Int, offset: Int,
                     named: String?) throws
        -> (local: [MailThread], askGmail: [String], account: String?) {
        let accounts = try Account.fetchAll(db).map(\.id)
        var account: String?
        if let named = named?.trimmingCharacters(in: .whitespacesAndNewlines), !named.isEmpty {
            account = accounts.first { $0 == named }
                ?? accounts.first { $0.caseInsensitiveCompare(named) == .orderedSame }
            guard account != nil else { throw MCPToolError("Unknown account: \(named)") }
        }
        let rows = try local(db, query: query, limit: limit, offset: offset, account: account)
        guard offset == 0 else { return (rows, [], account) }
        if let account { return (rows, rows.count < limit ? [account] : [], account) }
        let askGmail = try accounts.filter {
            try local(db, query: query, limit: 1, offset: 0, account: $0).isEmpty
        }
        return (rows, askGmail, account)
    }

    /// The first page once Gmail was asked for `accounts`, all at once, so a
    /// slow one costs only its own time. `local` runs after the downloads: its
    /// rows all stay, because the next page skips `limit` rows of the local
    /// index and would never show one cut here. Hits the index cannot match
    /// (body text) take the room left. Newest first.
    static func firstPage(
        asking accounts: [String], limit: Int,
        hits: @escaping @Sendable (_ account: String) async throws -> [MailThread],
        local: () async throws -> [MailThread]
    ) async throws -> [MailThread] {
        let found = try await withThrowingTaskGroup(of: [MailThread].self) { group in
            for account in accounts { group.addTask { try await hits(account) } }
            return try await group.reduce(into: [MailThread]()) { $0 += $1 }
        }
        let rows = try await local()
        let shown = Set(rows.map(\.id))
        let extra = found.filter { !shown.contains($0.id) }.sorted(by: newestFirst)
        return (rows + extra.prefix(max(limit - rows.count, 0))).sorted(by: newestFirst)
    }

    /// The id breaks ties: the replies arrive in any order.
    private static func newestFirst(_ a: MailThread, _ b: MailThread) -> Bool {
        (a.lastDate, b.id) > (b.lastDate, a.id)
    }
}

import Foundation
import GRDB

/// A bulk edit's conversations that one `messages.batchModify` can carry:
/// same account, same labels, each naming its messages
/// (`OptimisticThreadWrite.namingKnownMessages`). Tested with a fake Gmail.
enum SharedThreadEdits {
    struct Member: Sendable {
        let accountId: String
        let gmailThreadId: String
        let change: RemoteThreadChange
        /// The queued row it replays; a conversation has at most one.
        var row: PendingThreadOp? = nil
        var threadId: String { "\(accountId):\(gmailThreadId)" }
    }

    /// Gmail's limit of ids in one `batchModify`.
    static let maxIds = 1_000

    /// In input order; a conversation is never split. A change for a whole
    /// thread, or on single messages, stands alone.
    static func groups(_ members: [Member]) -> [[Member]] {
        struct Key: Hashable { let accountId: String, add: [String], remove: [String] }
        var groups: [[Member]] = []
        var open: [Key: (index: Int, ids: Int)] = [:]
        for member in members {
            guard case .modify(let add, let remove, let only?) = member.change else {
                groups.append([member])
                continue
            }
            let key = Key(accountId: member.accountId, add: add, remove: remove)
            if let last = open[key], last.ids + only.count <= maxIds {
                groups[last.index].append(member)
                open[key] = (last.index, last.ids + only.count)
            } else {
                open[key] = (groups.count, only.count)
                groups.append([member])
            }
        }
        return groups
    }

    /// The queued rows a replay can send together: `groups` with several
    /// members. Every other row is left to the replay's own loop.
    static func replayGroups(_ rows: [PendingThreadOp]) -> [[Member]] {
        groups(rows.compactMap { row in
            row.change.map { Member(accountId: row.accountId, gmailThreadId: row.gmailThreadId, change: $0, row: row) }
        }).filter { $0.count > 1 }
    }

    /// Replays one of `replayGroups` and returns the members sent: those whose
    /// row is still as read. Their rows go, but one edited while Gmail
    /// answered stays for the next pass.
    static func replay(_ group: [Member], db: some DatabaseWriter,
                       via client: any GmailThreadEditing) async throws -> [Member] {
        let ready = try await db.read { db in try group.filter { try $0.row?.isUnchanged(db) == true } }
        guard ready.count > 1 else { return [] }
        try await send(ready, via: client)
        _ = try? await db.write { db in
            for member in ready { _ = try member.row?.deleteIfUnchanged(db) }
        }
        return ready
    }

    /// Sends one of `groups` that has several members, as one request.
    static func send(_ group: [Member], via client: any GmailThreadEditing) async throws {
        guard let change = group.first?.change else { return }
        let ids = group.flatMap { member -> [String] in
            guard case .modify(_, _, let only?) = member.change else { return [] }
            return only
        }
        try await client.modifyMessages(ids: ids, add: change.addLabels, remove: change.removeLabels)
    }
}

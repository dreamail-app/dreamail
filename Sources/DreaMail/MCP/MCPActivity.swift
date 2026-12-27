import Foundation
import GRDB

/// One change an MCP agent made, kept on this Mac for 30 days (DEC-317). It
/// names what was changed, never what a message, subject, draft or summary
/// says. Ask AI's changes are not logged.
struct MCPActivity: Codable, Identifiable, Equatable, FetchableRecord, MutablePersistableRecord {
    static let databaseTableName = "mcpActivity"
    static let keptFor: TimeInterval = 30 * 24 * 60 * 60

    enum Action: String, Codable {
        case createDraft, setSummary, clearSummary, addVIP, setVIPGroups, removeVIP

        var title: String {
            switch self {
            case .createDraft: return "created a draft"
            case .setSummary: return "wrote a summary"
            case .clearSummary: return "deleted a summary"
            case .addVIP: return "added a VIP"
            case .setVIPGroups: return "changed a VIP's groups"
            case .removeVIP: return "removed a VIP"
            }
        }
    }

    /// What Undo needs: the state to go back to, and the one the agent left,
    /// which must still be there.
    struct Undo: Codable, Equatable {
        /// A VIP's groups before and after; nil: not a VIP.
        var before: [String]?
        var after: [String]?
        /// The groups that did not exist before the change.
        var newGroups: [String] = []
        /// `updatedAt` of the summary the agent wrote where there was none.
        var summaryAt: String?
    }

    var id: Int64?
    var at: Date
    /// The agent's name, not its row: the entry outlives a revoked agent.
    var agent: String
    var action: Action
    /// Nil for VIPs, which belong to no account.
    var accountId: String?
    var threadId: String?
    var email: String?
    /// Nil: cannot be undone.
    var undo: Undo?
    var undoneAt: Date?

    mutating func didInsert(_ inserted: InsertionSuccess) { id = inserted.rowID }

    // MARK: - Recording

    /// Call in the transaction that makes the change: a write that fails
    /// leaves no entry.
    static func record(_ db: Database, agent: String, _ action: Action, accountId: String? = nil,
                       threadId: String? = nil, email: String? = nil, undo: Undo? = nil,
                       at now: Date = Date()) throws {
        try prune(db, now: now)
        var row = MCPActivity(at: now, agent: agent, action: action, accountId: accountId,
                              threadId: threadId, email: email, undo: undo)
        try row.insert(db)
    }

    static func prune(_ db: Database, now: Date = Date()) throws {
        try filter(Column("at") < now.addingTimeInterval(-keptFor)).deleteAll(db)
    }

    /// Runs `change`, which edits the VIPs `emails`, and logs what it did to
    /// each one. With no agent the change is the user's: earlier entries about
    /// a VIP it touched lose their Undo, even if it put the same groups back.
    static func recordingVIPs(_ db: Database, agent: String?, emails: [String],
                              _ change: () throws -> Void) throws {
        let groupsBefore = try Set(VIPGroupRow.fetchAll(db).map(\.name))
        let before = try emails.map { try VIPSender.groups(db, of: $0) }
        try change()
        for (email, before) in zip(emails, before) {
            let after = try VIPSender.groups(db, of: email)
            guard before != after else { continue }
            guard let agent else {
                try db.execute(sql: "UPDATE mcpActivity SET undo = NULL WHERE email = ?", arguments: [email])
                continue
            }
            try record(db, agent: agent,
                       before == nil ? .addVIP : after == nil ? .removeVIP : .setVIPGroups,
                       email: email,
                       undo: Undo(before: before, after: after,
                                  newGroups: (after ?? []).filter { !groupsBefore.contains($0) }))
        }
    }

    /// Saves a summary; only one written where there was none can be undone,
    /// because the log does not keep the replaced text.
    static func saveSummary(_ db: Database, _ summary: ThreadSummaryRow, agent: String?) throws {
        guard let thread = try MailThread.fetchOne(db, key: summary.threadId) else {
            throw MCPToolError("Thread not found: \(summary.threadId)")
        }
        let replaces = try summaryStamp(db, threadId: thread.id) != nil
        try summary.save(db)
        guard let agent else { return }
        try record(db, agent: agent, .setSummary, accountId: thread.accountId, threadId: thread.id,
                   undo: replaces ? nil : Undo(summaryAt: summaryStamp(db, threadId: thread.id)))
    }

    /// Whether there was a summary to delete.
    static func clearSummary(_ db: Database, threadId: String, agent: String?) throws -> Bool {
        guard try ThreadSummaryRow.deleteOne(db, key: threadId) else { return false }
        if let agent {
            try record(db, agent: agent, .clearSummary,
                       accountId: MailThread.fetchOne(db, key: threadId)?.accountId, threadId: threadId)
        }
        return true
    }

    /// As stored, so two reads compare exactly.
    private static func summaryStamp(_ db: Database, threadId: String) throws -> String? {
        try String.fetchOne(db, sql: "SELECT updatedAt FROM threadSummary WHERE threadId = ?",
                            arguments: [threadId])
    }

    // MARK: - Reading and undoing

    /// An entry as Settings lists it. The subject is read from the mail now.
    struct Item: Identifiable, Equatable {
        var entry: MCPActivity
        var subject: String?
        var canUndo: Bool
        var id: Int64? { entry.id }
    }

    /// Newest first.
    static func recent(_ db: Database, limit: Int, now: Date = Date()) throws -> [Item] {
        try filter(Column("at") >= now.addingTimeInterval(-keptFor))
            .order(Column("id").desc).limit(limit).fetchAll(db)
            .map { entry in
                Item(entry: entry,
                     subject: try entry.threadId.flatMap { try MailThread.fetchOne(db, key: $0)?.subject },
                     canUndo: try entry.canUndo(db))
            }
    }

    /// True while the object is as the agent left it.
    func canUndo(_ db: Database) throws -> Bool {
        guard let undo, undoneAt == nil else { return false }
        if let email { return try VIPSender.groups(db, of: email) == undo.after }
        guard let threadId, let written = undo.summaryAt else { return false }
        return try Self.summaryStamp(db, threadId: threadId) == written
    }

    /// Takes the change back. False, with nothing changed, when it no longer can.
    static func undo(_ db: Database, id: Int64, now: Date = Date()) throws -> Bool {
        guard var entry = try fetchOne(db, key: id), try entry.canUndo(db), let undo = entry.undo else {
            return false
        }
        if let email = entry.email {
            if let before = undo.before {
                try VIPSender.write(db, email: email, groups: before)
            } else {
                try VIPSender.deleteOne(db, key: email)
            }
            // A group made for this change goes with its last member; one the
            // user paused stays.
            for name in undo.newGroups
            where try VIPSenderGroup.filter(Column("groupName") == name).isEmpty(db) {
                try VIPGroupRow.filter(Column("name") == name && Column("enabled") == true).deleteAll(db)
            }
        } else if let threadId = entry.threadId {
            try ThreadSummaryRow.deleteOne(db, key: threadId)
        }
        entry.undoneAt = now
        try entry.update(db)
        return true
    }
}

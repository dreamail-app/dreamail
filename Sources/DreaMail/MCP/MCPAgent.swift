import CryptoKit
import Foundation
import GRDB

/// An app the user let use the MCP server, with a key of its own (DEC-316).
/// Only the key's hash is stored: the key is shown once, when it is made.
struct MCPAgent: Codable, Identifiable, Equatable, FetchableRecord, PersistableRecord {
    static let databaseTableName = "mcpAgent"
    /// The name of the single key earlier builds shared among all agents.
    static let earlierKeyName = "Earlier shared key"
    static let maxNameLength = 60

    var id = UUID().uuidString
    var name: String
    var keyHash: String
    var createdAt = Date()

    static func all(_ db: Database) throws -> [MCPAgent] {
        try order(Column("createdAt"), Column.rowID).fetchAll(db)
    }

    /// Stores a new agent and returns its key: 256 random bits, so one round
    /// of SHA-256 is enough to keep it unreadable.
    static func create(_ db: Database, name: String) throws -> String {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw NameError.empty }
        guard name.count <= maxNameLength else { throw NameError.tooLong }
        guard try !all(db).contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) else {
            throw NameError.taken
        }
        let key = SymmetricKey(size: .bits256).withUnsafeBytes { hex($0) }
        try MCPAgent(name: name, keyHash: hash(key)).insert(db)
        return key
    }

    /// Whether an earlier build's key may still be in the Keychain, unmoved.
    static func isImportPending(_ db: Database) throws -> Bool {
        try Bool.fetchOne(db, sql: "SELECT EXISTS (SELECT 1 FROM mcpKeyImportPending)") ?? false
    }

    /// Keeps the key of an earlier build working, as an agent. Once per
    /// database: what the Keychain holds later never becomes an agent. A
    /// Keychain that cannot be read leaves the import for the next start.
    static func importEarlierKey(_ db: Database, from item: KeychainReadResult) throws {
        guard try isImportPending(db) else { return }
        switch item {
        case .unavailable:
            return
        case .value(let key) where !key.isEmpty:
            try MCPAgent(name: earlierKeyName, keyHash: hash(key)).insert(db)
        case .value, .notFound:
            break
        }
        try closeImport(db)
    }

    /// Revokes every key, an earlier build's unmoved one included.
    static func revokeAll(_ db: Database) throws {
        try deleteAll(db)
        try closeImport(db)
    }

    /// From here on no key is taken from the Keychain.
    static func closeImport(_ db: Database) throws {
        try db.execute(sql: "DELETE FROM mcpKeyImportPending")
    }

    /// The agent `key` belongs to. Compares every hash in constant time.
    static func holding(_ key: String, among agents: [MCPAgent]) -> MCPAgent? {
        let presented = hash(key)
        var found: MCPAgent?
        for agent in agents where MCPServerSecurity.constantTimeEqual(presented, agent.keyHash) {
            found = agent
        }
        return found
    }

    static func hash(_ key: String) -> String { hex(SHA256.hash(data: Data(key.utf8))) }

    private static func hex(_ bytes: some Sequence<UInt8>) -> String {
        bytes.map { String(format: "%02x", $0) }.joined()
    }

    enum NameError: LocalizedError {
        case empty, tooLong, taken

        var errorDescription: String? {
            switch self {
            case .empty: return "Give the agent a name."
            case .tooLong: return "The name is too long."
            case .taken: return "Another agent has this name."
            }
        }
    }
}

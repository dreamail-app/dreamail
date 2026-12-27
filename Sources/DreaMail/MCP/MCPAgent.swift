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

    /// Keeps the key of an earlier build working, as an agent. Once: a second
    /// call with the same key changes nothing.
    static func adopt(_ db: Database, key: String) throws {
        let hash = hash(key)
        guard try filter(Column("keyHash") == hash).isEmpty(db) else { return }
        try MCPAgent(name: earlierKeyName, keyHash: hash).insert(db)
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

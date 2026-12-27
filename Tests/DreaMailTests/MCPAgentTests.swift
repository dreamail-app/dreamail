import XCTest
import GRDB

/// One key per MCP agent, stored as a hash (DEC-316).
final class MCPAgentTests: XCTestCase {
    private var db: DatabaseQueue!

    override func setUpWithError() throws {
        db = try DatabaseQueue()
        try AppDatabase.migrator.migrate(db)
    }

    private func agents() throws -> [MCPAgent] { try db.read(MCPAgent.all) }

    func testAKeyIsShownOnceAndStoredOnlyAsAHash() throws {
        let key = try db.write { try MCPAgent.create($0, name: " Claude Code ") }
        XCTAssertEqual(key.count, 64)
        let agent = try XCTUnwrap(agents().first)
        XCTAssertEqual(agent.name, "Claude Code")
        XCTAssertEqual(MCPAgent.holding(key, among: [agent]), agent)
        try db.read { db in
            for row in try Row.fetchAll(db, sql: "SELECT * FROM mcpAgent") {
                XCTAssertFalse(row.description.contains(key))
            }
        }
        XCTAssertNil(MCPAgent.holding(agent.keyHash, among: [agent]), "the stored hash is not a key")
        XCTAssertNil(MCPAgent.holding("", among: [agent]))
    }

    func testEachAgentHasItsOwnKeyAndIsRevokedAlone() throws {
        let first = try db.write { try MCPAgent.create($0, name: "Claude Code") }
        let second = try db.write { try MCPAgent.create($0, name: "Codex CLI") }
        XCTAssertNotEqual(first, second)
        let before = try agents()
        XCTAssertEqual(MCPAgent.holding(first, among: before)?.name, "Claude Code")
        XCTAssertEqual(MCPAgent.holding(second, among: before)?.name, "Codex CLI")

        _ = try db.write { try XCTUnwrap(before.first).delete($0) }
        XCTAssertNil(MCPAgent.holding(first, among: try agents()))
        XCTAssertEqual(MCPAgent.holding(second, among: try agents())?.name, "Codex CLI")
    }

    func testANameIsRequiredAndUnique() throws {
        _ = try db.write { try MCPAgent.create($0, name: "Cursor") }
        for (name, error) in [("  ", MCPAgent.NameError.empty), ("cursor ", .taken),
                              (String(repeating: "a", count: 61), .tooLong)] {
            XCTAssertThrowsError(try db.write { try MCPAgent.create($0, name: name) }) {
                XCTAssertEqual($0 as? MCPAgent.NameError, error)
            }
        }
        XCTAssertEqual(try agents().count, 1)
    }

    // MARK: - The single key of earlier builds

    /// A database of the build before, updated.
    private func updated() throws -> DatabaseQueue {
        let db = try DatabaseQueue()
        try AppDatabase.migrator.migrate(db, upTo: "v111")
        try db.write {
            try $0.execute(sql: "INSERT INTO account (id, displayName, senderName) VALUES ('a@example.com', 'P', '')")
        }
        try AppDatabase.migrator.migrate(db)
        return db
    }

    private func importKey(_ item: KeychainReadResult, into db: DatabaseQueue) throws -> [MCPAgent] {
        try db.write { try MCPAgent.importEarlierKey($0, from: item) }
        return try db.read(MCPAgent.all)
    }

    func testTheEarlierKeyBecomesAnAgentAndNoLaterOneDoes() throws {
        let db = try updated()
        let agents = try importKey(.value("earlier"), into: db)
        XCTAssertEqual(agents.map(\.name), [MCPAgent.earlierKeyName])
        XCTAssertEqual(MCPAgent.holding("earlier", among: agents), agents.first)

        XCTAssertEqual(try importKey(.value("planted"), into: db), agents)
        _ = try db.write { try agents[0].delete($0) }
        XCTAssertEqual(try importKey(.value("planted"), into: db), [])
        XCTAssertEqual(try importKey(.value("earlier"), into: db), [], "a leftover item after a revoke")
    }

    func testAMissingKeyClosesTheImportAndAnUnreadableOneDoesNot() throws {
        let db = try updated()
        XCTAssertEqual(try importKey(.unavailable(errSecInteractionNotAllowed), into: db), [])
        XCTAssertTrue(try db.read(MCPAgent.isImportPending))
        XCTAssertEqual(try importKey(.notFound, into: db), [])
        XCTAssertFalse(try db.read(MCPAgent.isImportPending))
        XCTAssertEqual(try importKey(.value("planted"), into: db), [])
    }

    func testANewDatabaseAndARevocationOfAllTakeNoKeyIn() throws {
        XCTAssertEqual(try importKey(.value("planted"), into: db), [])
        let old = try updated()
        _ = try old.write { try MCPAgent.create($0, name: "Cursor") }
        try old.write { try MCPAgent.revokeAll($0) }
        XCTAssertEqual(try importKey(.value("earlier"), into: old), [])
    }

    func testClosingTheImportTakesNoKeyInAndKeepsTheAgents() throws {
        let db = try updated()
        _ = try db.write { try MCPAgent.create($0, name: "Cursor") }
        XCTAssertTrue(try db.read(MCPAgent.isImportPending))
        try db.write { try MCPAgent.closeImport($0) }
        XCTAssertFalse(try db.read(MCPAgent.isImportPending))
        XCTAssertEqual(try importKey(.value("planted"), into: db).map(\.name), ["Cursor"])
    }

    /// The Keychain half is app-only, so its order is pinned in the source: no
    /// demo or UI test run reaches the real key, revoking all fails closed, and
    /// the readable key goes only after its hash is stored.
    func testTheKeychainStepsAroundTheImport() throws {
        let store = try ForkIdentityTests.repoFile("Sources/DreaMail/App/MailStore.swift")
        XCTAssertTrue(store.contains("""
                guard Self.mcpOwnsStoredKeys else { return }
                try MCPSwitchedOff.revokeKeysIfMarked(defaults: .standard) {
                    try db.write { try MCPAgent.revokeAll($0) }
                }
                if try db.read(MCPAgent.isImportPending) {
                    let item = Keychain.read(Self.mcpTokenKey)
                    try db.write { try MCPAgent.importEarlierKey($0, from: item) }
        """))
        XCTAssertEqual(store.components(separatedBy: "Self.mcpTokenKey").count, 3, "the read above, and one delete after it")
        XCTAssertTrue(store.contains("""
                        return // kept: it is still to be moved
                    }
                }
                let status = Keychain.deleteReportingStatus(Self.mcpTokenKey)
        """))
        // Who never used MCP: the import closes, with no Keychain access.
        XCTAssertTrue(store.contains("""
                    try? settleMCPKeys()
                } else if Self.mcpOwnsStoredKeys {
                    // Never used here: no key to move, and the Keychain is not asked.
                    try? await db.write { try MCPAgent.closeImport($0) }
                }
        """))
        XCTAssertFalse(store.contains("forKey: Self.mcpTokenKey"), "nothing writes a readable key")
    }
}

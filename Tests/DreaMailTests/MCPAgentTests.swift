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

    /// The key of an earlier build works after the update, once and revocable.
    func testTheEarlierSharedKeyBecomesAnAgent() throws {
        let key = "0123456789abcdef"
        try db.write { try MCPAgent.adopt($0, key: key) }
        try db.write { try MCPAgent.adopt($0, key: key) }
        let all = try agents()
        XCTAssertEqual(all.map(\.name), [MCPAgent.earlierKeyName])
        XCTAssertEqual(MCPAgent.holding(key, among: all), all.first)
    }

    /// The Keychain half is app-only: its order is pinned in the source. The
    /// hash is stored before the readable key goes, and no demo or UI test run
    /// touches the real key.
    func testTheReadableKeyIsDeletedAfterItsHashIsStored() throws {
        let store = try ForkIdentityTests.repoFile("Sources/DreaMail/App/MailStore.swift")
        XCTAssertTrue(store.contains("""
                    if !key.isEmpty { try db.write { try MCPAgent.adopt($0, key: key) } }
                    try forgetMCPToken()
        """))
        XCTAssertTrue(store.contains("""
            private func forgetMCPToken() throws {
                guard Self.mcpOwnsStoredKeys else { return }
        """))
        XCTAssertTrue(store.contains("""
                guard Self.mcpOwnsStoredKeys else { return }
                try MCPSwitchedOff.revokeKeysIfMarked(
        """))
        XCTAssertFalse(store.contains("forKey: Self.mcpTokenKey"), "nothing writes a readable key")
    }
}

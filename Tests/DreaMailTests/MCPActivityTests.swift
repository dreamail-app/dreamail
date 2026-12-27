import XCTest
import GRDB

/// The log of what MCP agents changed, and its Undo (DEC-317).
final class MCPActivityTests: XCTestCase {
    private var db: DatabaseQueue!
    private let vip = "ada@example.org"
    private let thread = "a@example.com:t1"

    override func setUpWithError() throws {
        db = try DatabaseQueue()
        try AppDatabase.migrator.migrate(db)
        try db.write { db in
            for account in ["a@example.com", "b@example.com"] {
                try db.execute(sql: "INSERT INTO account (id, displayName, senderName) VALUES (?, 'P', '')",
                               arguments: [account])
                try db.execute(sql: """
                    INSERT INTO thread (id, accountId, gmailThreadId, subject, snippet, fromDisplay,
                        lastDate, isUnread, isStarred, inInbox, inTrash, labelIds, participants,
                        messageCount, hasAttachment)
                    VALUES (?, ?, 't1', 'Secret subject', 'Secret snippet', 'Jane',
                        '2026-08-01 12:00:00', 0, 0, 1, 0, 'INBOX', 'Jane', 1, 0)
                    """, arguments: ["\(account):t1", account])
            }
        }
    }

    private func setVIP(_ groups: [String]?, agent: String? = "Claude Code") throws {
        try db.write { db in
            try MCPActivity.recordingVIPs(db, agent: agent, emails: [vip]) {
                if let groups {
                    try VIPSender.write(db, email: vip, groups: groups)
                } else {
                    try VIPSender.deleteOne(db, key: vip)
                }
            }
        }
    }

    private func summarize(_ text: String = "Secret summary", at date: Date = Date(),
                           agent: String? = "Claude Code") throws {
        try db.write {
            try MCPActivity.saveSummary($0, ThreadSummaryRow(threadId: thread, summary: text, model: "m",
                                                             updatedAt: date), agent: agent)
        }
    }

    private func items() throws -> [MCPActivity.Item] { try db.read { try MCPActivity.recent($0, limit: 100) } }
    private func undo(_ item: MCPActivity.Item) throws -> Bool {
        try db.write { try MCPActivity.undo($0, id: XCTUnwrap(item.id)) }
    }
    private func groups() throws -> [String]? { try db.read { try VIPSender.groups($0, of: vip) } }
    private func groupNames() throws -> [String] { try db.read { try VIPGroupRow.fetchAll($0).map(\.name).sorted() } }

    // MARK: - Logging

    func testEachWriteIsLoggedWithoutItsText() throws {
        try summarize()
        try summarize("Secret again", at: Date(timeIntervalSinceNow: 1))
        XCTAssertTrue(try db.write { try MCPActivity.clearSummary($0, threadId: thread, agent: "Claude Code") })
        try setVIP(["Work"])
        try setVIP([])
        try setVIP(nil)
        try db.write {
            try MCPActivity.record($0, agent: "Claude Code", .createDraft, accountId: "a@example.com", threadId: thread)
        }
        let items = try items()
        XCTAssertEqual(items.map(\.entry.action),
                       [.createDraft, .removeVIP, .setVIPGroups, .addVIP, .clearSummary, .setSummary, .setSummary])
        XCTAssertEqual(items.map(\.entry.accountId),
                       ["a@example.com", nil, nil, nil, "a@example.com", "a@example.com", "a@example.com"])
        XCTAssertEqual(items.first?.subject, "Secret subject", "read from the mail for the list")
        XCTAssertEqual(items.map(\.canUndo), [false, true, false, false, false, false, false],
                       "no Undo for a draft, a replaced or deleted summary, or a state no longer there")
        try db.read { db in
            for row in try Row.fetchAll(db, sql: "SELECT * FROM mcpActivity") {
                XCTAssertFalse(row.description.contains("Secret"), row.description)
            }
        }
    }

    func testWhatChangesNothingOrFailsIsNotLogged() throws {
        XCTAssertFalse(try db.write { try MCPActivity.clearSummary($0, threadId: thread, agent: "A") })
        try setVIP(nil)
        try setVIP(["Work"], agent: nil)
        try setVIP(["Work"])
        struct Failed: Error {}
        XCTAssertThrowsError(try db.write { db in
            try MCPActivity.recordingVIPs(db, agent: "A", emails: [vip]) { try VIPSender.deleteOne(db, key: vip) }
            throw Failed()
        })
        XCTAssertThrowsError(try db.write {
            try MCPActivity.saveSummary($0, ThreadSummaryRow(threadId: "none", summary: "s", model: "m",
                                                             updatedAt: Date()), agent: "A")
        })
        XCTAssertEqual(try items(), [])
    }

    func testAskAIIsNotLogged() throws {
        try summarize(agent: nil)
        try setVIP(["Work"], agent: nil)
        XCTAssertTrue(try db.write { try MCPActivity.clearSummary($0, threadId: thread, agent: nil) })
        XCTAssertEqual(try items(), [])
        XCTAssertTrue(try ForkIdentityTests.repoFile("Sources/DreaMail/Support/AskAIController.swift")
            .contains("MCPBridge(store: store, searchesAllAccounts: false)"), "no agent named")
    }

    /// `MCPBridge` is app-only: each of its writes must hand on the agent, or
    /// that change is missing from the log.
    func testEveryWriteOfTheBridgeNamesTheAgent() throws {
        let bridge = try ForkIdentityTests.repoFile("Sources/DreaMail/MCP/MCPBridge.swift")
        for call in [
            "MCPActivity.record(db, agent: agent, .createDraft,",
            "MCPActivity.saveSummary(db, row, agent: agent)",
            "MCPActivity.clearSummary(db, threadId: tid, agent: agent)",
            #"store.addVIP(e, groups: explicit, defaultGroupsForNew: ["Suggested"], agent: agent)"#,
            """
                            defaultGroupsForNew: ["Suggested"],
                            agent: agent)
            """,
            "store.setVIPGroups(e, groups: names, agent: agent)",
            "store.removeVIP(e, agent: agent)",
        ] {
            XCTAssertEqual(bridge.components(separatedBy: call).count, 2, call)
        }
    }

    // MARK: - How long it stays

    func testEntriesLeaveAfterThirtyDays() throws {
        let now = Date()
        let day: TimeInterval = 24 * 60 * 60
        for age in [31, 29] {
            try db.write {
                try MCPActivity.record($0, agent: "\(age)", .createDraft, at: now.addingTimeInterval(-Double(age) * day))
            }
        }
        XCTAssertEqual(try items().map(\.entry.agent), ["29"], "an expired entry is not shown")
        try db.write { try MCPActivity.record($0, agent: "0", .createDraft, at: now) }
        XCTAssertEqual(try db.read { try MCPActivity.fetchCount($0) }, 2, "and the next write deletes it")
        try db.write { try MCPActivity.prune($0, now: now.addingTimeInterval(31 * day)) }
        XCTAssertEqual(try db.read { try MCPActivity.fetchCount($0) }, 0)
    }

    func testRemovingAnAccountRemovesItsEntriesOnly() throws {
        try setVIP([])
        try db.write { db in
            for account in ["a@example.com", "b@example.com"] {
                try MCPActivity.record(db, agent: "A", .createDraft, accountId: account)
            }
            try AccountLifecycle.purgeAccount(db, id: "a@example.com")
        }
        XCTAssertEqual(try items().map(\.entry.accountId), ["b@example.com", nil])
    }

    func testEntriesOutliveARevokedAgent() throws {
        try db.write { db in
            _ = try MCPAgent.create(db, name: "Claude Code")
            try MCPActivity.record(db, agent: "Claude Code", .createDraft)
            try MCPAgent.deleteAll(db)
        }
        XCTAssertEqual(try items().map(\.entry.agent), ["Claude Code"])
    }

    // MARK: - Undo

    func testUndoTakesBackAnAddedVIPAndTheGroupMadeForIt() throws {
        try setVIP(["Friends"], agent: nil)
        try setVIP(nil, agent: nil)
        try setVIP(["Suggested", "Friends"])
        XCTAssertTrue(try undo(XCTUnwrap(items().first)))
        XCTAssertNil(try groups())
        XCTAssertEqual(try groupNames(), ["Friends"])
        let item = try XCTUnwrap(items().first)
        XCTAssertNotNil(item.entry.undoneAt)
        XCTAssertFalse(item.canUndo)
        XCTAssertFalse(try undo(item), "once")
    }

    func testUndoBringsBackGroupsAndARemovedVIPInTurn() throws {
        try setVIP(["Work", "Family"], agent: nil)
        try setVIP(["Other"])
        try setVIP(nil)
        XCTAssertEqual(try items().map(\.canUndo), [true, false])
        XCTAssertTrue(try undo(items()[0]))
        XCTAssertEqual(try groups(), ["Other"])
        XCTAssertEqual(try items().map(\.canUndo), [false, true])
        XCTAssertTrue(try undo(items()[1]))
        XCTAssertEqual(try groups(), ["Work", "Family"], "the primary group first again")
        XCTAssertEqual(try groupNames(), ["Family", "Work"])
    }

    func testAGroupStillUsedStays() throws {
        try setVIP(["New"])
        try db.write { try VIPSender.write($0, email: "bob@example.org", groups: ["New"]) }
        XCTAssertTrue(try undo(items()[0]))
        XCTAssertEqual(try groupNames(), ["New"])
    }

    /// The user's later change wins, also when it ends in the state the agent
    /// left.
    func testUndoIsNotOfferedAfterTheUserChangedTheVIP() throws {
        try setVIP(["Work"])
        let offered = try items()[0]
        XCTAssertTrue(offered.canUndo)
        try setVIP(["Family"], agent: nil)
        XCTAssertFalse(try items()[0].canUndo)
        XCTAssertFalse(try undo(offered), "a list read before the change")
        try setVIP(["Work"], agent: nil)
        XCTAssertFalse(try items()[0].canUndo)
        XCTAssertEqual(try groups(), ["Work"])
    }

    func testUndoDeletesOnlyTheSummaryTheAgentWrote() throws {
        try summarize()
        XCTAssertTrue(try undo(items()[0]))
        XCTAssertNil(try db.read { try ThreadSummaryRow.fetchOne($0, key: thread) })

        try summarize()
        let offered = try items()[0]
        XCTAssertTrue(offered.canUndo)
        try summarize("Mine", at: Date(timeIntervalSinceNow: 1), agent: nil)
        XCTAssertFalse(try items()[0].canUndo)
        XCTAssertFalse(try undo(offered))
        XCTAssertEqual(try db.read { try ThreadSummaryRow.fetchOne($0, key: thread)?.summary }, "Mine")
    }
}

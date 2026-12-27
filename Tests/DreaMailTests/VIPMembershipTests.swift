import XCTest
import GRDB

final class VIPMembershipTests: XCTestCase {

    func testNormalizeGroupsTrimsDedupes() {
        XCTAssertEqual(
            VIPMembership.normalizeGroups(["  investors ", "board", "investors", "", "  "]),
            ["investors", "board"])
    }

    func testResolveGroupsMergesGroupAndGroups() {
        XCTAssertEqual(
            VIPMembership.resolveGroups(group: "family", groups: ["work", "family"]),
            ["work", "family"])
        XCTAssertEqual(
            VIPMembership.resolveGroups(group: nil, groups: nil),
            [])
        XCTAssertEqual(
            VIPMembership.resolveGroups(group: "  Suggested ", groups: nil),
            ["Suggested"])
    }

    func testUnionPreservesExistingOrder() {
        XCTAssertEqual(
            VIPMembership.union(existing: ["a", "b"], adding: ["b", "c"]),
            ["a", "b", "c"])
    }

    func testIsActiveAnyGroupEnabled() {
        XCTAssertTrue(VIPMembership.isActive(groups: [], groupEnabled: [:]))
        XCTAssertTrue(VIPMembership.isActive(
            groups: ["work", "family"],
            groupEnabled: ["work": false, "family": true]))
        XCTAssertFalse(VIPMembership.isActive(
            groups: ["work", "family"],
            groupEnabled: ["work": false, "family": false]))
        // Missing key defaults to enabled.
        XCTAssertTrue(VIPMembership.isActive(
            groups: ["new"],
            groupEnabled: [:]))
    }

    // MARK: - Two spellings of one name

    /// "Café" composed and decomposed: equal in Swift, two keys in SQLite.
    private let composed = "Caf\u{E9}", decomposed = "Cafe\u{301}"

    func testTwoSpellingsOfAGroupAreStoredAsOne() throws {
        let q = try makeDB()
        let rows = try q.write { db in
            try VIPSender.write(db, email: "a@example.com", groups: [composed])
            try VIPSender.write(db, email: "b@example.com", groups: [decomposed])
            return try VIPGroupRow.fetchAll(db)
        }
        XCTAssertEqual(rows.count, 1)
    }

    /// Both rows, as an earlier build could leave them: loading them stopped
    /// the app at every launch.
    func testADatabaseWithBothSpellingsOpensAsOneGroup() throws {
        let q = try makeDB()
        try q.write { db in
            try VIPGroupRow(name: decomposed, enabled: false).insert(db)
            try VIPGroupRow(name: composed).insert(db)
            try VIPSender(email: "a@example.com", groupName: decomposed).insert(db)
            try VIPSenderGroup(email: "a@example.com", groupName: decomposed).insert(db)
            try VIPSenderGroup(email: "a@example.com", groupName: composed).insert(db)
        }
        func state() throws -> [String: Bool] { VIPGroupRow.enabledByName(try q.read { try VIPGroupRow.fetchAll($0) }) }
        XCTAssertEqual(try state(), [composed: false], "the user's pause wins")
        XCTAssertEqual(try q.read { try VIPSender.groups($0, of: "a@example.com") }, [composed])

        try q.write { try VIPGroupRow.setEnabled($0, name: composed, true) }
        XCTAssertEqual(try state(), [composed: true], "resuming reaches both rows")
        try q.write { try VIPGroupRow.setEnabled($0, name: composed, false) }
        XCTAssertEqual(try state(), [composed: false])
    }

    func testAnOlderDecomposedGroupGetsNoSecondRow() throws {
        let q = try makeDB()
        let rows = try q.write { db in
            try VIPGroupRow(name: decomposed, enabled: false).insert(db)
            try VIPSender.write(db, email: "a@example.com", groups: [composed])
            try VIPGroupRow.setEnabled(db, name: "New", false)
            return try VIPGroupRow.fetchAll(db)
        }
        XCTAssertEqual(rows.count, 2)
        XCTAssertEqual(VIPGroupRow.enabledByName(rows), [composed: false, "New": false])
    }

    func testGroupNamesAreComposed() {
        let names = VIPMembership.normalizeGroups([decomposed, composed])
        XCTAssertEqual(names.map { Array($0.utf8) }, [Array(composed.utf8)])
    }

    /// `MailStore` and `MCPBridge` are app-only.
    func testBothReadersTolerateTwoSpellings() throws {
        let store = try ForkIdentityTests.repoFile("Sources/DreaMail/App/MailStore.swift")
        let bridge = try ForkIdentityTests.repoFile("Sources/DreaMail/MCP/MCPBridge.swift")
        XCTAssertTrue(store.contains("vipGroupEnabled = VIPGroupRow.enabledByName(groupRows)"))
        XCTAssertTrue(store.contains("try VIPGroupRow.setEnabled($0, name: name, enabled)"))
        XCTAssertTrue(bridge.contains("let enabledByName = VIPGroupRow.enabledByName(groups)"))
    }

    // MARK: - Migration + membership persistence

    private func makeDB() throws -> DatabaseQueue {
        let q = try DatabaseQueue()
        try AppDatabase.migrator.migrate(q)
        return q
    }

    func testMigrationV34CreatesJunctionAndBackfills() throws {
        // Simulate a pre-v34 DB: migrate through v33-equivalent by inserting
        // via the full migrator then verifying the junction exists. Fresh DB
        // already has v34; seed a sender with only groupName and check load path.
        let q = try makeDB()
        try q.read { db in
            XCTAssertTrue(try db.tableExists("vipSenderGroup"), "v34 must add vipSenderGroup")
        }

        try q.write { db in
            try VIPSender(email: "old@x.com", groupName: "Friends").insert(db)
            // Mimic pre-v34: no junction row yet. Backfill is migration-only;
            // load path should still fold denormalized groupName.
        }

        let tags = try q.read { try VIPSenderGroup.fetchAll($0) }
        XCTAssertTrue(tags.isEmpty, "insert via VIPSender alone does not auto-tag junction")

        // Full dual-write path used by MailStore.
        try q.write { db in
            try VIPSender(email: "new@x.com", groupName: "investors").save(db)
            try VIPSenderGroup(email: "new@x.com", groupName: "investors").insert(db)
            try VIPSenderGroup(email: "new@x.com", groupName: "board").insert(db)
            // Keep denormalized primary as first.
            try VIPSender(email: "new@x.com", groupName: "investors").save(db)
        }

        let multi = try q.read {
            try VIPSenderGroup
                .filter(Column("email") == "new@x.com")
                .fetchAll($0)
                .map(\.groupName)
                .sorted()
        }
        XCTAssertEqual(multi, ["board", "investors"])
    }

    func testCascadeDeletesMembershipTags() throws {
        let q = try makeDB()
        try q.write { db in
            try VIPSender(email: "gone@x.com", groupName: "work").insert(db)
            try VIPSenderGroup(email: "gone@x.com", groupName: "work").insert(db)
            try VIPSenderGroup(email: "gone@x.com", groupName: "family").insert(db)
            _ = try VIPSender.deleteOne(db, key: "gone@x.com")
        }
        let leftover = try q.read { try VIPSenderGroup.fetchAll($0) }
        XCTAssertTrue(leftover.isEmpty, "vipSenderGroup must cascade on sender delete")
    }

    func testBackfillOnMigratorFromLegacyGroupName() throws {
        // Build a DB stopped before v34, insert legacy VIP, then finish migrations.
        let q = try DatabaseQueue()
        try AppDatabase.migrator.migrate(q, upTo: "v33")
        try q.write { db in
            try VIPSender(email: "legacy@x.com", groupName: "Founders").insert(db)
            XCTAssertFalse(try db.tableExists("vipSenderGroup"))
        }
        try AppDatabase.migrator.migrate(q) // through v34
        let tags = try q.read {
            try VIPSenderGroup.fetchAll($0)
        }
        XCTAssertEqual(tags.map { "\($0.email):\($0.groupName)" }, ["legacy@x.com:Founders"])
    }

    /// Mirrors MailStore.addVIPs empty-groups semantics used by MCP:
    /// brand-new get defaultGroupsForNew; existing keep prior tags.
    func testDefaultGroupsApplyOnlyToNewRows() throws {
        let q = try makeDB()
        try q.write { db in
            try VIPSender(email: "old@x.com", groupName: "investors").insert(db)
            try VIPSenderGroup(email: "old@x.com", groupName: "investors").insert(db)
            try VIPGroupRow(name: "investors").insert(db)
            try VIPGroupRow(name: "Suggested").insert(db)
        }

        let emails = ["old@x.com", "new@x.com"]
        let wanted: [String] = [] // caller gave no groups
        let seed = ["Suggested"]
        var newCount = 0
        try q.write { db in
            for e in emails {
                let existing = try VIPSender.fetchOne(db, key: e) != nil
                if existing {
                    guard !wanted.isEmpty else { continue }
                    // would union — skipped when empty
                } else {
                    let tags = wanted.isEmpty ? seed : wanted
                    try VIPSender(email: e, groupName: tags.first).save(db)
                    for name in tags {
                        try VIPSenderGroup(email: e, groupName: name).insert(db)
                    }
                    newCount += 1
                }
            }
        }
        XCTAssertEqual(newCount, 1)
        let oldTags = try q.read {
            try VIPSenderGroup.filter(Column("email") == "old@x.com").fetchAll($0).map(\.groupName)
        }
        let newTags = try q.read {
            try VIPSenderGroup.filter(Column("email") == "new@x.com").fetchAll($0).map(\.groupName)
        }
        XCTAssertEqual(oldTags, ["investors"], "existing VIP must not gain Suggested")
        XCTAssertEqual(newTags, ["Suggested"])
    }

    // MARK: - threadIds (denormalized allFromEmails)

    private func thread(_ id: String, from: String, all: String) -> MailThread {
        var t = MailThread(
            id: id, accountId: "me@x.com", gmailThreadId: id,
            subject: "s", snippet: "", fromDisplay: "",
            lastDate: Date(timeIntervalSince1970: 0), isUnread: false, isStarred: false,
            inInbox: true, inTrash: false,
            labelIds: "INBOX", snoozeUntil: nil, participants: "",
            messageCount: 1, hasAttachment: false, reminderAt: nil)
        t.fromEmail = from
        t.allFromEmails = all
        return t
    }

    func testThreadIdsMatchNewestOrAnyOlderSender() {
        let threads = [
            thread("newest", from: "vip@a.com", all: "vip@a.com"),
            // VIP wrote earlier; the user replied last — must still pin.
            thread("older", from: "me@x.com", all: "me@x.com vip@a.com"),
            thread("none", from: "other@b.com", all: "other@b.com me@x.com"),
            // Substring of a VIP address is not a match (whole tokens only).
            thread("substr", from: "", all: "xvip@a.com"),
        ]
        XCTAssertEqual(
            VIPMembership.threadIds(in: threads, activeVIP: ["vip@a.com"]),
            ["newest", "older"])
    }

    func testThreadIdsEmptyInputs() {
        let threads = [thread("t", from: "vip@a.com", all: "vip@a.com")]
        XCTAssertTrue(VIPMembership.threadIds(in: threads, activeVIP: []).isEmpty)
        XCTAssertTrue(VIPMembership.threadIds(in: [], activeVIP: ["vip@a.com"]).isEmpty)
    }

    /// The denorm must be normalized the way the old message scan normalized
    /// From headers, or VIP pins would silently change.
    func testAllFromEmailsNormalizesLikeMessageScan() {
        let header = "Big Boss <VIP@A.com>"
        let scanned = MessageParser.emailAddress(header).lowercased()
        let msg = Message(
            id: "m", accountId: "me@x.com", gmailId: "g", threadId: "t",
            fromHeader: header, toHeader: "", ccHeader: "", subject: "",
            date: Date(timeIntervalSince1970: 0), snippet: "", bodyText: "",
            bodyHTML: nil, messageIdHeader: "", referencesHeader: "",
            labelIds: "INBOX", isUnread: false, hasAttachment: false)
        XCTAssertEqual(ThreadLabels.allFromEmails(from: [msg]), scanned)
        XCTAssertEqual(scanned, "vip@a.com")
    }
}


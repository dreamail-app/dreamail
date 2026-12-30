import XCTest
import GRDB

/// The address typed in Settings → Blocked senders.
final class TypedBlockTests: XCTestCase {
    private func makeDB() throws -> DatabaseQueue {
        let q = try DatabaseQueue()
        try AppDatabase.migrator.migrate(q)
        try q.write { db in
            for id in ["me@example.com", "Work@example.org"] {
                try Account(id: id, displayName: "A", historyId: nil, lastSyncAt: nil, senderName: "").save(db)
            }
            try OwnAddresses.replace(db, accountId: "Work@example.org", with: ["alias@example.net"])
            try BlockedSender(email: "bad@example.com").save(db)
        }
        return q
    }

    private func check(_ q: DatabaseQueue, _ typed: String,
                       own: Set<String> = []) throws -> Result<String, TypedBlock.Refusal> {
        try q.read { try TypedBlock.check($0, typed, own: own) }
    }

    func testTakesOneAddressTrimmedAndLowercased() throws {
        let q = try makeDB()
        for typed in ["  New@Example.com\n", "New Sender <new@example.com>", "\"Sender, New\" <NEW@example.com>"] {
            XCTAssertEqual(try check(q, typed), .success("new@example.com"), typed)
        }
        // As the From header carries it, or the block never acts.
        XCTAssertEqual(try check(q, "new@München.example"), .success("new@xn--mnchen-3ya.example"))
    }

    func testRefusesWhatIsNotOneAddress() throws {
        let q = try makeDB()
        for typed in ["", "new", "new@", "@example.com", "new@example", "a b@example.com",
                      "a@example.com, b@example.com", "a@example.com, B <b@example.com>",
                      "A <a@example.com>, b@example.com"] {
            XCTAssertEqual(try check(q, typed), .failure(.invalid), typed)
        }
    }

    func testRefusesTheOwnAddressesOfEveryAccount() throws {
        let q = try makeDB()
        for typed in ["ME@example.com", "Me <me@example.com>", "work@example.org", "Alias@example.net"] {
            XCTAssertEqual(try check(q, typed), .failure(.own), typed)
        }
        XCTAssertEqual(try check(q, "Extra@example.net", own: ["extra@example.net"]), .failure(.own),
                       "an alias known only in memory")
        XCTAssertEqual(try check(q, "me@xn--mnchen-3ya.example", own: ["me@münchen.example"]), .failure(.own))
    }

    /// A block made from a message counts, until it is taken away.
    func testFollowsTheStoredList() throws {
        let q = try makeDB()
        XCTAssertEqual(try check(q, "Bad <BAD@example.com>"), .failure(.duplicate))
        _ = try q.write { try BlockedSender.deleteAll($0, keys: ["bad@example.com"]) }
        XCTAssertEqual(try check(q, "bad@example.com"), .success("bad@example.com"))
    }

    /// The Unicode form does not act on `xn--` mail, so it is no duplicate.
    func testABlockStoredInUnicodeFormLeavesTheASCIIOneToAdd() throws {
        let q = try makeDB()
        try q.write { try BlockedSender(email: "bad@münchen.example").save($0) }
        let ascii = "bad@xn--mnchen-3ya.example"
        XCTAssertEqual(try check(q, "bad@münchen.example"), .success(ascii))
        try q.write { try BlockedSender(email: ascii).save($0) }
        XCTAssertEqual(try check(q, "bad@münchen.example"), .failure(.duplicate))
    }
}

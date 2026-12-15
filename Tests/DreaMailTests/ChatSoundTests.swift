import GRDB
import XCTest

/// The sound for new Chat messages (DEC-263): only the decision, with the
/// player, the sound list and the Mac's state injected.
@MainActor
final class ChatSoundTests: XCTestCase {
    typealias Harness = ChatConnectTests.Harness
    private let a = ChatSpaceItem.Key(accountId: "acct", space: "spaces/A")
    private let b = ChatSpaceItem.Key(accountId: "acct", space: "spaces/B")

    private func sound(enabled: Bool = true, chosen: String = "Pop", viewing: Set<ChatSpaceItem.Key> = [],
                       quiet: Bool = false, played: PlayLog) -> ChatSound {
        ChatSound(enabled: { enabled }, chosen: { chosen }, sounds: { ["Glass", "Pop"] },
                  viewing: { viewing.contains($0) }, quiet: { quiet }, now: { played.clock },
                  play: { played.names.append($0) })
    }

    final class PlayLog { var names: [String] = []; var clock = Date(timeIntervalSince1970: 1_000_000) }

    func testOptionOffIsSilent() {
        let log = PlayLog()
        var s = sound(enabled: false, played: log)
        XCTAssertFalse(s.notify(newIncoming: [a: 1], firstSync: false))
        XCTAssertTrue(log.names.isEmpty)
    }

    func testFirstSyncAndNothingNewAreSilent() {
        let log = PlayLog()
        var s = sound(played: log)
        s.notify(newIncoming: [a: 5], firstSync: true)
        s.notify(newIncoming: [:], firstSync: false)
        XCTAssertTrue(log.names.isEmpty)
    }

    func testOpenConversationInFrontIsSilentButAnotherOneIsNot() {
        let log = PlayLog()
        var s = sound(viewing: [a], played: log)
        s.notify(newIncoming: [a: 2], firstSync: false)
        XCTAssertTrue(log.names.isEmpty)
        s.notify(newIncoming: [a: 2, b: 1], firstSync: false)
        XCTAssertEqual(log.names, ["Pop"])
    }

    func testLockedOrPresentingIsSilent() {
        let log = PlayLog()
        var s = sound(quiet: true, played: log)
        s.notify(newIncoming: [a: 1], firstSync: false)
        XCTAssertTrue(log.names.isEmpty)
    }

    func testABatchOfThreeIsOneSoundWithTheChosenName() {
        let log = PlayLog()
        var s = sound(chosen: "Glass", played: log)
        s.notify(newIncoming: [a: 2, b: 1], firstSync: false)
        XCTAssertEqual(log.names, ["Glass"])
    }

    func testASecondSoundWithinTenSecondsIsSilent() {
        let log = PlayLog()
        var s = sound(played: log)
        s.notify(newIncoming: [a: 1], firstSync: false)
        log.clock += 3
        s.notify(newIncoming: [b: 1], firstSync: false)
        XCTAssertEqual(log.names, ["Pop"])
        log.clock += 10
        s.notify(newIncoming: [b: 1], firstSync: false)
        XCTAssertEqual(log.names, ["Pop", "Pop"])
    }

    func testAMissingSoundFallsBackToTheDefault() {
        let log = PlayLog()
        var s = sound(chosen: "Gone", played: log)
        s.notify(newIncoming: [a: 1], firstSync: false)
        XCTAssertEqual(log.names, ["Pop"])
    }

    func testStoreCountsOnlyNewIncomingRecentMessages() throws {
        let h = try Harness()
        try h.connectedAccount()
        try h.seedSpace()
        let now = Self.clockDate
        func msg(_ id: Int, from user: String, age: TimeInterval) throws -> GChatMessage {
            let t = ISO8601DateFormatter().string(from: now.addingTimeInterval(-age))
            let json: [String: Any] = ["name": "spaces/OLD/messages/\(id)", "createTime": t, "text": "x",
                                       "sender": ["name": user, "type": "HUMAN"]]
            return try JSONDecoder().decode(GChatMessage.self, from: JSONSerialization.data(withJSONObject: json))
        }
        // Newer than the cached message (at `now`) is news; older is not,
        // and the Mac's clock does not matter.
        let list = [try msg(11, from: "users/2", age: -5), try msg(12, from: "users/1", age: -5),
                    try msg(13, from: "users/2", age: 3 * 3600)]
        let first = try h.db.write {
            try ChatStore.saveMessages($0, accountId: ChatConnectTests.account, space: "spaces/OLD",
                                       messages: list, pageSize: 25, userName: "users/1",
                                       at: now.addingTimeInterval(-7 * 24 * 3600))
        }
        XCTAssertEqual(first, 1)
        let again = try h.db.write {
            try ChatStore.saveMessages($0, accountId: ChatConnectTests.account, space: "spaces/OLD",
                                       messages: list, pageSize: 25, userName: "users/1",
                                       at: now.addingTimeInterval(-7 * 24 * 3600))
        }
        XCTAssertEqual(again, 0)
    }

    private static var clockDate: Date { ChatConnectTests.clock }
}

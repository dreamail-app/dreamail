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
                  viewing: { viewing.contains($0) }, quiet: { quiet }, play: { played.names.append($0) })
    }

    final class PlayLog { var names: [String] = [] }

    func testOptionOffIsSilent() {
        let log = PlayLog()
        XCTAssertFalse(sound(enabled: false, played: log).notify(newIncoming: [a: 1], firstSync: false))
        XCTAssertTrue(log.names.isEmpty)
    }

    func testFirstSyncAndNothingNewAreSilent() {
        let log = PlayLog()
        let s = sound(played: log)
        s.notify(newIncoming: [a: 5], firstSync: true)
        s.notify(newIncoming: [:], firstSync: false)
        XCTAssertTrue(log.names.isEmpty)
    }

    func testOpenConversationInFrontIsSilentButAnotherOneIsNot() {
        let log = PlayLog()
        let s = sound(viewing: [a], played: log)
        s.notify(newIncoming: [a: 2], firstSync: false)
        XCTAssertTrue(log.names.isEmpty)
        s.notify(newIncoming: [a: 2, b: 1], firstSync: false)
        XCTAssertEqual(log.names, ["Pop"])
    }

    func testLockedOrPresentingIsSilent() {
        let log = PlayLog()
        sound(quiet: true, played: log).notify(newIncoming: [a: 1], firstSync: false)
        XCTAssertTrue(log.names.isEmpty)
    }

    func testABatchOfThreeIsOneSoundWithTheChosenName() {
        let log = PlayLog()
        sound(chosen: "Glass", played: log).notify(newIncoming: [a: 2, b: 1], firstSync: false)
        XCTAssertEqual(log.names, ["Glass"])
    }

    func testAMissingSoundFallsBackToTheDefault() {
        let log = PlayLog()
        sound(chosen: "Gone", played: log).notify(newIncoming: [a: 1], firstSync: false)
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
        let list = [try msg(11, from: "users/2", age: 5), try msg(12, from: "users/1", age: 5),
                    try msg(13, from: "users/2", age: 3 * 3600)]
        let first = try h.db.write {
            try ChatStore.saveMessages($0, accountId: ChatConnectTests.account, space: "spaces/OLD",
                                       messages: list, pageSize: 25, userName: "users/1", at: now)
        }
        XCTAssertEqual(first, 1)
        let again = try h.db.write {
            try ChatStore.saveMessages($0, accountId: ChatConnectTests.account, space: "spaces/OLD",
                                       messages: list, pageSize: 25, userName: "users/1", at: now)
        }
        XCTAssertEqual(again, 0)
    }

    private static var clockDate: Date { ChatConnectTests.clock }
}

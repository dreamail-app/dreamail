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
        ChatSound(enabled: { enabled }, chosen: { chosen }, sounds: { ["Glass", "Pop", ChatSound.defaultName] },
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
        XCTAssertEqual(log.names, ["Blow"])
    }

    /// DEC-285: on, with Blow, while unset; a stored choice stays.
    func testDefaultsOnWithBlowAndAStoredChoiceStays() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "ChatSoundTests.\(UUID().uuidString)"))
        XCTAssertEqual(ChatSound.defaultName, "Blow")
        XCTAssertTrue(ChatSound.isOn(defaults), "unset is on")
        defaults.set(false, forKey: ChatSound.enabledKey)
        XCTAssertFalse(ChatSound.isOn(defaults), "a stored off stays")
        defaults.set("NO", forKey: ChatSound.enabledKey)
        XCTAssertFalse(ChatSound.isOn(defaults), "a launch argument's NO is off")
        defaults.set(true, forKey: ChatSound.enabledKey)
        XCTAssertTrue(ChatSound.isOn(defaults))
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
        XCTAssertEqual(first.map(\.name), ["spaces/OLD/messages/11"])
        let again = try h.db.write {
            try ChatStore.saveMessages($0, accountId: ChatConnectTests.account, space: "spaces/OLD",
                                       messages: list, pageSize: 25, userName: "users/1",
                                       at: now.addingTimeInterval(-7 * 24 * 3600))
        }
        XCTAssertEqual(again, [])
    }

    func testANewSpaceUsesTheAccountsNewestMessageAsReference() throws {
        let h = try Harness()
        try h.connectedAccount()
        try h.seedSpace()
        let now = Self.clockDate
        func msg(_ id: Int, age: TimeInterval) throws -> GChatMessage {
            let t = ISO8601DateFormatter().string(from: now.addingTimeInterval(-age))
            let json: [String: Any] = ["name": "spaces/NEW/messages/\(id)", "createTime": t, "text": "x",
                                       "sender": ["name": "users/2", "type": "HUMAN"]]
            return try JSONDecoder().decode(GChatMessage.self, from: JSONSerialization.data(withJSONObject: json))
        }
        let count = try h.db.write { db -> Int in
            // The listing keeps spaces/OLD (a space not listed goes with its messages).
            try ChatStore.saveSpaces(db, accountId: ChatConnectTests.account, spaces: [
                GChatSpace(name: "spaces/OLD", spaceType: "SPACE", singleUserBotDm: nil,
                           lastActiveTime: "2026-12-01T09:00:00Z", displayName: "Old"),
                GChatSpace(name: "spaces/NEW", spaceType: "DIRECT_MESSAGE", singleUserBotDm: nil,
                           lastActiveTime: "2026-12-01T09:00:00Z", displayName: "")])
            // The cached message of spaces/OLD is at `now`: one newer counts, one older does not.
            return try ChatStore.saveMessages(db, accountId: ChatConnectTests.account, space: "spaces/NEW",
                                              messages: [try msg(1, age: -5), try msg(2, age: 3600)],
                                              pageSize: 25, userName: "users/1", at: now).count
        }
        XCTAssertEqual(count, 1)
    }

    private static var clockDate: Date { ChatConnectTests.clock }
}

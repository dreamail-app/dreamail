import XCTest

/// Add to Reminders (DEC-224): the reminder built from a conversation, and
/// Undo, on the in-memory store (never the real Reminders).
@MainActor
final class AppleRemindersTests: XCTestCase {
    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Rome")!
        return c
    }()

    private func draft(detailed: Bool, encrypted: Bool = false, snippet: String = "See you at noon",
                       due: Date? = nil) -> ReminderDraft {
        ReminderDraft.make(subject: " Lunch on Friday ", sender: "Ada Example", snippet: snippet,
                           encrypted: encrypted, accountEmail: "you@example.com",
                           gmailThreadId: "18c0ffee", detailed: detailed, due: due,
                           calendar: calendar)
    }

    func testTitleIsTheSubjectAndTheLinkOpensTheConversationInDreaMail() {
        let d = draft(detailed: false)
        XCTAssertEqual(d.title, "Lunch on Friday")
        XCTAssertEqual(d.url?.absoluteString, "dreamail://thread/18c0ffee?account=you@example.com")
        XCTAssertEqual(DreaMailDeepLinks.parseThreadURL(d.url!),
                       .init(token: "18c0ffee", accountEmail: "you@example.com"))
    }

    func testGenericAccountNotesCarryOnlyTheLink() {
        XCTAssertEqual(draft(detailed: false).notes,
                       "dreamail://thread/18c0ffee?account=you@example.com")
    }

    func testDetailedAccountNotesCarrySenderSnippetAndLink() {
        XCTAssertEqual(draft(detailed: true).notes, """
            From: Ada Example
            See you at noon
            dreamail://thread/18c0ffee?account=you@example.com
            """)
    }

    func testLongSnippetIsCutAndEncryptedSnippetIsLeftOut() {
        let long = String(repeating: "a", count: 500)
        let notes = draft(detailed: true, snippet: long).notes
        XCTAssertTrue(notes.contains(String(repeating: "a", count: ReminderDraft.snippetLimit) + "…\n"))
        XCTAssertFalse(notes.contains(String(repeating: "a", count: ReminderDraft.snippetLimit + 1)))
        XCTAssertFalse(draft(detailed: true, encrypted: true).notes.contains("See you"))
    }

    func testEmptySubjectAndUnlinkableIdFallBack() {
        let d = ReminderDraft.make(subject: "  ", sender: "", snippet: "", encrypted: false,
                                   accountEmail: "you@example.com", gmailThreadId: "a/b",
                                   detailed: true, due: nil)
        XCTAssertEqual(d.title, "(no subject)")
        // Not a valid app token: Gmail's web link instead.
        XCTAssertEqual(d.url?.host, "mail.google.com")
    }

    func testNoDateOrADueTimeThatRings() {
        XCTAssertNil(draft(detailed: false).due)
        XCTAssertNil(draft(detailed: false).alarm)
        let picked = calendar.date(from: DateComponents(year: 2026, month: 12, day: 11, hour: 9, minute: 5))!
        let timed = draft(detailed: false, due: picked)
        XCTAssertEqual(timed.due, DateComponents(year: 2026, month: 12, day: 11, hour: 9, minute: 5))
        XCTAssertEqual(timed.alarm, picked)
    }

    func testUndoRemovesWhatWasAdded() throws {
        let store = InMemoryReminderStore()
        let ids = try store.addAll([draft(detailed: false), draft(detailed: true)])
        XCTAssertEqual(ids.count, 2)
        XCTAssertEqual(store.reminders.count, 2)
        store.removeAll(ids)
        XCTAssertTrue(store.reminders.isEmpty)
    }

    func testAFailedBatchLeavesNothingBehind() {
        let store = FailingStore(failAt: 2)
        XCTAssertThrowsError(try store.addAll([draft(detailed: false), draft(detailed: false),
                                               draft(detailed: false)]))
        XCTAssertTrue(store.saved.isEmpty)
    }

    private final class FailingStore: ReminderStore {
        let failAt: Int
        private(set) var saved: [String] = []
        private var calls = 0
        init(failAt: Int) { self.failAt = failAt }
        func requestAccess() async -> ReminderAccess { .granted }
        func add(_ draft: ReminderDraft) throws -> String {
            calls += 1
            if calls == failAt { throw ReminderStoreError.noDefaultList }
            saved.append("r\(calls)")
            return "r\(calls)"
        }
        func remove(id: String) throws { saved.removeAll { $0 == id } }
    }
}

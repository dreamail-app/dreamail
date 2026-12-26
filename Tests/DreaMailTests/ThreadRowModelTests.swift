import XCTest

/// A list row redraws only when its `ThreadRowModel` differs
/// (`ThreadListRow`), so everything a row shows must make two models differ.
final class ThreadRowModelTests: XCTestCase {
    private let base = MailThread(
        id: "you@example.com:t", accountId: "you@example.com", gmailThreadId: "t",
        subject: "Plan", snippet: "The plan", fromDisplay: "Jane",
        lastDate: Date(timeIntervalSince1970: 1_700_000_000),
        isUnread: false, isStarred: false, inInbox: true, inTrash: false,
        labelIds: "INBOX", snoozeUntil: nil, participants: "Jane", messageCount: 1,
        hasAttachment: false, reminderAt: nil, inSent: false,
        fromEmail: "jane@example.com", allFromEmails: "jane@example.com")

    private func model(_ thread: MailThread, checked: Bool = false, category: String? = nil,
                       chips: [ThreadRowLabelChip] = []) -> ThreadRowModel {
        ThreadRowModel(thread: thread, isFocused: false, isChecked: checked, category: category,
                       display: ThreadRowDisplay(thread: thread, labels: chips))
    }

    func testAnEqualRowIsEqual() {
        XCTAssertEqual(model(base), model(base))
    }

    func testEveryChangeOfTheConversationRedrawsTheRow() {
        let changes: [(String, (inout MailThread) -> Void)] = [
            ("star", { $0.isStarred = true }),
            ("important", { $0.labelIds = "INBOX IMPORTANT" }),
            ("personal level", { $0.personalLevel = 2 }),
            ("unread", { $0.isUnread = true }),
            ("snooze", { $0.snoozeUntil = Date(timeIntervalSince1970: 1_800_000_000) }),
            ("reminder", { $0.reminderAt = Date(timeIntervalSince1970: 1_800_000_000) }),
            ("archive", { $0.inInbox = false }),
            ("trash", { $0.inTrash = true }),
            ("draft", { $0.inDrafts = true }),
            ("attachment", { $0.hasAttachment = true }),
            ("count", { $0.messageCount = 2 }),
            ("participants", { $0.participants = "Jane, Bob" }),
            ("subject", { $0.subject = "Plan B" }),
            ("snippet", { $0.snippet = "Another" }),
            ("date", { $0.lastDate = $0.lastDate.addingTimeInterval(1) }),
        ]
        for (name, change) in changes {
            var changed = base
            change(&changed)
            XCTAssertNotEqual(model(base), model(changed), name)
        }
    }

    func testCheckCategoryAndLabelsRedrawTheRow() {
        XCTAssertNotEqual(model(base), model(base, checked: true))
        XCTAssertNotEqual(model(base), model(base, category: "Work"))
        XCTAssertNotEqual(model(base), model(base, chips: [.init(name: "Work", colors: .none)]))
        var focused = model(base)
        focused.isFocused = true
        XCTAssertNotEqual(model(base), focused)
    }

    /// The row's date text depends on today ("14:32" becomes "Dec 4" at
    /// midnight) while the conversation stays the same: the display carries
    /// the same text, so the layout pass at midnight redraws the row.
    func testDateTextIsPartOfTheModel() {
        var today = base
        today.lastDate = Date()
        for thread in [base, today] {
            let shown = thread.lastDate.formatted(thread.lastDate.threadListFormat)
            XCTAssertTrue(model(thread).display.accessibilityLabel.hasSuffix(shown), shown)
        }
    }
}

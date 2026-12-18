import AppKit
import XCTest

/// DEC-222: "Copy sign-in codes as they arrive" (#455). On by default
/// (DEC-285); on,
/// the newest new mail's code goes to the clipboard, marked concealed and
/// transient, and its alert says "Code copied", never the code.
final class AutoCopyCodeTests: XCTestCase {
    private let salt = "test-salt"
    private let account = "you@example.com"

    private func item(_ n: Int, code: String? = nil) -> NotificationContent.MailItem {
        .init(accountId: account, threadId: "\(account):t\(n)", sender: "Ada",
              subject: "Your sign-in code", code: code)
    }

    func testOnByDefaultAndAStoredOffStays() {
        let defaults = UserDefaults(suiteName: "AutoCopyCodeTests-\(UUID())")!
        XCTAssertTrue(NotificationActions.autoCopyOn(defaults), "on by default")
        defaults.set(false, forKey: NotificationActions.autoCopyKey)
        XCTAssertFalse(NotificationActions.autoCopyOn(defaults), "a stored off stays")
        defaults.set("NO", forKey: NotificationActions.autoCopyKey)
        XCTAssertFalse(NotificationActions.autoCopyOn(defaults), "a launch argument's NO is off")
        defaults.set(true, forKey: NotificationActions.autoCopyKey)
        XCTAssertTrue(NotificationActions.autoCopyOn(defaults))
    }

    func testOffCopiesNothing() {
        var items = [item(1, code: "482193")]
        XCTAssertNil(NotificationActions.autoCopy(&items, enabled: false))
        XCTAssertFalse(items[0].codeCopied)
        XCTAssertEqual(NotificationContent.newMail(items, detailAccounts: [], salt: salt)[0].body, "")
    }

    func testOnTakesTheNewestCodeAndTheAlertSaysCodeCopied() {
        var items = [item(1), item(2, code: "482193"), item(3, code: "777111")]
        XCTAssertEqual(NotificationActions.autoCopy(&items, enabled: true), "482193")
        XCTAssertEqual(items.map(\.codeCopied), [false, true, false], "one code, the newest")

        let generic = NotificationContent.newMail([items[1]], detailAccounts: [], salt: salt)
        XCTAssertEqual(generic[0].title, "New mail")
        XCTAssertEqual(generic[0].body, "Code copied")
        let count = NotificationContent.newMail(items, detailAccounts: [], salt: salt)
        XCTAssertEqual(count[0].body, "Code copied", "a count says it too")
        let detailed = NotificationContent.newMail([items[1]], detailAccounts: [account], salt: salt)
        XCTAssertEqual(detailed[0].body, "Code copied\nYour sign-in code")
        for request in generic + count + detailed {
            XCTAssertFalse(request.title.contains("482193") || request.body.contains("482193"),
                           "the code itself never goes into the notification")
        }

        let pill = NotchPill.mail(items[1], preview: "", detailed: false, accountTitle: "Work", salt: salt)
        XCTAssertTrue(pill.codeCopied)
        XCTAssertTrue(pill.accessibilityLabel.hasSuffix("Code copied"))
        XCTAssertFalse(NotchPill.mail(items[2], preview: "", detailed: false, accountTitle: "Work", salt: salt).codeCopied)
    }

    func testNoCodeCopiesNothing() {
        var items = [item(1), item(2)]
        XCTAssertNil(NotificationActions.autoCopy(&items, enabled: true))
        XCTAssertFalse(items.contains(where: \.codeCopied))
    }

    /// The first pass and an account's backlog give no fresh mail, so no
    /// item reaches `autoCopy`.
    func testFirstSyncAndOldMailNeverCopy() {
        let added = Date(timeIntervalSince1970: 50_000)
        func candidate(_ id: String, _ inbound: Date) -> NewMailNotifications.Candidate {
            .init(id: id, fromEmail: "x@example.com", allFromEmails: "x@example.com",
                  lastInboundDate: inbound, isUnread: true, inInbox: true, inTrash: false,
                  inSpam: false, inPromotions: false, inSocial: false, snoozeUntil: nil)
        }
        var state = NewMailNotifications()
        let first = state.fresh(current: [candidate("\(account):t1", added)],
                                now: added, demoMode: false) { _ in false }
        XCTAssertEqual(first, [], "the first pass is the baseline")
        state.quietBacklog(accountId: "new@example.com", before: added)
        let old = candidate("new@example.com:t2", added.addingTimeInterval(-86_400))
        let backlog = state.fresh(current: [old], now: added.addingTimeInterval(600),
                                  demoMode: false) { _ in false }
        XCTAssertEqual(backlog, [], "old mail found on a sync")
        var items = (first + backlog).map {
            NotificationContent.MailItem(accountId: account, threadId: $0, sender: "", subject: "",
                                         code: "482193")
        }
        XCTAssertNil(NotificationActions.autoCopy(&items, enabled: true))
    }

    func testTheClipboardHoldsExactlyTheCodeMarkedConcealedAndTransient() {
        let board = NSPasteboard(name: .init("AutoCopyCodeTests-\(UUID())"))
        defer { board.releaseGlobally() }
        board.clearContents()
        board.setString("earlier", forType: .string)
        NotificationActions.copyConcealed("482193", to: board)
        XCTAssertEqual(board.string(forType: .string), "482193")
        let types = Set(board.types ?? [])
        XCTAssertTrue(types.contains(.init("org.nspasteboard.ConcealedType")))
        XCTAssertTrue(types.contains(.init("org.nspasteboard.TransientType")))
        XCTAssertEqual(board.pasteboardItems?.count, 1)
    }
}

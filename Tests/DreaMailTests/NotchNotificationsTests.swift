import XCTest

/// DEC-218: the notch pills' queue and timing, their privacy text, where the
/// pill goes, and the undo-send pill's rule.
final class NotchNotificationsTests: XCTestCase {
    private let t0 = Date(timeIntervalSinceReferenceDate: 1_000)
    private let salt = "test-salt"

    private func pill(_ n: Int) -> NotchPill {
        NotchPill(id: "p\(n)", threadId: "a:t\(n)", title: "Mail \(n)")
    }

    func testStyleDefaultsToMacOSNotifications() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "NotchTests.\(UUID().uuidString)"))
        XCTAssertEqual(NotificationStyle.current(defaults), .system)
        defaults.set("notch", forKey: NotificationStyle.storageKey)
        XCTAssertEqual(NotificationStyle.current(defaults), .notch)
        defaults.set("future", forKey: NotificationStyle.storageKey)
        XCTAssertEqual(NotificationStyle.current(defaults), .system)
    }

    // MARK: Queue and timing

    func testOnePillAtATimeEachForSixSeconds() {
        var q = NotchQueue()
        q.push(pill(1), now: t0)
        q.push(pill(2), now: t0.addingTimeInterval(1))
        XCTAssertEqual(q.current?.id, "p1")
        XCTAssertEqual(q.moreCount, 1, "the second waits, counted")
        XCTAssertFalse(q.tick(now: t0.addingTimeInterval(5.9)))
        XCTAssertTrue(q.tick(now: t0.addingTimeInterval(6)))
        XCTAssertEqual(q.current?.id, "p2")
        XCTAssertEqual(q.moreCount, 0)
        XCTAssertFalse(q.tick(now: t0.addingTimeInterval(11.9)), "p2 gets its own 6 s")
        XCTAssertTrue(q.tick(now: t0.addingTimeInterval(12)))
        XCTAssertTrue(q.isEmpty, "then it tucks back")
    }

    func testHoverKeepsItOpenAndRestartsTheTime() {
        var q = NotchQueue()
        q.push(pill(1), now: t0)
        q.hold(true, now: t0.addingTimeInterval(2))
        XCTAssertFalse(q.tick(now: t0.addingTimeInterval(60)), "held while the pointer is over it")
        q.hold(false, now: t0.addingTimeInterval(60))
        XCTAssertFalse(q.tick(now: t0.addingTimeInterval(65)))
        XCTAssertTrue(q.tick(now: t0.addingTimeInterval(66)))
    }

    func testTheSameMailReplacesItsPillAndWithdrawalsRemove() {
        var q = NotchQueue()
        q.push(pill(1), now: t0)
        q.push(pill(2), now: t0)
        q.push(pill(3), now: t0)
        q.push(NotchPill(id: "p2", title: "Mail 2 again"), now: t0)
        XCTAssertEqual(q.moreCount, 2, "no duplicate")
        q.remove(now: t0) { $0.id == "p1" || $0.id == "p3" }
        XCTAssertEqual(q.current?.title, "Mail 2 again", "closing the shown one brings the next")
        XCTAssertEqual(q.moreCount, 0)
        q.dismiss(now: t0)
        XCTAssertTrue(q.isEmpty)
    }

    func testASendGoesInFrontAndWaitsForItsOutcome() {
        var q = NotchQueue()
        q.push(pill(1), now: t0)
        let send = NotchPill.sending(messageId: "<m@x>", undoId: UUID())
        q.push(send, now: t0.addingTimeInterval(1), front: true)
        XCTAssertEqual(q.current?.id, "send:<m@x>")
        XCTAssertFalse(q.tick(now: t0.addingTimeInterval(100)), "stays for the undo window")
        q.push(NotchPill(id: send.id, kind: .sent, title: "Sent"), now: t0.addingTimeInterval(100))
        XCTAssertTrue(q.tick(now: t0.addingTimeInterval(100 + NotchQueue.sentFor)))
        XCTAssertEqual(q.current?.id, "p1", "the mail comes back after the send")
    }

    func testAReplyDraftNeverMovesToTheNextPill() {
        var q = NotchQueue()
        var a = pill(1)
        a.canReply = true
        var b = pill(2)
        b.canReply = true
        q.push(a, now: t0)
        q.push(b, now: t0)
        q.setReply("Text for Mail 1")
        q.hold(true, now: t0)
        q.remove(now: t0) { $0.id == "p1" } // read elsewhere while typing
        XCTAssertEqual(q.current?.id, "p2")
        XCTAssertEqual(q.replyDraft, "", "the draft went with its pill")
        q.setReply("For 2")
        q.dismiss(now: t0)
        XCTAssertEqual(q.replyDraft, "")
        q.push(pill(3), now: t0)
        q.setReply("ignored")
        XCTAssertEqual(q.replyDraft, "", "no reply on a pill without Reply")
    }

    // MARK: Privacy text

    private let item = NotificationContent.MailItem(
        accountId: "you@example.com", threadId: "you@example.com:t1",
        sender: "Ada Lovelace", subject: "Quarterly numbers", code: nil)

    func testGenericAccountsShowNewMailAndTheAccountOnly() {
        let p = NotchPill.mail(item, preview: "the merger closes Friday", detailed: false, salt: salt)
        XCTAssertEqual(p.title, "New mail")
        XCTAssertEqual(p.detail, "you@example.com")
        XCTAssertFalse(p.canReply)
        for secret in ["Ada", "Quarterly", "merger"] {
            XCTAssertFalse(p.accessibilityLabel.contains(secret), secret)
        }
        XCTAssertEqual(p.id, NotificationContent.threadIdentifiers(
            accountId: item.accountId, threadId: item.threadId, salt: salt)[0],
            "same identifier as the notification, so the actions and withdrawals match")
    }

    func testDetailedAccountsShowSenderSubjectAndPreview() {
        let p = NotchPill.mail(item, preview: "the merger closes Friday", detailed: true, salt: salt)
        XCTAssertEqual(p.title, "Ada Lovelace")
        XCTAssertEqual(p.detail, "Quarterly numbers\nthe merger closes Friday")
        XCTAssertTrue(p.canReply)
    }

    func testTheCodeShowsForEveryAccount() {
        var coded = item
        coded.code = "482193"
        XCTAssertEqual(NotchPill.mail(coded, preview: "", detailed: false, salt: salt).code, "482193")
        XCTAssertTrue(NotchPill.mail(coded, preview: "", detailed: false, salt: salt)
            .accessibilityLabel.contains("4 8 2 1 9 3"), "read digit by digit")
    }

    // MARK: Geometry

    func testNotchFromTheScreenAreas() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        XCTAssertNil(NotchGeometry.notch(screenFrame: screen, safeTop: 0, leftArea: nil, rightArea: nil))
        let notch = NotchGeometry.notch(
            screenFrame: screen, safeTop: 32,
            leftArea: CGRect(x: 0, y: 950, width: 661, height: 32),
            rightArea: CGRect(x: 851, y: 950, width: 661, height: 32))
        XCTAssertEqual(notch, CGRect(x: 661, y: 950, width: 190, height: 32))
    }

    func testPillHangsFromTheTopUnderTheNotchInsideTheScreen() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let notch = NotchGeometry.simulatedNotch(screenFrame: screen)
        let frame = NotchGeometry.pillFrame(notch: notch, screenFrame: screen,
                                            size: CGSize(width: 420, height: 150))
        XCTAssertEqual(frame.maxY, screen.maxY)
        XCTAssertEqual(frame.midX, notch.midX)
        XCTAssertEqual(frame.height, 150)
        let small = CGRect(x: 0, y: 0, width: 300, height: 600)
        let clamped = NotchGeometry.pillFrame(notch: NotchGeometry.simulatedNotch(screenFrame: small),
                                              screenFrame: small, size: CGSize(width: 420, height: 100))
        XCTAssertEqual(clamped.minX, 0)
        XCTAssertEqual(clamped.width, 300)
    }

    // MARK: Undo-send pill

    func testSendPillOnlyWhenDreaMailIsNotActive() {
        XCTAssertTrue(NotchSend.showsPill(style: .notch, hasNotch: true, appActive: false))
        XCTAssertFalse(NotchSend.showsPill(style: .notch, hasNotch: true, appActive: true),
                       "in front, only the window's toast")
        XCTAssertFalse(NotchSend.showsPill(style: .system, hasNotch: true, appActive: false))
        XCTAssertFalse(NotchSend.showsPill(style: .notch, hasNotch: false, appActive: false))
    }

    func testPillUndoRunsTheToastsUndoOfTheSameSend() {
        let id = UUID()
        var undone = 0
        let toastUndo = { undone += 1 }
        XCTAssertTrue(NotchSend.undo(pillUndoId: id, window: (id: id, run: toastUndo)))
        XCTAssertEqual(undone, 1)
        XCTAssertFalse(NotchSend.undo(pillUndoId: id, window: (id: UUID(), run: toastUndo)),
                       "a later send's window is not this pill's")
        XCTAssertFalse(NotchSend.undo(pillUndoId: id, window: nil), "already sent")
        XCTAssertEqual(undone, 1)
    }
}

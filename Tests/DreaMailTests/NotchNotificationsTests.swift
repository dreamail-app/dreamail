import XCTest

/// DEC-218: the notch pills' queue and timing, their privacy text, where the
/// pill goes, and the undo-send pill's rule.
final class NotchNotificationsTests: XCTestCase {
    private let t0 = Date(timeIntervalSinceReferenceDate: 1_000)
    private let salt = "test-salt"

    private func pill(_ n: Int) -> NotchPill {
        NotchPill(id: "p\(n)", threadId: "a:t\(n)", title: "Mail \(n)")
    }

    /// DEC-285: Notch while unset; a stored choice stays.
    func testStyleDefaultsToNotch() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "NotchTests.\(UUID().uuidString)"))
        XCTAssertEqual(NotificationStyle.current(defaults), .notch)
        defaults.set("system", forKey: NotificationStyle.storageKey)
        XCTAssertEqual(NotificationStyle.current(defaults), .system, "a stored macOS choice stays")
        defaults.set("notch", forKey: NotificationStyle.storageKey)
        XCTAssertEqual(NotificationStyle.current(defaults), .notch)
        defaults.set("future", forKey: NotificationStyle.storageKey)
        XCTAssertEqual(NotificationStyle.current(defaults), .notch)
    }

    /// DEC-235: Main display by default; the values stored before (DEC-218)
    /// keep their meaning, anything else is Main.
    func testShowOnDefaultsToMainAndKeepsStoredChoices() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "NotchTests.\(UUID().uuidString)"))
        XCTAssertEqual(NotchDisplays.current(defaults), .main, "nothing stored")
        defaults.set("builtIn", forKey: NotchDisplays.storageKey)
        XCTAssertEqual(NotchDisplays.current(defaults), .builtIn)
        defaults.set("all", forKey: NotchDisplays.storageKey)
        XCTAssertEqual(NotchDisplays.current(defaults), .all)
        defaults.set("main", forKey: NotchDisplays.storageKey)
        XCTAssertEqual(NotchDisplays.current(defaults), .main)
        defaults.set("future", forKey: NotchDisplays.storageKey)
        XCTAssertEqual(NotchDisplays.current(defaults), .main, "unknown value")
        XCTAssertEqual(NotchDisplays.allCases.map(\.title),
                       ["Built-in display", "Main display", "All displays"])
    }

    /// The owner's set-up: the MacBook screen open beside an external
    /// display that has the menu bar.
    func testShowOnChoosesTheDisplays() {
        let builtIn = (id: 1, isBuiltIn: true, isMain: false)
        let mainExternal = (id: 2, isBuiltIn: false, isMain: true)
        let otherExternal = (id: 3, isBuiltIn: false, isMain: false)
        let screens = [builtIn, mainExternal, otherExternal]
        XCTAssertEqual(NotchDisplays.choose(.builtIn, from: screens), [1])
        XCTAssertEqual(NotchDisplays.choose(.main, from: screens), [2], "the one with the menu bar")
        XCTAssertEqual(NotchDisplays.choose(.all, from: screens), [1, 2, 3])

        let laptopOnly = (id: 1, isBuiltIn: true, isMain: true)
        for mode in NotchDisplays.allCases {
            XCTAssertEqual(NotchDisplays.choose(mode, from: [laptopOnly]), [1], "\(mode)")
        }
    }

    /// Only Built-in can be empty while a display is attached: lid closed,
    /// or a Mac without a built-in screen. New mail then goes to macOS
    /// notifications (`NotchCenter.takesNewMail`).
    func testBuiltInIsEmptyWithoutABuiltInScreen() {
        let mainExternal = (id: 2, isBuiltIn: false, isMain: true)
        let otherExternal = (id: 3, isBuiltIn: false, isMain: false)
        let lidClosed = [otherExternal, mainExternal]
        XCTAssertEqual(NotchDisplays.choose(.builtIn, from: lidClosed), [])
        XCTAssertEqual(NotchDisplays.choose(.main, from: lidClosed), [2])
        XCTAssertEqual(NotchDisplays.choose(.all, from: lidClosed), [3, 2])
        for mode in NotchDisplays.allCases {
            XCTAssertEqual(NotchDisplays.choose(mode, from: []), [], "no display: \(mode)")
        }
    }

    func testPillBelowTheMenuBarOnADisplayWithoutANotch() {
        let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let frame = NotchGeometry.pillFrame(notch: CGRect(x: 960, y: 1056, width: 0, height: 0),
                                            screenFrame: screen, size: CGSize(width: 420, height: 100),
                                            top: 1056)
        XCTAssertEqual(frame.maxY, 1056, "top below the 24 pt menu bar")
        XCTAssertEqual(frame.midX, 960, "top centre")
    }

    // MARK: Queue and timing

    func testOnePillAtATimeEachForSixSeconds() {
        var q = NotchQueue()
        q.push(pill(1), now: t0)
        q.push(pill(2), now: t0.addingTimeInterval(1))
        XCTAssertEqual(q.current?.id, "p1")
        XCTAssertEqual(q.moreCount, 1, "the second waits, counted")
        XCTAssertFalse(q.isDue(now: t0.addingTimeInterval(5.9)))
        XCTAssertFalse(q.tick(now: t0.addingTimeInterval(5.9)))
        XCTAssertTrue(q.isDue(now: t0.addingTimeInterval(6)))
        XCTAssertTrue(q.tick(now: t0.addingTimeInterval(6)))
        XCTAssertEqual(q.current?.id, "p2")
        XCTAssertEqual(q.moreCount, 0)
        XCTAssertFalse(q.tick(now: t0.addingTimeInterval(11.9)), "p2 gets its own 6 s")
        XCTAssertTrue(q.tick(now: t0.addingTimeInterval(12)))
        XCTAssertTrue(q.isEmpty, "then it tucks back")
    }

    /// Owner's report on 0.12.0: a click meant for one pill must not act on
    /// the pill that takes its place (a click after Copy code trashed the
    /// next mail). Buttons act only for their own pill, and a pill that
    /// replaced another waits out the double-click interval.
    func testAPillThatReplacedAnotherIgnoresClicksMeantForIt() {
        var q = NotchQueue()
        XCTAssertFalse(q.accepts("p1", now: t0, armDelay: 0.5), "nothing on screen")
        q.push(pill(1), now: t0)
        q.push(pill(2), now: t0)
        XCTAssertTrue(q.accepts("p1", now: t0, armDelay: 0.5), "first on an empty notch: at once")
        XCTAssertFalse(q.accepts("p2", now: t0, armDelay: 0.5), "a waiting pill's buttons never act")
        q.dismiss(now: t0.addingTimeInterval(1))
        XCTAssertFalse(q.accepts("p1", now: t0.addingTimeInterval(1.1), armDelay: 0.5), "gone")
        XCTAssertFalse(q.accepts("p2", now: t0.addingTimeInterval(1.4), armDelay: 0.5),
                       "the rest of the click meant for p1")
        XCTAssertTrue(q.accepts("p2", now: t0.addingTimeInterval(1.5), armDelay: 0.5))
        var copied = pill(2)
        copied.codeCopied = true
        q.push(copied, now: t0.addingTimeInterval(1.5))
        XCTAssertTrue(q.accepts("p2", now: t0.addingTimeInterval(1.5), armDelay: 0.5),
                      "an update in place is the same pill")
        // The last pill closes, and new mail arrives right under the click.
        q.dismiss(now: t0.addingTimeInterval(2))
        q.push(pill(3), now: t0.addingTimeInterval(2.1))
        XCTAssertFalse(q.accepts("p3", now: t0.addingTimeInterval(2.2), armDelay: 0.5),
                       "armed from when the notch emptied")
        XCTAssertTrue(q.accepts("p3", now: t0.addingTimeInterval(2.5), armDelay: 0.5))
        XCTAssertFalse(q.accepts("p3", clickCount: 2, now: t0.addingTimeInterval(60), armDelay: 0.5),
                       "the second click of a double click never acts, however late it is handled")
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
        XCTAssertFalse(q.tick(now: t0.addingTimeInterval(50)), "stays for the undo window")
        q.push(NotchPill(id: send.id, kind: .sent, title: "Sent"), now: t0.addingTimeInterval(50))
        XCTAssertTrue(q.tick(now: t0.addingTimeInterval(50 + NotchQueue.sentFor)))
        XCTAssertEqual(q.current?.id, "p1", "the mail comes back after the send")
    }

    func testASendingPillLeavesAfterTheFallbackIfNoOutcomeComes() {
        var q = NotchQueue()
        q.push(NotchPill.sending(messageId: "<m@x>", undoId: UUID()), now: t0)
        XCTAssertFalse(q.tick(now: t0.addingTimeInterval(NotchQueue.sendingFor - 1)))
        XCTAssertTrue(q.tick(now: t0.addingTimeInterval(NotchQueue.sendingFor)))
        XCTAssertNil(q.current)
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

    // MARK: Keep on screen (DEC-301)

    func testPillDurationDefaultsToNormal() throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "NotchTests.\(UUID().uuidString)"))
        XCTAssertEqual(NotchPillDuration.current(defaults), .normal, "nothing stored")
        defaults.set("untilClosed", forKey: NotchPillDuration.storageKey)
        XCTAssertEqual(NotchPillDuration.current(defaults), .untilClosed)
        defaults.set("future", forKey: NotchPillDuration.storageKey)
        XCTAssertEqual(NotchPillDuration.current(defaults), .normal, "unknown value")
        XCTAssertEqual(NotchPillDuration.allCases.map(\.seconds), [4, 6, 12, nil])
        XCTAssertNotNil(SettingsBackup.preferences[NotchPillDuration.storageKey], "travels with the export")
    }

    /// Each timed value, also after a hold; a send keeps its own times.
    func testMailStaysForTheChosenTime() {
        for duration in [NotchPillDuration.short, .normal, .long] {
            let time = duration.seconds!
            var q = NotchQueue()
            q.apply(duration, style: .notch, now: t0)
            q.push(pill(1), now: t0)
            q.push(pill(2), now: t0)
            XCTAssertFalse(q.tick(now: t0.addingTimeInterval(time - 0.1)), "\(duration)")
            XCTAssertTrue(q.tick(now: t0.addingTimeInterval(time)), "\(duration)")
            q.hold(true, now: t0.addingTimeInterval(time))
            q.hold(false, now: t0.addingTimeInterval(100))
            XCTAssertFalse(q.tick(now: t0.addingTimeInterval(100 + time - 0.1)), "\(duration)")
            XCTAssertTrue(q.tick(now: t0.addingTimeInterval(100 + time)), "\(duration)")
            XCTAssertTrue(q.isEmpty)
        }
    }

    func testUntilClosedStaysAndTheNextWaits() {
        var q = NotchQueue()
        q.apply(.untilClosed, style: .notch, now: t0)
        q.push(pill(1), now: t0)
        q.push(pill(2), now: t0)
        let later = t0.addingTimeInterval(86_400)
        XCTAssertFalse(q.tick(now: later))
        q.hold(true, now: later)
        q.hold(false, now: later)
        XCTAssertFalse(q.tick(now: later.addingTimeInterval(86_400)), "letting go starts no timer")
        XCTAssertEqual(q.moreCount, 1)

        // A send goes in front with its own time, then the mail is back.
        let send = NotchPill.sending(messageId: "<m@x>", undoId: UUID())
        q.push(send, now: later, front: true)
        q.push(NotchPill(id: send.id, kind: .sent, title: "Sent"), now: later)
        XCTAssertTrue(q.tick(now: later.addingTimeInterval(NotchQueue.sentFor)))
        XCTAssertEqual(q.current?.id, "p1")

        q.dismiss(now: later)
        XCTAssertEqual(q.current?.id, "p2", "an action brings the next")
        XCTAssertFalse(q.tick(now: later.addingTimeInterval(86_400)))
        q.dismiss(now: later)
        XCTAssertTrue(q.isEmpty)
    }

    /// DEC-303: X and Esc take the whole queue only without a time limit.
    func testClosingTakesTheWholeQueueOnlyUntilClosed() {
        for (duration, left) in [(NotchPillDuration.untilClosed, nil), (.normal, "p2")] {
            var q = NotchQueue()
            q.apply(duration, style: .notch, now: t0)
            for n in 1...3 { q.push(pill(n), now: t0) }
            q.close(now: t0)
            XCTAssertEqual(q.current?.id, left, duration.rawValue)
        }
    }

    private func codePill(_ n: Int) -> NotchPill {
        var p = pill(n)
        p.code = "48219\(n)"
        return p
    }

    /// DEC-304: a code does not wait behind older mail, whatever the time.
    func testACodeGoesInFrontAndTheMailComesBack() {
        for duration in NotchPillDuration.allCases {
            var q = NotchQueue()
            q.apply(duration, style: .notch, now: t0)
            q.push([pill(1), pill(2)], now: t0)
            q.push([codePill(5), pill(3), codePill(4)], now: t0)
            XCTAssertEqual(q.current?.id, "p5", "the newest code")
            XCTAssertEqual(q.waiting.map(\.id), ["p4", "p1", "p2", "p3"])
            XCTAssertFalse(q.accepts("p5", now: t0, armDelay: 0.5), "not under a click meant for p1")
        }
    }

    func testACodeInAWaitingConversationMovesItToTheFront() {
        var q = NotchQueue()
        q.push([pill(1), pill(2), pill(3)], now: t0)
        q.push([codePill(3)], now: t0)
        XCTAssertEqual(q.current?.code, "482193")
        XCTAssertEqual(q.waiting.map(\.id), ["p1", "p2"])
    }

    func testACodeWaitsNextBehindAReplyOrASend() {
        var q = NotchQueue()
        q.apply(.untilClosed, style: .notch, now: t0)
        var written = pill(1)
        written.canReply = true
        q.push([written, pill(2)], now: t0)
        q.setReply("Half a reply")
        q.push([codePill(3)], now: t0)
        XCTAssertEqual(q.current?.id, "p1", "the reply is not interrupted")
        XCTAssertEqual(q.waiting.map(\.id), ["p3", "p2"])

        let send = NotchPill.sending(messageId: "<m@x>", undoId: UUID())
        q.push(send, now: t0, front: true)
        q.push([codePill(4)], now: t0)
        XCTAssertEqual(q.current?.id, send.id, "Undo stays")
        q.remove(now: t0) { $0.id == send.id }
        XCTAssertEqual(q.current?.id, "p4")

        q.close(now: t0)
        XCTAssertEqual(q.current?.id, "p1", "the unsent text outlives the queue")
        XCTAssertEqual(q.replyDraft, "Half a reply")
        XCTAssertEqual(q.moreCount, 0)
    }

    /// Pointer on the pill or focus in its empty reply field: both `hold`.
    func testACodeWaitsForThePillInUseThenComesUp() {
        var q = NotchQueue()
        q.apply(.untilClosed, style: .notch, now: t0)
        q.push([pill(1), pill(2)], now: t0)
        q.hold(true, now: t0)
        q.push([codePill(3)], now: t0)
        XCTAssertEqual(q.current?.id, "p1", "not swapped under the pointer")
        XCTAssertFalse(q.showHeldCode(now: t0))
        q.hold(false, now: t0)
        XCTAssertTrue(q.showHeldCode(now: t0))
        XCTAssertEqual(q.current?.id, "p3")
        XCTAssertEqual(q.waiting.map(\.id), ["p1", "p2"])
        q.hold(true, now: t0)
        q.hold(false, now: t0)
        XCTAssertFalse(q.showHeldCode(now: t0), "once")
    }

    func testAHeldCodeComesUpBeforeTheMailASendCovered() {
        var q = NotchQueue()
        q.push([pill(1)], now: t0)
        q.hold(true, now: t0)
        q.push([codePill(3)], now: t0)
        let send = NotchPill.sending(messageId: "<m@x>", undoId: UUID())
        q.push(send, now: t0, front: true)
        q.remove(now: t0) { $0.id == send.id }
        XCTAssertEqual(q.current?.id, "p3")
        XCTAssertEqual(q.waiting.map(\.id), ["p1"])
    }

    func testClosingKeepsACodeNotShownYet() {
        var q = NotchQueue()
        q.apply(.untilClosed, style: .notch, now: t0)
        q.push([pill(1), pill(2)], now: t0)
        q.hold(true, now: t0)
        q.push([codePill(3)], now: t0)
        q.close(now: t0)
        XCTAssertEqual(q.current?.id, "p3")
        XCTAssertEqual(q.moreCount, 0)
        q.close(now: t0)
        XCTAssertTrue(q.isEmpty)
    }

    // MARK: Arrows (DEC-306)

    func testTheArrowsMoveBothWaysAndKeepTheDraft() {
        var q = NotchQueue()
        var first = pill(1)
        first.canReply = true
        q.push([first, pill(2), pill(3)], now: t0)
        q.setReply("Half a reply")
        q.browse(forward: false, now: t0)
        XCTAssertEqual(q.current?.id, "p1", "nothing before the first")
        q.browse(forward: true, now: t0)
        XCTAssertEqual(q.positionText, "2 of 3")
        XCTAssertEqual(q.replyDraft, "", "the text stays with its mail")
        XCTAssertFalse(q.accepts("p2", now: t0, armDelay: 0.5), "a click meant for p1's buttons")
        q.browse(forward: true, now: t0)
        q.browse(forward: true, now: t0)
        XCTAssertEqual(q.current?.id, "p3", "nothing after the last")
        XCTAssertFalse(q.canGoForward)
        q.browse(forward: false, now: t0)
        q.browse(forward: false, now: t0)
        XCTAssertEqual(q.current?.id, "p1")
        XCTAssertEqual(q.replyDraft, "Half a reply")
        XCTAssertEqual(q.positionText, "1 of 3")
    }

    func testAnActionOnTheLastGoesBackToTheMailMovedPast() {
        var q = NotchQueue()
        q.apply(.untilClosed, style: .notch, now: t0)
        q.push([pill(1), pill(2)], now: t0)
        q.browse(forward: true, now: t0)
        q.dismiss(now: t0)
        XCTAssertEqual(q.current?.id, "p1")
        XCTAssertEqual(q.moreCount, 0)
    }

    func testTheMailMovedPastGoesWithTheQueue() {
        // Closed by the user, or its time over on the last one.
        for duration in [NotchPillDuration.untilClosed, .normal] {
            var q = NotchQueue()
            q.apply(duration, style: .notch, now: t0)
            q.push([pill(1), pill(2)], now: t0)
            q.browse(forward: true, now: t0)
            if duration == .untilClosed { q.close(now: t0) } else { q.tick(now: t0.addingTimeInterval(6)) }
            XCTAssertTrue(q.isEmpty, duration.rawValue)
        }
    }

    func testAReplyOnTheMailMovedPastOutlivesTheQueue() {
        for duration in [NotchPillDuration.untilClosed, .normal] {
            var q = NotchQueue()
            q.apply(duration, style: .notch, now: t0)
            var first = pill(1)
            first.canReply = true
            q.push([first, pill(2), pill(3)], now: t0)
            q.setReply("Half a reply")
            q.browse(forward: true, now: t0)
            q.browse(forward: true, now: t0)
            if duration == .untilClosed { q.close(now: t0) } else { q.tick(now: t0.addingTimeInterval(6)) }
            XCTAssertEqual(q.current?.id, "p1", duration.rawValue)
            XCTAssertEqual(q.replyDraft, "Half a reply")
            XCTAssertEqual(q.moreCount, 0, "the mail with no text went")
        }
    }

    func testTheArrowsStopBeforeASend() {
        var q = NotchQueue()
        q.push([pill(1)], now: t0)
        q.push(NotchPill.sending(messageId: "<m@x>", undoId: UUID()), now: t0, front: true)
        var sample = pill(9)
        sample.isSample = true
        q.push(sample, now: t0)
        XCTAssertFalse(q.canGoForward)
    }

    func testTheMailMovedPastFollowsWithdrawalsCodesAndNewMessages() {
        var q = NotchQueue()
        q.push([codePill(1), pill(2), pill(3)], now: t0)
        q.browse(forward: true, now: t0)
        q.browse(forward: true, now: t0)
        let late = t0.addingTimeInterval(MenuBarContent.codeWindow)
        XCTAssertTrue(q.hasStaleCode(now: late))
        q.expireCodes(now: late)
        XCTAssertFalse(q.hasStaleCode(now: late))

        q.push([pill(2)], now: t0)
        XCTAssertEqual(q.passed.map(\.id), ["p1"], "a new message is new again")
        XCTAssertEqual(q.waiting.map(\.id), ["p2"])
        q.remove(now: t0) { $0.id == "p1" }
        XCTAssertEqual(q.positionText, "1 of 2")
        q.browse(forward: true, now: t0)
        XCTAssertTrue(q.apply(.normal, style: .system, now: t0))
        XCTAssertTrue(q.isEmpty)
    }

    func testTheSampleClosesAlone() {
        var q = NotchQueue()
        q.apply(.untilClosed, style: .notch, now: t0)
        q.push(pill(1), now: t0)
        q.push(pill(2), now: t0)
        var sample = pill(9)
        sample.isSample = true
        q.push(sample, now: t0)
        q.close(now: t0)
        XCTAssertEqual(q.current?.id, "p1", "the real mail stays behind the sample")
        XCTAssertEqual(q.moreCount, 1)
    }

    func testASettingChangeReachesThePillAlreadyUp() {
        var q = NotchQueue()
        q.apply(.untilClosed, style: .notch, now: t0)
        q.push(pill(1), now: t0)
        XCTAssertTrue(q.holdsMailUntilClosed)
        XCTAssertFalse(q.apply(.untilClosed, style: .notch, now: t0), "nothing changed")
        XCTAssertTrue(q.apply(.normal, style: .notch, now: t0.addingTimeInterval(60)))
        XCTAssertFalse(q.holdsMailUntilClosed)
        XCTAssertFalse(q.tick(now: t0.addingTimeInterval(65.9)))
        XCTAssertTrue(q.tick(now: t0.addingTimeInterval(66)), "6 s from the change")
        XCTAssertTrue(q.isEmpty)
    }

    func testWithoutTheNotchStyleTheMailPillsGo() {
        var q = NotchQueue()
        q.apply(.untilClosed, style: .notch, now: t0)
        q.push(pill(1), now: t0)
        q.push(pill(2), now: t0)
        q.push(NotchPill.sending(messageId: "<m@x>", undoId: UUID()), now: t0, front: true)
        XCTAssertTrue(q.apply(.untilClosed, style: .system, now: t0))
        XCTAssertEqual(q.current?.id, "send:<m@x>", "the send keeps its Undo")
        XCTAssertEqual(q.moreCount, 0)
        XCTAssertFalse(q.apply(.untilClosed, style: .system, now: t0), "no mail pill left")
    }

    func testAMailPillHidesWhilePresentingAndGetsItsTimeAgain() {
        var q = NotchQueue()
        q.push(pill(1), now: t0)
        q.setPresenting(true, now: t0)
        XCTAssertTrue(q.quiet)
        q.apply(.short, style: .notch, now: t0)
        XCTAssertFalse(q.tick(now: t0.addingTimeInterval(60)), "not expired unseen")
        XCTAssertTrue(q.quiet, "a new time does not bring it back")
        q.setPresenting(false, now: t0.addingTimeInterval(60))
        XCTAssertFalse(q.tick(now: t0.addingTimeInterval(63.9)))
        XCTAssertTrue(q.tick(now: t0.addingTimeInterval(64)))
    }

    func testTheSampleAndSendsAreNeverHidden() {
        var q = NotchQueue()
        q.apply(.untilClosed, style: .notch, now: t0)
        q.push(pill(1), now: t0)
        var sample = pill(9)
        sample.isSample = true
        q.push(sample, now: t0)
        XCTAssertEqual(q.current?.id, "p9", "shown at once, over a pill that waits")
        q.setPresenting(true, now: t0)
        XCTAssertFalse(q.quiet)
        q.dismiss(now: t0)
        q.setPresenting(true, now: t0)
        XCTAssertTrue(q.quiet, "the mail behind it")
        q.push(NotchPill.sending(messageId: "<m@x>", undoId: UUID()), now: t0, front: true)
        q.setPresenting(true, now: t0)
        XCTAssertFalse(q.quiet)
    }

    func testALaterMessageNeverTakesAReplyBeingWritten() {
        var q = NotchQueue()
        var alice = pill(1)
        alice.canReply = true
        alice.messageId = "a:alice"
        var bob = alice
        bob.messageId = "a:bob"
        q.push(alice, now: t0)
        q.setReply("For Alice")
        q.push(bob, now: t0)
        XCTAssertEqual(q.current?.messageId, "a:alice")
        XCTAssertEqual(q.replyDraft, "For Alice")
        XCTAssertEqual(q.moreCount, 1)
        q.dismiss(now: t0.addingTimeInterval(5))
        XCTAssertEqual(q.current?.messageId, "a:bob")
        XCTAssertEqual(q.replyDraft, "")
        XCTAssertFalse(q.accepts("p1", now: t0.addingTimeInterval(5.1), armDelay: 0.5), "armed again")
        q.push(alice, now: t0)
        XCTAssertEqual(q.current?.messageId, "a:alice", "without a draft it replaces in place")
    }

    private func replyPill(_ n: Int) -> NotchPill {
        var p = pill(n)
        p.canReply = true
        return p
    }

    func testWithdrawingMailNeverTakesAReplyBeingWritten() {
        var q = NotchQueue()
        q.push(replyPill(1), now: t0)
        q.push(pill(2), now: t0)
        q.setReply("Half a reply")
        q.removeMail(now: t0) { _ in true }
        XCTAssertEqual(q.current?.id, "p1")
        XCTAssertEqual(q.replyDraft, "Half a reply")
        XCTAssertEqual(q.moreCount, 0, "the others go")
        // Also behind a send.
        q.push(NotchPill.sending(messageId: "<m@x>", undoId: UUID()), now: t0, front: true)
        q.removeMail(now: t0) { _ in true }
        XCTAssertEqual(q.moreCount, 1)
        q.dismiss(now: t0)
        q.setReply("")
        q.removeMail(now: t0) { _ in true }
        XCTAssertTrue(q.isEmpty, "nothing being written")
    }

    func testADraftStillHoldsAPillShownAgain() {
        var q = NotchQueue()
        q.push(replyPill(1), now: t0)
        q.setReply("Half a reply")
        q.hold(true, now: t0)
        q.holdOnShow(hovering: false, now: t0.addingTimeInterval(1))
        XCTAssertFalse(q.tick(now: t0.addingTimeInterval(60)))
        XCTAssertEqual(q.replyDraft, "Half a reply")
    }

    func testADraftComesBackAfterAPillInFront() {
        var sample = pill(9)
        sample.isSample = true
        for front in [sample, NotchPill.sending(messageId: "<m@x>", undoId: UUID())] {
            var q = NotchQueue()
            q.push(replyPill(1), now: t0)
            q.setReply("Half a reply")
            q.push(front, now: t0, front: true)
            XCTAssertEqual(q.replyDraft, "", "not on \(front.id)")
            // A later message of the conversation waits after the drafted one.
            var later = replyPill(1)
            later.messageId = "a:later"
            q.push(later, now: t0)
            q.dismiss(now: t0)
            XCTAssertNil(q.current?.messageId, "\(front.id)")
            XCTAssertEqual(q.replyDraft, "Half a reply", "\(front.id)")
            q.dismiss(now: t0)
            XCTAssertEqual(q.current?.messageId, "a:later")
            XCTAssertEqual(q.replyDraft, "")
        }
    }

    func testACodeLeavesThePillAfterItsWindow() {
        var q = NotchQueue()
        q.apply(.untilClosed, style: .notch, now: t0)
        var mail = pill(1)
        mail.code = "482193"
        mail.detail = "Your code is 482193"
        q.push(mail, now: t0)
        q.push(pill(2), now: t0)
        XCTAssertFalse(q.hasStaleCode(now: t0.addingTimeInterval(MenuBarContent.codeWindow - 1)))
        let end = t0.addingTimeInterval(MenuBarContent.codeWindow)
        XCTAssertTrue(q.hasStaleCode(now: end))
        q.expireCodes(now: end)
        XCTAssertEqual(q.current?.id, "p1", "the pill stays")
        XCTAssertNil(q.current?.code)
        XCTAssertEqual(q.current?.detail, "Your code is ••••")
        XCTAssertFalse(q.hasStaleCode(now: end))
    }

    // MARK: Privacy text

    private let item = NotificationContent.MailItem(
        accountId: "you@example.com", threadId: "you@example.com:t1",
        sender: "Ada Lovelace", subject: "Quarterly numbers", code: nil)

    /// DEC-228: the account by its label, never the raw address, and the
    /// account's avatar rather than the sender's.
    func testGenericAccountsShowNewMailAndTheAccountOnly() {
        let p = NotchPill.mail(item, preview: "the merger closes Friday", detailed: false,
                               accountTitle: "Personal", salt: salt)
        XCTAssertEqual(p.title, "New mail")
        XCTAssertEqual(p.detail, "")
        XCTAssertEqual(p.accountTitle, "Personal")
        XCTAssertFalse(p.canReply)
        XCTAssertFalse(p.showsSender)
        XCTAssertEqual(p.accessibilityLabel, "New mail, Personal")
        for secret in ["Ada", "Quarterly", "merger", "you@example.com"] {
            XCTAssertFalse(p.accessibilityLabel.contains(secret), secret)
        }
        XCTAssertEqual(p.id, NotificationContent.threadIdentifiers(
            accountId: item.accountId, threadId: item.threadId, salt: salt)[0],
            "same identifier as the notification, so the actions and withdrawals match")
    }

    func testDetailedAccountsShowSenderSubjectPreviewAndTheAccount() {
        let p = NotchPill.mail(item, preview: "the merger closes Friday", detailed: true,
                               accountTitle: "Personal", salt: salt)
        XCTAssertEqual(p.title, "Ada Lovelace")
        XCTAssertEqual(p.detail, "Quarterly numbers\nthe merger closes Friday")
        XCTAssertEqual(p.accountTitle, "Personal")
        XCTAssertTrue(p.canReply)
        XCTAssertTrue(p.showsSender)
        XCTAssertEqual(p.accessibilityLabel,
                       "Ada Lovelace, Personal, Quarterly numbers, the merger closes Friday")
    }

    func testTheCodeShowsForEveryAccount() {
        var coded = item
        coded.code = "482193"
        let p = NotchPill.mail(coded, preview: "", detailed: false, accountTitle: "Personal", salt: salt)
        XCTAssertEqual(p.code, "482193")
        XCTAssertTrue(p.accessibilityLabel.contains("4 8 2 1 9 3"), "read digit by digit")
    }

    /// "Send test notification": invented text under the account's own
    /// privacy setting, and an id that matches no notification or thread.
    func testTheSampleFollowsTheAccountsPrivacyAndNamesNoMail() {
        let generic = NotchPill.sample(accountId: "you@example.com", accountTitle: "Personal",
                                       detailed: false)
        XCTAssertEqual(generic.title, "New mail")
        XCTAssertEqual(generic.detail, "")
        XCTAssertFalse(generic.canReply)
        let detailed = NotchPill.sample(accountId: "you@example.com", accountTitle: "Personal",
                                        detailed: true)
        XCTAssertEqual(detailed.title, NotchPill.sampleItem.sender)
        XCTAssertTrue(detailed.detail.hasPrefix(NotchPill.sampleItem.subject))
        for pill in [generic, detailed] {
            XCTAssertTrue(pill.isSample)
            XCTAssertEqual(pill.id, "sample")
            XCTAssertEqual(pill.threadId, "")
            XCTAssertEqual(pill.accountTitle, "Personal")
            XCTAssertNil(NotificationActions.target(of: pill.id, accounts: ["you@example.com"],
                                                    threadIds: { _ in ["you@example.com:t1"] },
                                                    salt: salt))
        }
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

    func testASlideshowStaysOneWhenAnotherAppTakesTheFocus() {
        let display = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let show = NotchQuiet.Window(pid: 7, layer: 8, bounds: display)
        let overlay = NotchQuiet.Window(pid: 9, layer: 8, bounds: display)
        func pid(_ windows: [NotchQuiet.Window], front: pid_t, last: pid_t?) -> pid_t? {
            NotchQuiet.slideshow(displays: [display], windows: windows, frontmostPid: front, last: last)
        }
        XCTAssertEqual(pid([show], front: 7, last: nil), 7)
        XCTAssertEqual(pid([show], front: 3, last: 7), 7)
        XCTAssertNil(pid([overlay], front: 3, last: 7), "the slideshow ended; an overlay is not one")
        XCTAssertTrue(NotchQuiet.presenting(mirrored: false, displays: [display], windows: [show],
                                            frontmostPid: 3, last: 7, shieldLayer: 2000))
    }

    // MARK: Undo-send pill

    func testSendPillOnlyWhenDreaMailIsNotActive() {
        XCTAssertTrue(NotchSend.showsPill(style: .notch, hasDisplay: true, appActive: false))
        XCTAssertFalse(NotchSend.showsPill(style: .notch, hasDisplay: true, appActive: true),
                       "in front, only the window's toast")
        XCTAssertFalse(NotchSend.showsPill(style: .system, hasDisplay: true, appActive: false))
        XCTAssertFalse(NotchSend.showsPill(style: .notch, hasDisplay: false, appActive: false))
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

    // MARK: Quiet while presenting (DEC-236)

    func testPresentingSendsNewMailToMacOS() {
        let display = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        func presenting(_ windows: [NotchQuiet.Window], mirrored: Bool = false,
                        front: pid_t? = 42) -> Bool {
            NotchQuiet.presenting(mirrored: mirrored, displays: [display], windows: windows,
                                  frontmostPid: front, shieldLayer: 1_000_000)
        }
        let slideshow = NotchQuiet.Window(pid: 42, layer: 101, bounds: display)
        XCTAssertFalse(presenting([]))
        XCTAssertTrue(presenting([], mirrored: true), "mirrored display")
        XCTAssertTrue(presenting([slideshow]), "frontmost app covers the display above normal")
        XCTAssertFalse(presenting([NotchQuiet.Window(pid: 42, layer: 0, bounds: display)]),
                       "a full-screen Space is not presenting")
        XCTAssertFalse(presenting([NotchQuiet.Window(pid: 7, layer: 20, bounds: display)]),
                       "the Dock's full-display window is not the frontmost app's")
        XCTAssertFalse(presenting([slideshow], front: nil), "DreaMail itself in front")
        var small = slideshow
        small.bounds = CGRect(x: 0, y: 0, width: 800, height: 600)
        XCTAssertFalse(presenting([small]), "a floating window that leaves part of the display")
        XCTAssertTrue(presenting([NotchQuiet.Window(pid: 7, layer: 1_000_000, bounds: display)]),
                      "a captured display's shield, whoever owns it")
    }

    /// A missed "mouse exited" or focus change must not hold a pill for good.
    func testRealHoldDropsStaleHoverAndTyping() {
        let frames = [1: CGRect(x: 0, y: 0, width: 100, height: 50), 2: CGRect(x: 500, y: 0, width: 100, height: 50)]
        let inside = CGPoint(x: 10, y: 10)
        let away = CGPoint(x: 300, y: 300)
        var held = NotchQueue.realHold(hovered: [1, 2], typing: false, pointer: away, panelFrames: frames, hasKeyPanel: false)
        XCTAssertTrue(held.hovered.isEmpty, "stale hover with the pointer elsewhere")
        held = NotchQueue.realHold(hovered: [1, 2], typing: false, pointer: inside, panelFrames: frames, hasKeyPanel: false)
        XCTAssertEqual(held.hovered, [1], "only the display under the pointer")
        held = NotchQueue.realHold(hovered: [1], typing: false, pointer: CGPoint(x: 10, y: 50), panelFrames: frames,
                                   hasKeyPanel: false)
        XCTAssertEqual(held.hovered, [1], "pointer on the top edge (y == maxY) still counts")
        held = NotchQueue.realHold(hovered: [3], typing: false, pointer: inside, panelFrames: frames, hasKeyPanel: false)
        XCTAssertTrue(held.hovered.isEmpty, "a hidden panel has no frame")
        held = NotchQueue.realHold(hovered: [], typing: true, pointer: away, panelFrames: frames, hasKeyPanel: false)
        XCTAssertFalse(held.typing, "typing with no key panel")
        held = NotchQueue.realHold(hovered: [], typing: true, pointer: away, panelFrames: frames, hasKeyPanel: true)
        XCTAssertTrue(held.typing, "typing in the key panel")
    }

    /// Hiding the panels (display asleep or gone) clears the hover: only a
    /// draft may still hold the pill then.
    func testWithoutPointerOrFocusOnlyADraftHolds() {
        var q = NotchQueue()
        var mail = pill(1)
        mail.canReply = true
        q.push(mail, now: t0)
        q.hold(true, now: t0)
        XCTAssertFalse(q.shouldHold(hovering: false, typing: false))
        q.setReply("Draft")
        XCTAssertTrue(q.shouldHold(hovering: false, typing: false))
    }
}

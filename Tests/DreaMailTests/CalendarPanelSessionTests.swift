import XCTest

/// What the Calendar panel keeps when another layout rebuilds it.
@MainActor
final class CalendarPanelSessionTests: XCTestCase {
    private func editing(_ title: String, _ layout: CalendarPanelSession.EditorLayout = .panel)
        -> CalendarPanelSession.Editing {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        var editing = CalendarPanelSession.Editing(
            draft: CalendarEventDraft(accountId: "a@example.com", calendarId: "a@example.com", start: start,
                                      end: start.addingTimeInterval(3_600), timeZone: "UTC"),
            original: nil, layout: layout)
        editing.draft.title = title
        return editing
    }

    func testARebuiltPanelKeepsItsEditor() {
        let session = CalendarPanelSession()
        session.inline = editing("Plan")
        session.inline?.guestInput = "kim@exam"
        let id = session.inline?.id
        session.resume()
        XCTAssertEqual(session.inline?.id, id)
        XCTAssertEqual(session.inline?.draft.title, "Plan")
        XCTAssertEqual(session.inline?.guestInput, "kim@exam")
        XCTAssertTrue(session.editorHasChanges, "closing still asks")
    }

    func testTheLargeEditorComesBackInThePanel() {
        let session = CalendarPanelSession()
        session.reopen(editing("Plan", .sheet))
        XCTAssertNotNil(session.sheet)
        session.resume()
        XCTAssertNil(session.sheet)
        XCTAssertEqual(session.inline?.draft.title, "Plan")
        XCTAssertEqual(session.inline?.layout, .panel)
    }

    func testAQuestionAfterSaveGoesBackToTheEditor() {
        let item = editing("Plan", .sheet)
        let write = CalendarPanelSession.PendingWrite(kind: .create(item.draft), editing: item)
        let prompt = CalendarPanelSession(), scope = CalendarPanelSession()
        prompt.pendingWrite = write
        prompt.promptShown = true
        scope.scopeQuestion = write
        scope.scopeShown = true
        for session in [prompt, scope] {
            session.resume()
            XCTAssertEqual(session.inline?.draft.title, "Plan")
            XCTAssertNil(session.pendingWrite, "nothing is written")
            XCTAssertNil(session.scopeQuestion)
            XCTAssertFalse(session.promptShown || session.scopeShown)
        }
    }

    func testAPanelWithNothingOpenStaysOnTheDay() {
        let session = CalendarPanelSession()
        session.resume()
        XCTAssertNil(session.inline)
        XCTAssertFalse(session.editorHasChanges)
    }

    func testARemovedAccountsEventIsGone() {
        let item = editing("Plan")
        let write = CalendarPanelSession.PendingWrite(kind: .create(item.draft), editing: item)
        func filled() -> CalendarPanelSession {
            let session = CalendarPanelSession()
            session.inline = item
            session.sheet = item
            session.pendingWrite = write
            session.promptShown = true
            session.scopeQuestion = write
            session.scopeShown = true
            session.remoteDay = (.init(day: item.draft.start, scope: nil, accounts: ["a@example.com"]), [])
            session.writeMessage = "“Plan” was not deleted."
            session.calendars = ["a@example.com", "b@example.com"].map {
                CalendarPanelCalendarRecord(accountId: $0, calendarId: $0, name: $0, colorHex: "#039be5",
                                            textHex: nil, accessRole: "owner", timeZone: nil, isPrimary: true,
                                            googleSelected: true, userShown: nil, position: 0, refreshedAt: nil)
            }
            return session
        }
        let kept = filled(), gone = filled()
        kept.forget(accountId: "b@example.com")
        XCTAssertNotNil(kept.inline)
        XCTAssertNotNil(kept.sheet)
        XCTAssertNotNil(kept.pendingWrite)
        XCTAssertNotNil(kept.scopeQuestion)
        XCTAssertTrue(kept.promptShown && kept.scopeShown)
        gone.forget(accountId: "a@example.com")
        XCTAssertNil(gone.inline)
        XCTAssertNil(gone.sheet)
        XCTAssertNil(gone.pendingWrite)
        XCTAssertNil(gone.scopeQuestion)
        XCTAssertNil(gone.remoteDay)
        XCTAssertNil(gone.writeMessage)
        XCTAssertEqual(gone.calendars.map(\.accountId), ["b@example.com"])
        XCTAssertFalse(gone.promptShown || gone.scopeShown)
    }

    /// A write that did not go opens its editor again, never after its
    /// account was removed.
    func testALateFailureKeepsTheEventUnlessItsAccountIsGone() {
        let item = editing("Plan")
        let write = CalendarPanelSession.PendingWrite(kind: .create(item.draft), editing: item)
        func finished(_ result: CalendarPanelWriteResult, isCurrent: Bool = true) -> CalendarPanelSession {
            let session = CalendarPanelSession()
            session.writing = true
            session.finish(write, result, isCurrent: isCurrent)
            XCTAssertFalse(session.writing)
            return session
        }
        let unconfirmed = CalendarPanelWriteResult.refused(CalendarIntegration.unconfirmedMessage)
        let kept = finished(unconfirmed)
        XCTAssertEqual(kept.inline?.draft.title, "Plan")
        XCTAssertEqual(kept.writeMessage, CalendarIntegration.unconfirmedMessage)
        let gone = finished(unconfirmed, isCurrent: false)
        XCTAssertNil(gone.inline)
        XCTAssertNil(gone.writeMessage)
        XCTAssertNil(finished(.refused(CalendarIntegration.goneMessage)).inline, "a stale copy")
        XCTAssertNil(finished(CalendarPanelWriteResult(saved: true, message: nil)).inline)
    }

    /// A new event starts in its title; a rebuilt panel takes the keyboard
    /// only if the editor still had it.
    func testTheCursorGoesBackOnlyWhereItWas() {
        let session = CalendarPanelSession()
        session.inline = editing("Plan")
        XCTAssertEqual(session.inline?.focus, .title)
        for field in [CalendarPanelSession.EditorField.location, nil] {
            session.inline?.focus = field
            session.resume()
            XCTAssertEqual(session.inline?.focus, field)
        }
    }

    func testAGuestStillBeingTypedIsAChange() {
        let session = CalendarPanelSession()
        session.inline = editing("")
        XCTAssertFalse(session.editorHasChanges)
        session.inline?.guestInput = "kim@example.com"
        XCTAssertTrue(session.editorHasChanges)
    }
}

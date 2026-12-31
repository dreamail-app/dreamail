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
        XCTAssertFalse(gone.promptShown || gone.scopeShown)
    }

    /// A new event starts in its title; a rebuilt panel takes the keyboard
    /// only if the title still had it.
    func testTheTitleKeepsTheCursorOnlyIfItHadIt() {
        let session = CalendarPanelSession()
        session.inline = editing("Plan")
        XCTAssertEqual(session.inline?.titleFocused, true)
        session.inline?.titleFocused = false
        session.resume()
        XCTAssertEqual(session.inline?.titleFocused, false)
    }

    func testAGuestStillBeingTypedIsAChange() {
        let session = CalendarPanelSession()
        session.inline = editing("")
        XCTAssertFalse(session.editorHasChanges)
        session.inline?.guestInput = "kim@example.com"
        XCTAssertTrue(session.editorHasChanges)
    }
}

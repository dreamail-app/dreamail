import XCTest

/// What each account context has open (`AccountContextPanels`, DEC-288):
/// open, switch, switch back, close, and "All accounts" as a context of its
/// own. Each switch is done in the app's order (`MailStore.switchContextPanels`):
/// park what is left, show what the other context had, then remove it.
final class AccountContextPanelsTests: XCTestCase {
    /// Compose and Contacts stand-ins: a draft's text, the panel's search.
    private typealias Panels = AccountContextPanels<String, String>

    private func open(_ compose: String? = nil, contacts: String? = nil,
                      chat: Panels.ChatCard? = nil) -> Panels.Open {
        Panels.Open(compose: compose, contacts: contacts, chat: chat)
    }

    /// The app's switch: what `to` shows afterwards.
    private func switchContext(_ panels: inout Panels, from: String?,
                               leaving: Panels.Open, to: String?) -> Panels.Open {
        guard Panels.scope(from) != Panels.scope(to) else { return leaving }
        panels.park(leaving, in: from)
        let back = panels.parked[Panels.scope(to)] ?? Panels.Open()
        // Between the two steps every compose is still somewhere.
        if let compose = leaving.compose { XCTAssertTrue(panels.composes.contains(compose)) }
        panels.remove(Panels.scope(to))
        return back
    }

    func testSwitchingAwayHidesAndSwitchingBackShowsAsItWas() {
        var panels = Panels()
        let card = Panels.ChatCard(openedId: "a|spaces/1", minimized: true)
        let other = switchContext(&panels, from: "a", leaving: open("draft A", chat: card), to: "b")
        XCTAssertTrue(other.isEmpty, "b never opened anything")
        XCTAssertEqual(panels.composes, ["draft A"], "A's compose stays alive, parked")

        let back = switchContext(&panels, from: "b", leaving: other, to: "a")
        XCTAssertEqual(back.compose, "draft A")
        XCTAssertEqual(back.chat, card)
        XCTAssertTrue(panels.composes.isEmpty, "on screen again, no longer parked")
    }

    func testEachContextSeesOnlyWhatWasOpenedThere() {
        var panels = Panels()
        _ = switchContext(&panels, from: "a", leaving: open("draft A", contacts: "sam"), to: "b")
        var shown = open(contacts: "")                        // Contacts opened in b
        shown = switchContext(&panels, from: "b", leaving: shown, to: "c")
        XCTAssertTrue(shown.isEmpty)
        shown = switchContext(&panels, from: "c", leaving: shown, to: "b")
        XCTAssertNil(shown.compose, "A's compose is not b's")
        XCTAssertEqual(shown.contacts, "", "b's own panel, not A's search")
        shown = switchContext(&panels, from: "b", leaving: shown, to: "a")
        XCTAssertEqual(shown.contacts, "sam", "A's search comes back with A")
    }

    func testAllAccountsIsAContextOfItsOwn() {
        var panels = Panels()
        // A compose opened in All accounts, whatever its From, stays there.
        let a = switchContext(&panels, from: nil, leaving: open("from a"), to: "a")
        XCTAssertNil(a.compose)
        let all = switchContext(&panels, from: "a", leaving: a, to: nil)
        XCTAssertEqual(all.compose, "from a")
    }

    func testClosingAParkedComposeLeavesTheRestOfItsContext() {
        var panels = Panels()
        _ = switchContext(&panels, from: "a", leaving: open("draft", contacts: ""), to: "b")
        XCTAssertEqual(panels.context(ofCompose: { $0 == "draft" }), .account("a"))
        XCTAssertTrue(panels.updateCompose(where: { $0 == "draft" }) { _ in nil })
        XCTAssertTrue(panels.composes.isEmpty)
        XCTAssertNil(panels.context(ofCompose: { $0 == "draft" }))
        let back = switchContext(&panels, from: "b", leaving: open(), to: "a")
        XCTAssertNotNil(back.contacts, "the panel opened there is still there")
        XCTAssertFalse(panels.updateCompose(where: { $0 == "draft" }) { $0 }, "nothing left to update")
    }

    func testUpdatingAParkedCompose() {
        var panels = Panels()
        _ = switchContext(&panels, from: nil, leaving: open("v1"), to: "b")
        panels.updateCompose(where: { $0 == "v1" }) { _ in "v2" }
        XCTAssertEqual(panels.composes, ["v2"])
    }

    func testUpdatingTheParkedContactsPanels() {
        var panels = Panels()
        panels.park(open("draft", contacts: "form"), in: "a")
        panels.park(open("other"), in: "b")
        panels.updateContacts { $0 += " closed" }
        XCTAssertEqual(panels.parked[.account("a")]?.contacts, "form closed")
        XCTAssertEqual(panels.composes.sorted(), ["draft", "other"])
        XCTAssertNil(panels.parked[.account("b")]?.contacts)
    }

    func testARemovedContextHandsBackWhatItHad() {
        var panels = Panels()
        _ = switchContext(&panels, from: "a", leaving: open("draft"), to: "b")
        XCTAssertEqual(panels.remove(.account("a"))?.compose, "draft")
        XCTAssertNil(panels.remove(.account("a")))
        XCTAssertTrue(panels.composes.isEmpty)
        // A compose that must stay alive can be parked again where it was.
        panels.park(open("kept"), at: .all)
        XCTAssertEqual(panels.context(ofCompose: { $0 == "kept" }), .all)
    }

    func testAnEmptyContextKeepsNoEntry() {
        var panels = Panels()
        panels.park(open("B"), in: "b")
        panels.park(open(), in: "b")
        XCTAssertTrue(panels.parked.isEmpty)
    }
}

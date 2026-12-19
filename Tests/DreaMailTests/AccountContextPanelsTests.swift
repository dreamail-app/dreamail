import XCTest

/// What each account context has open (`AccountContextPanels`, DEC-288):
/// open, switch, switch back, close, and "All accounts" as a context of its own.
final class AccountContextPanelsTests: XCTestCase {
    private typealias Panels = AccountContextPanels<String>

    private func open(_ compose: String? = nil, contacts: Bool = false,
                      chat: Panels.ChatCard? = nil) -> Panels.Open {
        Panels.Open(compose: compose, contacts: contacts, chat: chat)
    }

    func testSwitchingAwayHidesAndSwitchingBackShowsAsItWas() {
        var panels = Panels()
        let card = Panels.ChatCard(openedId: "a|spaces/1", minimized: true)
        let other = panels.switchContext(from: "a", leaving: open("draft A", chat: card), to: "b")
        XCTAssertTrue(other.isEmpty, "b never opened anything")
        XCTAssertEqual(panels.composes, ["draft A"], "A's compose stays alive, parked")

        let back = panels.switchContext(from: "b", leaving: other, to: "a")
        XCTAssertEqual(back.compose, "draft A")
        XCTAssertEqual(back.chat, card)
        XCTAssertTrue(panels.composes.isEmpty, "on screen again, no longer parked")
    }

    func testEachContextSeesOnlyWhatWasOpenedThere() {
        var panels = Panels()
        _ = panels.switchContext(from: "a", leaving: open("draft A"), to: "b")
        var shown = open(contacts: true)                   // Contacts opened in b
        shown = panels.switchContext(from: "b", leaving: shown, to: "c")
        XCTAssertTrue(shown.isEmpty)
        shown = panels.switchContext(from: "c", leaving: shown, to: "b")
        XCTAssertNil(shown.compose, "A's compose is not b's")
        XCTAssertTrue(shown.contacts)
        XCTAssertEqual(panels.composes, ["draft A"])
    }

    func testAllAccountsIsAContextOfItsOwn() {
        var panels = Panels()
        // A compose opened in All accounts, whatever its From, stays there.
        let a = panels.switchContext(from: nil, leaving: open("from a"), to: "a")
        XCTAssertNil(a.compose)
        let all = panels.switchContext(from: "a", leaving: a, to: nil)
        XCTAssertEqual(all.compose, "from a")
    }

    func testTheSameContextKeepsWhatItShows() {
        var panels = Panels()
        let shown = panels.switchContext(from: "a", leaving: open("draft"), to: "a")
        XCTAssertEqual(shown.compose, "draft")
        XCTAssertTrue(panels.composes.isEmpty)
    }

    func testClosingAParkedComposeLeavesTheRestOfItsContext() {
        var panels = Panels()
        _ = panels.switchContext(from: "a", leaving: open("draft", contacts: true), to: "b")
        XCTAssertEqual(panels.context(ofCompose: { $0 == "draft" }), .account("a"))
        XCTAssertTrue(panels.updateCompose(where: { $0 == "draft" }) { _ in nil })
        XCTAssertTrue(panels.composes.isEmpty)
        XCTAssertNil(panels.context(ofCompose: { $0 == "draft" }))
        let back = panels.switchContext(from: "b", leaving: open(), to: "a")
        XCTAssertTrue(back.contacts, "the panel opened there is still there")
        XCTAssertFalse(panels.updateCompose(where: { $0 == "draft" }) { $0 }, "nothing left to update")
    }

    func testUpdatingAParkedCompose() {
        var panels = Panels()
        _ = panels.switchContext(from: nil, leaving: open("v1"), to: "b")
        panels.updateCompose(where: { $0 == "v1" }) { _ in "v2" }
        XCTAssertEqual(panels.composes, ["v2"])
    }

    func testARemovedContextHandsBackWhatItHad() {
        var panels = Panels()
        _ = panels.switchContext(from: "a", leaving: open("draft"), to: "b")
        XCTAssertEqual(panels.remove(.account("a"))?.compose, "draft")
        XCTAssertNil(panels.remove(.account("a")))
        XCTAssertTrue(panels.composes.isEmpty)
    }

    /// The app parks before it takes the other context out, so a card is
    /// never missing from what is mounted in between.
    func testParkingAloneKeepsTheOtherContextParked() {
        var panels = Panels()
        _ = panels.switchContext(from: "a", leaving: open("A"), to: "b")
        panels.park(open("B"), in: "b")
        XCTAssertEqual(panels.composes, ["A", "B"])
        XCTAssertEqual(panels.remove(.account("a"))?.compose, "A")
        panels.park(open(), in: "b")
        XCTAssertTrue(panels.parked.isEmpty, "an empty context keeps no entry")
    }

    func testParkedComposesComeInAStableOrder() {
        var panels = Panels()
        _ = panels.switchContext(from: "b", leaving: open("b"), to: nil)
        _ = panels.switchContext(from: nil, leaving: open("all"), to: "a")
        _ = panels.switchContext(from: "a", leaving: open("a"), to: "c")
        XCTAssertEqual(panels.composes, ["all", "a", "b"])
    }
}

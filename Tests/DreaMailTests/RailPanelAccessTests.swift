import XCTest

final class RailPanelAccessTests: XCTestCase {
    private let contacts: [String: ContactsAccountStatus] = ["a": .connected, "b": .notConnected, "c": .needsConsent]
    private let chat: [String: ChatAccountStatus] = [
        "a": .connected, "b": .notConnected, "c": .needsUpgrade, "d": .unavailable("x"), "e": .notOffered,
        "f": .off, "g": .needsConsent]

    private func contactsShown(_ ids: [String], demo: Bool = false) -> Bool {
        RailPanelAccess.contactsShown(ids, demo: demo) { contacts[$0] ?? .notConnected }
    }

    private func chatShown(_ ids: [String], enabled: Bool = true, demo: Bool = false) -> Bool {
        RailPanelAccess.chatShown(ids, enabled: enabled, demo: demo) { chat[$0] ?? .notConnected }
    }

    func testContactsSingleAccount() {
        XCTAssertTrue(contactsShown(["a"]))
        XCTAssertFalse(contactsShown(["b"]))
        XCTAssertTrue(contactsShown(["c"]), "a grant that needs renewal still shows the button")
    }

    func testContactsAllAccounts() {
        XCTAssertFalse(contactsShown([]))
        XCTAssertFalse(contactsShown(["b", "b"]))
        XCTAssertTrue(contactsShown(["b", "a"]))
        XCTAssertEqual(RailPanelAccess.contactsAccounts(["a", "b", "c"], demo: false) { contacts[$0] ?? .notConnected },
                       ["a", "c"], "the panel lists only the connected accounts")
        XCTAssertEqual(RailPanelAccess.contactsAccounts(["b"], demo: true) { contacts[$0] ?? .notConnected }, ["b"])
        XCTAssertTrue(contactsShown(["b"], demo: true))
    }

    func testChatSingleAccount() {
        XCTAssertTrue(chatShown(["a"]))
        for id in ["c", "d", "g"] { XCTAssertTrue(chatShown([id]), id) }
        for id in ["b", "e", "f"] { XCTAssertFalse(chatShown([id]), id) }
    }

    func testChatAllAccounts() {
        XCTAssertFalse(chatShown([]))
        XCTAssertFalse(chatShown(["b", "e"]))
        XCTAssertTrue(chatShown(["b", "a", "e"]))
        XCTAssertEqual(RailPanelAccess.chatAccounts(["a", "b", "c", "e"], demo: false) { chat[$0] ?? .notConnected },
                       ["a", "c"])
    }

    func testChatNeedsTheSwitchAndTheDemoShowsIt() {
        XCTAssertFalse(chatShown(["a"], enabled: false))
        XCTAssertTrue(chatShown(["b"], demo: true))
        XCTAssertFalse(chatShown(["b"], enabled: false, demo: true))
        XCTAssertFalse(chatShown([], demo: true) , "no account, nothing to show")
    }
}

@MainActor
final class RailPanelCloseTests: XCTestCase {
    func testAHiddenButtonClosesItsPanelAndKeepsTheOther() {
        let contacts = ContactsPanelShell(), chat = ChatShell(demo: true)
        contacts.panelShown = true
        chat.panelShown = true
        // The grant is dropped (Settings → Accounts): Contacts goes, Chat stays.
        RailPanelAccess.closeHidden(contactsShown: false, chatShown: true, contacts: contacts, chat: chat)
        XCTAssertFalse(contacts.panelShown)
        XCTAssertTrue(chat.panelShown)
        RailPanelAccess.closeHidden(contactsShown: true, chatShown: false, contacts: contacts, chat: chat)
        XCTAssertFalse(chat.panelShown)
    }

    func testAPanelBroughtBackWhereItsButtonIsHiddenEndsClosed() {
        let contacts = ContactsPanelShell(), chat = ChatShell(demo: true)
        // A switch or an adoption puts both panels on screen, then the rule runs.
        contacts.panelShown = true
        chat.panelShown = true
        contacts.query = "x"
        RailPanelAccess.closeHidden(contactsShown: false, chatShown: false, contacts: contacts, chat: chat)
        XCTAssertFalse(contacts.panelShown || chat.panelShown)
        XCTAssertEqual(contacts.query, "", "its search and form go with it")
    }

    func testShownButtonsLeavePanelsOpen() {
        let contacts = ContactsPanelShell(), chat = ChatShell(demo: true)
        contacts.panelShown = true
        chat.panelShown = true
        RailPanelAccess.closeHidden(contactsShown: true, chatShown: true, contacts: contacts, chat: chat)
        XCTAssertTrue(contacts.panelShown && chat.panelShown)
    }
}

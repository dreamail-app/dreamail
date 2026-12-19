import Foundation

/// Which accounts of the context on screen connected Contacts and Chat
/// (DEC-289): the rail's two buttons, the menu items and the panels' account
/// lists all read these. "Connected" means a grant exists, even one that needs
/// renewal, so a panel can still say what is wrong.
enum RailPanelAccess {
    /// Closes the panel of a button that is hidden. Shells are the app's, or a test's
    /// (no `.shared` defaults: Xcode 27.2 rejects a main-actor default argument).
    @MainActor
    static func closeHidden(contactsShown: Bool, chatShown: Bool,
                            contacts: ContactsPanelShell, chat: ChatShell) {
        if !contactsShown { contacts.panelShown = false }
        if !chatShown { chat.panelShown = false }
    }

    static func contactsConnected(_ status: ContactsAccountStatus) -> Bool {
        status == .connected || status == .needsConsent
    }

    static func chatConnected(_ status: ChatAccountStatus) -> Bool {
        switch status {
        case .connected, .needsConsent, .needsUpgrade, .unavailable: true
        case .off, .notOffered, .notConnected: false
        }
    }

    /// The accounts the Contacts panel lists; the demo has them all.
    static func contactsAccounts(_ accounts: [String], demo: Bool,
                                 status: (String) -> ContactsAccountStatus) -> [String] {
        demo ? accounts : accounts.filter { contactsConnected(status($0)) }
    }

    /// The accounts the Chat panel lists; the demo has them all.
    static func chatAccounts(_ accounts: [String], demo: Bool,
                             status: (String) -> ChatAccountStatus) -> [String] {
        demo ? accounts : accounts.filter { chatConnected(status($0)) }
    }

    static func contactsShown(_ accounts: [String], demo: Bool,
                              status: (String) -> ContactsAccountStatus) -> Bool {
        !contactsAccounts(accounts, demo: demo, status: status).isEmpty
    }

    /// Also needs the build switch.
    static func chatShown(_ accounts: [String], enabled: Bool, demo: Bool,
                          status: (String) -> ChatAccountStatus) -> Bool {
        enabled && !chatAccounts(accounts, demo: demo, status: status).isEmpty
    }
}

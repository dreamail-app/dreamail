import Foundation

/// Which of the context's accounts the Contacts panel lists (DEC-289).
extension MailStore {
    /// The accounts of the context `scope` (one, or all).
    func contextAccountIds(in scope: String?) -> [String] {
        ChatPanelView.scoped(scope, accounts.map(\.id))
    }

    var contactsPanelAccounts: [String] {
        RailPanelAccess.contactsAccounts(contextAccountIds(in: activeAccountId), demo: demoMode) {
            peopleContacts.status(for: $0)
        }
    }

    var contactsButtonShown: Bool { contactsButtonShown(in: activeAccountId) }

    func contactsButtonShown(in scope: String?) -> Bool {
        RailPanelAccess.contactsShown(contextAccountIds(in: scope), demo: demoMode) { peopleContacts.status(for: $0) }
    }

    /// A panel whose button is hidden in the context `scope` closes (DEC-289):
    /// after a disconnect, a switch or an adoption brought it there. `scope`
    /// is the context being shown, which a switch has not yet made current.
    func closeHiddenPanels(in scope: String?) {
        RailPanelAccess.closeHidden(contactsShown: contactsButtonShown(in: scope),
                                    chatShown: chatButtonShown(in: scope),
                                    contacts: .shared, chat: .shared)
    }
}

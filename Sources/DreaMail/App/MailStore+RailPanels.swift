import Foundation

/// Which of the context's accounts the Contacts panel lists (DEC-289).
extension MailStore {
    /// The accounts of the context on screen (one, or all).
    var contextAccountIds: [String] {
        ChatPanelView.scoped(activeAccountId, accounts.map(\.id))
    }

    var contactsPanelAccounts: [String] {
        RailPanelAccess.contactsAccounts(contextAccountIds, demo: demoMode) { peopleContacts.status(for: $0) }
    }

    var contactsButtonShown: Bool {
        RailPanelAccess.contactsShown(contextAccountIds, demo: demoMode) { peopleContacts.status(for: $0) }
    }
}

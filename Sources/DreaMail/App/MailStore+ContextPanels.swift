import SwiftUI

/// The compose card, the Contacts panel and the Chat panel belong to the
/// account context they were opened in (DEC-288), as each Gmail account is
/// its own browser tab with its own compose windows. Switching account in
/// the rail parks what the context shows; switching back brings it back as
/// it was. "All accounts" is a context of its own.
///
/// A parked compose stays mounted (`mountedComposes`), drawn as nothing:
/// its text, attachments, autosave and send state never leave its view.
/// `composeRequest` stays the card on screen, the only one that takes the
/// keyboard, shortcuts and Esc.
extension MailStore {
    struct ParkedCompose {
        var request: ComposeRequest
        var mode: ComposeMode
        var fullScreen: Bool
    }

    /// Every compose card alive, on screen or parked, each once, oldest
    /// first. A switch moves a card between `composeRequest` and
    /// `parkedPanels` in steps, and SwiftUI may draw between two of them: a
    /// card listed twice would get a second view, and a card missing from
    /// one step would be unmounted, its text gone. So a switch adds before
    /// it removes (`switchContextPanels`), and this list drops the repeat.
    var mountedComposes: [ComposeRequest] {
        var seen = Set<UUID>()
        return ((composeRequest.map { [$0] } ?? []) + parkedPanels.composes.map(\.request))
            .filter { seen.insert($0.id).inserted }
            .sorted { $0.openedAt < $1.openedAt }
    }

    /// The card is on screen or parked: it still owns its drafts.
    func composeIsLive(_ id: UUID) -> Bool {
        composeRequest?.id == id || parkedPanels.context(ofCompose: { $0.request.id == id }) != nil
    }

    /// A card finished (sent, saved, discarded): it leaves, on screen or
    /// parked (a save that ends after its context was left).
    func closeCompose(_ id: UUID) {
        if composeRequest?.id == id { return clearComposeRequest() }
        parkedPanels.updateCompose(where: { $0.request.id == id }) { _ in nil }
    }

    /// A finish that could not complete gives the card back, parked or not.
    func resumeCompose(_ id: UUID) {
        if composeRequest?.id == id { composeMode = .expanded; return }
        parkedPanels.updateCompose(where: { $0.request.id == id }) {
            var parked = $0
            parked.mode = .expanded
            return parked
        }
    }

    /// Shows the card `id`: expanded, and its account context brought back
    /// when it is parked. False when no card has that id.
    @discardableResult
    func bringComposeForward(_ id: UUID) -> Bool {
        if composeRequest?.id != id {
            guard let scope = parkedPanels.context(ofCompose: { $0.request.id == id }) else { return false }
            switch scope {
            case .all: setActiveAccount(nil)
            case .account(let account): setActiveAccount(account)
            }
        }
        if composeMinimized { composeMode = .expanded }
        return true
    }

    typealias ContextPanels = AccountContextPanels<ParkedCompose, ParkedContacts>

    /// The Contacts panel as its context left it: its search and an open
    /// "Edit contact" form, with what was typed in it.
    struct ParkedContacts {
        var query: String
        var editor: ContactEditor?
    }

    /// Parks what the context `from` shows and brings back what `to` had.
    func switchContextPanels(from: String?, to: String?) {
        guard ContextPanels.scope(from) != ContextPanels.scope(to) else { return }
        let chat = ChatShell.shared, contacts = ContactsPanelShell.shared
        // The form is parked as it is: "Discard" would reach the one that comes.
        contacts.closeGuard.keep()
        var leaving = ContextPanels.Open()
        if var request = composeRequest {
            // Docked in a conversation that is no longer on screen: it comes
            // back as the floating card (same request, same editor state).
            request.presentation = .floating
            leaving.compose = ParkedCompose(request: request, mode: composeMode,
                                            fullScreen: composeFullScreen)
        }
        if contacts.panelShown {
            leaving.contacts = ParkedContacts(query: contacts.query, editor: contacts.editor)
        }
        if chat.panelShown {
            leaving.chat = .init(openedId: chat.openedId, minimized: chat.minimized,
                                 fullScreen: chat.fullScreen)
        }
        // Parked first, taken out last: see `mountedComposes`.
        parkedPanels.park(leaving, in: from)
        let back = parkedPanels.parked[ContextPanels.scope(to)] ?? ContextPanels.Open()
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) { apply(back, in: to) }
        parkedPanels.remove(ContextPanels.scope(to))
        // A link that waited for the card left behind opens here.
        if composeRequest == nil { openPendingMailto() }
    }

    /// The context `scope` is gone (a removed account, the unified view
    /// turned off): what it had parked comes to the context on screen where
    /// that has nothing in its place. A compose with encrypted text saved
    /// nowhere comes even then, and the card on screen leaves (saved as any
    /// replaced card); if that one holds such text too, the parked one stays
    /// parked, alive. Any other compose that cannot come leaves, saved to
    /// Drafts on unmount as a replaced card.
    func adoptParkedPanels(of scope: SidebarSystemOrder.Scope) {
        guard var parked = parkedPanels.parked[scope] else { return }
        var open = ContextPanels.Open()
        if let compose = parked.compose {
            let unsaved = { (id: UUID) in self.composeUnsavedEncryptedRequestIds.contains(id) }
            if composeRequest == nil || (unsaved(compose.request.id) && !composeHoldsUnsavedEncryptedText) {
                open.compose = compose
                parked.compose = nil
            } else if !unsaved(compose.request.id) {
                parked.compose = nil
            }
        }
        // A removed account's memory goes with it (DEC-019): only its compose
        // comes, never its contact form or its Chat conversation.
        let known: Bool
        switch scope {
        case .all: known = true
        case .account(let id): known = isKnownAccount(id)
        }
        if known {
            let contacts = ContactsPanelShell.shared
            if !ChatShell.shared.panelShown && !contacts.panelShown {
                open.contacts = parked.contacts
                open.chat = parked.chat
            } else if contacts.panelShown, contacts.editor == nil, parked.contacts?.editor != nil {
                // A form with what was typed in it beats an empty list.
                open.contacts = parked.contacts
            }
        }
        // Shown before it leaves `parkedPanels`: see `mountedComposes`.
        apply(open, in: activeAccountId, keepingShown: true)
        parkedPanels.remove(scope)
        if let kept = parked.compose { parkedPanels.park(.init(compose: kept), at: scope) }
    }

    /// Puts `open` on screen. `keepingShown`: what is already shown stays
    /// where `open` has nothing.
    private func apply(_ open: ContextPanels.Open, in scope: String?, keepingShown: Bool = false) {
        defer { closeHiddenPanels(in: scope) }
        let chat = ChatShell.shared, contacts = ContactsPanelShell.shared
        if let parked = open.compose {
            composeRequest = parked.request
            composeMode = parked.mode
            composeFullScreen = parked.fullScreen
        } else if !keepingShown {
            composeRequest = nil
        }
        if let card = open.chat {
            chat.panelShown = true
            if let id = card.openedId {
                if chat.openedId != id { chat.open(id, restored: true) }
            } else if chat.openedId != nil {
                chat.back()
            }
            chat.minimized = card.minimized
            chat.fullScreen = card.fullScreen
        } else if !keepingShown {
            chat.panelShown = false
            if chat.openedId != nil { chat.back() }
        }
        if let panel = open.contacts {
            // Another context's search, form or pending delete never shows here.
            contacts.panelShown = true
            contacts.pendingDelete = nil
            contacts.notice = nil
            contacts.cards.allObjects.forEach {
                $0.editorHasFocus = false
                $0.awaitsForm = false
            }
            contacts.query = panel.query
            // A save that ended while parked closed its form.
            contacts.editor = panel.editor?.saved == true ? nil : panel.editor
        } else if !keepingShown {
            contacts.panelShown = false
        }
    }
}

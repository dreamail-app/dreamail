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

    /// Parks what the context `from` shows and brings back what `to` had.
    func switchContextPanels(from: String?, to: String?) {
        typealias Panels = AccountContextPanels<ParkedCompose>
        guard Panels.scope(from) != Panels.scope(to) else { return }
        let chat = ChatShell.shared, contacts = ContactsPanelShell.shared
        var leaving = Panels.Open()
        if var request = composeRequest {
            // Docked in a conversation that is no longer on screen: it comes
            // back as the floating card (same request, same editor state).
            request.presentation = .floating
            leaving.compose = ParkedCompose(request: request, mode: composeMode,
                                            fullScreen: composeFullScreen)
        }
        leaving.contacts = contacts.panelShown
        if chat.panelShown {
            leaving.chat = .init(openedId: chat.openedId, minimized: chat.minimized,
                                 fullScreen: chat.fullScreen)
        }
        // Parked first, taken out last: see `mountedComposes`.
        parkedPanels.park(leaving, in: from)
        let back = parkedPanels.parked[Panels.scope(to)] ?? Panels.Open()
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) { apply(back) }
        _ = parkedPanels.remove(Panels.scope(to))
    }

    /// The context `scope` is gone (a removed account, the unified view
    /// turned off): what it had parked comes to the context on screen when
    /// that has nothing in its place; else it leaves (a compose that leaves
    /// unmounts, which saves it to Drafts as any replaced card).
    func adoptParkedPanels(of scope: SidebarSystemOrder.Scope) {
        guard let parked = parkedPanels.parked[scope] else { return }
        // Shown before it leaves `parkedPanels`: see `mountedComposes`.
        defer { _ = parkedPanels.remove(scope) }
        var open = AccountContextPanels<ParkedCompose>.Open()
        if composeRequest == nil { open.compose = parked.compose }
        if !ChatShell.shared.panelShown && !ContactsPanelShell.shared.panelShown {
            open.contacts = parked.contacts
            open.chat = parked.chat
        }
        apply(open, keepingShown: true)
    }

    /// Puts `open` on screen. `keepingShown`: what is already shown stays
    /// where `open` has nothing.
    private func apply(_ open: AccountContextPanels<ParkedCompose>.Open, keepingShown: Bool = false) {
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
                if chat.openedId != id { chat.open(id) }
            } else if chat.openedId != nil {
                chat.back()
            }
            chat.minimized = card.minimized
            chat.fullScreen = card.fullScreen
        } else if !keepingShown {
            chat.panelShown = false
            if chat.openedId != nil { chat.back() }
        }
        if open.contacts || !keepingShown { contacts.panelShown = open.contacts }
    }
}


import AppKit
import SwiftUI

/// The menu of the optional menu bar icon (#456, DEC-223). Its text comes
/// from `MenuBarContent`, which applies each account's notification privacy;
/// one section per account with unread mail (DEC-227).
struct MenuBarMenu: View {
    @Environment(MailStore.self) private var store
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let content = store.menuBar
        if let code = content.code {
            Button(code.title) {
                NotificationActions.copyConcealed(code.value)
                store.trashCodeMail(threadId: code.threadId, code: code.value)
            }
            Divider()
        }
        if content.sections.isEmpty {
            Text("No unread mail")
        } else {
            ForEach(content.sections) { section in
                Button {
                    MainWindow.show(openWindow)
                    store.openAccountInbox(section.id)
                } label: {
                    Label {
                        Text(section.title)
                    } icon: {
                        Image(nsImage: AccountLabelColor.dotImage(hex: section.colorHex,
                                                                  accountId: section.id))
                    }
                }
                .badge(section.count)
                ForEach(section.items) { item in
                    Button(item.title) { store.openFromMenuBar(threadId: item.id) }
                }
                Divider()
            }
        }
        if content.sections.isEmpty { Divider() }
        Button("Open DreaMail") { MainWindow.show(openWindow) }
        Button("Check for Mail") { Task { await store.syncAll() } }
        Divider()
        Button("Quit DreaMail") { NSApp.terminate(nil) }
    }
}

/// The mail window, brought forward from outside it (menu bar icon, Dock menu).
@MainActor
enum MainWindow {
    /// Set by the main window when it appears; the Dock menu has no SwiftUI
    /// environment of its own to open a window with.
    static var openAction: OpenWindowAction?

    /// Brings the mail window forward, or opens it again when it was closed
    /// (the app keeps running without it). `openWindow` alone would add a
    /// second window next to an open one.
    static func show(_ openWindow: OpenWindowAction? = nil) {
        // A hidden app's (⌘H) windows are not visible: unhide first, or the
        // search below misses the window and opens a second one.
        NSApp.unhide(nil)
        NSApp.activate(ignoringOtherApps: true)
        if let window = NSApp.windows.first(where: {
            $0.identifier?.rawValue.hasPrefix("main") == true && ($0.isVisible || $0.isMiniaturized)
        }) {
            window.deminiaturize(nil)
            window.makeKeyAndOrderFront(nil)
        } else {
            (openWindow ?? openAction)?(id: "main")
        }
    }
}

/// The icon: an envelope with the Dock badge's text next to it.
struct MenuBarLabel: View {
    @Environment(MailStore.self) private var store

    var body: some View {
        let label = DockBadge.label(for: store.menuBar.count ?? 0)
        Image(systemName: "envelope")
        if !label.isEmpty { Text(label) }
    }
}

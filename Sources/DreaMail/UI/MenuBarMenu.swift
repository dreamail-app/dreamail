import AppKit
import SwiftUI

/// The menu of the optional menu bar icon (#456, DEC-223). Its text comes
/// from `MenuBarContent`, which applies each account's notification privacy.
struct MenuBarMenu: View {
    @Environment(MailStore.self) private var store
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let content = store.menuBar
        if let code = content.code {
            Button(code.title) { NotificationActions.copyConcealed(code.value) }
            Divider()
        }
        if content.items.isEmpty {
            Text("No unread mail")
        } else {
            ForEach(content.items) { item in
                Button(item.title) {
                    showWindow()
                    store.openFromMenuBar(threadId: item.id)
                }
            }
        }
        Divider()
        Button("Open DreaMail") { showWindow() }
        Button("Check for Mail") { Task { await store.syncAll() } }
        Divider()
        Button("Quit DreaMail") { NSApp.terminate(nil) }
    }

    /// Brings the mail window forward, or opens it again when it was closed
    /// (the app keeps running without it). `openWindow` alone would add a
    /// second window next to an open one.
    private func showWindow() {
        NSApp.activate(ignoringOtherApps: true)
        if let window = NSApp.windows.first(where: {
            $0.identifier?.rawValue.hasPrefix("main") == true && ($0.isVisible || $0.isMiniaturized)
        }) {
            window.deminiaturize(nil)
            window.makeKeyAndOrderFront(nil)
        } else {
            openWindow(id: "main")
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

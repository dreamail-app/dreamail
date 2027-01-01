import AppKit
import SwiftUI

/// The mail window: brought forward from outside it (menu bar icon, Dock,
/// notification), and hidden instead of destroyed when the user closes the
/// last one (DEC-344), so that it comes back at once and as it was.
@MainActor
@Observable
final class MainWindow {
    static let shared = MainWindow()

    /// The last main window, closed by the user and kept; nil while one is
    /// open. No key and no command acts in it, and nothing in it is read.
    var hidden: NSWindow?

    static var isHidden: Bool { shared.hidden != nil }

    /// Set by the main window when it appears; the Dock menu has no SwiftUI
    /// environment of its own to open a window with.
    static var openAction: OpenWindowAction?

    /// On screen or in the Dock.
    private static func isOpen(_ window: NSWindow) -> Bool {
        window.identifier?.rawValue.hasPrefix("main") == true && (window.isVisible || window.isMiniaturized)
    }

    /// No other main window is open. A tab behind another is not visible.
    static func isLast(_ window: NSWindow) -> Bool {
        !(NSApp.windows.filter(isOpen) + (window.tabbedWindows ?? [])).contains { $0 !== window }
    }

    /// Brings the mail window forward, hidden or not, or opens one.
    /// `openWindow` alone would add a second window next to an open one.
    static func show(_ openWindow: OpenWindowAction? = nil) {
        // A hidden app's (⌘H) windows are not visible: unhide first, or the
        // search below misses the window and opens a second one.
        NSApp.unhide(nil)
        NSApp.activate(ignoringOtherApps: true)
        if let window = NSApp.windows.first(where: isOpen) ?? shared.hidden {
            shared.hidden = nil
            window.deminiaturize(nil)
            window.makeKeyAndOrderFront(nil)
        } else {
            (openWindow ?? openAction)?(id: "main")
        }
    }

    /// A main window came to the front, by `show` or any other way: nothing
    /// is hidden any more. One opened past the hidden one takes its place.
    static func cameForward(_ window: NSWindow) {
        guard let hidden = shared.hidden else { return }
        shared.hidden = nil
        if hidden !== window { hidden.close() }
    }
}

/// The main window's delegate, in front of SwiftUI's own, which still gets
/// every message (SwiftUI sets its delegate once, when it makes the window).
/// The red X, ⌘W and File > Close all ask `windowShouldClose`.
@MainActor
final class MainWindowCloser: NSObject, NSWindowDelegate {
    private weak var original: NSWindowDelegate?
    /// The window shows a Calendar event being written.
    private let hasEventEditor: (NSWindow) -> Bool
    private var hidesAfterFullScreen = false

    init(hasEventEditor: @escaping (NSWindow) -> Bool) { self.hasEventEditor = hasEventEditor }

    func join(_ window: NSWindow) {
        guard original == nil else { return }
        original = window.delegate
        window.delegate = self
    }

    func leave(_ window: NSWindow) {
        if window.delegate === self { window.delegate = original }
        original = nil
    }

    override func responds(to selector: Selector!) -> Bool {
        super.responds(to: selector) || original?.responds(to: selector) == true
    }

    override func forwardingTarget(for selector: Selector!) -> Any? { original }

    func windowShouldClose(_ window: NSWindow) -> Bool {
        // File > Close over an event with changes: Gmail's question first,
        // as the X and ⌘W ask it before they come here.
        let calendar = CalendarPanelCloseGuard.shared
        if calendar.editorHasChanges, hasEventEditor(window) {
            calendar.close { window.performClose(nil) }
            return false
        }
        guard MainWindow.isLast(window), window.attachedSheet == nil else {
            return original?.windowShouldClose?(window) ?? true
        }
        // A full-screen window ordered out would leave its empty space behind.
        if window.styleMask.contains(.fullScreen) {
            hidesAfterFullScreen = true
            window.toggleFullScreen(nil)
        } else {
            hide(window)
        }
        return false
    }

    func windowDidExitFullScreen(_ notification: Notification) {
        original?.windowDidExitFullScreen?(notification)
        guard hidesAfterFullScreen, let window = notification.object as? NSWindow else { return }
        hidesAfterFullScreen = false
        hide(window)
    }

    func windowDidFailToExitFullScreen(_ window: NSWindow) {
        hidesAfterFullScreen = false
        original?.windowDidFailToExitFullScreen?(window)
    }

    private func hide(_ window: NSWindow) {
        MainWindow.shared.hidden = window
        window.orderOut(nil)
    }
}

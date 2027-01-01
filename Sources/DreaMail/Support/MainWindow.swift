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

    /// Closed by the user in full screen: hidden when the animation ends,
    /// unless `show` is called before.
    @ObservationIgnored weak var leavingFullScreen: NSWindow?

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
        shared.leavingFullScreen = nil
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
    /// This window's Calendar session, while its event has changes.
    private let changedSession: () -> AnyObject?
    /// "Discard" was pressed: the close goes on when the question has gone.
    private var closesAfterSheet = false

    init(changedSession: @escaping () -> AnyObject?) { self.changedSession = changedSession }

    func join(_ window: NSWindow) {
        // Already in front: as its own `original` it would forward for ever.
        guard original == nil, window.delegate !== self else { return }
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
        // An event with changes: Gmail's question first.
        if let session = changedSession() {
            let calendar = CalendarPanelCloseGuard.shared
            // Another main window may have cleared the shared flag.
            calendar.editorHasChanges = true
            calendar.close(for: session) { [weak self] in
                // The alert's button runs with its sheet still attached, and
                // `performClose` does nothing in a window with a sheet.
                if window.attachedSheet == nil { window.performClose(nil) } else { self?.closesAfterSheet = true }
            }
            return false
        }
        guard MainWindow.isLast(window), window.attachedSheet == nil else {
            return original?.windowShouldClose?(window) ?? true
        }
        // A full-screen window ordered out would leave its empty space behind.
        if window.styleMask.contains(.fullScreen) {
            MainWindow.shared.leavingFullScreen = window
            window.toggleFullScreen(nil)
        } else {
            hide(window)
        }
        return false
    }

    func windowDidEndSheet(_ notification: Notification) {
        original?.windowDidEndSheet?(notification)
        guard closesAfterSheet, let window = notification.object as? NSWindow else { return }
        closesAfterSheet = false
        window.performClose(nil)
    }

    func windowDidExitFullScreen(_ notification: Notification) {
        original?.windowDidExitFullScreen?(notification)
        guard let window = notification.object as? NSWindow,
              MainWindow.shared.leavingFullScreen === window else { return }
        MainWindow.shared.leavingFullScreen = nil
        // Another one opened during the animation: this is not the last now.
        if MainWindow.isLast(window) { hide(window) } else { window.close() }
    }

    func windowDidFailToExitFullScreen(_ window: NSWindow) {
        MainWindow.shared.leavingFullScreen = nil
        original?.windowDidFailToExitFullScreen?(window)
    }

    /// SwiftUI takes its window apart now: its delegate is back in place.
    func windowWillClose(_ notification: Notification) {
        let original = original
        if let window = notification.object as? NSWindow { leave(window) }
        original?.windowWillClose?(notification)
    }

    private func hide(_ window: NSWindow) {
        MainWindow.shared.hidden = window
        window.orderOut(nil)
    }
}

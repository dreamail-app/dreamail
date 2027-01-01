import AppKit
import SwiftUI

/// Puts `MainWindowCloser` on the window it is placed in: the main one only.
struct MainWindowCloseHook: NSViewRepresentable {
    /// Runs each time this window becomes key.
    let onKey: () -> Void

    func makeNSView(context: Context) -> HookView {
        let view = HookView()
        view.onKey = onKey
        return view
    }
    func updateNSView(_ view: HookView, context: Context) {}

    final class HookView: NSView {
        var onKey: () -> Void = {}
        private let closer = MainWindowCloser(hasEventEditor: {
            $0.standardWindowButton(.closeButton)?.target is CalendarWindowCloseHook.HookView
        })
        private var observer: NSObjectProtocol?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewWillMove(toWindow newWindow: NSWindow?) {
            super.viewWillMove(toWindow: newWindow)
            observer.map(NotificationCenter.default.removeObserver)
            observer = nil
            if let window { closer.leave(window) }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            // Later: SwiftUI may set its own delegate after the content.
            DispatchQueue.main.async { [weak self] in
                if let self, let window = self.window { self.closer.join(window) }
            }
            observer = NotificationCenter.default.addObserver(
                forName: NSWindow.didBecomeKeyNotification, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated {
                        guard let self, let window = self.window else { return }
                        MainWindow.cameForward(window)
                        self.onKey()
                    }
                }
        }
    }
}

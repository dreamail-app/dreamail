#if DEBUG
import AppKit
import SwiftUI

/// `make bench-smooth` only (DEC-260): the time between the main thread's
/// display-link callbacks, in ms, so the benchmark sees the frames the app
/// was too busy to update. On in the UI-test build launched with
/// `DREAMAIL_UI_TEST=1` and `DREAMAIL_BENCH_FRAMES=1`; compiled out of
/// Release. The intervals are read as the accessibility value
/// "refresh;i1,i2,…" of the view `benchFrameIntervals`, built only when
/// asked; nothing is written to disk or to the log.
struct FrameIntervalRecorder: NSViewRepresentable {
    static let isOn: Bool = {
        let env = ProcessInfo.processInfo.environment
        return env["DREAMAIL_UI_TEST"] == "1" && env["DREAMAIL_BENCH_FRAMES"] == "1"
            && UITestIdentity.isUITestBundle(Bundle.main.bundleIdentifier)
    }()

    func makeNSView(context: Context) -> RecorderView { RecorderView() }
    func updateNSView(_ nsView: RecorderView, context: Context) {}

    final class RecorderView: NSView {
        private var link: CADisplayLink?
        private var last: CFTimeInterval = 0
        private var refreshMS = 0.0
        private var intervalsMS: [Double] = []

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            link?.invalidate()
            link = nil
            last = 0
            guard window != nil else { return }
            // The main run loop in common modes: a callback the main thread
            // misses (busy, or tracking a scroll or a resize) shows as a long interval.
            let link = displayLink(target: self, selector: #selector(tick(_:)))
            link.add(to: .main, forMode: .common)
            self.link = link
        }

        @objc private func tick(_ link: CADisplayLink) {
            if last > 0 { intervalsMS.append((link.timestamp - last) * 1000) }
            last = link.timestamp
            refreshMS = link.duration * 1000
        }

        override func isAccessibilityElement() -> Bool { true }
        override func accessibilityRole() -> NSAccessibility.Role? { .staticText }
        override func accessibilityIdentifier() -> String { "benchFrameIntervals" }
        override func accessibilityValue() -> Any? {
            String(format: "%.3f;", refreshMS)
                + intervalsMS.map { String(format: "%.2f", $0) }.joined(separator: ",")
        }
    }
}
#endif

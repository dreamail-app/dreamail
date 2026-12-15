import AppKit
import GRDB
import WebKit
import XCTest

/// Rendering fidelity harness (#542, DEC-259), run by `make fidelity`.
///
/// Each document goes through the reading pane's own pipeline: the
/// documents `MessageHTMLPrepBuilder` assembles (CSP, injected light/dark
/// CSS, tracking-pixel removal, `<link>` removal), loaded into a web view
/// with `HTMLWebViewPool.makeConfiguration()` (no page JavaScript, the
/// contrast and autolink scripts), the remote-image content rule when
/// images are blocked, and the pane's layout script. Each is snapshotted at
/// a fixed width in light and dark, with remote images loaded (the default
/// policy, Always) and blocked. One PNG per variant goes to
/// `DREAMAIL_FIDELITY_OUT`: `<name>.<light|dark>.<images|blocked>.png`.
///
/// The documents are the demo inbox's HTML messages and the `*.html` files
/// in `DREAMAIL_FIDELITY_CORPUS` (downloaded by `scripts/fidelity.py`).
/// Without `DREAMAIL_FIDELITY_OUT` (every normal test run) it returns at
/// once; xcodebuild hands it `TEST_RUNNER_`-prefixed variables.
final class HTMLFidelityTests: XCTestCase {
    static let width: CGFloat = 700
    /// Taller bodies are cut here: enough for a newsletter's layout.
    static let maxHeight: CGFloat = 6000

    @MainActor
    func testRenderCorpus() async throws {
        let env = ProcessInfo.processInfo.environment
        guard let outPath = env["DREAMAIL_FIDELITY_OUT"], !outPath.isEmpty else { return }
        let out = URL(fileURLWithPath: outPath, isDirectory: true)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)

        var corpus = try demoDocuments()
        if let dir = env["DREAMAIL_FIDELITY_CORPUS"], !dir.isEmpty {
            corpus += try corpusFiles(in: URL(fileURLWithPath: dir, isDirectory: true))
        }
        let blockRule = await withCheckedContinuation { done in
            HTMLRemoteImageBlocker.ruleList { done.resume(returning: $0) }
        }
        let rule = try XCTUnwrap(blockRule, "the remote-image content rule did not compile")

        for (name, html) in corpus {
            let documents = MessageHTMLPrepBuilder.prep(
                bodyText: "", bodyHTML: html, fontScale: 1).documents
            for images in [true, false] {
                guard let document = documents?.document(authored: false, allowRemoteImages: images) else {
                    XCTFail("\(name): no document (over the 2 MB render budget?)")
                    continue
                }
                for dark in [false, true] {
                    let png = try await render(document, dark: dark, blockRule: images ? nil : rule)
                    let file = "\(name).\(dark ? "dark" : "light").\(images ? "images" : "blocked").png"
                    try png.write(to: out.appendingPathComponent(file))
                }
            }
        }
    }

    // MARK: - Corpus

    /// The demo inbox's HTML bodies, named by thread (`demo-t14`, `demo-t14-2`).
    private func demoDocuments() throws -> [(String, String)] {
        let path = NSTemporaryDirectory() + "dreamail-fidelity-\(UUID().uuidString).sqlite"
        defer { try? FileManager.default.removeItem(atPath: path) }
        let pool = try DatabasePool(path: path)
        try AppDatabase.migrator.migrate(pool)
        XCTAssertTrue(DemoSeed.activate(pool))
        defer { DemoSeed.deactivate(pool) }
        // Bodies live in message_body (v24), as sync writes them.
        let rows = try pool.read {
            try Row.fetchAll($0, sql: """
                SELECT m.threadId, b.bodyHTML FROM message m JOIN message_body b ON b.messageId = m.id
                WHERE b.bodyHTML <> '' ORDER BY m.threadId, m.date, m.id
                """)
        }
        var out: [(String, String)] = []
        var seen: [String: Int] = [:]
        for row in rows {
            let threadId: String = row["threadId"]
            let html: String = row["bodyHTML"]
            let thread = threadId.split(separator: ":").last.map(String.init) ?? "x"
            let count = (seen[thread] ?? 0) + 1
            seen[thread] = count
            out.append((count == 1 ? "demo-\(thread)" : "demo-\(thread)-\(count)", html))
        }
        XCTAssertFalse(out.isEmpty, "the demo inbox has no HTML message")
        return out
    }

    private func corpusFiles(in dir: URL) throws -> [(String, String)] {
        try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "html" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .map { ($0.deletingPathExtension().lastPathComponent,
                    String(decoding: try Data(contentsOf: $0), as: UTF8.self)) }
    }

    // MARK: - Render

    @MainActor
    private func render(_ document: String, dark: Bool,
                        blockRule: WKContentRuleList?) async throws -> Data {
        let appearance = try XCTUnwrap(NSAppearance(named: dark ? .darkAqua : .aqua))
        let config = HTMLWebViewPool.makeConfiguration()
        if let blockRule { config.userContentController.add(blockRule) }
        let heights = HeightSink()
        config.userContentController.add(heights, name: HTMLBodyLayout.heightHandlerName)
        defer {
            config.userContentController.removeScriptMessageHandler(
                forName: HTMLBodyLayout.heightHandlerName)
        }
        // Off every display, as the dark-mode WebKit tests do; ordered in so
        // WebKit paints it.
        let window = NSWindow(contentRect: NSRect(x: -12000, y: -12000, width: Self.width, height: 800),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = appearance
        let webView = PassthroughWebView(
            frame: NSRect(x: 0, y: 0, width: Self.width, height: 800), configuration: config)
        webView.setValue(false, forKey: "drawsBackground")
        window.contentView?.addSubview(webView)
        window.orderFrontRegardless()
        defer { window.orderOut(nil); webView.removeFromSuperview() }

        let navigation = NavigationWaiter()
        webView.navigationDelegate = navigation
        webView.loadHTMLString(document, baseURL: nil)
        await navigation.wait(seconds: 30)

        // The pane measures once loaded, then follows the reports.
        heights.observe(try? await webView.evaluateJavaScript(HTMLBodyLayout.installLayoutAndMeasureJS))
        // Settled: the same height twice, 150 ms apart (at most about 5 s).
        var height: CGFloat = -1
        for _ in 0..<30 {
            if heights.last == height { break }
            height = heights.last
            try await Task.sleep(nanoseconds: 150_000_000)
        }
        height = min(max(height, CGFloat(HTMLBodyLayout.minContentHeight)), Self.maxHeight).rounded()
        webView.setFrameSize(NSSize(width: Self.width, height: height))
        try await Task.sleep(nanoseconds: 300_000_000)

        let snapshot = WKSnapshotConfiguration()
        snapshot.afterScreenUpdates = true
        let image = try await webView.takeSnapshot(configuration: snapshot)
        return try png(image, width: Int(Self.width), height: Int(height), appearance: appearance)
    }

    /// 1x RGBA PNG of `image` over the pane's background colour.
    private func png(_ image: NSImage, width: Int, height: Int, appearance: NSAppearance) throws -> Data {
        let rep = try XCTUnwrap(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
            samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: width * 4, bitsPerPixel: 32))
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let rect = NSRect(x: 0, y: 0, width: width, height: height)
        appearance.performAsCurrentDrawingAppearance {
            NSColor.textBackgroundColor.setFill()
            rect.fill()
        }
        image.draw(in: rect)
        return try XCTUnwrap(rep.representation(using: .png, properties: [:]))
    }
}

/// The layout script's height reports, as the coordinator receives them.
private final class HeightSink: NSObject, WKScriptMessageHandler {
    private(set) var last: CGFloat = 0

    func observe(_ body: Any?) {
        if let height = HTMLBodyLayout.measuredHeight(fromScriptResult: body) { last = height }
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard !HTMLBodyLayout.isDOMReadyMessage(message.body) else { return }
        observe(message.body)
    }
}

/// Waits for the load to end (window load, remote images included) or fail.
private final class NavigationWaiter: NSObject, WKNavigationDelegate {
    private var done = false
    private var waiter: CheckedContinuation<Void, Never>?

    @MainActor
    func wait(seconds: Double) async {
        guard !done else { return }
        await withCheckedContinuation { continuation in
            waiter = continuation
            DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in self?.finish() }
        }
    }

    private func finish() {
        done = true
        waiter?.resume()
        waiter = nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) { finish() }
    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { finish() }
    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) { finish() }
}

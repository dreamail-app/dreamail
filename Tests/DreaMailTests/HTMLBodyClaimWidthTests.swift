import AppKit
import WebKit
import XCTest

/// A neighbour pre-render is painted at one width and claimed into a card
/// the pane then sizes to another. The body must end up laid out at the
/// card's width with the height of that layout. Guards the claim path; the
/// stale WebKit width behind the cut text and both scroll bars was inferred,
/// not reproduced, so this may pass without `relayoutIfStale`.
@MainActor
final class HTMLBodyClaimWidthTests: XCTestCase {
    func testClaimedPaintLaysOutAndMeasuresAtTheCardWidth() async throws {
        let paintWidth: CGFloat = 900
        let cardWidth: CGFloat = 520
        let paragraph = "<p>Gentile Fabio, in allegato trovi il documento richiesto: ti chiedo "
            + "di verificare i dati e di restituirlo firmato entro venerdì.</p>"
        let html = String(repeating: paragraph, count: 4)
            + "<p style=\"font:10pt 'Segoe UI',sans-serif\">Mario Rossi – Ufficio Amministrazione</p>"
        let contentID = "claim-width-\(UUID().uuidString):full"
        let key = HTMLBodyLoadKey(contentID: contentID, allowRemoteImages: false, fontScale: 1)
        let document = HTMLBodyDocument.assemble(
            html: html, cspMeta: HTMLBodyCSP.metaTag(allowRemoteImages: false),
            styleCSS: HTMLBodyDarkMode.injectedCSS(fontScale: 1))

        // Painted and parked as `HTMLBodyNeighborPrerender` does: offscreen,
        // at another width, layout installed.
        let painted = HTMLWebViewPool.dequeue()
        painted.frame = NSRect(x: -10_000, y: -10_000, width: paintWidth, height: 900)
        painted.loadHTMLString(document, baseURL: nil)
        try await wait { await self.string(painted, "document.readyState") == "complete" }
        let paintMeasure = await number(painted, HTMLBodyLayout.installLayoutAndMeasureJS)
        let paintHeight = try XCTUnwrap(paintMeasure)
        HTMLWebViewPool.parkPrerender(painted, for: key)
        defer { HTMLWebViewPool.discardAllPrerenders() }

        // The card: a new container, sized by the pane only after the mount
        // (as SwiftUI does), and given every published height.
        let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 1000, height: 900),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        let container = HTMLBodyContainerView(frame: .zero)
        window.contentView?.addSubview(container)
        var heights: [CGFloat] = []
        let coordinator = HTMLBodyView.Coordinator()
        coordinator.container = container
        coordinator.contentID = contentID
        coordinator.loadedKey = key
        coordinator.setHeight = { height in
            heights.append(height)
            container.setFrameSize(NSSize(width: container.frame.width, height: height))
        }
        defer { coordinator.dismantle() }

        coordinator.mount(key: key, html: html, preassembled: document, documents: nil,
                          authored: false, in: container)
        XCTAssertIdentical(coordinator.current, painted, "the open claimed the paint")
        container.setFrameSize(NSSize(width: cardWidth, height: max(container.frame.height, 120)))

        try await wait { await self.number(painted, "window.innerWidth") == Double(cardWidth) }
        let inner = await number(painted, "window.innerWidth")
        XCTAssertEqual(inner, Double(cardWidth), "laid out at the card's width")

        // The layout script's measure: children's bottom below the body top.
        let measureJS = """
            (function(){ var b = document.body, top = b.getBoundingClientRect().top, bottom = top;
              for (var i = 0; i < b.children.length; i++) {
                var r = b.children[i].getBoundingClientRect();
                if (r.height > 0) bottom = Math.max(bottom, r.bottom); }
              return Math.ceil(bottom - top); })()
            """
        try await wait {
            guard let last = heights.last, let content = await self.number(painted, measureJS)
            else { return false }
            return abs(Double(last) - content) <= 1
        }
        let contentMeasure = await number(painted, measureJS)
        let content = try XCTUnwrap(contentMeasure)
        let published = try XCTUnwrap(heights.last.map(Double.init))
        XCTAssertEqual(published, content, accuracy: 1, "published the height at the card's width")
        XCTAssertGreaterThan(published, paintHeight, "narrower than the paint, so taller")
    }

    private func number(_ view: WKWebView, _ js: String) async -> Double? {
        (try? await view.evaluateJavaScript(js) as? NSNumber)?.doubleValue
    }

    private func string(_ view: WKWebView, _ js: String) async -> String? {
        try? await view.evaluateJavaScript(js) as? String
    }

    private func wait(seconds: TimeInterval = 5, _ done: () async -> Bool) async throws {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if await done() { return }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
    }
}

import SwiftUI
import WebKit
import XCTest

/// The compose window shows the signature on the surface behind it, in the
/// body's colours (`HTMLBodyDarkMode`); what goes out is not touched.
final class SignaturePreviewTests: XCTestCase {
    private let signature = "<span style=\"color:#000\">Alex Rivera</span><br><a href=\"https://example.com\">example.com</a>"

    func testTheDocumentHasNoWhitePageAndFollowsTheAppearance() {
        let doc = SignaturePreviewDocument.html(signature)
        XCTAssertFalse(doc.contains("padding:6px 8px;background:#fff"))
        XCTAssertFalse(doc.contains("html{margin:0;padding:0;background:#fff}"))
        XCTAssertFalse(doc.contains("content=\"light\""), "no light-only colour scheme")
        XCTAssertTrue(doc.contains("background:transparent"))
        XCTAssertTrue(doc.contains(HTMLBodyDarkMode.injectedCSS(fontScale: 1)), "the reading pane's dark rule")
        XCTAssertTrue(doc.contains("@media (prefers-color-scheme: dark)"))
        XCTAssertTrue(doc.contains(signature), "the signature HTML is embedded as it is")
    }

    func testTheOutgoingBlockIsTheSameBytes() {
        // Golden: the display rule adds nothing to the HTML that is sent.
        let block = ComposeSignature.htmlBlock(innerHTML: signature)
        XCTAssertEqual(block, "<div class=\"gmail_signature\" data-smartmail=\"gmail_signature\">-- <br>"
            + signature + "</div>")
        XCTAssertFalse(block.contains(HTMLBodyDarkMode.fgOnDarkClass))
        XCTAssertFalse(block.contains("prefers-color-scheme"))
        // Building the display document leaves the source string alone.
        _ = SignaturePreviewDocument.html(block)
        XCTAssertEqual(block, ComposeSignature.htmlBlock(innerHTML: signature))
    }

    /// The compose block takes its content's height again when the width
    /// changes, and its page has no scroll bar. Measured once at load, the
    /// height went stale: with "Show scroll bars: Always" WebKit drew a
    /// scroller beside the signature; with overlay scrollers (CI) the last
    /// lines were cut, which the height check below catches.
    @MainActor
    func testTheComposeBlockFollowsItsContentWithNoScrollBar() async throws {
        let title = String(repeating: "Associate Professor of Software Engineering ", count: 3)
        let html = ComposeSignature.htmlBlock(
            innerHTML: "<b>Alex Rivera</b><br>\(title)<hr><a href=\"https://example.com\">example.com</a>")
        let host = NSHostingView(rootView: ComposeSignatureBlock(html: html, text: "Alex Rivera"))
        host.sizingOptions = []
        host.frame = NSRect(x: 0, y: 0, width: 480, height: 600)
        let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 480, height: 600),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        defer { withExtendedLifetime(window) {} }
        window.contentView?.addSubview(host)

        let wide = try await contentHeightOnceFitted(host)
        host.setFrameSize(NSSize(width: 240, height: 600))
        let narrow = try await contentHeightOnceFitted(host)
        XCTAssertGreaterThan(narrow, wide, "the title wraps onto more lines")

        let page = try XCTUnwrap(webView(in: host))
        let style = try await page.evaluateJavaScript(
            "getComputedStyle(document.documentElement).getPropertyValue('scrollbar-width')") as? String
        XCTAssertEqual(style, "none", "no scroll bar, in either scroller style")
        let scrollerWidth = try await page.evaluateJavaScript(
            "window.innerWidth - document.documentElement.clientWidth") as? NSNumber
        XCTAssertEqual(scrollerWidth?.doubleValue, 0, "no width taken by a scroller")
    }

    /// The page's height once the web view's frame matches it (within 1 pt).
    @MainActor
    private func contentHeightOnceFitted(_ host: NSView) async throws -> Double {
        let deadline = Date().addingTimeInterval(10)
        var last = "no web view"
        while Date() < deadline {
            host.layoutSubtreeIfNeeded()
            if let page = webView(in: host),
               let content = (try? await page.evaluateJavaScript(
                   "Math.ceil(document.body.getBoundingClientRect().height)") as? NSNumber)?.doubleValue {
                if abs(Double(page.frame.height) - content) <= 1 { return content }
                last = "frame \(page.frame.height), content \(content)"
            }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTFail("the frame never took the content's height: \(last)")
        return 0
    }

    @MainActor
    private func webView(in view: NSView) -> WKWebView? {
        if let page = view as? WKWebView { return page }
        return view.subviews.lazy.compactMap { self.webView(in: $0) }.first
    }
}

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

    /// The page reports its content's height again when the width changes,
    /// and has no scroll bar. Measured once at load, the height went stale:
    /// with "Show scroll bars: Always" WebKit drew a scroller beside the
    /// signature; with overlay scrollers (CI) the last lines were cut.
    @MainActor
    func testThePageReportsItsHeightAtEachWidthWithNoScrollBar() async throws {
        let title = String(repeating: "Associate Professor of Software Engineering ", count: 3)
        let html = ComposeSignature.htmlBlock(
            innerHTML: "<b>Alex Rivera</b><br>\(title)<hr><a href=\"https://example.com\">example.com</a>")
        var reported: CGFloat = 0
        let preview = SignaturePreview(html: html, maxHeight: ComposeSignatureBlock.maxHeight,
                                       height: Binding(get: { reported }, set: { reported = $0 }))
        let coordinator = SignaturePreview.Coordinator(preview)
        let page = SignaturePreview.webView(coordinator: coordinator)
        page.frame = NSRect(x: 0, y: 0, width: 480, height: 40)
        let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 600, height: 400),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        defer { withExtendedLifetime(window) {} }
        window.contentView?.addSubview(page)
        coordinator.load(html, into: page)

        let wide = try await contentHeight(of: page, reported: { reported })
        page.setFrameSize(NSSize(width: 240, height: 40))
        let narrow = try await contentHeight(of: page, reported: { reported })
        XCTAssertGreaterThan(narrow, wide, "the title wraps onto more lines")

        let style = try await page.evaluateJavaScript(
            "getComputedStyle(document.documentElement).getPropertyValue('scrollbar-width')") as? String
        XCTAssertEqual(style, "none", "no scroll bar, in either scroller style")
        let scrollerWidth = try await page.evaluateJavaScript(
            "window.innerWidth - document.documentElement.clientWidth") as? NSNumber
        XCTAssertEqual(scrollerWidth?.doubleValue, 0, "no width taken by a scroller")
    }

    /// The content's height once the page is laid out at the view's width
    /// and the coordinator has reported that height (within 1 pt).
    @MainActor
    private func contentHeight(of page: WKWebView, reported: () -> CGFloat) async throws -> Double {
        let deadline = Date().addingTimeInterval(10)
        var last = "nothing measured"
        while Date() < deadline {
            let values = try? await page.evaluateJavaScript(
                "[window.innerWidth, Math.ceil(document.body.getBoundingClientRect().height)]") as? [NSNumber]
            if let values, values.count == 2 {
                let (inner, content) = (values[0].doubleValue, values[1].doubleValue)
                // content > 0: not the blank page before the load commits.
                if content > 0, abs(inner - Double(page.frame.width)) <= 1,
                   abs(Double(reported()) - content) <= 1 {
                    return content
                }
                last = "width \(inner) for \(page.frame.width), content \(content), reported \(reported())"
            }
            try await Task.sleep(nanoseconds: 50_000_000)
        }
        XCTFail("the reported height never matched the content: \(last)")
        return 0
    }
}

import Foundation

/// The page behind the compose window's signature and the Settings preview
/// (`SignaturePreview`), a pure string so a test can read it.
enum SignaturePreviewDocument {
    static let heightHandlerName = "signatureHeight"

    /// App script (page scripts stay off): the body's own height (not the
    /// viewport's, so it can shrink), at load and whenever it changes, as when
    /// a new width wraps the text again.
    static let heightReportJS = "new ResizeObserver(function(){window.webkit.messageHandlers."
        + "\(heightHandlerName).postMessage(Math.ceil(document.body.getBoundingClientRect().height))})"
        + ".observe(document.body)"

    static func html(_ html: String) -> String {
        let csp = HTMLBodyCSP.metaTag(allowRemoteImages: false)
            .replacingOccurrences(of: "img-src data: cid:", with: "img-src 'none'")
        // After the reading pane's sheet (same specificity, later wins): the
        // signature's own size and, in light, Gmail's text and link colours.
        // No scroll bar of its own, as in Gmail: with "Show scroll bars:
        // Always" WebKit drew one whenever the page outgrew the frame.
        let style = HTMLBodyDarkMode.injectedCSS(fontScale: 1)
            + "html{margin:0;padding:0;background:transparent;scrollbar-width:none}"
            + "body{margin:0;padding:6px 8px;background:transparent;color:#222;"
            + "font:13px Arial,Helvetica,sans-serif}a{color:#1155cc}"
        return "<!doctype html><html><head><meta charset=\"utf-8\">\(csp)"
            // The class gives the signature the reading pane's dark rule for it.
            + "<style>\(style)</style></head><body><div class=\"gmail_signature\">\(html)</div></body></html>"
    }
}

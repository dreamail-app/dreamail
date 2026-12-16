import SwiftUI
import WebKit

/// A signature as it will be sent, drawn like the body of a message: on
/// the surface behind it (no white page), in the body's text colour and
/// link colour, in light and dark appearance alike. In dark the reading
/// pane's rule applies (`HTMLBodyDarkMode`): text is forced light and links
/// blue, so authored text colours do not show there; in light they do.
/// Display only: the HTML that goes out is not touched.
///
/// No page script, nothing remote (`HTMLBodyCSP` with no image source; the
/// HTML was already rebuilt by `SignatureHTML`, which drops images), no
/// navigation: a click on a link does nothing.
struct SignaturePreview: NSViewRepresentable {
    /// Rebuilt signature HTML (or the rendered Markdown of a local one).
    let html: String
    var maxHeight: CGFloat = 160
    @Binding var height: CGFloat

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> WKWebView {
        let view = Self.webView(coordinator: context.coordinator)
        context.coordinator.load(html, into: view)
        return view
    }

    /// The page view, wired to `coordinator`; outside `makeNSView` so a test
    /// can build it.
    static func webView(coordinator: Coordinator) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        // App script (page scripts stay off): per-element contrast, as in the reading pane.
        config.userContentController.addUserScript(WKUserScript(
            source: HTMLBodyDarkMode.applyContrastJS, injectionTime: .atDocumentEnd,
            forMainFrameOnly: true))
        config.userContentController.addUserScript(WKUserScript(
            source: SignaturePreviewDocument.heightReportJS, injectionTime: .atDocumentEnd,
            forMainFrameOnly: true))
        config.userContentController.add(coordinator,
                                         name: SignaturePreviewDocument.heightHandlerName)
        let view = PreviewWebView(frame: .zero, configuration: config)
        view.navigationDelegate = coordinator
        view.setValue(false, forKey: "drawsBackground")
        view.setAccessibilityElement(false)
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.load(html, into: view)
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
        var parent: SignaturePreview
        private var loaded: String?

        init(_ parent: SignaturePreview) { self.parent = parent }

        func load(_ html: String, into view: WKWebView) {
            guard loaded != html else { return }
            loaded = html
            view.loadHTMLString(SignaturePreviewDocument.html(html), baseURL: nil)
        }

        /// Only the page DreaMail loads (`loadHTMLString` with no base URL
        /// is about:blank); a click, a drop or anything else is cancelled.
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                     decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
            let url = action.request.url?.absoluteString ?? ""
            let initial = action.navigationType == .other
                && action.targetFrame?.isMainFrame == true
                && (url.isEmpty || url == "about:blank")
            decisionHandler(initial ? .allow : .cancel)
        }

        /// Measured once at load, the height went stale when the width
        /// changed later, and the page scrolled inside its frame.
        func userContentController(_ userContentController: WKUserContentController,
                                   didReceive message: WKScriptMessage) {
            guard message.frameInfo.isMainFrame, let h = message.body as? Double else { return }
            let next = min(CGFloat(h), parent.maxHeight)
            if abs(next - parent.height) > 0.5 { parent.height = next }
        }
    }
}

/// A preview box that takes the height of its content (up to a limit).
struct SignaturePreviewBox: View {
    let html: String
    @State private var height: CGFloat = 40

    var body: some View {
        SignaturePreview(html: html, height: $height)
            .frame(height: height)
            .frame(maxWidth: 440, alignment: .leading)
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(.separator))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Preview as sent")
    }
}

/// The signature in the compose window: shown once, as it is sent, with
/// no label and no frame, as plain text on the card's own surface (Gmail).
/// Read-only; its content's height down to `minHeight` as the card's room
/// allows, scrolling inside past that (no scroll bar drawn).
struct ComposeSignatureBlock: View {
    let html: String
    /// The signature's text, for VoiceOver: it is not in the editor.
    let text: String
    /// Only a guard: the whole signature shows, as in Gmail, where the card
    /// has room (240 cut a tall one with no sign of the rest).
    static let maxHeight: CGFloat = 2000
    /// About three lines.
    static let minHeight: CGFloat = 60
    @State private var height: CGFloat = 40

    var body: some View {
        SignaturePreview(html: html, maxHeight: Self.maxHeight, height: $height)
            .frame(minHeight: min(height, Self.minHeight), maxHeight: height)
            .frame(maxWidth: 480, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Signature")
            .accessibilityValue(text)
            .accessibilityIdentifier("compose.richSignature")
    }
}

/// No context menu: "Open Link" or "Download Linked File" would reach past
/// the preview's no-navigation rule.
///
/// Not a drop target either: a file or link dropped on it is refused (the
/// web view would otherwise try to open it) instead of being taken here.
private final class PreviewWebView: WKWebView {
    override init(frame: CGRect, configuration: WKWebViewConfiguration) {
        super.init(frame: frame, configuration: configuration)
        unregisterDraggedTypes()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        unregisterDraggedTypes()
    }

    override func registerForDraggedTypes(_ newTypes: [NSPasteboard.PasteboardType]) {}

    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        menu.removeAllItems()
    }
}

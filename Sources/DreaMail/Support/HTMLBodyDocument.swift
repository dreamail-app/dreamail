import Foundation

/// Assembles the document string loaded into the message-pane `WKWebView`.
///
/// The trusted head (CSP `<meta>` + DreaMail `<style>`) is always a synthetic
/// wrapper placed *before the first byte of message markup* — never injected
/// into it. Two payload shapes arrive from Gmail, both wrapped identically:
/// - **Fragments** — body markup only (common for plain/simple mail).
/// - **Complete documents** — full `<!DOCTYPE html>…` (common for
///   transactional / marketing templates).
///
/// Earlier revisions injected the CSP into a complete document's existing
/// `<head>` so author head chrome kept its position. That scanner had to
/// agree with the HTML parser about where the real head is, and a decoy
/// `<head>` inside containers it didn't model — `<template>`, `<iframe>`
/// fallback, `<noscript>` (parsed as markup here because content JS is
/// disabled), `<plaintext>`, SVG/MathML breakout — misdirected the meta into
/// inert content, leaving the message with no CSP at all (Ask-policy remote
/// content bypass). Wrapping is structurally immune: the synthetic head is
/// parsed first, author `<html>`/`<head>` tokens inside the body are ignored
/// by the parser, and author `<style>` elements still apply document-wide
/// wherever they appear, so templates keep their look. A second,
/// attacker-supplied CSP meta can only tighten the effective policy, never
/// loosen it.
enum HTMLBodyDocument {
    /// Build the final HTML string for `loadHTMLString`.
    ///
    /// - Parameters:
    ///   - html: Message body HTML (fragment or complete document) — untrusted.
    ///   - cspMeta: CSP `<meta http-equiv=…>` tag from `HTMLBodyCSP`.
    ///   - styleCSS: Stylesheet *contents* (no outer `<style>` tags) from
    ///     `HTMLBodyDarkMode.injectedCSS` (includes layout image rules).
    ///
    /// Kept as the render call sites' entry point so the name documents the
    /// step ("assemble the document"); `trustedWrapper` is the fail-closed
    /// form blockers/pre-render name directly. Both are one behavior — do not
    /// add a third assembly path.
    static func assemble(html: String, cspMeta: String, styleCSS: String) -> String {
        trustedWrapper(html: html, cspMeta: cspMeta, styleCSS: styleCSS)
    }

    /// Trusted head ahead of untrusted markup. The wrapper's head position
    /// cannot be influenced by message markup, so the CSP always applies —
    /// this is also the fail-closed path used when WebKit's remote-image
    /// content rule cannot be prepared.
    ///
    /// With the allowed CSP, protocol-relative image URLs get the `https:`
    /// scheme first (`RemoteImageHTML.upgradingInsecureImageURLs`): `//host/…`
    /// has no base to resolve against (`about:blank`). `http:` ones are
    /// upgraded by that CSP's `upgrade-insecure-requests`. Tracking pixels
    /// leave the document in the same pass (`TrackingPixels`, unless turned
    /// off). The blocked variant loads no remote image, so it is not scanned.
    /// `<link>` elements leave both variants (`removingLinkElements`), after
    /// that pass so no tag can form where a pixel was taken out. DNS
    /// prefetching is turned off ahead of the markup, which cannot turn it
    /// back on: a link's host is looked up only when it is clicked.
    static func trustedWrapper(html: String, cspMeta: String, styleCSS: String) -> String {
        let styleTag = "<style>\n\(styleCSS)\n</style>"
        let body = removingLinkElements(HTMLBodyCSP.allowsRemoteImages(cspMeta)
            ? RemoteImageHTML.upgradingInsecureImageURLs(in: html) : html)
        return "<html><head>\(cspMeta)\(noDNSPrefetch)\(styleTag)</head><body>\(body)</body></html>"
    }

    static let noDNSPrefetch = "<meta http-equiv=\"x-dns-prefetch-control\" content=\"off\">"

    /// The markup without `<link>` tags. WebKit opens a connection for
    /// `rel=preconnect` whatever the CSP and the content rules say, so a
    /// sender would learn that a message was shown with its images blocked,
    /// or pre-rendered unopened. A message has no other use for `<link>`: the
    /// CSP refuses its style sheets, icons and preloads (Gmail drops them
    /// too). Replaced by a space, so no tag can form across a removed one;
    /// an unclosed one runs to the end, as it would close on the wrapper's
    /// `</body>`.
    static func removingLinkElements(_ html: String) -> String {
        guard html.range(of: "<link", options: .caseInsensitive) != nil else { return html }
        return html.replacingOccurrences(of: #"<link\b[^>]*>?"#, with: " ",
                                         options: [.regularExpression, .caseInsensitive])
    }
}

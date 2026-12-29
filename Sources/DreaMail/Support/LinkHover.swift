import Foundation
import SwiftUI
import WebKit

/// What a link in a message shows on hover: the real destination, as the
/// status bar of a browser does under Gmail web. The host is what the
/// reader must trust, so it is separate (bold) from the rest (dimmed).
struct LinkHoverLabel: Equatable {
    /// Dimmed text before the host: the scheme when it is not `https`.
    var prefix = ""
    /// Bold: the real host (no user info), or the address of a `mailto:`.
    var host = ""
    /// Dimmed: port, path, query. Truncated in the middle when long.
    var rest = ""
    /// The link text names another site (`DeceptiveLink`): the pill warns.
    var deceptive = false

    static let maxRest = 72
    /// Input bound; the page script cuts at the same length.
    static let maxInput = 2048

    /// Nil for no link (empty). A scheme that is not web or mail
    /// (`javascript:`, `data:`, ...) is shown as written, all in `rest`.
    static func parse(_ raw: String, text: String = "") -> LinkHoverLabel? {
        guard var label = parseURL(raw) else { return nil }
        label.deceptive = DeceptiveLink.isDeceptive(text: text, href: String(raw.prefix(maxInput)))
        return label
    }

    private static func parseURL(_ raw: String) -> LinkHoverLabel? {
        // Control and format scalars (bidi overrides) could reorder the text.
        let text = String(String.UnicodeScalarView(raw.prefix(maxInput).unicodeScalars.filter {
            $0.properties.generalCategory != .control && $0.properties.generalCategory != .format
        }))
        guard !text.isEmpty else { return nil }
        guard let comps = URLComponents(string: text), let scheme = comps.scheme?.lowercased() else {
            return LinkHoverLabel(rest: middleTruncated(text))
        }
        switch scheme {
        case "mailto":
            let address = comps.percentEncodedPath.removingPercentEncoding ?? comps.path
            return LinkHoverLabel(host: headTruncated(displayAddress(address)))
        case "http", "https", "ftp":
            guard let host = comps.host, let shown = displayHost(host) else {
                return LinkHoverLabel(rest: middleTruncated(text))
            }
            var rest = comps.port.map { ":\($0)" } ?? ""
            rest += comps.percentEncodedPath
            if let q = comps.percentEncodedQuery { rest += "?" + q }
            if let f = comps.percentEncodedFragment { rest += "#" + f }
            return LinkHoverLabel(
                prefix: scheme == "https" ? "" : scheme + "://",
                host: headTruncated(shown), rest: middleTruncated(rest))
        default:
            return LinkHoverLabel(rest: middleTruncated(text))
        }
    }

    /// Punycode when a label looks Latin but is not (`imitatesLatin`:
    /// `аpple.com` with a Cyrillic а); a plain IDN (`münchen.de`) stays
    /// readable. Nil for an empty host, or one to encode that cannot be.
    static func displayHost(_ host: String) -> String? {
        let lower = host.lowercased()
        guard !lower.utf8.allSatisfy({ $0 < 0x80 }) else { return lower.isEmpty ? nil : lower }
        let labels = lower.split(separator: ".").map { String($0).precomposedStringWithCanonicalMapping }
        // `xn--p1ai` is `рф`: not a Latin top-level domain.
        let latinTLD = labels.last.map { $0.utf8.allSatisfy { $0 < 0x80 } && !$0.hasPrefix("xn--") } ?? false
        let imitates = labels.enumerated().contains { index, label in
            imitatesLatin(label, wholeLabel: latinTLD || index == labels.count - 1)
        }
        return imitates ? ChatLinkRule.asciiHost(lower.precomposedStringWithCanonicalMapping) : lower
    }

    /// An address, or any text that may hold one (a display name, a whole
    /// header), as it is shown: every domain after an `@` as `displayHost`
    /// gives it. Bidirectional controls, which could reorder the text around
    /// the address, are dropped. Display only: actions, stored text and text
    /// that leaves the app keep the real address.
    static func displayAddress(_ text: String) -> String {
        // Runs for each row: plain ASCII is returned as it is.
        guard !text.utf8.allSatisfy({ $0 < 0x80 }) else { return text }
        // Scalars, not characters: a combining mark after the `@` would hide it.
        let parts = text.unicodeScalars.split(separator: "@", omittingEmptySubsequences: false)
        func plain(_ s: Substring.UnicodeScalarView) -> String {
            String(String.UnicodeScalarView(s.filter { !$0.properties.isBidiControl }))
        }
        return parts.enumerated().map { index, part in
            guard index > 0 else { return plain(part) }
            let domain = part.prefix { !" \t\r\n<>()\"',;:".unicodeScalars.contains($0) }
            return displayDomain(String(domain)) + plain(part[domain.endIndex...])
        }.joined(separator: "@")
    }

    /// `displayHost` for a domain that may be malformed: one that imitates
    /// Latin letters and has no ASCII form shows `�` for each of them.
    static func displayDomain(_ domain: String) -> String {
        guard !domain.utf8.allSatisfy({ $0 < 0x80 }) else { return domain }
        return displayHost(domain)
            ?? String(String.UnicodeScalarView(domain.unicodeScalars.map { $0.isASCII ? $0 : "\u{FFFD}" }))
    }

    /// Whether a lowercased, precomposed label can pass for a Latin one: it
    /// mixes alphabets, holds a character no domain has (invisible,
    /// punctuation such as `∕`, a compatibility form such as `ｐ` or `𝐩`, a dot
    /// put above an `i`) or, with `wholeLabel`, all its letters are
    /// `latinLookalikes`.
    private static func imitatesLatin(_ label: String, wholeLabel: Bool) -> Bool {
        guard !label.utf8.allSatisfy({ $0 < 0x80 }) else { return false }
        // Catalan `l·l` is the one honest use of `·`.
        let label = label.replacingOccurrences(of: "l·l", with: "ll")
        let scalars = label.unicodeScalars
        if scalars.contains(where: { $0.value == 0x307 || (!$0.isASCII && isOutsideDomains($0)) }) { return true }
        if scripts(of: label).count > 1 { return true }
        func asciiCount(_ s: String) -> Int { s.unicodeScalars.count(where: \.isASCII) }
        if asciiCount(label.precomposedStringWithCompatibilityMapping) > asciiCount(label) { return true }
        guard wholeLabel else { return false }
        // Decomposed: `ё` counts as `е`.
        let letters = label.decomposedStringWithCanonicalMapping.unicodeScalars.filter(\.properties.isAlphabetic)
        return !letters.isEmpty && letters.allSatisfy(latinLookalikes.contains)
    }

    private static func isOutsideDomains(_ s: Unicode.Scalar) -> Bool {
        if s.properties.isDefaultIgnorableCodePoint { return true }
        switch s.properties.generalCategory {
        case .lowercaseLetter, .uppercaseLetter, .titlecaseLetter, .modifierLetter, .otherLetter,
             .nonspacingMark, .spacingMark, .decimalNumber: return false
        default: return s.value != 0x30FB // The Japanese `・`.
        }
    }

    /// Lower-case letters drawn as a Latin one: Cyrillic, Greek, Armenian.
    /// As Chrome, a label made only of these under a Latin top-level domain
    /// is shown in punycode (`аррӏе.com`).
    /// shortcut: near misses (`п` for n, `г` for r) and other alphabets are
    /// left out, so that ordinary words stay readable; add a letter when a
    /// real imitation uses it.
    private static let latinLookalikes = Set(
        ("\u{430}\u{441}\u{501}\u{435}\u{4BB}\u{456}\u{458}\u{4CF}\u{43E}\u{440}\u{51B}\u{455}\u{51D}\u{445}\u{443}\u{475}\u{461}" // а с ԁ е һ і ј ӏ о р ԛ ѕ ԝ х у ѵ ѡ
            + "\u{3B1}\u{3B9}\u{3BA}\u{3BD}\u{3BF}\u{3C1}\u{3C5}\u{3C7}\u{3B3}\u{3F3}" // α ι κ ν ο ρ υ χ γ ϳ
            + "\u{578}\u{57D}\u{570}\u{581}\u{585}\u{566}\u{575}").unicodeScalars) // ո ս հ ց օ զ յ

    /// The alphabets of a label's letters. Chinese, Japanese and Korean
    /// writing counts as one, and so does Ethiopic, each spread over many
    /// blocks; any other block of 256 is its own.
    private static func scripts(of label: String) -> Set<Int> {
        var found = Set<Int>()
        for s in label.unicodeScalars where s.properties.isAlphabetic {
            switch s.value {
            case 0x41...0x5A, 0x61...0x7A, 0xC0...0x24F, 0x1E00...0x1EFF: found.insert(0)
            case 0x370...0x3FF, 0x1F00...0x1FFF: found.insert(1)
            case 0x400...0x52F: found.insert(2)
            case 0x1100...0x11FF, 0x3005...0x9FFF, 0xAC00...0xD7FF, 0xF900...0xFAFF, 0x20000...0x3FFFF:
                found.insert(3)
            case 0x1200...0x139F: found.insert(4)
            default: found.insert(5 + Int(s.value >> 8))
            }
        }
        return found
    }

    static let maxHost = 60

    /// Keeps the END of a host: the registrable domain is what matters.
    static func headTruncated(_ s: String, limit: Int = maxHost) -> String {
        s.count > limit ? "…" + s.suffix(limit) : s
    }

    static func middleTruncated(_ s: String, limit: Int = maxRest) -> String {
        guard s.count > limit else { return s }
        let head = (limit - 1) / 2 + 1, tail = limit - 1 - head
        return String(s.prefix(head)) + "…" + String(s.suffix(tail))
    }
}

/// The link under the pointer in the open message, or nil. One value for the
/// app: there is one pointer.
@MainActor @Observable
final class LinkHoverState {
    static let shared = LinkHoverState()
    var label: LinkHoverLabel?
}

/// Receives the hovered URL from `script` (WKWebView on macOS has no public
/// mouse-over callback). Content JavaScript is off for the message; this is
/// an app-injected user script.
final class LinkHoverHandler: NSObject, WKScriptMessageHandler {
    static let handlerName = "mmLinkHover"

    static let script = """
    (function(){
      var h=null;
      try{ h=window.webkit.messageHandlers.\(handlerName); }catch(e){}
      if(!h) return;
      function post(v){ try{ h.postMessage(v); }catch(e){} }
      document.addEventListener('mouseover',function(e){
        var t=e.target, a=t&&t.closest?t.closest('a[href]'):null;
        var u=a&&typeof a.href==='string'?a.href:'';
        var x=a?String(a.textContent||'').slice(0,\(LinkHoverLabel.maxInput)):'';
        post([u.slice(0,\(LinkHoverLabel.maxInput)),x]);
      },true);
      document.addEventListener('mouseout',function(e){ if(!e.relatedTarget) post(''); },true);
    })();
    """

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame else { return }
        let parts = (message.body as? [Any])?.compactMap { $0 as? String } ?? [message.body as? String ?? ""]
        let label = LinkHoverLabel.parse(parts.first ?? "", text: parts.count > 1 ? parts[1] : "")
        Task { @MainActor in LinkHoverState.shared.label = label }
    }
}

/// Bottom-left pill of the reading pane, as the browser status bar.
struct LinkHoverPill: View {
    private let state = LinkHoverState.shared

    var body: some View {
        if let label = state.label {
            // The host keeps its end (the real domain); the rest gives way first.
            HStack(spacing: 0) {
                if label.deceptive {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .padding(.trailing, 4)
                }
                Text(label.prefix).foregroundStyle(.secondary).lineLimit(1)
                Text(label.host).bold().lineLimit(1).truncationMode(.head)
                    .layoutPriority(1)
                Text(label.rest).foregroundStyle(.secondary).lineLimit(1)
                    .truncationMode(.middle)
            }
                .font(.system(size: 12))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(.separator))
                .padding(8)
                .allowsHitTesting(false)
                .accessibilityIdentifier("linkHoverPill")
                .accessibilityLabel((label.deceptive ? "Suspicious link, goes to " : "")
                    + label.prefix + label.host + label.rest)
        }
    }
}

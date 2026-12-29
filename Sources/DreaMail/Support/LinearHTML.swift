import Foundation

/// Replacements over a sender's markup in time linear in its length. A
/// pattern that ends at a `>`, a `-->` or a closing tag reads to the end of
/// the body again from every opening one that has none, so its time grows
/// with the square of the length. These give the same result and look no
/// further than the last closing one.
///
/// White space here is `[\s]*`, not `\s*`: ICU repeats a set in place, and
/// anything else on its stack, which a run of some hundred thousand fills.
/// The whole search then finds nothing, without an error.
enum LinearHTML {
    /// What `open[\s\S]*?close` matches. Both parts end at a `>`, or have
    /// none (`<!--`).
    struct Span {
        let open: NSRegularExpression
        let close: NSRegularExpression
    }

    static let style = element("style")
    static let script = element("script")
    static let head = element("head")
    static let title = element("title")
    static let comment = span("<!--", "-->")

    private static func element(_ name: String) -> Span {
        span("<\(name)\\b[^>]*>", "</\(name)[\\s]*>")
    }

    private static func span(_ open: String, _ close: String) -> Span {
        // Literal patterns: a compile failure is a programmer error.
        Span(open: try! NSRegularExpression(pattern: open, options: .caseInsensitive),
             close: try! NSRegularExpression(pattern: close, options: .caseInsensitive))
    }

    /// Each `span`, contents included, replaced. One that is not closed
    /// stays as it is.
    static func replacing(_ span: Span, in html: String, with replacement: String) -> String {
        let range = throughLastTag(html)
        let opens = span.open.matches(in: html, range: range).map(\.range)
        guard !opens.isEmpty else { return html }
        let ns = html as NSString
        // UTF-16, as the patterns read it: with other than ASCII text in a
        // String, each pattern that runs on the result is slower.
        let out = NSMutableString()
        var copied = 0
        for open in opens where open.location >= copied {
            let from = NSMaxRange(open)
            guard let close = span.close.firstMatch(
                in: html, range: NSRange(location: from, length: range.length - from)) else { break }
            out.append(ns.substring(with: NSRange(location: copied, length: open.location - copied)))
            out.append(replacement)
            copied = NSMaxRange(close.range)
        }
        out.append(ns.substring(from: copied))
        return out as String
    }

    /// The matches of `tag` replaced: a pattern from a `<` to the next `>`.
    static func replacing(_ tag: NSRegularExpression, in html: String, with template: String) -> String {
        tag.stringByReplacingMatches(in: html, range: throughLastTag(html), withTemplate: template)
    }

    /// From the start through the last `>`: no tag ends after it.
    static func throughLastTag(_ html: String) -> NSRange {
        // In UTF-8: NSString reads other than ASCII text backwards slowly.
        let last = html.utf8.lastIndex(of: UInt8(ascii: ">"))
        return NSRange(location: 0, length: last.map { $0.utf16Offset(in: html) + 1 } ?? 0)
    }
}

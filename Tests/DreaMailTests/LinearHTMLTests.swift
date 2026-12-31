import XCTest

/// The scans over a sender's body take time linear in its length, whatever
/// the sender wrote, and give what the patterns they replaced gave. The
/// `legacy*` functions are those patterns, verbatim.
final class LinearHTMLTests: XCTestCase {

    // MARK: - Time

    /// Each took more than 2 seconds before (a body of a few tens of
    /// kilobytes) and takes hundredths of a second now.
    private func assertQuick(_ name: String, file: StaticString = #filePath, line: UInt = #line,
                             _ body: () -> Void) {
        let time = ContinuousClock().measure(body)
        XCTAssertLessThan(time, .seconds(1), name, file: file, line: line)
    }

    private func many(_ piece: String, _ count: Int) -> String { String(repeating: piece, count: count) }

    func testStrippingHTMLIsLinear() {
        assertQuick("elements") { _ = MessageParser.stripHTML(many("<script>", 8_000)) }
        assertQuick("comments") { _ = MessageParser.stripHTML(many("<!--", 10_000)) }
        assertQuick("tags") { _ = MessageParser.stripHTML(many("<", 25_000)) }
        assertQuick("breaks") { _ = MessageParser.stripHTML("<br" + many(" ", 12_000)) }
    }

    func testFindingTheQuoteIsLinear() {
        assertQuick("text") { _ = QuotedReply.splitText("x" + many("\n", 10_000)) }
        assertQuick("compose body") { _ = ComposeQuote.quoteStart(in: "x" + many("\n", 10_000)) }
        assertQuick("tags") { _ = QuotedReply.rawHTMLHead(many("<", 15_000)) }
        assertQuick("blockquotes") { _ = QuotedReply.rawHTMLHead(many("<blockquote ", 4_000)) }
    }

    func testQuotingAndAttachingHTMLIsLinear() {
        assertQuick("elements") { _ = ComposeQuote.sanitizeQuotedHTML(many("<script>", 8_000)) }
        assertQuick("document tags") { _ = ComposeQuote.sanitizeQuotedHTML(many("<html ", 10_000)) }
        assertQuick("images") { _ = ComposeQuote.sanitizeQuotedHTML(many("<img src=cid:a ", 400)) }
        assertQuick("attached styles") { _ = EmbeddedMessage.withoutStyleSheets(many("<style>", 8_000)) }
        assertQuick("attached links") { _ = EmbeddedMessage.withoutStyleSheets(many("<link ", 10_000)) }
    }

    func testInlineImagesAreLinear() {
        let row = AttachmentRow(id: nil, messageId: "m", gmailAttachmentId: "x", filename: "a.png",
                                mimeType: "image/png", size: 1, contentId: "a")
        let shown = "<img src=cid:a>"
        assertQuick("comments") { _ = CIDImageInliner.hiddenIdentities([row], html: shown + many("<!--", 12_000)) }
        assertQuick("images") { _ = CIDImageInliner.hiddenIdentities([row], html: shown + many("<img ", 6_000)) }
        assertQuick("placeholders") {
            _ = ComposeInlineImages.reopened(body: many("[image: ", 8_000), html: nil, contentIds: [])
        }
    }

    func testExportAndLinkTextAreLinear() {
        assertQuick("blocks") { _ = ThreadExporter.stripHTML(many("<p ", 10_000)) }
        assertQuick("anchors") { _ = ThreadExporter.linkifyAnchors(many("<a href=\"x\">", 350)) }
        assertQuick("link text") { _ = ListUnsubscribe.normalizedLinkText(many("<", 25_000)) }
        assertQuick("wrapper tag") { _ = AskAIContext.sanitizeUntrusted("<" + many(" ", 12_000)) }
        assertQuick("addresses") { _ = DiagnosticsReport.scrub(many("a", 20_000)) }
    }

    func testComposeLinksAndMarkdownAreLinear() {
        assertQuick("links") { _ = ComposeLinks.htmlFragment(from: many("https://a.co ", 400)) }
        assertQuick("brackets") { _ = ComposeLinks.htmlFragment(from: many("[", 20_000)) }
        assertQuick("detection, links") { _ = Markdown.looksLikeMarkdown(many("[a](", 450)) }
        assertQuick("detection, blank lines") { _ = Markdown.looksLikeMarkdown(many("\n", 15_000)) }
        assertQuick("detection, underline") { _ = Markdown.looksLikeMarkdown(many("<u>", 5_000)) }
        assertQuick("code spans") { _ = Markdown.toHTML(many("`a` ", 4_000)) }
        assertQuick("list item") { _ = Markdown.toHTML(many(" ", 400_000) + "- a\n- b") }
        assertQuick("math") { _ = Markdown.toHTML(many("$$a\n", 5_000)) }
    }

    // MARK: - Large input

    /// A pattern that runs out of stack on a long run reports no match: a
    /// megabyte of one is still found, and what must go still goes.
    func testAMegabyteRunIsStillMatched() {
        let n = 1_000_000
        XCTAssertEqual(MessageParser.stripHTML("a<style>\(many("x", n))</style>b"), "a b")
        XCTAssertEqual(MessageParser.stripHTML("a<!--\(many("<", n))-->b"), "a b")
        XCTAssertEqual(MessageParser.stripHTML("a<x \(many("<", n))>b"), "ab")
        XCTAssertEqual(MessageParser.stripHTML("a<br\(many(" ", n))>b"), "a\nb")
        XCTAssertEqual(QuotedReply.splitText("Hi\(many("\n", n))On Monday, Bob wrote:\nold")?.head, "Hi")
        XCTAssertEqual(QuotedReply.rawHTMLHead("Hi<div \(many("<", n)) class=\"gmail_quote\">old</div>"), "Hi")
        XCTAssertEqual(QuotedReply.rawHTMLHead("Hi<x \(many("x", n))><blockquote type=cite>old"), "Hi<x \(many("x", n))>")
        XCTAssertEqual(QuotedReply.rawHTMLHead("Hi<x \(many("y", n))<blockquote type=cite>old"), "Hi<x \(many("y", n))")
        XCTAssertEqual(ComposeQuote.sanitizeQuotedHTML("a<img \(many("x", n)) src=cid:y \(many("x", n))>b"), "ab")
        XCTAssertEqual(ThreadExporter.linkifyAnchors("<a \(many("x", n)) href=\"u\">\(many("y", n))</a>"),
                       "[\(many("y", n))](u)")
        XCTAssertEqual(DiagnosticsReport.scrub(many("a", n) + "@example.com"), "<address>")
        XCTAssertEqual(ComposeInlineImages.imageOrder(in: "<img \(many("x", n)) src=cid:y>"), ["y"])

        // What comes after a long run of blanks is not missed either.
        let blanks = many(" ", n)
        XCTAssertEqual(MessageParser.stripHTML("a<style>x</style\(blanks)>b<script>x</script>c"), "a b c")
        XCTAssertEqual(MessageParser.stripHTML("a</p\(blanks)>b"), "a\nb")
        XCTAssertEqual(EmbeddedMessage.withoutStyleSheets("a<style>x</style\(blanks)><style>x</style>b"), "ab")
        XCTAssertEqual(ComposeQuote.sanitizeQuotedHTML("<img src\(blanks)>a<img src=cid:x>b"), "<img src\(blanks)>ab")
        XCTAssertEqual(QuotedReply.rawHTMLHead("<x class\(blanks)>a<x class='gmail_quote'>"), "<x class\(blanks)>a")
        XCTAssertEqual(ComposeInlineImages.imageOrder(in: "<img src\(blanks)><img src=cid:y>"), ["y"])
        XCTAssertFalse(AskAIContext.sanitizeUntrusted("<\(blanks)x</untrusted-mail>").contains("</untrusted-mail>"))
    }

    func testExportOfBlankLinesBeforeACombiningMarkEnds() {
        // In the background: a loop that never ends fails here, and does not
        // hold the suite.
        let ended = expectation(description: "ended")
        DispatchQueue.global().async {
            XCTAssertEqual(ThreadExporter.stripHTML("a\n\n\n\n\u{301}b"), "a\n\n\u{301}b")
            ended.fulfill()
        }
        wait(for: [ended], timeout: 5)
    }

    /// Two million: a repeated group or `{n,}` holds out for longer than
    /// `\s*`. One value of each kind after the run is still masked.
    func testNothingIsLeftUnmaskedAfterAVeryLongRun() {
        let n = 2_000_000
        for run in ["7", "x", "_", " ", "https://example.com/", "password x"] {
            let found = SensitiveValues.find(in: many(run, n / run.count)
                + "\nCard: 4111 1111 1111 1111\nPassword: s3cret-word\nYour code is 482 915\nhttps://example.com/reset?token=ab12cd34ef")
            XCTAssertEqual(Set(found.filter { $0.range.location > n - 20 }.map(\.kind)), [.card, .password, .code, .link], run)
        }
        let key = many("k", 40)
        XCTAssertEqual(DiagnosticsReport.scrub(many("a", n) + " " + key), "<redacted> <redacted>")
        let image = many(" ", n) + "><img src=\"cid:a\">"
        XCTAssertTrue(CIDImageInliner.containsCIDReferences("<img src" + image))
        XCTAssertEqual(CIDImageInliner.referencedIDs(in: "<img src" + image), ["a"])
        XCTAssertTrue(CIDImageInliner.rewrite("<img src" + image, parts: ["a": ("image/png", Data([1]))])
            .hasSuffix("base64,AQ==\">"))
    }

    func testManyCalendarPartsAreLinear() throws {
        let parts = (0..<4_000).flatMap { [calendarPart("\($0).ics", id: nil), calendarPart("\($0).ics", id: "f\($0)")] }
        let message = try message(parts)
        var files: [AttachmentRow] = []
        assertQuick("calendar parts") { files = MessageParser.parse(message, accountId: "me", pgp: false).1 }
        XCTAssertEqual(files.count, 4_000)
    }

    private func calendarPart(_ name: String, id: String?) -> [String: Any] {
        ["mimeType": "text/calendar", "filename": name, "body": id.map { ["attachmentId": $0] } ?? ["data": "QQ"]]
    }

    private func message(_ parts: [[String: Any]]) throws -> GMessage {
        try JSONDecoder().decode(GMessage.self, from: JSONSerialization.data(withJSONObject: [
            "id": "m", "threadId": "t", "payload": ["mimeType": "multipart/mixed", "parts": parts]]))
    }

    // MARK: - Same result

    /// Bodies of up to 14 pieces of markup, well formed or not. Seeded: a
    /// failure repeats.
    private func bodies(of pieces: [String], count: Int = 5_000) -> [String] {
        var state: UInt64 = 42
        func next(_ bound: Int) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((state >> 33) % UInt64(bound))
        }
        return (0..<count).map { _ in (0...next(14)).map { _ in pieces[next(pieces.count)] }.joined() }
    }

    private static let markup = [
        "<", ">", "/>", " ", "\n", "\r\n", "x", "é", "👍", "\"", "'", "<x ", "</p>", "</p ", "<p>", "<br", "<br / >", "/",
        "<style>", "<STYLE a=b", "</style>", "</style >", "</style", "<script>", "<script ", "</script>",
        "<head>", "</head>", "<header>", "<title>", "</title>", "<!--", "-->", "--", "->", "<html>", "</BODY ", "<link ", "<link>",
        "<img ", "<img", " src=cid:a", " src = \"cid:b\"", " src='cid:c", "src=x", "<a ", "<a>", "<abbr ", "</a>", "</A>",
        " href=\"u\"", " href='v'", " href=\"", "data-href=\"w\"", " class=\"gmail_quote\"", "<div ", " class='y gmail_quote", "gmail_quote",
        " id=divRplyFwdMsg", " id=\"", "divRplyFwdMsg", "<blockquote ", "<blockquote", " type=cite", " type=\"cite\"",
    ]

    /// Replies and a newsletter as mail clients write them, also cut in the
    /// middle of a tag.
    private static let realMail: [String] = {
        let outlook = """
            <html xmlns:o="urn:schemas-microsoft-com:office:office"><head>\r
            <meta http-equiv="Content-Type" content="text/html; charset=utf-8">\r
            <style><!--\r
            /* Font Definitions */ p.MsoNormal {margin:0cm; font-family:"Calibri",sans-serif;}\r
            --></style></head>\r
            <body lang="IT"><div class="WordSection1"><p class="MsoNormal">Va bene, è perfetto.<o:p></o:p></p>\r
            <img width="120" src="cid:a" alt="logo > firma"></div><hr tabindex="-1">\r
            <div id="divRplyFwdMsg" dir="ltr"><b>From:</b> Ann &lt;ann@example.com&gt;<br></div><p>old</p></body></html>
            """
        let newsletter = """
            <!DOCTYPE html>\r
            <html><head><title>Novità 👍</title><!--[if gte mso 9]><xml><o:x/></xml><![endif]-->\r
            <style type="text/css">@media (max-width:600px){.a>b{color:red}}</style></head>\r
            <body><!--[if !mso]><!--><div style="display:none">Anteprima</div><!--<![endif]--><table>\r
            <TR><td title="a > b"><a href="https://example.com/c?id=1&amp;u=2" class=btn><b>Offerta</b> &nbsp;d’estate</a><br/>\r
            Testo</td><td><IMG SRC="https://example.com/i.png" alt='x > y' width=1></td></TR>\r
            </table><p><a href='https://example.com/unsubscribe'>Unsubscribe</a></p></body></html>
            """
        let apple = """
            <html><body style="overflow-wrap: break-word;">Grazie!<br><div><br><blockquote type="cite">
            <div>On 1 Jan 2026, at 10:00, Bob &lt;bob@example.com&gt; wrote:</div><br><div>x<img src='cid:b' alt="a>b"></div>
            </blockquote></div><br></body></html>
            """
        let gmail = """
            <div dir="ltr">Ciao 👍🏽</div><br><div class="gmail_quote gmail_quote_container"><div dir="ltr" class="gmail_attr">
            On Mon, Jan 5, 2026 at 10:00 AM Bob &lt;<a href="mailto:bob@example.com">bob@example.com</a>&gt; wrote:<br></div>
            <blockquote class="gmail_quote" style="margin:0px 0px 0px 0.8ex"><div>old</div></blockquote></div>
            """
        return [outlook, newsletter, apple, gmail].flatMap { mail in
            [mail] + stride(from: 0, to: mail.utf16.count, by: 7).map { (mail as NSString).substring(to: $0) }
        }
    }()

    private static var patterns: [String: NSRegularExpression] = [:]

    private static func replaced(_ s: String, _ pattern: String, _ template: String) -> String {
        let regex = patterns[pattern] ?? (try! NSRegularExpression(pattern: pattern, options: .caseInsensitive))
        patterns[pattern] = regex
        return regex.stringByReplacingMatches(
            in: s, range: NSRange(location: 0, length: (s as NSString).length), withTemplate: template)
    }

    func testStripHTMLGivesTheSame() {
        for html in Self.realMail + bodies(of: Self.markup) {
            XCTAssertEqual(MessageParser.stripHTML(html), SyncCPUEquivalenceTests.legacyStripHTML(html), html.debugDescription)
        }
    }

    func testQuotedAndAttachedHTMLGiveTheSame() {
        for html in Self.realMail + bodies(of: Self.markup) {
            var quoted = html
            for tag in ["style", "script", "head", "title"] {
                quoted = Self.replaced(quoted, "<\(tag)\\b[^>]*>[\\s\\S]*?</\(tag)\\s*>", " ")
            }
            quoted = Self.replaced(quoted, #"</?(html|body)\b[^>]*>"#, "")
            quoted = Self.replaced(quoted, #"<img\b[^>]*\bsrc\s*=\s*(['"]?)cid:[^'"\s>]*\1[^>]*/?>"#, "")
            XCTAssertEqual(ComposeQuote.sanitizeQuotedHTML(html), quoted, html.debugDescription)

            var attached = Self.replaced(html, #"<style\b[^>]*>[\s\S]*?</style\s*>"#, "")
            attached = Self.replaced(attached, #"</?(style|link)\b[^>]*>"#, "")
            XCTAssertEqual(EmbeddedMessage.withoutStyleSheets(html), attached, html.debugDescription)
        }
    }

    func testQuoteMarkersAreFoundAtTheSamePlace() throws {
        let marker = try NSRegularExpression(
            pattern: #"<[^>]+class\s*=\s*["'][^"']*gmail_quote"# + "|"
                + #"<[^>]+id\s*=\s*["']?divRplyFwdMsg"# + "|"
                + #"<blockquote[^>]*type\s*=\s*["']?cite"#, options: .caseInsensitive)
        var found = 0
        for html in Self.realMail + bodies(of: Self.markup) {
            let ns = html as NSString
            let old = marker.firstMatch(in: html, range: NSRange(location: 0, length: ns.length))
            XCTAssertEqual(QuotedReply.rawHTMLHead(html), old.map { ns.substring(to: $0.range.location) }, html.debugDescription)
            found += old == nil ? 0 : 1
        }
        XCTAssertGreaterThan(found, 250)
    }

    func testTextQuotesAreFoundAtTheSamePlace() throws {
        let marker = try NSRegularExpression(
            pattern: #"\n+(On .+(\n.+)? wrote:\s*\n|-{2,} ?Forwarded message ?-{2,})"#)
        let pieces = ["\n", "\n\n", "\r", "\r\n", " ", "x", "On ", "On", "\nOn Monday", " Bob", " wrote:", " wrote:\n", "wrote:", "--",
                      "---", "\n---------- Forwarded message ---------", " Forwarded message ", "é", "👍", "\t"]
        var found = 0
        for typed in ["\r\n\nOn Monday Bob wrote:\nold"] + bodies(of: pieces) {
            // The compose body as it is; the reader without `\r`.
            let start = typed.range(of: "\n" + ForwardComposer.marker)
                ?? typed.range(of: #"\n+On .+ wrote:\n"#, options: .regularExpression)
            XCTAssertEqual(ComposeQuote.quoteStart(in: typed), start?.lowerBound, typed.debugDescription)
            let collapsed = ComposeQuote.collapsed(typed), old = Self.legacyCollapsed(typed, start: start?.lowerBound)
            XCTAssertEqual(collapsed?.head, old?.head, typed.debugDescription)
            XCTAssertEqual(collapsed?.tail, old?.tail, typed.debugDescription)

            let text = typed.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
            let ns = text as NSString
            let cut = marker.firstMatch(in: text, range: NSRange(location: 0, length: ns.length))?.range.location
            let head = cut.map { ns.substring(to: $0).trimmingCharacters(in: .whitespacesAndNewlines) }
            let split = QuotedReply.splitText(text)
            XCTAssertEqual(split?.head, head.flatMap { $0.isEmpty ? nil : $0 }, text.debugDescription)
            if let split, let cut { XCTAssertEqual(split.tail, ns.substring(from: cut), text.debugDescription) }
            found += split == nil ? 0 : 1
        }
        XCTAssertGreaterThan(found, 250)
    }

    func testExportedLinksGiveTheSame() {
        for html in Self.realMail + bodies(of: Self.markup) {
            XCTAssertEqual(ThreadExporter.linkifyAnchors(html), Self.legacyLinkifyAnchors(html), html.debugDescription)
        }
    }

    func testExportedTextGivesTheSame() {
        // One difference, on purpose: `</script >` and `</style >` close
        // their element as in a browser, so its contents do not show.
        for html in Self.realMail + bodies(of: Self.markup.filter { $0 != "</style >" && $0 != "</style" }) {
            var s = Self.legacyLinkifyAnchors(html)
            for tag in ["br", "p", "div", "tr", "li", "h1", "h2", "h3", "h4", "h5", "h6"] {
                s = Self.replaced(s, #"</?\#(tag)\b[^>]*>"#, "\n")
            }
            s = Self.replaced(s, #"<script\b[^>]*>[\s\S]*?</script>"#, "")
            s = Self.replaced(s, #"<style\b[^>]*>[\s\S]*?</style>"#, "")
            s = Self.replaced(s, "<[^>]+>", "").decodingHTMLEntities()
            while s.contains("\n\n\n") { s = s.replacingOccurrences(of: "\n\n\n", with: "\n\n") }
            XCTAssertEqual(ThreadExporter.stripHTML(html), s.trimmingCharacters(in: .whitespacesAndNewlines),
                           html.debugDescription)
        }
        XCTAssertEqual(ThreadExporter.stripHTML("a<style>p{}</style >b"), "ab")
    }

    func testInlineImagesGiveTheSame() throws {
        let image = try NSRegularExpression(
            pattern: #"<img\b[^>]*?\bsrc\s*=\s*(['"]?)cid:([^'"\s>]+)\1"#, options: .caseInsensitive)
        let source = try NSRegularExpression(
            pattern: #"(src\s*=\s*)(['"]?)cid:([^'"\s>]+)\2"#, options: .caseInsensitive)
        let parts: [String: (mimeType: String, data: Data)] = ["a": ("image/png", Data([1])), "b": ("image/gif", Data([2, 3]))]
        for html in Self.realMail + bodies(of: Self.markup) {
            let ns = html as NSString
            let all = NSRange(location: 0, length: ns.length)
            XCTAssertEqual(ComposeInlineImages.imageOrder(in: html), image.matches(in: html, range: all)
                .map { CIDImageInliner.normalize(ns.substring(with: $0.range(at: 2))) }, html.debugDescription)

            let result = NSMutableString(string: html)
            for match in source.matches(in: html, range: all).reversed() {
                guard let part = parts[CIDImageInliner.normalize(ns.substring(with: match.range(at: 3)))] else { continue }
                result.replaceCharacters(in: match.range, with: ns.substring(with: match.range(at: 1))
                    + "\"\(CIDImageInliner.dataURI(mimeType: part.mimeType, data: part.data))\"")
            }
            XCTAssertEqual(CIDImageInliner.rewrite(html, parts: parts), result as String, html.debugDescription)
        }
    }

    func testMarkdownIsDetectedTheSame() throws {
        let link = try NSRegularExpression(pattern: #"\[([^\]]*)\]\(([^)\s]+)\)"#)
        // No other Markdown in the pieces: only the four patterns decide.
        let patterns = [#"(<u>)([^\n]+?)(</u>)"#, #"\[.+?\]\(.+?\)"#, #"(?m)^(\s*[-*+])\s+\S.*\n(\s*[-*+])\s+\S"#,
                        #"(?m)^(\s*\d+\.)\s+\S.*\n(\s*\d+\.)\s+\S"#]
        var detected = 0
        for text in bodies(of: ["<u>", "</u>", "[", "]", "](", ")", "a", "é", " ", "\t", "\n", "\n\n", "\r", "\u{2028}",
                                "- ", "-", "\n- a", "\n - b", "+ ", "1. ", "\n2. c", "3", "."]) where !text.contains("  ") {
            let old = patterns.contains { text.range(of: $0, options: .regularExpression) != nil }
            XCTAssertEqual(Markdown.looksLikeMarkdown(text), old, text.debugDescription)
            detected += old ? 1 : 0

            let ns = text as NSString
            XCTAssertEqual(ComposeLinks.markdownLinks(in: text).map(\.url),
                           link.matches(in: text, range: NSRange(location: 0, length: ns.length))
                .map { ns.substring(with: $0.range(at: 2)) }.filter { ComposeLinks.normalizeURL($0) != nil },
                           text.debugDescription)
        }
        XCTAssertGreaterThan(detected, 250)
    }

    /// A combining mark right after a code span or a pasted U+FFFC.
    func testProtectedSpansSurviveCombiningMarks() {
        XCTAssertEqual(Markdown.plainText("`a`\u{301} b"), "a\u{301} b")
        XCTAssertEqual(Markdown.plainText("\u{FFFC}\u{301} `a` 0"), "\u{301} a 0")
        XCTAssertTrue(Markdown.toHTML("\u{FFFC}\u{301} `a` 0").contains(">a</code> 0"))
    }

    func testAddressesAreMaskedTheSame() {
        for text in bodies(of: ["a", "@", " ", ".", "(", ")", "=", ",", "é", "👍", "example.com", "a@example.com", "\n", "<", ">"]) {
            let masked = Self.replaced(text, #"[^\s<>"'(),;:=]+@[^\s<>"'(),;:=]+"#, "<address>")
            XCTAssertEqual(DiagnosticsReport.scrub(text), Self.replaced(masked, #"[A-Za-z0-9_\-+.]{33,}"#, "<redacted>"),
                           text.debugDescription)
        }
    }

    func testSensitiveValuesAreFoundTheSame() throws {
        let cards = try NSRegularExpression(pattern: #"(?<![\p{L}\p{N}#+/=])[0-9](?:[ \u00A0-]?[0-9]){12,}(?!\p{L})"#)
        var found = 0
        for text in bodies(of: ["4111 1111 1111 1111", "4111111111111111", "5500-0000-0000-0004", "378282246310005", "4", "12", "0004",
                                " ", "  ", "-", "\u{A0}", "x", "é", "#", "+", "/", "\n", ".", "👍", "𝐀"]) {
            // A card is a run of its own: what the old pattern finds, one by one.
            let ns = text as NSString
            let old = cards.matches(in: text, range: NSRange(location: 0, length: ns.length)).flatMap { match in
                SensitiveValues.find(in: "\n" + ns.substring(with: match.range)).filter { $0.kind == .card }
                    .map { NSRange(location: $0.range.location - 1 + match.range.location, length: $0.range.length) }
            }
            XCTAssertEqual(SensitiveValues.find(in: text).filter { $0.kind == .card }.map(\.range), old, text.debugDescription)
            found += old.count
        }
        XCTAssertGreaterThan(found, 1_000)
    }

    /// Calendar files and inline parts of three names, in the message and in
    /// messages attached to it, against the list searched for each one.
    func testCalendarFilesAreListedTheSame() throws {
        /// `f` a file, `i` an inline part; `[` starts an attached message, `]` ends it.
        func parts(_ marks: inout Substring) -> (parts: [[String: Any]], old: [String]) {
            var made: [[String: Any]] = [], old: [String] = []
            while let mark = marks.popFirst(), mark != "]" {
                let name = "\(made.count * 7 % 3).ics"
                switch mark {
                case "f":
                    made.append(calendarPart(name, id: "f"))
                    old.removeAll { $0 == "i" + name }
                    if !old.contains("f" + name) { old.append("f" + name) }
                case "i":
                    made.append(calendarPart(name, id: nil))
                    if !old.contains("i" + name), !old.contains("f" + name) { old.append("i" + name) }
                default:
                    let inner = parts(&marks)
                    made.append(["mimeType": "message/rfc822", "filename": "x.eml",
                                 "parts": [["mimeType": "multipart/mixed", "parts": inner.parts]]])
                    old += ["x.eml"] + inner.old.filter { !$0.hasPrefix("i") }
                }
            }
            return (made, old)
        }
        for marks in bodies(of: ["f", "i", "f", "i", "ii", "if", "[", "]"]) {
            var rest = marks.drop { $0 == "]" }
            let expected = parts(&rest)
            let listed = try MessageParser.parse(message(expected.parts), accountId: "me", pgp: false).1.map {
                $0.filename.hasSuffix(".eml") ? "x.eml" : (AttachmentRow.isInlineCalendarId($0.gmailAttachmentId) ? "i" : "f") + $0.filename
            }
            XCTAssertEqual(listed, expected.old, marks)
        }
    }

    /// `ComposeQuote.collapsed` from `start`, verbatim.
    private static func legacyCollapsed(_ body: String, start: String.Index?) -> (head: String, tail: String)? {
        guard let start else { return nil }
        var lower = start
        while lower > body.startIndex, body[body.index(before: lower)] == "\n" {
            lower = body.index(before: lower)
        }
        var upper = start
        while upper < body.endIndex, body[upper] == "\n" { upper = body.index(after: upper) }
        guard upper < body.endIndex, !body[upper...].contains("\u{FFFC}") else { return nil }
        let extra = max(body.distance(from: lower, to: upper) - 2, 0)
        return (String(body[..<lower]), String(repeating: "\n", count: extra) + body[upper...])
    }

    /// `ThreadExporter.linkifyAnchors` before it was made linear, verbatim.
    private static func legacyLinkifyAnchors(_ html: String) -> String {
        let pattern = #"<a\b[^>]*\bhref\s*=\s*(["'])(.*?)\1[^>]*>([\s\S]*?)</a>"#
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return html
        }
        let ns = html as NSString
        let matches = re.matches(in: html, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return html }

        var result = ""
        var cursor = 0
        for match in matches {
            let full = match.range(at: 0)
            guard full.location != NSNotFound else { continue }
            if full.location > cursor {
                result += ns.substring(with: NSRange(location: cursor, length: full.location - cursor))
            }
            let href = ns.substring(with: match.range(at: 2)).decodingHTMLEntities()
                .trimmingCharacters(in: .whitespacesAndNewlines)
            var label = ns.substring(with: match.range(at: 3))
            label = label.replacingOccurrences(
                of: #"<[^>]+>"#, with: "", options: .regularExpression)
            label = label.decodingHTMLEntities()
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if href.isEmpty {
                result += label
            } else if label.isEmpty {
                result += href
            } else {
                result += "[\(label)](\(href))"
            }
            cursor = full.location + full.length
        }
        if cursor < ns.length {
            result += ns.substring(from: cursor)
        }
        return result
    }
}

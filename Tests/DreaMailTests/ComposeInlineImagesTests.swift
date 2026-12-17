import AppKit
import ImageIO
import UniformTypeIdentifiers
import XCTest

/// Images in the compose body (DEC-276): the MIME tree they go out in, the
/// text/plain placeholder, the size caps, a draft read back into the
/// editor, and the editor's text model. Generated images only.
final class ComposeInlineImagesTests: XCTestCase {

    // MARK: - Fixtures

    private func image(width: Int, height: Int, as type: UTType = .png) -> Data {
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 0.1, green: 0.6, blue: 0.7, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(red: 1, green: 0.5, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height / 3))
        let out = NSMutableData()
        let destination = CGImageDestinationCreateWithData(out, type.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return out as Data
    }

    private func pixelSize(_ data: Data) -> CGSize? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int,
              let h = props[kCGImagePropertyPixelHeight] as? Int else { return nil }
        return CGSize(width: w, height: h)
    }

    private func pasted(_ name: String = "image.png") -> MIMEBuilder.Attachment {
        ComposeInlineImages.prepared(image(width: 64, height: 48), name: name)!
    }

    private let envelope = MIMEBuilder.Envelope(from: "Marco <marco@example.edu>", to: "alias@example.edu",
                                                subject: "Screens")

    /// A depth-first outline: "type" for a leaf, "type[children]" otherwise.
    private func outline(_ part: RawMIMEPart) -> String {
        part.children.isEmpty ? part.contentType.mimeType
            : part.contentType.mimeType + "[" + part.children.map(outline).joined(separator: ",") + "]"
    }

    private func leaves(_ part: RawMIMEPart) -> [RawMIMEPart] {
        part.children.isEmpty ? [part] : part.children.flatMap(leaves)
    }

    private func text(_ part: RawMIMEPart, in raw: Data) -> String {
        String(decoding: RawMIME.decodedBody(part, in: raw), as: UTF8.self)
    }

    /// What `MailStore.outgoingMessage` builds for a send.
    private func sent(_ body: String, attachments: [MIMEBuilder.Attachment]) -> MIMEBuilder.Content {
        let marked = ComposeInlineImages.marked(body)
        return ComposeInlineImages.content(text: Markdown.sentPlainText(marked),
                                           html: OutgoingHTML.base(body: marked, forwardOf: nil, replyTo: nil,
                                                                   draft: nil, threadMessages: []),
                                           attachments: attachments)
    }

    // MARK: - MIME tree

    func testHTMLAndImageGoInRelatedInsideAlternative() {
        let shot = pasted()
        let content = sent("Hi Marco,\n\u{FFFC}\nThat's the screen.", attachments: [shot])
        let raw = MIMEBuilder.build(envelope, content)
        let root = RawMIME.parse(raw)
        XCTAssertEqual(outline(root), "multipart/alternative[text/plain,multipart/related[text/html,image/png]]")
        let png = leaves(root)[2]
        XCTAssertEqual(png.header("content-id"), "<\(shot.contentId!)>")
        XCTAssertTrue(png.header("content-disposition")!.hasPrefix("inline;"))
        XCTAssertEqual(png.filename, "image.png")
        XCTAssertEqual(RawMIME.decodedBody(png, in: raw), shot.data)
        let html = text(leaves(root)[1], in: raw)
        XCTAssertTrue(html.contains("<img src=\"cid:\(shot.contentId!)\" alt=\"image.png\""), html)
        XCTAssertFalse(html.contains("\u{E000}"))
    }

    func testAttachmentsWrapTheBodyInMixed() {
        let shot = pasted()
        let pdf = MIMEBuilder.Attachment(filename: "plan.pdf", mimeType: "application/pdf", data: Data("pdf".utf8))
        let raw = MIMEBuilder.build(envelope, sent("See \u{FFFC} and the plan.", attachments: [pdf, shot]))
        let root = RawMIME.parse(raw)
        XCTAssertEqual(outline(root),
                       "multipart/mixed[multipart/alternative[text/plain,multipart/related[text/html,image/png]],"
                       + "application/pdf]")
        let file = root.children[1]
        XCTAssertTrue(file.header("content-disposition")!.hasPrefix("attachment;"))
        XCTAssertNil(file.header("content-id"))
    }

    /// Without images the message is as before: no related part.
    func testNoImageNoRelated() {
        let raw = MIMEBuilder.build(envelope, sent("**Bold** text", attachments: []))
        XCTAssertEqual(outline(RawMIME.parse(raw)), "multipart/alternative[text/plain,text/html]")
    }

    func testTextPlainSaysImageAsGmail() {
        let content = sent("Before\n\u{FFFC}\nafter \u{FFFC}", attachments: [pasted(), pasted("photo.jpg")])
        XCTAssertEqual(content.bodyText, "Before\n[image: image.png]\nafter [image: photo.png]")
    }

    /// An image right after a URL: the link stays a link, the image follows.
    func testImageAfterURLStaysOutOfTheLink() {
        let shot = pasted()
        let html = sent("See https://example.edu/page\u{FFFC}", attachments: [shot]).bodyHTML!
        XCTAssertTrue(html.contains("href=\"https://example.edu/page\""), html)
        XCTAssertTrue(html.contains("<img src=\"cid:\(shot.contentId!)\""), html)
    }

    func testContentIdsAreUniqueAndARepeatGoesOnce() {
        let a = pasted(), b = pasted()
        XCTAssertNotEqual(a.contentId, b.contentId)
        XCTAssertTrue(a.contentId!.hasPrefix("ii_"))
        // The same image twice in the body (copied): one part, shown twice.
        let content = sent("\u{FFFC} and again \u{FFFC}", attachments: [a, a])
        XCTAssertEqual(content.inlineImages.map(\.contentId), [a.contentId])
        XCTAssertEqual(content.bodyHTML!.components(separatedBy: "cid:\(a.contentId!)").count, 3)
    }

    /// A place with no image (or an image with no place) goes: nothing broken is sent.
    func testPlacesAndImagesThatDoNotMatch() {
        let a = pasted()
        let content = sent("one \u{FFFC} two \u{FFFC}", attachments: [a])
        XCTAssertEqual(content.bodyText, "one [image: image.png] two ")
        let extra = sent("no image here", attachments: [a])
        XCTAssertTrue(extra.inlineImages.isEmpty)
        XCTAssertTrue(extra.attachments.isEmpty)
    }

    func testPlainTextModeSendsNoImagePart() {
        let marked = ComposeInlineImages.marked("Hi \u{FFFC}")
        let content = ComposeInlineImages.content(text: Markdown.sentPlainText(marked, emphasis: ""), html: nil,
                                                  attachments: [pasted()])
        XCTAssertNil(content.bodyHTML)
        XCTAssertTrue(content.inlineImages.isEmpty)
        XCTAssertEqual(outline(RawMIME.parse(MIMEBuilder.build(envelope, content))), "text/plain")
    }

    /// OpenPGP signs and encrypts the whole tree: the entity holds the
    /// related part, 7-bit, and the signed message wraps it unchanged.
    func testOpenPGPWrapsTheWholeTree() throws {
        let shot = pasted("café.png")
        let entity = try PGPMIMEBuilder.entity(sent("Signed \u{FFFC}", attachments: [shot]))
        XCTAssertTrue(entity.bytes.allSatisfy { $0 < 0x80 })
        XCTAssertEqual(outline(RawMIME.parse(entity.bytes)),
                       "multipart/alternative[text/plain,multipart/related[text/html,image/png]]")
        let signed = try PGPMIMEBuilder.signed(envelope, entity: entity,
                                               signature: PGPCorpus.lf(PGPCorpus.fakeSignature), micalg: .sha256)
        let root = RawMIME.parse(signed)
        XCTAssertEqual(outline(root),
                       "multipart/signed[multipart/alternative[text/plain,multipart/related[text/html,image/png]],"
                       + "application/pgp-signature]")
        XCTAssertEqual(leaves(root)[2].header("content-id"), "<\(shot.contentId!)>")
    }

    /// A reply with a screenshot: the quote keeps Gmail's HTML, the image
    /// sits in the authored part above it.
    func testReplyKeepsTheImageAboveTheQuote() {
        let parent = Message(id: "marco@example.edu:m1", accountId: "marco@example.edu", gmailId: "m1",
                             threadId: "marco@example.edu:t1", fromHeader: "Alias <alias@example.edu>",
                             toHeader: "marco@example.edu", ccHeader: "", bccHeader: "", subject: "Bug",
                             date: Date(timeIntervalSince1970: 1_783_372_500), snippet: "",
                             bodyText: "What do you see?", bodyHTML: "<div dir=\"ltr\">What do you see?</div>",
                             messageIdHeader: "<m1@example.edu>", referencesHeader: "", labelIds: "INBOX",
                             isUnread: false, hasAttachment: false)
        let shot = pasted()
        let body = "This:\n\u{FFFC}\n\n" + ReplyComposer.plainQuote(of: parent)
        let marked = ComposeInlineImages.marked(body)
        let html = OutgoingHTML.base(body: marked, forwardOf: nil, replyTo: parent, draft: nil, threadMessages: [])
        let content = ComposeInlineImages.content(text: Markdown.sentPlainText(marked), html: html,
                                                  attachments: [shot])
        let shown = content.bodyHTML!
        let img = shown.range(of: "<img src=\"cid:\(shot.contentId!)\"")
        let quote = shown.range(of: "gmail_quote")
        XCTAssertNotNil(img, shown)
        XCTAssertNotNil(quote, shown)
        XCTAssertLessThan(img!.lowerBound, quote!.lowerBound)
        XCTAssertEqual(content.inlineImages.count, 1)
        XCTAssertTrue(content.bodyText.hasPrefix("This:\n[image: image.png]\n"), content.bodyText)
    }

    /// The reply shown in its conversation during the undo window has no
    /// parts to fetch: its images are `data:` URIs.
    func testSentEchoShowsTheImage() {
        let shot = pasted()
        let echo = SentEcho.message(threadId: "marco@example.edu:t1", accountId: "marco@example.edu",
                                    envelope: envelope, content: sent("Here \u{FFFC}", attachments: [shot]))
        XCTAssertTrue(echo.bodyHTML!.contains("src=\"data:image/png;base64,"), echo.bodyHTML!)
        XCTAssertFalse(echo.bodyHTML!.contains("cid:"))
    }

    // MARK: - Size caps

    func testPNGWithinTheCapGoesAsItIs() {
        let png = image(width: 300, height: 200)
        let file = ComposeInlineImages.prepared(png, name: "image.png")!
        XCTAssertEqual(file.data, png)
        XCTAssertEqual(file.mimeType, "image/png")
    }

    func testLargerImageIsScaledToTheCap() {
        let file = ComposeInlineImages.prepared(image(width: 5000, height: 100), name: "wide.png")!
        XCTAssertEqual(pixelSize(file.data)?.width, CGFloat(ComposeInlineImages.maxPixelSide))
        XCTAssertEqual(file.filename, "wide.png")
    }

    func testTIFFBecomesPNGAndHEICBecomesJPEG() {
        let tiff = ComposeInlineImages.prepared(image(width: 40, height: 30, as: .tiff), name: "image.png")!
        XCTAssertEqual(tiff.mimeType, "image/png")
        XCTAssertEqual(tiff.filename, "image.png")
        let heic = ComposeInlineImages.prepared(image(width: 40, height: 30, as: .heic), name: "IMG_0001.HEIC")!
        XCTAssertEqual(heic.mimeType, "image/jpeg")
        XCTAssertEqual(heic.filename, "IMG_0001.jpeg")
    }

    /// A header that claims 10000×10000 pixels is refused before decoding.
    func testHugeImageIsRefusedUnread() {
        func le32(_ v: UInt32) -> [UInt8] { withUnsafeBytes(of: v.littleEndian, Array.init) }
        func le16(_ v: UInt16) -> [UInt8] { withUnsafeBytes(of: v.littleEndian, Array.init) }
        var bmp: [UInt8] = Array("BM".utf8) + le32(58) + le32(0) + le32(54)
        bmp += le32(40) + le32(10_000) + le32(10_000) + le16(1) + le16(24) + le32(0) + le32(4)
        bmp += le32(2835) + le32(2835) + le32(0) + le32(0) + [0, 0, 0, 0]
        XCTAssertNil(ComposeInlineImages.prepared(Data(bmp), name: "bomb.bmp"))
        XCTAssertNil(ComposeInlineImages.thumbnail(Data(bmp)))
        XCTAssertNil(ComposeInlineImages.prepared(Data("not an image".utf8), name: "image.png"))
    }

    func testOnlyImageFilesGoInline() {
        for name in ["a.png", "b.JPG", "c.jpeg", "d.gif", "e.heic"] {
            XCTAssertTrue(ComposeInlineImages.isInlineImageFile(URL(fileURLWithPath: "/tmp/\(name)")), name)
        }
        for name in ["a.pdf", "b.svg", "c.txt", "d"] {
            XCTAssertFalse(ComposeInlineImages.isInlineImageFile(URL(fileURLWithPath: "/tmp/\(name)")), name)
        }
    }

    // MARK: - A draft read back

    /// Saved as `saveDraft` saves it, read as Gmail returns it, opened again:
    /// the image is back in the body, the file stays a file.
    func testDraftRoundTrip() {
        let shot = pasted()
        let pdf = MIMEBuilder.Attachment(filename: "plan.pdf", mimeType: "application/pdf", data: Data("pdf".utf8))
        let body = "Hi Marco,\n\u{FFFC}\nBye"
        let html = OutgoingHTML.base(body: ComposeInlineImages.marked(body), forwardOf: nil, replyTo: nil,
                                     draft: nil, threadMessages: [])
        let raw = MIMEBuilder.build(envelope, ComposeInlineImages.content(text: body, html: html,
                                                                         attachments: [pdf, shot]))
        let parts = leaves(RawMIME.parse(raw))
        let savedText = text(parts[0], in: raw)
        let savedHTML = text(parts[1], in: raw)
        XCTAssertEqual(savedText, body)
        // The files as `loadAttachments(keepingContentIds:)` gives them.
        let loaded = parts.dropFirst(2).map {
            MIMEBuilder.Attachment(filename: $0.filename ?? "", mimeType: $0.contentType.mimeType,
                                   data: RawMIME.decodedBody($0, in: raw),
                                   contentId: $0.header("content-id").map(CIDImageInliner.normalize))
        }
        let reopened = ComposeInlineImages.reopened(body: savedText, html: savedHTML,
                                                    contentIds: Set(loaded.compactMap(\.contentId)))
        XCTAssertEqual(reopened.body, body)
        XCTAssertEqual(reopened.order, [shot.contentId])
        let split = ComposeInlineImages.split(loaded, order: reopened.order)
        XCTAssertEqual(split.files.map(\.filename), ["plan.pdf"])
        XCTAssertNil(split.files[0].contentId)
        XCTAssertEqual(split.images.map(\.contentId), [shot.contentId])

        let storage = NSTextStorage(string: reopened.body)
        ComposeInlineImages.attach(split.images.compactMap(ComposeInlineImageAttachment.init(file:)), in: storage)
        XCTAssertEqual(ComposeInlineImages.images(in: storage).map(\.file.data), [shot.data])
    }

    /// A draft Gmail wrote says `[image: name]` in its text.
    func testGmailDraftPlaceholdersBecomeImages() {
        let reopened = ComposeInlineImages.reopened(
            body: "Look:\n[image: image.png]\nand [image: chart.png]",
            html: "<div>Look:<br><img src=\"cid:ii_ABC\" alt=\"image.png\"><br>and <img src='cid:ii_def'></div>",
            contentIds: ["ii_abc", "ii_def"])
        XCTAssertEqual(reopened.body, "Look:\n\u{FFFC}\nand \u{FFFC}")
        XCTAssertEqual(reopened.order, ["ii_abc", "ii_def"])
        // An image the draft no longer has keeps its text; a U+FFFC without one goes.
        XCTAssertEqual(ComposeInlineImages.reopened(body: "[image: gone.png]", html: "<img src=\"cid:x\">",
                                                    contentIds: []).body, "[image: gone.png]")
        XCTAssertEqual(ComposeInlineImages.reopened(body: "a\u{FFFC}b\u{FFFC}", html: "<img src=\"cid:x\">",
                                                    contentIds: ["x"]).body, "a\u{FFFC}b")
    }

    /// A reopened draft sent unchanged reuses its HTML, images included;
    /// one Gmail web wrote too.
    func testUnchangedDraftReusesItsHTML() {
        let shot = pasted()
        var gmail = Message(id: "marco@example.edu:d2", accountId: "marco@example.edu", gmailId: "d2",
                            threadId: "marco@example.edu:t2", fromHeader: "marco@example.edu",
                            toHeader: "alias@example.edu", ccHeader: "", bccHeader: "", subject: "Screens",
                            date: Date(), snippet: "", bodyText: "Look:\n[image: image.png]",
                            bodyHTML: "<div dir=\"ltr\">Look:<br><img src=\"cid:ii_abc\" alt=\"image.png\"></div>",
                            messageIdHeader: "", referencesHeader: "", labelIds: "DRAFT",
                            isUnread: false, hasAttachment: true)
        let body = ComposeInlineImages.reopened(body: gmail.bodyText, html: gmail.bodyHTML,
                                                contentIds: ["ii_abc"]).body
        XCTAssertEqual(OutgoingHTML.base(body: ComposeInlineImages.marked(body), forwardOf: nil, replyTo: nil,
                                         draft: ComposeInlineImages.marked(gmail), threadMessages: []),
                       gmail.bodyHTML)
        gmail.bodyHTML = nil
        XCTAssertEqual(ComposeInlineImages.marked(gmail)?.bodyText, "Look:\n[image: image.png]")

        let draft = Message(id: "marco@example.edu:d1", accountId: "marco@example.edu", gmailId: "d1",
                            threadId: "marco@example.edu:t1", fromHeader: "marco@example.edu",
                            toHeader: "alias@example.edu", ccHeader: "", bccHeader: "", subject: "Screens",
                            date: Date(), snippet: "", bodyText: "Hi \u{FFFC}",
                            bodyHTML: "<div dir=\"ltr\">Hi <img src=\"cid:\(shot.contentId!)\"></div>",
                            messageIdHeader: "", referencesHeader: "", labelIds: "DRAFT",
                            isUnread: false, hasAttachment: true)
        let html = OutgoingHTML.base(body: ComposeInlineImages.marked(draft.bodyText), forwardOf: nil,
                                     replyTo: nil, draft: ComposeInlineImages.marked(draft), threadMessages: [])
        XCTAssertEqual(html, draft.bodyHTML)
        let content = ComposeInlineImages.content(text: "", html: html, attachments: [shot])
        XCTAssertEqual(content.inlineImages.map(\.contentId), [shot.contentId])
    }

    // MARK: - Editor text model

    func testAttachKeepsShownImagesAndFillsEmptyPlaces() {
        let a = ComposeInlineImageAttachment(file: pasted())!
        let b = ComposeInlineImageAttachment(file: pasted())!
        let c = ComposeInlineImageAttachment(file: pasted())!
        let storage = NSTextStorage(string: "x\u{FFFC}y\u{FFFC}z\u{FFFC}")
        storage.addAttribute(.attachment, value: b, range: NSRange(location: 3, length: 1))
        ComposeInlineImages.attach([b, a, c], in: storage)
        XCTAssertEqual(ComposeInlineImages.images(in: storage).map(\.file.contentId),
                       [a, b, c].map(\.file.contentId))
        // Fewer images than places: the last place shows nothing.
        ComposeInlineImages.attach([a, b], in: storage)
        XCTAssertEqual(ComposeInlineImages.images(in: storage).count, 2)
    }

    /// A span rewritten as plain text (a format toggle, a move) keeps
    /// U+FFFC but not its image: the image comes back.
    func testReattachMissing() {
        let a = ComposeInlineImageAttachment(file: pasted())!
        let b = ComposeInlineImageAttachment(file: pasted())!
        let storage = NSTextStorage(string: "> \u{FFFC} and \u{FFFC}")
        storage.addAttribute(.attachment, value: b, range: NSRange(location: 8, length: 1))
        ComposeInlineImages.reattachMissing([a, b], in: storage)
        XCTAssertEqual(ComposeInlineImages.images(in: storage).map(\.file.contentId),
                       [a, b].map(\.file.contentId))
    }

    func testPasteKeepsKnownImagesAndDropsBareCharacters() {
        let a = ComposeInlineImageAttachment(file: pasted())!
        let id = a.file.contentId!
        let copied = ComposeInlineImages.pasted("one \u{FFFC} two", ids: [id], known: [id: a])
        XCTAssertEqual(copied.string, "one \u{FFFC} two")
        XCTAssertEqual(ComposeInlineImages.images(in: copied).map(\.file.contentId), [id])
        let foreign = ComposeInlineImages.pasted("one \u{FFFC} two", ids: [], known: [id: a])
        XCTAssertEqual(foreign.string, "one  two")
    }

    func testImageFitsTheLineKeepingItsAspect() {
        let a = ComposeInlineImageAttachment(file: ComposeInlineImages.prepared(image(width: 800, height: 400),
                                                                               name: "image.png")!)!
        XCTAssertEqual(a.fitted(toWidth: 400).size, CGSize(width: 400, height: 200))
        XCTAssertEqual(a.fitted(toWidth: 2000).size, CGSize(width: 800, height: 400))
    }
}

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

    /// What `MailStore.outgoingMessage` (a send) and `saveDraft` (`.draft`)
    /// build: the entry point both call, `OutgoingHTML` standing in for
    /// `htmlAlternative` (`testMailStoreBuildsThroughTheOneEntryPoint`).
    private func built(_ purpose: ComposeInlineImages.Purpose, _ body: String,
                       attachments: [MIMEBuilder.Attachment], draft: Message? = nil,
                       replyTo: Message? = nil) -> MIMEBuilder.Content {
        ComposeInlineImages.content(for: purpose, body: body, attachments: attachments, draft: draft) {
            OutgoingHTML.base(body: $0, forwardOf: nil, replyTo: replyTo, draft: $1, threadMessages: [])
        }
    }

    private func sent(_ body: String, attachments: [MIMEBuilder.Attachment],
                      draft: Message? = nil) -> MIMEBuilder.Content {
        built(.send(emphasis: "*"), body, attachments: attachments, draft: draft)
    }

    private func draftMessage(text: String, html: String?) -> Message {
        Message(id: "marco@example.edu:d1", accountId: "marco@example.edu", gmailId: "d1",
                threadId: "marco@example.edu:t1", fromHeader: "marco@example.edu",
                toHeader: "alias@example.edu", ccHeader: "", bccHeader: "", subject: "Screens",
                date: Date(), snippet: "", bodyText: text, bodyHTML: html,
                messageIdHeader: "", referencesHeader: "", labelIds: "DRAFT",
                isUnread: false, hasAttachment: true)
    }

    private func reply(html: String, text: String = "What do you see?") -> Message {
        Message(id: "marco@example.edu:m1", accountId: "marco@example.edu", gmailId: "m1",
                threadId: "marco@example.edu:t1", fromHeader: "Alias <alias@example.edu>",
                toHeader: "marco@example.edu", ccHeader: "", bccHeader: "", subject: "Bug",
                date: Date(timeIntervalSince1970: 1_783_372_500), snippet: "",
                bodyText: text, bodyHTML: html,
                messageIdHeader: "<m1@example.edu>", referencesHeader: "", labelIds: "INBOX",
                isUnread: false, hasAttachment: false)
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
        // An image without a place goes as a file, never dropped.
        let extra = sent("no image here", attachments: [a])
        XCTAssertTrue(extra.inlineImages.isEmpty)
        XCTAssertEqual(extra.attachments.map(\.data), [a.data])
        XCTAssertNil(extra.attachments[0].contentId)
    }

    /// Plain text mode has no HTML to show images in: each goes as a file
    /// (once), never dropped. A draft reopened with images while the mode
    /// is on, or ⌘Z after the conversion, can leave some in the body.
    func testPlainTextModeSendsTheImagesAsFiles() {
        let shot = pasted()
        let content = built(.sendPlainText, "Hi \u{FFFC} and \u{FFFC}", attachments: [shot, shot])
        XCTAssertNil(content.bodyHTML)
        XCTAssertTrue(content.inlineImages.isEmpty)
        XCTAssertEqual(content.bodyText, "Hi [image: image.png] and [image: image.png]")
        XCTAssertEqual(content.attachments.map(\.data), [shot.data])
        XCTAssertNil(content.attachments[0].contentId)
        XCTAssertEqual(outline(RawMIME.parse(MIMEBuilder.build(envelope, content))),
                       "multipart/mixed[text/plain,image/png]")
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
        let parent = reply(html: "<div dir=\"ltr\">What do you see?</div>")
        let shot = pasted()
        let body = "This:\n\u{FFFC}\n\n" + ReplyComposer.plainQuote(of: parent)
        let content = built(.send(emphasis: "*"), body, attachments: [shot], replyTo: parent)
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

    /// Only PNG, JPEG, GIF, HEIC (and a pasted TIFF) reach ImageIO, which
    /// must read the bytes as the type they declare (F2). PNG and GIF
    /// decode whole: over 4096² pixels the body never shows one as it is;
    /// JPEG decodes subsampled.
    func testOnlyCheckedBytesReachTheDecoder() {
        let bmp = image(width: 40, height: 30, as: .bmp)
        XCTAssertNil(ComposeInlineImages.prepared(bmp, name: "image.png"))
        XCTAssertNil(ComposeInlineImages.thumbnail(bmp))
        let lying = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) + image(width: 40, height: 30, as: .jpeg)
        XCTAssertNil(ComposeInlineImages.thumbnail(lying))
        // A TIFF goes in re-encoded, never shown as it is.
        XCTAssertNil(ComposeInlineImages.thumbnail(image(width: 40, height: 30, as: .tiff)))
        // Never shown as it is (a draft's), only once scaled to the cap.
        let big = image(width: 4200, height: 4100)
        XCTAssertNil(ComposeInlineImages.thumbnail(big))
        let scaled = ComposeInlineImages.prepared(big, name: "big.png")!
        XCTAssertEqual(pixelSize(scaled.data)?.width, CGFloat(ComposeInlineImages.maxPixelSide))
        XCTAssertTrue(ComposeInlineImages.isShowable(scaled))
        XCTAssertNotNil(ComposeInlineImages.thumbnail(image(width: 4200, height: 4100, as: .jpeg)))
        XCTAssertTrue(ComposeInlineImages.isShowable(pasted()))
        XCTAssertFalse(ComposeInlineImages.isShowable(.init(filename: "image.png", mimeType: "image/png",
                                                            data: bmp, contentId: "ii_x")))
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
        let raw = MIMEBuilder.build(envelope, built(.draft, body, attachments: [pdf, shot]))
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
        XCTAssertTrue(split.dropped.isEmpty)
        ComposeInlineImages.attach(split.images.map(ComposeInlineImageAttachment.init(file:)), in: storage)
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
        // Gmail's placeholders win: a U+FFFC quoted from a received mail
        // gets no image, the image keeps its own place.
        let quoting = ComposeInlineImages.reopened(
            body: "Look [image: a.png]\n> see\u{FFFC}this [image: x\u{FFFC}]", html: "<img src=\"cid:a\">",
            contentIds: ["a"])
        XCTAssertEqual(quoting.body, "Look \u{FFFC}\n> seethis [image: x]")
        XCTAssertEqual(quoting.order, ["a"])
        // A DreaMail draft whose quote says `[image: x]` keeps its images
        // where they were: one U+FFFC per image.
        let mine = ComposeInlineImages.reopened(body: "Hi \u{FFFC}\n> see [image: x]",
                                                html: "<img src=\"cid:a\">", contentIds: ["a"])
        XCTAssertEqual(mine.body, "Hi \u{FFFC}\n> see [image: x]")
        XCTAssertEqual(mine.order, ["a"])
        let two = ComposeInlineImages.reopened(
            body: "A \u{FFFC} B \u{FFFC}\n> logo [image: logo.png]",
            html: "<img src=\"cid:a\"><img src=\"cid:b\"><blockquote><img src=\"cid:logo\"></blockquote>",
            contentIds: ["a", "b"])
        XCTAssertEqual(two.body, "A \u{FFFC} B \u{FFFC}\n> logo [image: logo.png]")
        XCTAssertEqual(two.order, ["a", "b"])
    }

    /// A reopened draft sent unchanged reuses its HTML, images included;
    /// one Gmail web wrote too.
    func testUnchangedDraftReusesItsHTML() {
        var gmail = draftMessage(text: "Look:\n[image: image.png]",
                                 html: "<div dir=\"ltr\">Look:<br><img src=\"cid:ii_abc\" alt=\"image.png\"></div>")
        var fromGmail = pasted()
        fromGmail.contentId = "ii_abc"
        let body = ComposeInlineImages.reopened(body: gmail.bodyText, html: gmail.bodyHTML,
                                                contentIds: ["ii_abc"]).body
        let resent = sent(body, attachments: [fromGmail], draft: gmail)
        XCTAssertEqual(resent.bodyHTML, gmail.bodyHTML)
        XCTAssertEqual(resent.inlineImages.map(\.contentId), ["ii_abc"])
        gmail.bodyHTML = nil
        XCTAssertEqual(ComposeInlineImages.marked(gmail, showing: [])?.bodyText, "Look:\n[image: image.png]")

        let shot = pasted()
        let draft = draftMessage(text: "Hi \u{FFFC}",
                                 html: "<div dir=\"ltr\">Hi <img src=\"cid:\(shot.contentId!)\"></div>")
        let content = sent(draft.bodyText, attachments: [shot], draft: draft)
        XCTAssertEqual(content.bodyHTML, draft.bodyHTML)
        XCTAssertEqual(content.inlineImages.map(\.contentId), [shot.contentId])
    }

    /// The same text with another image in the place (replaced since the
    /// last save), or two images swapped: the draft's HTML is not reused,
    /// so the image shown is the one sent, with its part.
    func testReplacedImageIsTheOneSent() {
        let a = pasted(), b = pasted()
        let draft = draftMessage(text: "Hi \u{FFFC}",
                                 html: "<div dir=\"ltr\">Hi <img src=\"cid:\(a.contentId!)\"></div>")
        for purpose in [ComposeInlineImages.Purpose.send(emphasis: "*"), .draft] {
            let content = built(purpose, "Hi \u{FFFC}", attachments: [b], draft: draft)
            XCTAssertTrue(content.bodyHTML!.contains("cid:\(b.contentId!)"), content.bodyHTML!)
            XCTAssertFalse(content.bodyHTML!.contains("cid:\(a.contentId!)"))
            XCTAssertEqual(content.inlineImages.map(\.contentId), [b.contentId])
        }
        let two = draftMessage(text: "x \u{FFFC} y \u{FFFC}",
                               html: "<div>x <img src=\"cid:\(a.contentId!)\"> y <img src=\"cid:\(b.contentId!)\"></div>")
        let swapped = sent("x \u{FFFC} y \u{FFFC}", attachments: [b, a], draft: two).bodyHTML!
        XCTAssertLessThan(swapped.range(of: "cid:\(b.contentId!)")!.lowerBound,
                          swapped.range(of: "cid:\(a.contentId!)")!.lowerBound)
        // A quoted original's own `cid:` image does not stop the reuse.
        let quoted = draftMessage(text: "Hi \u{FFFC}",
                                  html: "<div>Hi <img src=\"cid:\(a.contentId!)\"></div>"
                                      + "<blockquote><img src=\"cid:logo@example.edu\"></blockquote>")
        XCTAssertEqual(sent("Hi \u{FFFC}", attachments: [a], draft: quoted).bodyHTML, quoted.bodyHTML)
    }

    /// A draft's image the body cannot show (bytes no image check accepts),
    /// or one that did not load, comes back as a file and its place goes.
    func testDraftImageTheBodyCannotShowComesBackAsAFile() throws {
        let a = pasted(), b = pasted()
        var bad = MIMEBuilder.Attachment(filename: "scan.png", mimeType: "image/png",
                                         data: Data("not an image".utf8))
        bad.contentId = "ii_bad"
        let order = [a.contentId!, "ii_bad", "ii_gone", b.contentId!]
        let split = ComposeInlineImages.split([a, bad, b], order: order)
        XCTAssertEqual(split.images.map(\.contentId), [a.contentId, b.contentId])
        XCTAssertEqual(split.files.map(\.filename), ["scan.png"])
        XCTAssertNil(split.files[0].contentId)
        XCTAssertEqual(split.dropped, IndexSet([1, 2]))
        let fixed = ComposeInlineImages.removingPlaces("1\u{FFFC}2\u{FFFC}3\u{FFFC}4\u{FFFC}5",
                                                       split.dropped, caret: 9)
        XCTAssertEqual(fixed.body, "1\u{FFFC}234\u{FFFC}5")
        XCTAssertEqual(fixed.caret, 7)
        // After a failed download the places go too, but nothing is saved
        // for it: the Gmail draft keeps its images until the user edits.
        let compose = try ForkIdentityTests.repoFile("Sources/DreaMail/UI/ComposeView.swift")
        XCTAssertTrue(compose.contains("keepingSavedState { setBody(fixed.body, caretUTF16: fixed.caret) }"))
        XCTAssertTrue(compose.contains("change()\n        if wasSaved { lastSavedFingerprint = contentFingerprint }"))
        // A save while the files still load keeps every image as it was.
        XCTAssertEqual(ComposeInlineImages.split([a, bad], order: [a.contentId!, "ii_bad"],
                                                 showable: { _ in true }).images.count, 2)
    }

    // MARK: - Quoted text cannot make image places (F1)

    func testQuotedTextHasNoImagePlaces() {
        XCTAssertEqual(MessageParser.replyQuotableText(text: "a\u{FFFC}b", html: nil), "ab")
        XCTAssertEqual(MessageParser.replyQuotableText(
            text: "", html: "<p>a<span style=\"display:none\">&#xFFFC;</span>b</p>"), "ab")
        let quote = ReplyComposer.plainQuote(of: reply(html: "<div>see&#xFFFC;this</div>"))
        XCTAssertFalse(quote.contains("\u{FFFC}"))
    }

    /// A token spelled inside a quoted original (old form, no nonce) is
    /// never filled: the user's image shows once, in the authored part.
    func testQuotedOriginalCannotSpellAToken() {
        let forged = "\u{00A0}\u{E000}0\u{E001}\u{00A0}"
        let parent = reply(html: "<div>\(forged)\(forged)</div>", text: forged)
        let shot = pasted()
        let body = "Mine \u{FFFC}\n\n" + ReplyComposer.plainQuote(of: parent)
        let content = built(.send(emphasis: "*"), body, attachments: [shot], replyTo: parent)
        XCTAssertEqual(content.bodyHTML!.components(separatedBy: "cid:").count, 2, content.bodyHTML!)
        XCTAssertEqual(content.bodyText.components(separatedBy: "[image:").count, 2, content.bodyText)
    }

    /// Wiring: `MailStore` builds a send and a draft only through
    /// `ComposeInlineImages.content(for:)`, which the tests above drive.
    func testMailStoreBuildsThroughTheOneEntryPoint() throws {
        let store = try ForkIdentityTests.repoFile("Sources/DreaMail/App/MailStore+Compose.swift")
        XCTAssertFalse(store.contains("MIMEBuilder.Content("))
        XCTAssertTrue(store.contains("for: plainText ? .sendPlainText : .send(emphasis: \"*\"), body: body, attachments: attachments,"))
        XCTAssertTrue(store.contains("for: .draft, body: body, attachments: attachments, draft: draft) { marked, reusable in"))
        XCTAssertEqual(store.components(separatedBy: "draft: reusable, accountId: accountId").count, 3)
        XCTAssertEqual(store.components(separatedBy: "htmlAlternative(body: marked,").count, 3)
    }

    /// A reply's quote holding an image stays expanded: the collapsed tail
    /// is plain text and the image would be lost (Undo send, a reopened
    /// draft, Gmail web's `> [image: x]`).
    func testQuoteWithAnImageDoesNotCollapse() {
        let quote = "\n\nOn Mon, Jan 5, 2026 at 9:00 AM Alias <alias@example.edu> wrote:\n> Hi\n"
        XCTAssertNotNil(ComposeQuote.collapsed("Thanks" + quote))
        XCTAssertNil(ComposeQuote.collapsed("Thanks" + quote + "\u{FFFC}\n"))
        XCTAssertNil(ComposeQuote.collapsed("Thanks" + quote + "> \u{FFFC}\n"))
        // An image above the quote does not stop it.
        XCTAssertEqual(ComposeQuote.collapsed("Look \u{FFFC}" + quote)?.head, "Look \u{FFFC}")
    }

    /// Text from outside the user's editing brings no image place: a
    /// `mailto:` body (and Ask AI's create_draft) through compose's prefill,
    /// AI answers, suggested replies, a greeting.
    func testOutsideTextHasNoImagePlaces() throws {
        let mail = try XCTUnwrap(DefaultMailClient.parseMailto("mailto:x@example.invalid?body=Hello%EF%BF%BC"))
        let body = try XCTUnwrap(DefaultMailClient.composePrefill(from: mail).body)
        XCTAssertTrue(body.contains("\u{FFFC}"))
        XCTAssertEqual(ComposeInlineImages.withoutPlaces(body), "Hello")
        let compose = try ForkIdentityTests.repoFile("Sources/DreaMail/UI/ComposeView.swift")
        XCTAssertEqual(compose.components(separatedBy:
            "if let b = request.prefillBody.map(ComposeInlineImages.withoutPlaces) {").count, 3)
        XCTAssertFalse(compose.contains("if let b = request.prefillBody {"))
        XCTAssertTrue(compose.contains("let generated = ComposeInlineImages.withoutPlaces(version.text)"))
        XCTAssertTrue(compose.contains("let text = ComposeInlineImages.withoutPlaces(suggested)"))
        // A snippet saved from a body with an image, inserted later.
        // A snippet saved from a body with an image, and a sender-chosen
        // name, inserted later.
        var ctx = SnippetExpander.Context()
        ctx.recipientName = "Marco\u{FFFC}"
        let expanded = SnippetExpander.expand("Hi {name},\n\u{FFFC}\nBye", ctx)
        XCTAssertTrue(expanded.contains("Marco"), expanded)
        XCTAssertFalse(ComposeInlineImages.withoutPlaces(expanded).contains("\u{FFFC}"))
        XCTAssertTrue(compose.contains(
            "return ComposeInlineImages.withoutPlaces(SnippetExpander.expand(snippet.body, ctx))"))
        let editor = try ForkIdentityTests.repoFile("Sources/DreaMail/UI/ComposeBodyEditor.swift")
        XCTAssertTrue(editor.contains("suggestions?.accept().map(ComposeInlineImages.withoutPlaces)"))
    }

    /// Help me write's Undo / Redo brings each version back with its images.
    func testHelpMeWriteVersionsKeepTheirImages() throws {
        let body = "Bug: \u{FFFC} see \u{FFFC}\n\nOn Mon wrote:\n> \u{FFFC}"
        XCTAssertEqual(ComposeInlineImages.imageIndexes(in: NSRange(location: 0, length: 13), of: body), 0..<2)
        XCTAssertEqual(ComposeInlineImages.imageIndexes(in: NSRange(location: 6, length: 7), of: body), 1..<2)
        XCTAssertEqual(ComposeInlineImages.imageIndexes(in: NSRange(location: 13, length: 3), of: body), 2..<2)
        let compose = try ForkIdentityTests.repoFile("Sources/DreaMail/UI/ComposeView.swift")
        XCTAssertTrue(compose.contains("helpMeWriteImages[replaced] = Array(inlineImages[gone])"))
        XCTAssertTrue(compose.contains("helpMeWriteImages[head] = Array(inlineImages[shown])"))
        XCTAssertTrue(compose.contains("inlineImages.replaceSubrange(shown, with: helpMeWriteImages[text] ?? [])"))
    }

    /// Two drafts may give two images one Content-ID: each shows its own.
    func testThumbnailsAreKeyedByTheBytesToo() {
        var a = pasted(), b = MIMEBuilder.Attachment(filename: "image.png", mimeType: "image/png",
                                                     data: image(width: 30, height: 90))
        a.contentId = "image1"
        b.contentId = "image1"
        ComposeInlineImages.warm([a, b])
        XCTAssertEqual(ComposeInlineImages.cachedThumbnail(a)?.pixelSize, CGSize(width: 64, height: 48))
        XCTAssertEqual(ComposeInlineImages.cachedThumbnail(b)?.pixelSize, CGSize(width: 30, height: 90))
    }

    // MARK: - Editor text model

    func testAttachKeepsShownImagesAndFillsEmptyPlaces() {
        let a = ComposeInlineImageAttachment(file: pasted())
        let b = ComposeInlineImageAttachment(file: pasted())
        let c = ComposeInlineImageAttachment(file: pasted())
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
        let a = ComposeInlineImageAttachment(file: pasted())
        let b = ComposeInlineImageAttachment(file: pasted())
        let storage = NSTextStorage(string: "> \u{FFFC} and \u{FFFC}")
        storage.addAttribute(.attachment, value: b, range: NSRange(location: 8, length: 1))
        ComposeInlineImages.reattachMissing([a, b], placesBefore: 2, in: storage)
        XCTAssertEqual(ComposeInlineImages.images(in: storage).map(\.file.contentId),
                       [a, b].map(\.file.contentId))
    }

    /// A list over the whole body rewrote both places as plain text: they
    /// get back the images the body showed, in body order; an image
    /// deleted earlier (`c`, known to the editor) never comes back.
    func testReattachUsesTheBodyOrderNotDeletedImages() {
        let c = ComposeInlineImageAttachment(file: pasted())
        let a = ComposeInlineImageAttachment(file: pasted())
        let b = ComposeInlineImageAttachment(file: pasted())
        _ = c
        let storage = NSTextStorage(string: "- \u{FFFC} x\n- y \u{FFFC}")
        ComposeInlineImages.reattachMissing([a, b], placesBefore: 2, in: storage)
        XCTAssertEqual(ComposeInlineImages.images(in: storage).map(\.file.contentId),
                       [a, b].map(\.file.contentId))
        // A copy pasted twice: one of its two places lost it.
        let twice = NSTextStorage(string: "\u{FFFC} \u{FFFC}")
        twice.addAttribute(.attachment, value: a, range: NSRange(location: 0, length: 1))
        ComposeInlineImages.reattachMissing([a, a], placesBefore: 2, in: twice)
        XCTAssertEqual(ComposeInlineImages.images(in: twice).count, 2)
    }

    /// A bare U+FFFC someone else's text left (a `mailto:` body): deleting
    /// the user's image lowers the places, so it never lands on that one.
    func testDeletedImageNeverMovesToAnotherPlace() {
        let a = ComposeInlineImageAttachment(file: pasted())
        let storage = NSTextStorage(string: "Hello\u{FFFC} ")
        XCTAssertEqual(ComposeInlineImages.reattachMissing([a], placesBefore: 2, in: storage), 1)
        XCTAssertTrue(ComposeInlineImages.images(in: storage).isEmpty)
    }

    /// The editor refills from the images it last published, in body order,
    /// and counts the places (`ComposeBodyEditor.publishImages`).
    func testEditorRefillsFromWhatItPublished() throws {
        let editor = try ForkIdentityTests.repoFile("Sources/DreaMail/UI/ComposeBodyEditor.swift")
        XCTAssertTrue(editor.contains("let before = publishedImageIds.compactMap { $0.flatMap { knownImages[$0] } }"))
        XCTAssertTrue(editor.contains("publishedPlaceCount = ComposeInlineImages.reattachMissing(\n"
                                      + "                before, placesBefore: publishedPlaceCount, in: storage)"))
        XCTAssertFalse(editor.contains("imageOrder"))
    }

    /// A pasted image goes in when it is ready, after ⌘V and outside any
    /// event: a Delete right after it is its own undo step, so one ⌘Z brings
    /// the image back (CI run 52361443350: it undid the paste as well).
    @MainActor
    func testDeleteAfterAPastedImageIsItsOwnUndoStep() throws {
        let editor = try ForkIdentityTests.repoFile("Sources/DreaMail/UI/ComposeBodyEditor.swift")
        XCTAssertTrue(editor.contains("_ = UndoableTextEdit.asOneStep(in: textView) {"), "insertImages")
        let textView = NSTextView()
        textView.allowsUndo = true
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 300, height: 200),
                              styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = textView
        let image = NSAttributedString(attachment: ComposeInlineImageAttachment(file: pasted()))
        XCTAssertTrue(UndoableTextEdit.asOneStep(in: textView) {
            let caret = NSRange(location: 0, length: 0)
            guard textView.shouldChangeText(in: caret, replacementString: image.string) else { return false }
            textView.textStorage?.replaceCharacters(in: caret, with: image)
            textView.didChangeText()
            return true
        })
        XCTAssertEqual(textView.string, "\u{FFFC}")
        let undo = try XCTUnwrap(textView.undoManager)
        XCTAssertEqual(undo.groupingLevel, 0)
        XCTAssertTrue(undo.groupsByEvent)
        textView.deleteBackward(nil)
        XCTAssertEqual(textView.string, "")
        undo.undo()
        XCTAssertEqual(textView.string, "\u{FFFC}")
        undo.undo()
        XCTAssertEqual(textView.string, "")
    }

    func testPasteKeepsKnownImagesAndDropsBareCharacters() {
        let a = ComposeInlineImageAttachment(file: pasted())
        let id = a.file.contentId!
        let copied = ComposeInlineImages.pasted("one \u{FFFC} two", ids: [id], known: [id: a])
        XCTAssertEqual(copied.string, "one \u{FFFC} two")
        XCTAssertEqual(ComposeInlineImages.images(in: copied).map(\.file.contentId), [id])
        let foreign = ComposeInlineImages.pasted("one \u{FFFC} two", ids: [], known: [id: a])
        XCTAssertEqual(foreign.string, "one  two")
    }

    func testImageFitsTheLineKeepingItsAspect() {
        let a = ComposeInlineImageAttachment(file: ComposeInlineImages.prepared(image(width: 800, height: 400),
                                                                               name: "image.png")!)
        XCTAssertEqual(a.fitted(toWidth: 400).size, CGSize(width: 400, height: 200))
        XCTAssertEqual(a.fitted(toWidth: 2000).size, CGSize(width: 800, height: 400))
    }
}

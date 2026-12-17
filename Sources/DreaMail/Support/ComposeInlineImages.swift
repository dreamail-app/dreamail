import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Images in the compose body, as in Gmail web (DEC-276): a pasted image,
/// or an image file dropped or pasted on the body, goes in at the caret and
/// is sent as a `cid:` part of `multipart/related`. In the body text each
/// image is U+FFFC, AppKit's attachment character; the images travel in
/// body order beside it, as attachments with a `contentId`, so drafts,
/// undo, scheduled sends and the recovery copy keep them with no change of
/// their own. Pure, but for the editor's attachment — unit-tested.
enum ComposeInlineImages {
    /// Where an image stands in the body text.
    static let placeholder = "\u{FFFC}"
    /// Longest side an image is sent with: a larger one is scaled down.
    static let maxPixelSide = 4096
    /// An image of more pixels is refused before it is decoded: decoding
    /// it would take too much memory.
    static let maxSourcePixels = 50_000_000
    /// Longest side of the copy the editor draws.
    static let maxDisplayPixelSide = 1600
    /// Gmail's limit for the files of a message, images of the body included.
    static let messageFilesLimit = DriveClient.attachmentLimit

    // MARK: - Going in

    /// Image files that go in the body when dropped or pasted on it; any
    /// other file is attached.
    static func isInlineImageFile(_ url: URL) -> Bool {
        guard let type = UTType(filenameExtension: url.pathExtension) else { return false }
        return [UTType.png, .jpeg, .gif, .heic, .heif].contains { type.conforms(to: $0) }
    }

    static func newContentId() -> String {
        "ii_" + UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
    }

    /// `data` as it goes in the message, named `name`, with a new
    /// Content-ID. PNG, JPEG and GIF go as they are when no side is over
    /// `maxPixelSide`; anything else (a TIFF screenshot, an HEIC photo) or
    /// a larger one is scaled down to it and written as JPEG (a photo) or
    /// PNG. Nil: not an image, or over `maxSourcePixels`.
    static func prepared(_ data: Data, name: String) -> MIMEBuilder.Attachment? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let size = pixelSize(source),
              Int(size.width) * Int(size.height) <= maxSourcePixels,
              let type = (CGImageSourceGetType(source) as String?).flatMap(UTType.init) else { return nil }
        let side = Int(max(size.width, size.height))
        if side <= maxPixelSide, let kept = [UTType.png, .jpeg, .gif].first(where: { $0 == type }) {
            return file(data, type: kept, name: name)
        }
        let output: UTType = type == .jpeg || type.conforms(to: .heif) || type.conforms(to: .heic) ? .jpeg : .png
        guard let image = downscaled(source, maxSide: min(side, maxPixelSide)) else { return nil }
        let out = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(out, output.identifier as CFString, 1, nil)
        else { return nil }
        let options = output == .jpeg ? [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary : nil
        CGImageDestinationAddImage(destination, image, options)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return file(out as Data, type: output, name: name)
    }

    private static func file(_ data: Data, type: UTType, name: String) -> MIMEBuilder.Attachment {
        let ext = type.preferredFilenameExtension ?? "png"
        let base = (name as NSString).deletingPathExtension
        let filename = type.conforms(to: UTType(filenameExtension: (name as NSString).pathExtension) ?? .data)
            ? name : "\(base.isEmpty ? "image" : base).\(ext)"
        return .init(filename: filename, mimeType: type.preferredMIMEType ?? "image/png",
                     data: data, contentId: newContentId())
    }

    private static func pixelSize(_ source: CGImageSource) -> CGSize? {
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = props[kCGImagePropertyPixelWidth] as? Int,
              let height = props[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0 else { return nil }
        // EXIF orientations 5-8 turn the image a quarter.
        let turned = ((props[kCGImagePropertyOrientation] as? Int) ?? 1) >= 5
        return turned ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
    }

    /// Decoded at most `maxSide` pixels a side, upright.
    private static func downscaled(_ source: CGImageSource, maxSide: Int) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxSide,
        ] as CFDictionary)
    }

    /// The copy the editor draws, and the image's size in pixels (its
    /// natural size in the body).
    static func thumbnail(_ data: Data) -> (image: NSImage, pixelSize: CGSize)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let size = pixelSize(source),
              Int(size.width) * Int(size.height) <= maxSourcePixels,
              let image = downscaled(source, maxSide: min(Int(max(size.width, size.height)),
                                                       maxDisplayPixelSide)) else { return nil }
        return (NSImage(cgImage: image, size: size), size)
    }

    // MARK: - Sending

    /// Markdown and the HTML builders drop U+FFFC, so the send path writes
    /// each one as a numbered token they keep as text. The no-break spaces
    /// end a URL typed right before the image.
    private static let tokenPattern = try! NSRegularExpression(pattern: "\u{00A0}?\u{E000}(\\d+)\u{E001}\u{00A0}?")

    /// `body` with its k-th image as token k.
    static func marked(_ body: String) -> String {
        guard body.contains(placeholder) else { return body }
        let pieces = body.split(separator: placeholder, omittingEmptySubsequences: false)
        var out = String(pieces[0])
        for (k, piece) in pieces.dropFirst().enumerated() {
            out += "\u{00A0}\u{E000}\(k)\u{E001}\u{00A0}" + piece
        }
        return out
    }

    /// The draft the HTML may be reused from, its text as it reopened
    /// (`reopened`) and marked the same way: `OutgoingHTML.base` compares
    /// it with the body.
    static func marked(_ draft: Message?) -> Message? {
        guard var draft else { return nil }
        let text = draft.bodyText.contains(placeholder) ? draft.bodyText
            : reopened(body: draft.bodyText, html: draft.bodyHTML,
                       contentIds: Set(imageOrder(in: draft.bodyHTML))).body
        guard text.contains(placeholder) else { return draft }
        draft.bodyText = marked(text)
        return draft
    }

    /// Each token in `text` replaced by `replacement(k)`.
    private static func filled(_ text: String, _ replacement: (Int) -> String) -> String {
        let ns = text as NSString
        var out = ""
        var last = 0
        for match in tokenPattern.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            out += ns.substring(with: NSRange(location: last, length: match.range.location - last))
            out += replacement(Int(ns.substring(with: match.range(at: 1))) ?? -1)
            last = NSMaxRange(match.range)
        }
        return out + ns.substring(from: last)
    }

    /// The message's content from its text/plain `text` and `html`, both
    /// built from `marked(body)` (a draft's text is the body as it is),
    /// and `attachments`: the files, then the body's images in order. Each
    /// image's place gets Gmail's `[image: name]` in the text and an
    /// `<img src="cid:…">` in the HTML; the images the HTML shows go in
    /// `multipart/related`, each once.
    static func content(text: String, html: String?,
                        attachments: [MIMEBuilder.Attachment]) -> MIMEBuilder.Content {
        let images = attachments.filter { $0.contentId != nil }
        let files = attachments.filter { $0.contentId == nil }
        func image(_ k: Int) -> MIMEBuilder.Attachment? { images.indices.contains(k) ? images[k] : nil }
        let shown = html.map { html in
            filled(html) { k in
                guard let image = image(k), let id = image.contentId else { return "" }
                return "<img src=\"cid:\(ComposeLinks.escapeAttribute(id))\" "
                    + "alt=\"\(ComposeLinks.escapeAttribute(image.filename))\" style=\"max-width:100%\">"
            }
        }
        let plain = filled(text) { k in image(k).map { "[image: \($0.filename)]" } ?? "" }
        let referenced = shown.map(CIDImageInliner.referencedIDs(in:)) ?? []
        var seen = Set<String>()
        let parts = images.filter {
            guard let id = $0.contentId else { return false }
            return referenced.contains(CIDImageInliner.normalize(id)) && seen.insert(id).inserted
        }
        return MIMEBuilder.Content(bodyText: plain, bodyHTML: shown, attachments: files,
                                   inlineImages: parts)
    }

    // MARK: - A draft opened again

    private static let imageRef = try! NSRegularExpression(
        pattern: #"<img\b[^>]*?\bsrc\s*=\s*(['"]?)cid:([^'"\s>]+)\1"#, options: [.caseInsensitive])
    /// Gmail's text for an image in a draft it wrote.
    private static let gmailPlaceholder = try! NSRegularExpression(pattern: #"\[image: [^\]\n]*\]"#)

    /// The Content-IDs of the `<img src="cid:…">` in `html`, in order.
    static func imageOrder(in html: String?) -> [String] {
        guard let html else { return [] }
        let ns = html as NSString
        return imageRef.matches(in: html, range: NSRange(location: 0, length: ns.length))
            .map { CIDImageInliner.normalize(ns.substring(with: $0.range(at: 2))) }
    }

    /// A draft's body with U+FFFC where each image is, and the Content-IDs
    /// of those images in order. `contentIds`: the draft's parts. A
    /// DreaMail draft keeps U+FFFC in its text; one Gmail wrote says
    /// `[image: name]`. A place without an image is dropped.
    static func reopened(body: String, html: String?,
                         contentIds: Set<String>) -> (body: String, order: [String]) {
        let refs = imageOrder(in: html).filter(contentIds.contains)
        if body.contains(placeholder) {
            let pieces = body.split(separator: placeholder, omittingEmptySubsequences: false)
            let count = min(pieces.count - 1, refs.count)
            var text = String(pieces[0])
            for (k, piece) in pieces.dropFirst().enumerated() {
                text += (k < count ? placeholder : "") + piece
            }
            return (text, Array(refs.prefix(count)))
        }
        let ns = NSMutableString(string: body)
        let matches = gmailPlaceholder.matches(in: body, range: NSRange(location: 0, length: ns.length))
        let count = min(matches.count, refs.count)
        for match in matches.prefix(count).reversed() {
            ns.replaceCharacters(in: match.range, with: placeholder)
        }
        return (ns as String, Array(refs.prefix(count)))
    }

    /// A draft's files, loaded with their Content-IDs, as the body's images
    /// in `order` and the files left (no Content-ID: attachments).
    static func split(_ loaded: [MIMEBuilder.Attachment],
                      order: [String]) -> (images: [MIMEBuilder.Attachment], files: [MIMEBuilder.Attachment]) {
        func id(_ file: MIMEBuilder.Attachment) -> String? { file.contentId.map(CIDImageInliner.normalize) }
        let images = order.compactMap { want in loaded.first { id($0) == want } }
        let used = Set(order)
        let files = loaded.filter { !(id($0).map(used.contains) ?? false) }.map { file -> MIMEBuilder.Attachment in
            var file = file
            file.contentId = nil
            return file
        }
        return (images, files)
    }

    // MARK: - The editor

    /// The images of `text`, in order.
    static func images(in text: NSAttributedString) -> [ComposeInlineImageAttachment] {
        var out: [ComposeInlineImageAttachment] = []
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, _, _ in
            if let image = value as? ComposeInlineImageAttachment { out.append(image) }
        }
        return out
    }

    private static func placeholderIndexes(_ text: NSAttributedString) -> [Int] {
        let ns = text.string as NSString
        return (0..<ns.length).filter { ns.character(at: $0) == 0xFFFC }
    }

    /// Shows `images` on the U+FFFC characters of `storage`: one already
    /// showing one of them keeps it, the others take the rest in order, and
    /// one past them shows nothing. After the text was set again, an undone
    /// send came back, or a draft's images loaded.
    static func attach(_ images: [ComposeInlineImageAttachment], in storage: NSTextStorage) {
        let wanted = Set(images.compactMap(\.file.contentId))
        let indexes = placeholderIndexes(storage)
        let current = indexes.map {
            storage.attribute(.attachment, at: $0, effectiveRange: nil) as? ComposeInlineImageAttachment
        }
        let kept = Set(current.compactMap { $0?.file.contentId }.filter(wanted.contains))
        var rest = images.filter { !kept.contains($0.file.contentId ?? "") }.makeIterator()
        storage.beginEditing()
        for (index, shown) in zip(indexes, current) {
            if let id = shown?.file.contentId, kept.contains(id) { continue }
            let range = NSRange(location: index, length: 1)
            if let next = rest.next() {
                storage.addAttribute(.attachment, value: next, range: range)
            } else if shown != nil {
                storage.removeAttribute(.attachment, range: range)
            }
        }
        storage.endEditing()
    }

    /// Each U+FFFC without an image gets the next of `known` that is no
    /// longer in the text: an edit that rewrote the span (a format toggle,
    /// a move) keeps the character but not its image.
    static func reattachMissing(_ known: [ComposeInlineImageAttachment], in storage: NSTextStorage) {
        let bare = placeholderIndexes(storage).filter {
            !(storage.attribute(.attachment, at: $0, effectiveRange: nil) is ComposeInlineImageAttachment)
        }
        guard !bare.isEmpty else { return }
        let present = Set(images(in: storage).compactMap(\.file.contentId))
        var missing = known.filter { !present.contains($0.file.contentId ?? "") }.makeIterator()
        storage.beginEditing()
        for index in bare {
            guard let image = missing.next() else { break }
            storage.addAttribute(.attachment, value: image, range: NSRange(location: index, length: 1))
        }
        storage.endEditing()
    }

    /// Pasted or dropped `text`: its k-th U+FFFC shows the image `ids[k]`
    /// names when `known` has it (a copy within the body), else it is dropped.
    static func pasted(_ text: String, ids: [String],
                       known: [String: ComposeInlineImageAttachment]) -> NSAttributedString {
        let out = NSMutableAttributedString()
        for (k, piece) in text.split(separator: placeholder, omittingEmptySubsequences: false).enumerated() {
            if k > 0, ids.indices.contains(k - 1), let image = known[ids[k - 1]] {
                out.append(NSAttributedString(attachment: image))
            }
            out.append(NSAttributedString(string: String(piece)))
        }
        return out
    }
}

/// An image in the compose body: the file sent as its `cid:` part, and a
/// copy of at most `maxDisplayPixelSide` drawn at its natural size, or
/// scaled to the line's width, aspect kept.
final class ComposeInlineImageAttachment: NSTextAttachment {
    let file: MIMEBuilder.Attachment
    private let pixelSize: CGSize

    init?(file: MIMEBuilder.Attachment) {
        guard let thumbnail = ComposeInlineImages.thumbnail(file.data) else { return nil }
        self.file = file
        pixelSize = thumbnail.pixelSize
        super.init(data: nil, ofType: nil)
        thumbnail.image.accessibilityDescription = file.filename
        image = thumbnail.image
    }

    required init?(coder: NSCoder) { nil }

    func fitted(toWidth width: CGFloat) -> CGRect {
        let w = max(1, min(pixelSize.width, width))
        return CGRect(x: 0, y: 0, width: w, height: (w * pixelSize.height / pixelSize.width).rounded())
    }

    override func attachmentBounds(for textContainer: NSTextContainer?, proposedLineFragment lineFrag: NSRect,
                                   glyphPosition position: CGPoint, characterIndex charIndex: Int) -> NSRect {
        fitted(toWidth: lineFrag.width - 2 * (textContainer?.lineFragmentPadding ?? 0))
    }
}

import AppKit
import CryptoKit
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
    /// An image of more pixels is refused before it is decoded.
    static let maxSourcePixels = 50_000_000
    /// The body shows a PNG or GIF of at most this many pixels: it decodes
    /// whole (about 64 MB), maybe on the main thread. JPEG and HEIC decode
    /// subsampled. A larger one put in is first scaled to `maxPixelSide`,
    /// off the main thread.
    static let maxFullDecodePixels = maxPixelSide * maxPixelSide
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

    /// The types the body shows; a pasted TIFF (a screenshot) only goes in
    /// re-encoded.
    private static let shownTypes: Set<String> = [UTType.png.identifier, UTType.jpeg.identifier,
                                                  UTType.gif.identifier, UTType.heic.identifier]

    /// An image ImageIO may read, as Chat and remote images are checked:
    /// only a type its leading bytes declare (`ChatAttachments.magicType`,
    /// or TIFF's) and `allowed` reaches ImageIO, which must read it as that
    /// type, within the pixel limits, from the header alone (no decode).
    private static func checked(_ data: Data, allowed: Set<String>, toShow: Bool)
        -> (source: CGImageSource, type: UTType, size: CGSize)? {
        let b = [UInt8](data.prefix(4))
        let tiff = b == [0x49, 0x49, 0x2A, 0x00] || b == [0x4D, 0x4D, 0x00, 0x2A]
        guard let declared = ChatAttachments.magicType(data) ?? (tiff ? UTType.tiff.identifier : nil),
              allowed.contains(declared) else { return nil }
        let options = [kCGImageSourceShouldCache: false,
                       kCGImageSourceTypeIdentifierHint: declared] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, options),
              let actual = CGImageSourceGetType(source) as String?,
              actual == declared || (declared == UTType.heic.identifier && actual == UTType.heif.identifier),
              let type = UTType(actual),
              let size = pixelSize(source, options) else { return nil }
        let subsampled = [UTType.jpeg.identifier, UTType.heic.identifier].contains(declared)
        guard max(size.width, size.height) <= CGFloat(RemoteImageFetchPolicy.maxDimension),
              Int(size.width) * Int(size.height) <= (toShow && !subsampled ? maxFullDecodePixels : maxSourcePixels)
        else { return nil }
        return (source, type, size)
    }

    /// `data` as it goes in the message, named `name`, with a new
    /// Content-ID. PNG, JPEG and GIF go as they are when no side is over
    /// `maxPixelSide`; anything else (a TIFF screenshot, an HEIC photo) or
    /// a larger one is scaled down to it and written as JPEG (a photo) or
    /// PNG. Nil: not one of those images, or over the pixel limits.
    static func prepared(_ data: Data, name: String) -> MIMEBuilder.Attachment? {
        guard let (source, type, size) = checked(data, allowed: shownTypes.union([UTType.tiff.identifier]),
                                                 toShow: false) else { return nil }
        let side = Int(max(size.width, size.height))
        // Within `maxPixelSide` a side, it is within `maxFullDecodePixels`.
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

    private static func pixelSize(_ source: CGImageSource, _ options: CFDictionary) -> CGSize? {
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, 0, options) as? [CFString: Any],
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

    /// Whether the body can show `file`: the header check alone, no decode.
    /// A draft's image that fails it goes back as a file.
    static func isShowable(_ file: MIMEBuilder.Attachment) -> Bool {
        checked(file.data, allowed: shownTypes, toShow: true) != nil
    }

    /// The copy the editor draws, and the image's size in pixels (its
    /// natural size in the body). Decodes: call `warm` off the main actor
    /// first where there can be many.
    static func thumbnail(_ data: Data) -> (image: NSImage, pixelSize: CGSize)? {
        guard let (source, _, size) = checked(data, allowed: shownTypes, toShow: true),
              let image = downscaled(source, maxSide: min(Int(max(size.width, size.height)),
                                                       maxDisplayPixelSide)) else { return nil }
        return (NSImage(cgImage: image, size: size), size)
    }

    /// Thumbnails made ahead, for the editor to take. Keyed by the bytes
    /// too: two drafts may use one Content-ID (`image1`) for two images.
    private final class Thumbnails: @unchecked Sendable {
        final class Entry {
            let image: NSImage
            let pixelSize: CGSize
            init(_ image: NSImage, _ pixelSize: CGSize) { self.image = image; self.pixelSize = pixelSize }
        }
        let cache: NSCache<NSString, Entry> = {
            let cache = NSCache<NSString, Entry>()
            cache.countLimit = 64
            return cache
        }()
    }
    private static let thumbnails = Thumbnails()

    private static func thumbnailKey(_ file: MIMEBuilder.Attachment) -> NSString {
        ((file.contentId ?? "") + ":" + SHA256.hash(data: file.data).map { String(format: "%02x", $0) }.joined())
            as NSString
    }

    /// Makes the thumbnails of `files` now (off the main actor), so the
    /// editor does not decode them while it lays out.
    static func warm(_ files: [MIMEBuilder.Attachment]) {
        for file in files {
            let key = thumbnailKey(file)
            guard thumbnails.cache.object(forKey: key) == nil, let made = thumbnail(file.data) else { continue }
            thumbnails.cache.setObject(.init(made.image, made.pixelSize), forKey: key)
        }
    }

    /// The thumbnail `warm` made, else one made now.
    static func cachedThumbnail(_ file: MIMEBuilder.Attachment) -> (image: NSImage, pixelSize: CGSize)? {
        if let entry = thumbnails.cache.object(forKey: thumbnailKey(file)) {
            return (entry.image, entry.pixelSize)
        }
        return thumbnail(file.data)
    }

    // MARK: - Sending

    /// What a message is built for.
    enum Purpose {
        /// A draft: its text part is the body as it is, U+FFFC and all,
        /// to reopen from.
        case draft
        /// A send: Gmail's text part (`Markdown.sentPlainText`).
        case send(emphasis: String)
        /// A send in Plain text mode: no HTML, the images as files.
        case sendPlainText
    }

    /// The content `MailStore` sends or saves as a draft (DEC-276).
    /// `attachments`: the files, then the body's images in order. `html`
    /// makes the HTML part from the marked body and the draft whose HTML
    /// may be reused (`MailStore.htmlAlternative`).
    static func content(for purpose: Purpose, body: String, attachments: [MIMEBuilder.Attachment],
                        draft: Message?,
                        html: (_ marked: String, _ draft: Message?) -> String?) -> MIMEBuilder.Content {
        let markedBody = marked(body)
        let reusable = marked(draft, showing: attachments)
        switch purpose {
        case .draft:
            return content(text: body, html: html(markedBody, reusable), attachments: attachments)
        case .send(let emphasis):
            return content(text: Markdown.sentPlainText(markedBody, emphasis: emphasis),
                           html: html(markedBody, reusable), attachments: attachments)
        case .sendPlainText:
            return content(text: Markdown.sentPlainText(markedBody, emphasis: ""), html: nil,
                           attachments: attachments)
        }
    }

    /// Random per launch, so text quoted from a received message can never
    /// spell a token.
    private static let nonce = String(UInt64.random(in: .min ... .max), radix: 36)

    /// Markdown and the HTML builders drop U+FFFC, so the send path writes
    /// each one as a numbered token they keep as text. The no-break spaces
    /// end a URL typed right before the image.
    private static let tokenPattern = try! NSRegularExpression(
        pattern: "\u{00A0}?\u{E000}\(nonce)-(\\d+)\u{E001}\u{00A0}?")

    /// `body` with its k-th image as token k.
    static func marked(_ body: String) -> String {
        guard body.contains(placeholder) else { return body }
        let pieces = body.split(separator: placeholder, omittingEmptySubsequences: false)
        var out = String(pieces[0])
        for (k, piece) in pieces.dropFirst().enumerated() {
            out += "\u{00A0}\u{E000}\(nonce)-\(k)\u{E001}\u{00A0}" + piece
        }
        return out
    }

    /// The draft whose HTML may be reused (`OutgoingHTML.base` compares its
    /// text with the body): its text as it reopened (`reopened`), marked
    /// the same way. Its HTML goes unless it shows the body's images in
    /// `attachments` in the same order (an image replaced in place, two
    /// swapped); other `cid:` images it has (a quoted original's) count not.
    static func marked(_ draft: Message?, showing attachments: [MIMEBuilder.Attachment]) -> Message? {
        guard var draft else { return nil }
        let shown = attachments.compactMap(\.contentId).map(CIDImageInliner.normalize)
        if imageOrder(in: draft.bodyHTML).filter(Set(shown).contains) != shown { draft.bodyHTML = nil }
        let text = reopened(body: draft.bodyText, html: draft.bodyHTML,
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
    /// `multipart/related`, each once. Any other (no HTML in Plain text
    /// mode, no place left for it) goes as a file, once: never dropped.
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
        let unique = images.filter { seen.insert($0.contentId ?? "").inserted }
        let parts = unique.filter { referenced.contains(CIDImageInliner.normalize($0.contentId ?? "")) }
        let unplaced = unique.filter { !referenced.contains(CIDImageInliner.normalize($0.contentId ?? "")) }
            .map { image -> MIMEBuilder.Attachment in
                var file = image
                file.contentId = nil
                return file
            }
        return MIMEBuilder.Content(bodyText: plain, bodyHTML: shown, attachments: files + unplaced,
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
    /// DreaMail draft keeps U+FFFC in its text, one per image (its quote
    /// may still say `[image: x]`). A draft Gmail wrote says `[image: name]`
    /// and has no U+FFFC of its own: its places come from those, and a
    /// U+FFFC in it (quoted from a received mail) is dropped. A place
    /// without an image is dropped.
    static func reopened(body: String, html: String?,
                         contentIds: Set<String>) -> (body: String, order: [String]) {
        let refs = imageOrder(in: html).filter(contentIds.contains)
        let gmail = gmailPlaceholder.matches(in: body, range: NSRange(location: 0, length: (body as NSString).length))
        let places = placeholderIndexes(in: body).count
        if places > 0, gmail.isEmpty || places == refs.count {
            let pieces = body.split(separator: placeholder, omittingEmptySubsequences: false)
            let count = min(pieces.count - 1, refs.count)
            var text = String(pieces[0])
            for (k, piece) in pieces.dropFirst().enumerated() {
                text += (k < count ? placeholder : "") + piece
            }
            return (text, Array(refs.prefix(count)))
        }
        let ns = body as NSString
        let count = min(gmail.count, refs.count)
        var text = ""
        var last = 0
        for (k, match) in gmail.enumerated() {
            text += withoutPlaces(ns.substring(with: NSRange(location: last, length: match.range.location - last)))
            text += k < count ? placeholder : withoutPlaces(ns.substring(with: match.range))
            last = NSMaxRange(match.range)
        }
        return (text + withoutPlaces(ns.substring(from: last)), Array(refs.prefix(count)))
    }

    /// A draft's files, loaded with their Content-IDs, as the body's images
    /// in `order`, and the files left, without a Content-ID: attachments.
    /// An image of `order` that is missing or that `showable` refuses goes
    /// with the files (once), never lost; `dropped` holds its places (the
    /// k-th of `order`), for `removingPlaces`.
    static func split(_ loaded: [MIMEBuilder.Attachment], order: [String],
                      showable: (MIMEBuilder.Attachment) -> Bool = isShowable)
        -> (images: [MIMEBuilder.Attachment], files: [MIMEBuilder.Attachment], dropped: IndexSet) {
        func id(_ file: MIMEBuilder.Attachment) -> String? { file.contentId.map(CIDImageInliner.normalize) }
        var verdict: [String: Bool] = [:]
        var images: [MIMEBuilder.Attachment] = []
        var dropped = IndexSet()
        for (k, want) in order.enumerated() {
            guard let file = loaded.first(where: { id($0) == want }) else {
                dropped.insert(k)
                continue
            }
            let ok = verdict[want] ?? showable(file)
            verdict[want] = ok
            if ok { images.append(file) } else { dropped.insert(k) }
        }
        let shown = Set(images.compactMap(id))
        let files = loaded.filter { !(id($0).map(shown.contains) ?? false) }.map { file -> MIMEBuilder.Attachment in
            var file = file
            file.contentId = nil
            return file
        }
        return (images, files, dropped)
    }

    /// `body` without the image places `places` (the k-th U+FFFC), and
    /// `caret` moved back past the ones before it.
    static func removingPlaces(_ body: String, _ places: IndexSet, caret: Int) -> (body: String, caret: Int) {
        let ns = NSMutableString(string: body)
        var caret = caret
        for index in placeholderIndexes(in: body).enumerated().filter({ places.contains($0.offset) })
            .map(\.element).reversed() {
            ns.replaceCharacters(in: NSRange(location: index, length: 1), with: "")
            if index < caret { caret -= 1 }
        }
        return (ns as String, caret)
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

    /// Text from outside the user's own editing (a `mailto:` body, an AI
    /// answer, a quote) with no image places: an image never lands on one.
    static func withoutPlaces(_ text: String) -> String {
        text.replacingOccurrences(of: placeholder, with: "")
    }

    /// The indexes, in the body's images (in order), of those in `range`
    /// of `body`.
    static func imageIndexes(in range: NSRange, of body: String) -> Range<Int> {
        let places = placeholderIndexes(in: body)
        let first = places.prefix { $0 < range.location }.count
        return first..<(first + places.filter { NSLocationInRange($0, range) }.count)
    }

    /// UTF-16 offsets of the U+FFFC characters of `text`.
    static func placeholderIndexes(in text: String) -> [Int] {
        let ns = text as NSString
        var out: [Int] = []
        var range = NSRange(location: 0, length: ns.length)
        while true {
            let found = ns.range(of: placeholder, options: .literal, range: range)
            guard found.location != NSNotFound else { return out }
            out.append(found.location)
            range = NSRange(location: NSMaxRange(found), length: ns.length - NSMaxRange(found))
        }
    }

    private static func placeholderIndexes(_ text: NSAttributedString) -> [Int] {
        placeholderIndexes(in: text.string)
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

    /// An edit that rewrote a span as plain text (a format toggle, a list)
    /// keeps U+FFFC but not its image. Each U+FFFC without one gets back,
    /// in order, the images of `before` (the body's images before the edit,
    /// in body order) that the text no longer shows; a deleted image is not
    /// among them. Only when the edit kept every place (`placesBefore`): one
    /// that deleted an image never puts it on another U+FFFC. Returns the
    /// places the text has now.
    @discardableResult
    static func reattachMissing(_ before: [ComposeInlineImageAttachment], placesBefore: Int,
                                in storage: NSTextStorage) -> Int {
        let places = placeholderIndexes(storage)
        guard !before.isEmpty, places.count >= placesBefore else { return places.count }
        let bare = places.filter {
            !(storage.attribute(.attachment, at: $0, effectiveRange: nil) is ComposeInlineImageAttachment)
        }
        guard !bare.isEmpty else { return places.count }
        // Counted: an image copied twice may have lost one of its two places.
        var present: [String: Int] = [:]
        for image in images(in: storage) { present[image.file.contentId ?? "", default: 0] += 1 }
        var missing = before.filter { image in
            let id = image.file.contentId ?? ""
            guard let left = present[id], left > 0 else { return true }
            present[id] = left - 1
            return false
        }.makeIterator()
        storage.beginEditing()
        for index in bare {
            guard let image = missing.next() else { break }
            storage.addAttribute(.attachment, value: image, range: NSRange(location: index, length: 1))
        }
        storage.endEditing()
        return places.count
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

    /// An image the body cannot show (it should never get here: a draft's
    /// go back as files first) is drawn as a photo symbol and still sent.
    init(file: MIMEBuilder.Attachment) {
        let thumbnail = ComposeInlineImages.cachedThumbnail(file)
        self.file = file
        pixelSize = thumbnail?.pixelSize ?? CGSize(width: 48, height: 48)
        super.init(data: nil, ofType: nil)
        let shown = thumbnail?.image ?? NSImage(systemSymbolName: "photo", accessibilityDescription: nil)
        shown?.accessibilityDescription = file.filename
        image = shown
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

import XCTest
import AppKit

final class ComposeAttachmentDropTests: XCTestCase {
    func testDedupeAppendSkipsPathDuplicates() {
        let a = URL(fileURLWithPath: "/tmp/a.pdf")
        let b = URL(fileURLWithPath: "/tmp/b.pdf")
        let aAgain = URL(fileURLWithPath: "/tmp/a.pdf")
        let result = ComposeAttachmentDrop.dedupeAppend(existing: [a],
                                                        incoming: [b, aAgain, b])
        XCTAssertEqual(result.map(\.path), ["/tmp/a.pdf", "/tmp/b.pdf"])
    }

    func testDedupeAppendIgnoresNonFileURLs() {
        let file = URL(fileURLWithPath: "/tmp/doc.pdf")
        let web = URL(string: "https://example.com/doc.pdf")!
        let result = ComposeAttachmentDrop.dedupeAppend(existing: [],
                                                        incoming: [web, file])
        XCTAssertEqual(result.map(\.lastPathComponent), ["doc.pdf"])
    }

    func testDedupeAppendPreservesExistingOrder() {
        let a = URL(fileURLWithPath: "/tmp/a.pdf")
        let b = URL(fileURLWithPath: "/tmp/b.pdf")
        let c = URL(fileURLWithPath: "/tmp/c.pdf")
        let result = ComposeAttachmentDrop.dedupeAppend(existing: [a, b],
                                                        incoming: [c, a])
        XCTAssertEqual(result.map(\.lastPathComponent), ["a.pdf", "b.pdf", "c.pdf"])
    }

    func testDedupeAppendStandardizesPaths() {
        // `/tmp/./x.pdf` and `/tmp/x.pdf` are the same file.
        let a = URL(fileURLWithPath: "/tmp/./x.pdf")
        let b = URL(fileURLWithPath: "/tmp/x.pdf")
        let result = ComposeAttachmentDrop.dedupeAppend(existing: [a],
                                                        incoming: [b])
        XCTAssertEqual(result.count, 1)
    }

    func testFileURLsFromEmptyPasteboard() {
        let pb = NSPasteboard.withUniqueName()
        defer { pb.releaseGlobally() }
        pb.clearContents()
        XCTAssertTrue(ComposeAttachmentDrop.fileURLs(from: pb).isEmpty)
        XCTAssertFalse(ComposeAttachmentDrop.containsFileURLs(pb))
    }

    func testFileURLsFromPasteboardReadsFileOnly() {
        let pb = NSPasteboard.withUniqueName()
        defer { pb.releaseGlobally() }
        pb.clearContents()
        let file = URL(fileURLWithPath: "/tmp/attach-test.pdf")
        let web = URL(string: "https://example.com/x.pdf")!
        pb.writeObjects([file as NSURL, web as NSURL])
        let urls = ComposeAttachmentDrop.fileURLs(from: pb)
        XCTAssertEqual(urls.map(\.path), [file.path])
        XCTAssertTrue(ComposeAttachmentDrop.containsFileURLs(pb))
    }

    func testMergeNewFilenamesSkipsDuplicates() {
        let merge = ComposeAttachmentDrop.mergeNewFilenames(
            existing: ["a.pdf"],
            incoming: ["b.pdf", "a.pdf", "c.pdf"])
        XCTAssertEqual(merge.added, ["b.pdf", "c.pdf"])
        XCTAssertEqual(merge.skippedDuplicate, 1)
        XCTAssertEqual(merge.failedReads, 0)
    }

    func testMergeNewFilenamesAllDuplicates() {
        let merge = ComposeAttachmentDrop.mergeNewFilenames(
            existing: ["a.pdf", "b.pdf"],
            incoming: ["a.pdf", "b.pdf"],
            failedReads: 0)
        XCTAssertTrue(merge.added.isEmpty)
        XCTAssertEqual(merge.skippedDuplicate, 2)
        XCTAssertEqual(
            ComposeAttachmentDrop.dropStatusMessage(merge: merge, attempted: 2),
            "Those files are already attached.")
    }

    func testDropStatusAllFailed() {
        let merge = ComposeAttachmentDrop.FilenameMerge(
            added: [], skippedDuplicate: 0, failedReads: 2)
        XCTAssertEqual(
            ComposeAttachmentDrop.dropStatusMessage(merge: merge, attempted: 2),
            "Couldn't read the files.")
    }

    func testDropStatusPartialFailures() {
        let merge = ComposeAttachmentDrop.FilenameMerge(
            added: ["ok.pdf"], skippedDuplicate: 1, failedReads: 1)
        let msg = ComposeAttachmentDrop.dropStatusMessage(merge: merge, attempted: 3)
        XCTAssertEqual(msg, "1 file couldn't be read; 1 already attached.")
    }

    func testDropStatusCleanAddIsNil() {
        let merge = ComposeAttachmentDrop.FilenameMerge(
            added: ["a.pdf"], skippedDuplicate: 0, failedReads: 0)
        XCTAssertNil(ComposeAttachmentDrop.dropStatusMessage(merge: merge, attempted: 1))
    }

    // MARK: - Paste (owner's bug 2026-12-16: ⌘V of an image did nothing)

    /// A pasteboard of its own, filled by `fill`, released after `body`.
    private func withPasteboard(_ fill: (NSPasteboard) -> Void,
                                _ body: (NSPasteboard) -> Void) {
        let pb = NSPasteboard.withUniqueName()
        defer { pb.releaseGlobally() }
        pb.clearContents()
        fill(pb)
        body(pb)
    }

    private static func tiff() -> Data {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 2, pixelsHigh: 2,
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                   isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: 0, bitsPerPixel: 0)!
        return rep.tiffRepresentation!
    }

    private static func png() -> Data {
        NSBitmapImageRep(data: tiff())!.representation(using: .png, properties: [:])!
    }

    func testScreenshotPasteIsAnImage() {
        let png = Self.png()
        withPasteboard({ $0.setData(png, forType: .png) }) { pb in
            XCTAssertTrue(ComposeAttachmentDrop.mayAttachOnPaste(pb), "Paste stays on")
            XCTAssertEqual(ComposeAttachmentDrop.pastedAttachment(from: pb), .image(png, .png))
        }
    }

    func testTIFFOnlyPasteIsAnImageSavedAsPNG() {
        let tiff = Self.tiff()
        withPasteboard({ $0.setData(tiff, forType: .tiff) }) { pb in
            XCTAssertEqual(ComposeAttachmentDrop.pastedAttachment(from: pb), .image(tiff, .tiff))
        }
        let png = ComposeAttachmentDrop.pngData(tiff, type: .tiff)
        XCTAssertEqual(png.flatMap { NSBitmapImageRep(data: $0)?.pixelsWide }, 2)
        XCTAssertEqual(png?.prefix(4), Data([0x89, 0x50, 0x4E, 0x47]), "PNG bytes")
        XCTAssertNil(ComposeAttachmentDrop.pngData(Data("not an image".utf8), type: .tiff))
    }

    /// A browser's Copy Image also puts the image's address as text.
    func testCopiedWebImageWithItsURLIsAnImage() {
        let png = Self.png()
        withPasteboard({
            $0.setData(png, forType: .png)
            $0.setString("https://example.com/photo.png", forType: .string)
        }) { pb in
            XCTAssertEqual(ComposeAttachmentDrop.pastedAttachment(from: pb), .image(png, .png))
        }
    }

    /// Text copied with a picture (a page, a document) pastes as text.
    func testImageWithRealTextPastesText() {
        withPasteboard({
            $0.setData(Self.png(), forType: .png)
            $0.setString("Quarterly report, see below", forType: .string)
        }) { pb in
            XCTAssertNil(ComposeAttachmentDrop.pastedAttachment(from: pb))
        }
    }

    /// A spreadsheet cell (Numbers, Excel) comes with a picture and rich
    /// text: a cell holding a link, or an empty one, still pastes as text.
    func testSpreadsheetCellWithALinkPastesText() {
        for text in ["https://example.com", "\n"] {
            withPasteboard({
                $0.setData(Self.png(), forType: .png)
                $0.setString("<table><tr><td>\(text)</td></tr></table>", forType: .html)
                $0.setString(text, forType: .string)
            }) { pb in
                XCTAssertNil(ComposeAttachmentDrop.pastedAttachment(from: pb), text)
            }
        }
    }

    func testTextPastesText() {
        withPasteboard({ $0.setString("Hello there", forType: .string) }) { pb in
            XCTAssertFalse(ComposeAttachmentDrop.mayAttachOnPaste(pb), "the text view decides")
            XCTAssertNil(ComposeAttachmentDrop.pastedAttachment(from: pb))
        }
        withPasteboard({
            $0.setString("<b>Hello</b> there", forType: .html)
            $0.setString("Hello there", forType: .string)
        }) { pb in
            XCTAssertNil(ComposeAttachmentDrop.pastedAttachment(from: pb), "rich text stays text")
        }
    }

    /// Finder's Copy puts the file and its name as text: the file wins.
    func testFinderCopyIsTheFile() {
        let file = URL(fileURLWithPath: "/tmp/report.pdf")
        withPasteboard({
            $0.writeObjects([file as NSURL])
            $0.setString("report.pdf", forType: .string)
        }) { pb in
            XCTAssertTrue(ComposeAttachmentDrop.mayAttachOnPaste(pb))
            XCTAssertEqual(ComposeAttachmentDrop.pastedAttachment(from: pb), .files([file]))
        }
    }

    func testPastedImageNamesDoNotCollide() {
        XCTAssertEqual(ComposeAttachmentDrop.pastedImageName(taken: []), "image.png")
        XCTAssertEqual(ComposeAttachmentDrop.pastedImageName(taken: ["image.png"]), "image 2.png")
        XCTAssertEqual(ComposeAttachmentDrop.pastedImageName(taken: ["image.png", "image 2.png"]),
                       "image 3.png")
    }
}

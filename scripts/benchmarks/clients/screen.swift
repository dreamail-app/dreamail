// Reads times off the screen for the mail client comparison
// (docs/performance.md), the same way for every app: ScreenCaptureKit hands
// over each new picture of the display with the time it was shown.
//   screen shot OUT.png [X,Y,W,H]
//   screen text IN.png                    the text on a picture, as JSON (Vision)
//   screen body IN.png X,Y,W,H            is a message body in the area? as JSON
//   screen share IN.png X,Y,W,H RRGGBB    the share of the area with about that colour
//   screen diff A.png B.png X,Y,W,H       the box of what differs in the area, as X Y W H
//   screen start X,Y,W,H --list X,Y,W,H [--seconds N] [--save DIR] -- APP [K=V ...] [-- ARG ...]
//   screen clicks X,Y,W,H --points X,Y;X,Y;... [--seconds N] [--save DIR]
// With BENCH_ONLY=1 (a Mac in use, see mac.py) a picture holds the windows of
// the measured app and nothing else: those of BENCH_PID, or, while an app is
// being launched, those of apps that were not running before. And `clicks`
// posts no event unless BENCH_PID is in front and under the point; else it
// exits with 77.
// Areas and points are in points of the main display. Times are in ms from
// just before the launch request or the mouse press.
import AppKit
import CoreMedia
import ScreenCaptureKit
import Vision

/// A colour channel this many of 255 shades off is not a visible change.
let unseen = 3

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

func rect(_ string: String) -> CGRect {
    let v = string.split(separator: ",").compactMap { Double($0) }
    guard v.count == 4 else { fail("not X,Y,W,H: \(string)") }
    return CGRect(x: v[0], y: v[1], width: v[2], height: v[3])
}

let ticksToMs: Double = {
    var base = mach_timebase_info_data_t()
    mach_timebase_info(&base)
    return Double(base.numer) / Double(base.denom) / 1e6
}()

struct Picture {
    let time: UInt64
    let pixels: [UInt8]
    let width: Int
    let height: Int

    func image() -> CGImage? {
        var copy = pixels
        return copy.withUnsafeMutableBytes { raw in
            CGContext(data: raw.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)?.makeImage()
        }
    }

    private func count(in area: CGRect, _ test: (Int, Int, Int) -> Bool) -> (hits: Int, all: Int) {
        var hits = 0, all = 0
        for y in max(0, Int(area.minY))..<max(0, min(height, Int(area.maxY))) {
            for x in max(0, Int(area.minX))..<max(0, min(width, Int(area.maxX))) {
                let i = (y * width + x) * 4
                all += 1
                if test(Int(pixels[i + 2]), Int(pixels[i + 1]), Int(pixels[i])) { hits += 1 }
            }
        }
        return (hits, max(all, 1))
    }

    func share(of color: Int, in area: CGRect) -> Double {
        let r = color >> 16, g = color >> 8 & 255, b = color & 255
        let found = count(in: area) { abs($0 - r) < 40 && abs($1 - g) < 40 && abs($2 - b) < 40 }
        return Double(found.hits) / Double(found.all)
    }

    /// What of a message is there, under the 130 points that sender, subject
    /// and buttons take: dark text, and the dark title bar (#111827) and blue
    /// buttons (#2563eb) that only the test newsletters have.
    func body(in area: CGRect) -> [String: Any] {
        let part = CGRect(x: area.minX, y: area.minY + 130, width: area.width, height: max(0, area.height - 130))
        let text = count(in: part) { max($0, $1, $2) < 130 && max($0, $1, $2) - min($0, $1, $2) < 60 }.hits
        let bar = count(in: part) { abs($0 - 17) < 14 && abs($1 - 24) < 14 && abs($2 - 39) < 14 }.hits
        let button = count(in: part) { abs($0 - 37) < 25 && abs($1 - 99) < 25 && abs($2 - 235) < 25 }.hits
        return ["dark_pixels": text, "newsletter_pixels": bar + button]
    }

    /// Pixels in `area` that differ visibly from `other`'s; stops at `enough`.
    func changed(from other: Picture, in area: CGRect, enough: Int = .max) -> Int {
        let x0 = max(0, Int(area.minX)), x1 = min(width, Int(area.maxX))
        let y0 = max(0, Int(area.minY)), y1 = min(height, Int(area.maxY))
        guard x1 > x0, y1 > y0 else { return 0 }
        var count = 0
        pixels.withUnsafeBufferPointer { a in
            other.pixels.withUnsafeBufferPointer { b in
                for y in y0..<y1 {
                    let start = (y * width + x0) * 4, length = (x1 - x0) * 4
                    if memcmp(a.baseAddress! + start, b.baseAddress! + start, length) == 0 { continue }
                    var i = start
                    while i < start + length {
                        if abs(Int(a[i]) - Int(b[i])) > unseen || abs(Int(a[i + 1]) - Int(b[i + 1])) > unseen
                            || abs(Int(a[i + 2]) - Int(b[i + 2])) > unseen { count += 1 }
                        i += 4
                    }
                    if count >= enough { return }
                }
            }
        }
        return count
    }
}

let environment = ProcessInfo.processInfo.environment
/// Marks the events of these tools: see `watch` in ui.swift.
let ours: Int64 = 0xBE7C4

func checkTarget(_ point: CGPoint) {
    guard let wanted = environment["BENCH_PID"] else { return }
    func refuse(_ why: String) -> Never {
        FileHandle.standardError.write(Data("refused: \(why)\n".utf8))
        exit(77)
    }
    guard let pid = pid_t(wanted) else { refuse("no app to act on") }
    let front = NSWorkspace.shared.frontmostApplication
    guard front?.processIdentifier == pid else { refuse("\(front?.localizedName ?? "no app") is in front, not the measured app") }
    let list = (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]) ?? []
    let under = list.first { window in
        let bounds = (window["kCGWindowBounds"] as? [String: Any]) ?? [:]
        func side(_ name: String) -> Double { (bounds[name] as? NSNumber)?.doubleValue ?? 0 }
        return (window["kCGWindowLayer"] as? NSNumber)?.intValue == 0
            && CGRect(x: side("X"), y: side("Y"), width: side("Width"), height: side("Height")).contains(point)
    }
    guard (under?["kCGWindowOwnerPID"] as? NSNumber)?.int32Value == pid else { refuse("the point is not on the measured app's window") }
}

/// The text of an area as it is on the final picture: which pixels are ink,
/// how much they stand out from the background, and the rest.
struct Text {
    private var ink: [(at: Int, contrast: Int)] = [], paper: [(at: Int, shade: Int)] = []
    private let ground: Int

    static func shade(_ p: [UInt8], _ i: Int) -> Int { (Int(p[i]) * 11 + Int(p[i + 1]) * 59 + Int(p[i + 2]) * 30) / 100 }

    init(_ picture: Picture, in area: CGRect) {
        var places: [Int] = [], count = [Int](repeating: 0, count: 256)
        for y in max(0, Int(area.minY))..<min(picture.height, Int(area.maxY)) {
            for x in max(0, Int(area.minX))..<min(picture.width, Int(area.maxX)) {
                let i = (y * picture.width + x) * 4
                places.append(i)
                count[Text.shade(picture.pixels, i)] += 1
            }
        }
        ground = count.indices.max { count[$0] < count[$1] } ?? 255
        for i in places {
            let shade = Text.shade(picture.pixels, i)
            if abs(shade - ground) > 60 { ink.append((i, shade - ground)) } else { paper.append((i, shade)) }
        }
    }

    var pixels: Int { ink.count }

    /// Four fifths of the ink has at least 40% of its strength, on the
    /// background it has in the end: the text can be read.
    func isReadable(on picture: Picture) -> Bool {
        guard !ink.isEmpty else { return false }
        let strong = ink.filter { spot in
            let now = Text.shade(picture.pixels, spot.at) - ground
            return spot.contrast > 0 ? now * 10 >= spot.contrast * 4 : now * 10 <= spot.contrast * 4
        }.count
        let quiet = paper.filter { abs(Text.shade(picture.pixels, $0.at) - $0.shade) <= 40 }.count
        return strong * 5 >= ink.count * 4 && quiet * 5 >= paper.count * 4
    }
}

/// Keeps every new picture of one area of the display.
final class Recorder: NSObject, SCStreamOutput, SCStreamDelegate {
    private let lock = NSLock()
    private var kept: [Picture] = []
    private(set) var dropped = 0
    private var session: SCStream?
    private let queue = DispatchQueue(label: "recorder", qos: .userInteractive)

    func start(_ area: CGRect, launching: Bool = false) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: false)
        guard let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) else { fail("no display") }
        let configuration = SCStreamConfiguration()
        configuration.sourceRect = area
        configuration.width = Int(area.width)
        configuration.height = Int(area.height)
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 120)
        configuration.pixelFormat = kCVPixelFormatType_32BGRA
        configuration.colorSpaceName = CGColorSpace.sRGB
        configuration.showsCursor = false
        configuration.queueDepth = 8
        let filter: SCContentFilter
        if environment["BENCH_ONLY"] != "1" {
            filter = SCContentFilter(display: display, excludingWindows: [])
        } else if launching {
            // The app is not running yet: leave out every app that is.
            filter = SCContentFilter(display: display, excludingApplications: content.applications, exceptingWindows: [])
        } else {
            guard let wanted = environment["BENCH_PID"].flatMap({ pid_t($0) }) else { fail("no app to take a picture of") }
            let measured = content.applications.filter { $0.processID == wanted }
            guard !measured.isEmpty else { fail("the measured app has no window") }
            filter = SCContentFilter(display: display, including: measured, exceptingWindows: [])
        }
        let stream = SCStream(filter: filter, configuration: configuration, delegate: self)
        try stream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        try await stream.startCapture()
        session = stream
    }

    func stop() async { try? await session?.stopCapture() }

    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, let pixels = CMSampleBufferGetImageBuffer(buffer),
              let info = (CMSampleBufferGetSampleAttachmentsArray(buffer, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]])?.first,
              let status = info[.status] as? Int, status == SCFrameStatus.complete.rawValue else { return }
        let time = (info[.displayTime] as? NSNumber)?.uint64Value ?? mach_absolute_time()
        CVPixelBufferLockBaseAddress(pixels, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pixels) else { return }
        let width = CVPixelBufferGetWidth(pixels), height = CVPixelBufferGetHeight(pixels)
        let stride = CVPixelBufferGetBytesPerRow(pixels)
        var copy = [UInt8](repeating: 0, count: width * height * 4)
        copy.withUnsafeMutableBytes { target in
            for y in 0..<height { memcpy(target.baseAddress! + y * width * 4, base + y * stride, width * 4) }
        }
        lock.lock()
        defer { lock.unlock() }
        if let last = kept.last, last.pixels == copy { return }
        // About 1.7 GB of pictures at 1320 x 800.
        if kept.count < 400 { kept.append(Picture(time: time, pixels: copy, width: width, height: height)) } else { dropped += 1 }
    }

    func stream(_ stream: SCStream, didStopWithError error: Error) { fail("the recording stopped: \(error)") }

    func pictures() -> [Picture] {
        lock.lock()
        defer { lock.unlock() }
        return kept
    }

    /// Forgets all but the picture now on the screen.
    func restart() {
        lock.lock()
        defer { lock.unlock() }
        kept = Array(kept.suffix(1))
    }
}

func read(_ image: CGImage) -> [(text: String, box: CGRect)] {
    // A virtual machine may lack what the accurate model runs on.
    for (level, onlyCPU) in [(VNRequestTextRecognitionLevel.accurate, false), (.accurate, true), (.fast, true)] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = level
        request.usesLanguageCorrection = false
        if onlyCPU, request.responds(to: NSSelectorFromString("setUsesCPUOnly:")) { request.setValue(true, forKey: "usesCPUOnly") }
        do { try VNImageRequestHandler(cgImage: image, options: [:]).perform([request]) } catch {
            FileHandle.standardError.write(Data("text recognition: \(error)\n".utf8))
            continue
        }
        let width = Double(image.width), height = Double(image.height)
        let lines = (request.results ?? []).compactMap { line -> (text: String, box: CGRect)? in
            guard let best = line.topCandidates(1).first else { return nil }
            let b = line.boundingBox
            return (best.string, CGRect(x: b.minX * width, y: (1 - b.maxY) * height, width: b.width * width, height: b.height * height))
        }
        if !lines.isEmpty { return lines }
    }
    return []
}

func save(_ image: CGImage?, _ path: String) {
    guard let image, let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { return }
    try? data.write(to: URL(fileURLWithPath: path))
}

func load(_ path: String) -> Picture? {
    guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)), let image = NSBitmapImageRep(data: data)?.cgImage else { return nil }
    var pixels = [UInt8](repeating: 0, count: image.width * image.height * 4)
    pixels.withUnsafeMutableBytes { raw in
        let context = CGContext(data: raw.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        context?.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    }
    return Picture(time: 0, pixels: pixels, width: image.width, height: image.height)
}

func orNull(_ value: Double?) -> Any {
    if let value { return value }
    return NSNull()
}

func printJSON(_ value: Any) {
    print(String(data: try! JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]), encoding: .utf8)!)
}

@main
struct Screen {
    @MainActor static func main() async {
        _ = NSApplication.shared
        var args = Array(CommandLine.arguments.dropFirst())
        guard !args.isEmpty else { fail("usage: see the top of screen.swift") }
        let command = args.removeFirst()
        func option(_ name: String) -> String? {
            let end = args.firstIndex(of: "--") ?? args.count
            guard let at = args[..<end].firstIndex(of: name), at + 1 < end else { return nil }
            return args[at + 1]
        }
        do {
            switch command {
            case "shot":
                let area = args.count > 1 ? rect(args[1]) : CGDisplayBounds(CGMainDisplayID())
                let recorder = Recorder()
                try await recorder.start(area)
                for _ in 0..<50 where recorder.pictures().isEmpty { try await Task.sleep(nanoseconds: 100_000_000) }
                await recorder.stop()
                guard let picture = recorder.pictures().last else { fail("no picture") }
                save(picture.image(), args[0])
            case "text":
                guard let image = NSBitmapImageRep(data: try Data(contentsOf: URL(fileURLWithPath: args[0])))?.cgImage else { fail("not a picture") }
                printJSON(read(image).map { ["text": $0.text, "x": $0.box.minX, "y": $0.box.minY, "width": $0.box.width, "height": $0.box.height] as [String: Any] })
            case "body":
                guard let picture = load(args[0]) else { fail("not a picture") }
                printJSON(picture.body(in: rect(args[1])))
            case "share":
                guard let picture = load(args[0]), let color = Int(args[2], radix: 16) else { fail("not a picture and a colour") }
                print(picture.share(of: color, in: rect(args[1])))
            case "diff":
                guard let a = load(args[0]), let b = load(args[1]), a.width == b.width, a.height == b.height else { fail("not two pictures of one size") }
                let area = rect(args[2]).intersection(CGRect(x: 0, y: 0, width: a.width, height: a.height))
                func differs(_ part: CGRect) -> Bool { a.changed(from: b, in: part, enough: 1) > 0 }
                let columns = (Int(area.minX)..<Int(area.maxX)).filter { differs(CGRect(x: CGFloat($0), y: area.minY, width: 1, height: area.height)) }
                let lines = (Int(area.minY)..<Int(area.maxY)).filter { differs(CGRect(x: area.minX, y: CGFloat($0), width: area.width, height: 1)) }
                guard let x0 = columns.first, let x1 = columns.last, let y0 = lines.first, let y1 = lines.last else { fail("no difference") }
                print(x0, y0, x1 - x0 + 1, y1 - y0 + 1)
            case "start":
                try await start(args, option)
            case "clicks":
                try await clicks(args, option)
            default:
                fail("unknown command \(command)")
            }
        } catch { fail("\(command): \(error)") }
        exit(0)
    }

    @MainActor static func start(_ args: [String], _ option: (String) -> String?) async throws {
        let area = rect(args[0]), list = rect(option("--list") ?? "").offsetBy(dx: -area.minX, dy: -area.minY)
        let seconds = Double(option("--seconds") ?? "") ?? 12
        var rest = Array(args[(args.firstIndex(of: "--")! + 1)...])
        let app = URL(fileURLWithPath: rest.removeFirst())
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        let split = rest.firstIndex(of: "--") ?? rest.count
        for pair in rest[..<split] {
            let parts = pair.split(separator: "=", maxSplits: 1).map(String.init)
            configuration.environment[parts[0]] = parts.count > 1 ? parts[1] : ""
        }
        configuration.arguments = Array(rest[min(split + 1, rest.count)...])

        let recorder = Recorder()
        try await recorder.start(area, launching: true)
        try await Task.sleep(nanoseconds: 1_000_000_000)
        recorder.restart()
        let began = mach_absolute_time()
        let running = try await NSWorkspace.shared.openApplication(at: app, configuration: configuration)
        try await Task.sleep(nanoseconds: UInt64(seconds * 1e9))
        await recorder.stop()

        let pictures = recorder.pictures()
        guard let before = pictures.first else { fail("no picture of the screen") }
        let after = Array(pictures.dropFirst()).filter { $0.time >= began }
        func ms(_ picture: Picture) -> Double { ((Double(picture.time - began) * ticksToMs) * 10).rounded() / 10 }
        // A window covers far more than 2% of its own area as soon as it shows.
        let least = Int(area.width * area.height * 0.02)
        let window = after.first { $0.changed(from: before, in: CGRect(origin: .zero, size: area.size), enough: least) >= least }
        // The first rows as they are in the end, and the first picture that has them.
        let text = after.last.map { Text($0, in: list) }
        let at = text.flatMap { text in after.firstIndex { text.isReadable(on: $0) } }
        let rows = at.map { after[$0] }
        if let directory = option("--save") {
            save(rows?.image(), "\(directory)/list-shown.png")
            if let at, at > 0 { save(after[at - 1].image(), "\(directory)/list-before.png") }
            save(window?.image(), "\(directory)/window-first.png")
            save(after.last?.image(), "\(directory)/launch-end.png")
        }
        printJSON(["pid": Int(running.processIdentifier), "window_ms": orNull(window.map(ms)), "list_ms": orNull(rows.map(ms)),
                   "ink_pixels": text?.pixels ?? 0, "pictures": after.count, "dropped": recorder.dropped,
                   "last_change_ms": orNull(after.last.map(ms))] as [String: Any])
    }

    @MainActor static func clicks(_ args: [String], _ option: (String) -> String?) async throws {
        let area = rect(args[0]), seconds = Double(option("--seconds") ?? "") ?? 3
        let points = (option("--points") ?? "").split(separator: ";").map { pair -> CGPoint in
            let v = pair.split(separator: ",").compactMap { Double($0) }
            return CGPoint(x: v[0], y: v[1])
        }
        let recorder = Recorder()
        try await recorder.start(area)
        try await Task.sleep(nanoseconds: 1_000_000_000)
        var results: [[String: Any]] = []
        let whole = CGRect(origin: .zero, size: area.size)
        for (index, point) in points.enumerated() {
            checkTarget(point)
            let move = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left)
            move?.setIntegerValueField(.eventSourceUserData, value: ours)
            move?.post(tap: .cghidEventTap)
            // The row under the pointer lights up first.
            try await Task.sleep(nanoseconds: 400_000_000)
            recorder.restart()
            checkTarget(point)
            let began = mach_absolute_time()
            for type in [CGEventType.leftMouseDown, .leftMouseUp] {
                let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)
                event?.flags = []  // else a modifier key of an earlier event still counts
                event?.setIntegerValueField(.eventSourceUserData, value: ours)
                event?.post(tap: .cghidEventTap)
            }
            try await Task.sleep(nanoseconds: UInt64(seconds * 1e9))
            let pictures = recorder.pictures()
            guard let before = pictures.first else { fail("no picture of the screen") }
            let after = Array(pictures.dropFirst()).filter { $0.time >= began }
            func ms(_ picture: Picture) -> Double { ((Double(picture.time - began) * ticksToMs) * 10).rounded() / 10 }
            let first = after.first { $0.changed(from: before, in: whole, enough: 1) > 0 }
            // Whole: the first picture after which nothing differs from the last.
            var complete: Picture?
            if let last = after.last {
                complete = last
                for picture in after.reversed() {
                    if picture.changed(from: last, in: whole, enough: 1) > 0 { break }
                    complete = picture
                }
            }
            if let directory = option("--save") { save((after.last ?? before).image(), String(format: "%@/click-%02d.png", directory, index)) }
            results.append(["first_ms": orNull(first.map(ms)), "complete_ms": orNull(first == nil ? nil : complete.map(ms)),
                            "pictures": after.count, "changes_ms": after.prefix(12).map(ms), "body": (after.last ?? before).body(in: whole)])
        }
        await recorder.stop()
        printJSON(results)
    }
}

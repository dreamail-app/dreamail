// Drives other apps for the mail client comparison (docs/performance.md):
// starts and quits them, sizes their window, reads their accessibility tree,
// clicks and types. On a throwaway CI runner, or on a Mac in use through
// mac.py: with BENCH_PID set it posts no event unless that process is the
// frontmost app and the point is on its window; else it exits with 77.
//   ui info
//   ui mode W H                          the display's best mode of at least W x H
//   ui launch APP [K=V ...] [-- ARG ...] prints the PID
//   ui quit PID
//   ui frame PID [X Y W H]               reads or sets the main window's frame
//   ui tree PID                          one line per accessibility element
//   ui press PID REGEX                   presses the first button-like element that matches
//   ui fields PID                        the text fields, as JSON
//   ui fill PID INDEX TEXT               types TEXT into the INDEXth text field
//   ui click X Y | ui type TEXT | ui key CODE [cmd] | ui scroll X Y LINES | ui wheel X Y POINTS
//   ui raise PID                         activates the app and brings its window to the front
//   ui state PID                         is it frontmost, is its window on the screen, is the display asleep?
//   ui release                           lets go of every modifier key
//   ui bounds PID                        the biggest window's frame, without touching the app
//   ui watch PID                         sends SIGUSR1 to PID when a person touches the mouse or a key
//   ui handler                           the app that opens mailto: links
//   ui decline [SECONDS]                 answers "Don't Allow" to a privacy question of macOS
import AppKit
import ApplicationServices

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(1)
}

func attribute(_ element: AXUIElement, _ name: String) -> AnyObject? {
    var value: AnyObject?
    return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
}

func text(_ element: AXUIElement, _ name: String) -> String {
    guard let value = attribute(element, name) else { return "" }
    if let string = value as? String { return string }
    if let number = value as? NSNumber { return number.stringValue }
    return ""
}

func frame(_ element: AXUIElement) -> CGRect {
    var point = CGPoint.zero, size = CGSize.zero
    if let value = attribute(element, kAXPositionAttribute) { AXValueGetValue(value as! AXValue, .cgPoint, &point) }
    if let value = attribute(element, kAXSizeAttribute) { AXValueGetValue(value as! AXValue, .cgSize, &size) }
    return CGRect(origin: point, size: size)
}

func label(_ element: AXUIElement) -> String {
    var parts = [kAXTitleAttribute, kAXDescriptionAttribute, "AXPlaceholderValue", kAXHelpAttribute]
        .map { text(element, $0) }
    if let titled = attribute(element, kAXTitleUIElementAttribute) {
        let owner = titled as! AXUIElement
        parts.append(text(owner, kAXValueAttribute))
        parts.append(text(owner, kAXTitleAttribute))
    }
    return parts.filter { !$0.isEmpty }.joined(separator: " | ")
}

/// Every element under the application, windows first, at most `limit`.
func elements(_ pid: pid_t, limit: Int = 4000) -> [(depth: Int, element: AXUIElement)] {
    let app = AXUIElementCreateApplication(pid)
    AXUIElementSetMessagingTimeout(app, 5)
    // Electron and Chromium build their tree only when asked to.
    AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
    var found: [(depth: Int, element: AXUIElement)] = []
    func walk(_ element: AXUIElement, _ depth: Int) {
        guard found.count < limit, depth < 60 else { return }
        found.append((depth, element))
        for child in (attribute(element, kAXChildrenAttribute) as? [AXUIElement]) ?? [] { walk(child, depth + 1) }
    }
    for window in (attribute(app, kAXWindowsAttribute) as? [AXUIElement]) ?? [] { walk(window, 0) }
    return found
}

func windows(_ pid: pid_t) -> [AXUIElement] {
    (attribute(AXUIElementCreateApplication(pid), kAXWindowsAttribute) as? [AXUIElement]) ?? []
}

/// Marks the events of these tools, so that `watch` can tell them from a person's.
let ours: Int64 = 0xBE7C4

/// See the top of the file. Does nothing on CI, where BENCH_PID is not set.
func checkTarget(_ point: CGPoint? = nil) {
    guard let wanted = ProcessInfo.processInfo.environment["BENCH_PID"] else { return }
    func refuse(_ why: String) -> Never {
        FileHandle.standardError.write(Data("refused: \(why)\n".utf8))
        exit(77)
    }
    guard let pid = pid_t(wanted) else { refuse("no app to act on") }
    let front = NSWorkspace.shared.frontmostApplication
    guard front?.processIdentifier == pid else { refuse("\(front?.localizedName ?? "no app") is in front, not the measured app") }
    if let point, screenWindows().first(where: { $0.layer == 0 && $0.box.contains(point) })?.pid != pid {
        refuse("the point \(Int(point.x)),\(Int(point.y)) is not on the measured app's window")
    }
}

func click(_ point: CGPoint) {
    checkTarget(point)
    let move = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left)
    move?.setIntegerValueField(.eventSourceUserData, value: ours)
    move?.post(tap: .cghidEventTap)
    usleep(150_000)
    print("mouse down at", String(format: "%.3f", Date().timeIntervalSince1970))
    for type in [CGEventType.leftMouseDown, .leftMouseUp] {
        let event = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)
        event?.flags = []  // else a modifier key of an earlier event still counts
        event?.setIntegerValueField(.eventSourceUserData, value: ours)
        event?.post(tap: .cghidEventTap)
        usleep(40_000)
    }
}

func key(_ code: CGKeyCode, _ flags: CGEventFlags = []) {
    checkTarget()
    for down in [true, false] {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
        event?.flags = flags
        event?.setIntegerValueField(.eventSourceUserData, value: ours)
        event?.post(tap: .cghidEventTap)
        usleep(20_000)
    }
}

/// Lets go of every modifier key.
func release() {
    checkTarget()
    for code in [55, 54, 56, 60, 58, 61, 59, 62] as [CGKeyCode] {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: false)
        event?.flags = []
        event?.setIntegerValueField(.eventSourceUserData, value: ours)
        event?.post(tap: .cghidEventTap)
    }
    usleep(50_000)
}

func type(_ string: String) {
    checkTarget()
    for character in string {
        let units = Array(String(character).utf16)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down)
            event?.flags = []
            event?.setIntegerValueField(.eventSourceUserData, value: ours)
            event?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
            event?.post(tap: .cghidEventTap)
            usleep(12_000)
        }
    }
}

#if IN_USE  // compiled by mac.py only
/// How far a person has moved the mouse, in points.
var movedByHand = 0.0
var watchedParent: pid_t = 0
var watchTap: CFMachPort?

/// Listens for the mouse and the keyboard until a person uses them. It keeps
/// nothing of what is typed: that something was typed is all it looks at.
func watch(_ parent: pid_t) {
    // Asking for a tap without the permission would show a question.
    guard AXIsProcessTrusted() || CGPreflightListenEventAccess() else { fail("not allowed to listen for input") }
    watchedParent = parent
    let kinds: [CGEventType] = [.mouseMoved, .leftMouseDragged, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel, .keyDown, .flagsChanged]
    let mask = kinds.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << CGEventMask($1.rawValue)) }
    watchTap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly, eventsOfInterest: mask,
                                 callback: { _, type, event, _ in
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = watchTap { CGEvent.tapEnable(tap: tap, enable: true) }
        } else if event.getIntegerValueField(.eventSourceUserData) != ours {
            if type == .mouseMoved || type == .leftMouseDragged {
                // A table that shakes is not a person.
                movedByHand += abs(event.getDoubleValueField(.mouseEventDeltaX)) + abs(event.getDoubleValueField(.mouseEventDeltaY))
            } else { movedByHand = 1000 }
            if movedByHand > 10 {
                kill(watchedParent, SIGUSR1)
                exit(0)
            }
        }
        return Unmanaged.passUnretained(event)
    }, userInfo: nil)
    guard let tap = watchTap else { fail("the system gave no way to listen for input") }
    CFRunLoopAddSource(CFRunLoopGetCurrent(), CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
    CGEvent.tapEnable(tap: tap, enable: true)
    print("watching")
    fflush(stdout)
    CFRunLoopRun()
}
#endif

func isField(_ element: AXUIElement) -> Bool {
    ["AXTextField", "AXTextArea", "AXComboBox", "AXSecureTextField"].contains(text(element, kAXRoleAttribute))
}

/// Every window on the screen, front to back, as the window server has it.
func screenWindows() -> [(pid: pid_t, owner: String, layer: Int, box: CGRect)] {
    let list = (CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]]) ?? []
    return list.map { window in
        let bounds = (window["kCGWindowBounds"] as? [String: Any]) ?? [:]
        func side(_ name: String) -> Double { (bounds[name] as? NSNumber)?.doubleValue ?? 0 }
        return (pid_t((window["kCGWindowOwnerPID"] as? NSNumber)?.int32Value ?? 0), (window["kCGWindowOwnerName"] as? String) ?? "",
                (window["kCGWindowLayer"] as? NSNumber)?.intValue ?? 0,
                CGRect(x: side("X"), y: side("Y"), width: side("Width"), height: side("Height")))
    }
}

func number(_ string: String) -> Int { Int(string) ?? 0 }

@main
struct UI {
    @MainActor static func main() async {
        _ = NSApplication.shared
        var args = Array(CommandLine.arguments.dropFirst())
        guard !args.isEmpty else { fail("usage: see the top of ui.swift") }
        let command = args.removeFirst()
        switch command {
        case "info":
            print("accessibility:", AXIsProcessTrusted())
            print("screen capture:", CGPreflightScreenCaptureAccess())
            print("post events:", CGPreflightPostEventAccess())
            let id = CGMainDisplayID()
            print("main display:", id, CGDisplayBounds(id), "refresh", CGDisplayCopyDisplayMode(id)?.refreshRate ?? -1)
            print("scale:", NSScreen.main?.backingScaleFactor ?? -1)
            for mode in (CGDisplayCopyAllDisplayModes(id, nil) as? [CGDisplayMode]) ?? [] {
                print("  mode", mode.width, "x", mode.height, "pixels", mode.pixelWidth, "x", mode.pixelHeight, "at", mode.refreshRate)
            }
        case "mode":
            let id = CGMainDisplayID(), width = number(args[0]), height = number(args[1])
            let modes = ((CGDisplayCopyAllDisplayModes(id, nil) as? [CGDisplayMode]) ?? [])
                .filter { $0.width >= width && $0.height >= height && $0.pixelWidth == $0.width }
                .sorted { $0.width * $0.height < $1.width * $1.height }
            guard let mode = modes.first else { fail("no display mode of at least \(width) x \(height)") }
            print("set", mode.width, "x", mode.height, "result", CGDisplaySetDisplayMode(id, mode, nil).rawValue)
            // The mode lasts while the process that set it lives, unless it is saved.
            var config: CGDisplayConfigRef?
            CGBeginDisplayConfiguration(&config)
            CGConfigureDisplayWithDisplayMode(config, id, mode, nil)
            print("saved", CGCompleteDisplayConfiguration(config, .permanently).rawValue)
        case "launch":
            let app = URL(fileURLWithPath: args.removeFirst())
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.createsNewApplicationInstance = true
            let split = args.firstIndex(of: "--") ?? args.count
            for pair in args[..<split] {
                let parts = pair.split(separator: "=", maxSplits: 1).map(String.init)
                configuration.environment[parts[0]] = parts.count > 1 ? parts[1] : ""
            }
            configuration.arguments = Array(args[min(split + 1, args.count)...])
            do {
                let running = try await NSWorkspace.shared.openApplication(at: app, configuration: configuration)
                print(running.processIdentifier)
            } catch { fail("launch failed: \(error)") }
        case "quit":
            guard let app = NSRunningApplication(processIdentifier: pid_t(number(args[0]))) else { fail("not running") }
            print("asked to quit:", app.terminate())
        case "frame":
            let pid = pid_t(number(args[0]))
            NSRunningApplication(processIdentifier: pid)?.activate()
            // The biggest one: some apps keep small helper windows.
            guard let window = windows(pid).max(by: { frame($0).width * frame($0).height < frame($1).width * frame($1).height })
            else { fail("no window") }
            if args.count == 5 {
                var point = CGPoint(x: number(args[1]), y: number(args[2]))
                var size = CGSize(width: number(args[3]), height: number(args[4]))
                for _ in 0..<2 {
                    AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, AXValueCreate(.cgPoint, &point)!)
                    AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, AXValueCreate(.cgSize, &size)!)
                    usleep(300_000)
                }
            }
            let now = frame(window)
            print(Int(now.minX), Int(now.minY), Int(now.width), Int(now.height))
        case "tree":
            for (depth, element) in elements(pid_t(number(args[0]))) {
                let role = text(element, kAXRoleAttribute), name = label(element)
                let value = String(text(element, kAXValueAttribute).prefix(80))
                if role == "AXGroup" || role == "AXUnknown", name.isEmpty, value.isEmpty { continue }
                let box = frame(element)
                print(String(repeating: " ", count: depth), role, "[\(name.prefix(120))]", value.isEmpty ? "" : "= \(value)",
                      "@\(Int(box.minX)),\(Int(box.minY)) \(Int(box.width))x\(Int(box.height))")
            }
        case "press":
            let pid = pid_t(number(args[0]))
            let roles = ["AXButton", "AXRadioButton", "AXCheckBox", "AXLink", "AXMenuItem", "AXPopUpButton", "AXTab"]
            for (_, element) in elements(pid) where roles.contains(text(element, kAXRoleAttribute)) {
                let name = label(element)
                guard name.range(of: args[1], options: [.regularExpression, .caseInsensitive]) != nil,
                      (attribute(element, kAXEnabledAttribute) as? Bool) ?? true else { continue }
                print("pressing [\(name)]")
                let box = frame(element)
                if AXUIElementPerformAction(element, kAXPressAction as CFString) != .success, box.width > 0 {
                    click(CGPoint(x: box.midX, y: box.midY))
                }
                return
            }
            fail("nothing matches \(args[1])")
        case "fields":
            let fields = elements(pid_t(number(args[0]))).map { $0.element }.filter(isField).enumerated().map { index, element -> [String: Any] in
                let box = frame(element)
                return ["index": index, "label": label(element), "value": text(element, kAXValueAttribute),
                        "secure": text(element, kAXSubroleAttribute) == "AXSecureTextField",
                        "x": box.midX, "y": box.midY, "width": box.width]
            }
            print(String(data: try! JSONSerialization.data(withJSONObject: fields), encoding: .utf8)!)
        case "fill":
            let fields = elements(pid_t(number(args[0]))).map { $0.element }.filter(isField)
            guard fields.indices.contains(number(args[1])) else { fail("no such field") }
            let field = fields[number(args[1])], box = frame(field)
            AXUIElementSetAttributeValue(field, kAXFocusedAttribute as CFString, kCFBooleanTrue)
            click(CGPoint(x: box.midX, y: box.midY))
            usleep(200_000)
            key(0, .maskCommand)  // select all
            release()
            type(args[2])
            usleep(300_000)
            if text(field, kAXValueAttribute).isEmpty {
                print("set by accessibility:", AXUIElementSetAttributeValue(field, kAXValueAttribute as CFString, args[2] as CFString).rawValue)
                usleep(200_000)
            }
            print("now:", text(field, kAXValueAttribute))
        #if IN_USE
        case "watch":
            watch(pid_t(number(args[0])))
        #endif
        case "handler":
            print(NSWorkspace.shared.urlForApplication(toOpen: URL(string: "mailto:probe@example.com")!)?.path ?? "none")
        case "scroll":
            checkTarget(CGPoint(x: number(args[0]), y: number(args[1])))
            let over = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: CGPoint(x: number(args[0]), y: number(args[1])),
                               mouseButton: .left)
            over?.setIntegerValueField(.eventSourceUserData, value: ours)
            over?.post(tap: .cghidEventTap)
            usleep(150_000)
            for _ in 0..<10 {
                let event = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 1, wheel1: Int32(number(args[2]) / 10), wheel2: 0, wheel3: 0)
                event?.setIntegerValueField(.eventSourceUserData, value: ours)
                event?.post(tap: .cghidEventTap)
                usleep(30_000)
            }
        case "wheel":
            // By points: an app takes them as they are, while it may speed up lines.
            let place = CGPoint(x: number(args[0]), y: number(args[1]))
            checkTarget(place)
            let over = CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: place, mouseButton: .left)
            over?.setIntegerValueField(.eventSourceUserData, value: ours)
            over?.post(tap: .cghidEventTap)
            usleep(150_000)
            for _ in 0..<10 {
                let event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: Int32(number(args[2]) / 10), wheel2: 0, wheel3: 0)
                event?.setIntegerValueField(.eventSourceUserData, value: ours)
                event?.post(tap: .cghidEventTap)
                usleep(30_000)
            }
        case "bounds":
            let mine = screenWindows().filter { $0.pid == pid_t(number(args[0])) && $0.layer == 0 }
            guard let box = mine.map({ $0.box }).max(by: { $0.width * $0.height < $1.width * $1.height }) else { fail("no window") }
            print(Int(box.minX), Int(box.minY), Int(box.width), Int(box.height))
        case "decline":
            // The question is a small window of a system process.
            let end = Date().addingTimeInterval(Double(args.first ?? "") ?? 1)
            repeat {
                for window in screenWindows() where window.layer > 0 && (200...400).contains(window.box.width) && (150...400).contains(window.box.height) {
                    print("small window of \(window.owner):", window.box)
                    let known = window.owner == "UserNotificationCenter" || (abs(window.box.width - 260) < 30 && abs(window.box.height - 234) < 60)
                    let refuse = elements(window.pid).first {
                        text($0.element, kAXRoleAttribute) == "AXButton"
                            && label($0.element).range(of: "^don.t allow", options: [.regularExpression, .caseInsensitive]) != nil
                    }
                    if let refuse, AXUIElementPerformAction(refuse.element, kAXPressAction as CFString) == .success {
                        print("declined")
                    } else if !known {
                        continue
                    } else {
                        // "Don't Allow" is the left of the two buttons at the bottom.
                        click(CGPoint(x: window.box.minX + window.box.width * 0.27, y: window.box.minY + window.box.height * 0.87))
                        print("declined with a click")
                    }
                    return
                }
                usleep(500_000)
            } while Date() < end
        case "click":
            click(CGPoint(x: number(args[0]), y: number(args[1])))
        case "raise":
            let pid = pid_t(number(args[0]))
            NSRunningApplication(processIdentifier: pid)?.activate()
            AXUIElementSetAttributeValue(AXUIElementCreateApplication(pid), "AXFrontmost" as CFString, kCFBooleanTrue)
            for window in windows(pid) { AXUIElementPerformAction(window, "AXRaise" as CFString) }
            usleep(500_000)
        case "state":
            let pid = pid_t(number(args[0])), app = NSRunningApplication(processIdentifier: pid)
            let front = NSWorkspace.shared.frontmostApplication
            let mine = windows(pid).map { "main \(text($0, "AXMain")) minimized \(text($0, "AXMinimized"))" }
            let above = screenWindows().prefix { !($0.pid == pid && $0.layer == 0) }.filter { $0.layer == 0 }.map { $0.owner }
            print("frontmost: \(front?.localizedName ?? "none") (\(front?.processIdentifier == pid ? "this app" : "another app")),",
                  "active \(app?.isActive ?? false), hidden \(app?.isHidden ?? false), windows \(mine), windows above it \(above),",
                  "display asleep \(CGDisplayIsAsleep(CGMainDisplayID()) != 0)")
        case "release":
            release()
        case "type":
            type(args[0])
        case "key":
            key(CGKeyCode(number(args[0])), args.count > 1 ? .maskCommand : [])
        default:
            fail("unknown command \(command)")
        }
    }
}

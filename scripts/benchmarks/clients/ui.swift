// Drives other apps for the mail client comparison (docs/performance.md):
// starts and quits them, sizes their window, reads their accessibility tree,
// clicks and types. Runs only on a throwaway CI runner.
//   ui info
//   ui mode W H                          the display's best mode of at least W x H
//   ui launch APP [K=V ...] [-- ARG ...] prints the PID
//   ui quit PID
//   ui frame PID [X Y W H]               reads or sets the main window's frame
//   ui tree PID                          one line per accessibility element
//   ui press PID REGEX                   presses the first button-like element that matches
//   ui fields PID                        the text fields, as JSON
//   ui fill PID INDEX TEXT               types TEXT into the INDEXth text field
//   ui click X Y | ui type TEXT | ui key CODE [cmd]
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

func click(_ point: CGPoint) {
    CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
    usleep(150_000)
    for type in [CGEventType.leftMouseDown, .leftMouseUp] {
        CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?.post(tap: .cghidEventTap)
        usleep(40_000)
    }
}

func key(_ code: CGKeyCode, _ flags: CGEventFlags = []) {
    for down in [true, false] {
        let event = CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: down)
        event?.flags = flags
        event?.post(tap: .cghidEventTap)
        usleep(20_000)
    }
}

func type(_ string: String) {
    for character in string {
        let units = Array(String(character).utf16)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down)
            event?.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
            event?.post(tap: .cghidEventTap)
            usleep(12_000)
        }
    }
}

func isField(_ element: AXUIElement) -> Bool {
    ["AXTextField", "AXTextArea", "AXComboBox", "AXSecureTextField"].contains(text(element, kAXRoleAttribute))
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
            let roles = ["AXButton", "AXRadioButton", "AXCheckBox", "AXLink", "AXMenuItem", "AXPopUpButton", "AXCell", "AXRow", "AXTab"]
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
            type(args[2])
            usleep(200_000)
            print("now:", text(field, kAXValueAttribute))
        case "click":
            click(CGPoint(x: number(args[0]), y: number(args[1])))
        case "type":
            type(args[0])
        case "key":
            key(CGKeyCode(number(args[0])), args.count > 1 ? .maskCommand : [])
        default:
            fail("unknown command \(command)")
        }
    }
}

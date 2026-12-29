import Foundation
import XCTest

/// In the dark theme the window tint is under 4.5:1 as text (DEC-318), so in
/// Settings and its sheets every picker, menu and button that writes its title
/// in the tint takes `.accentTextTint()`. It cannot go on the container:
/// toggles, radio and segmented pickers and prominent buttons fill with the
/// same tint. A destructive button draws its title in the tint too.
final class SettingsTintSourceTests: XCTestCase {

    private static let files = [
        "SettingsView", "AccountIdentitySettings", "CalendarAccountSettings", "ChatAccountSettings",
        "ComposeSpellLanguageSettings", "ContactsAccountSettings", "ExternalSenderSettings",
        "InstantMailSettings", "PGPKeySettings", "ShortcutsSettings", "SignatureSettings",
        "ViewEditor", "LabelOrganizer", "GmailFilterEditorSheet",
        // Rows and links the panes are built from.
        "DockBadgeStatusRow", "MailNotificationStatusRow", "SupportLinks", "SyncWindowPicker",
    ]

    /// Styles that draw no tinted text: white on a fill, or their own colour.
    private static let exempt = [
        ".accentTextTint()", ".buttonStyle(.borderedProminent)", ".buttonStyle(.plain)",
        ".pickerStyle(.segmented)", ".pickerStyle(.radioGroup)", ".keyboardShortcut(.defaultAction)",
    ]

    func testTintedSettingsControlsTakeTheTextTint() throws {
        let ui = ForkIdentityTests.repoRoot.appendingPathComponent("Sources/DreaMail/UI")
        for name in Self.files {
            let source = try String(contentsOf: ui.appendingPathComponent("\(name).swift"), encoding: .utf8)
            for line in Self.untinted(in: source) {
                XCTFail("\(name).swift:\(line): add .accentTextTint()")
            }
        }
    }

    func testTheScanSeesAnUntintedControl() {
        let source = """
        Picker("A (", selection: $a) { Text("}") }
        Button("B") { b() }
            .accentTextTint()
        Button { c() } label: { Text("C") }
        Menu("D") { Button("in a menu") {} }
            .accentTextTint()
        x.confirmationDialog("E", isPresented: $e) { Button("in a dialog") {} }
            .sheet(item: $f) { _ in Toggle("F", isOn: $g); Button("after a dialog") {} }
        """
        XCTAssertEqual(Self.untinted(in: source), [1, 4, 8])
    }

    /// Line numbers of the controls in `source` that have no exemption.
    private static func untinted(in source: String) -> [Int] {
        // Comments go, and what strings hold: their brackets do not count.
        let string = #""(?:\\.|[^"\\\n])*""#
        let code = source
            .replacingOccurrences(of: "(\(string))|//[^\n]*", with: "$1", options: .regularExpression)
            .replacingOccurrences(of: string, with: "\"\"", options: .regularExpression)
        let text = Array(code)

        func skipSpace(_ i: Int) -> Int {
            var i = i
            while i < text.count, text[i].isWhitespace { i += 1 }
            return i
        }
        /// The end of the bracket group opening at `i`.
        func skipGroup(_ i: Int) -> Int {
            var depth = 0, i = i
            repeat {
                if "([{".contains(text[i]) { depth += 1 }
                if ")]}".contains(text[i]) { depth -= 1 }
                i += 1
            } while depth > 0 && i < text.count
            return i
        }
        /// The end of the call starting at `i`: arguments, trailing closures
        /// (`label:` included) and, unless `chain` is off, the modifiers.
        func end(of i: Int, chain: Bool = true) -> Int {
            var end = i
            while true {
                var next = skipSpace(end)
                guard next < text.count else { return end }
                if "({".contains(text[next]) { end = skipGroup(next); continue }
                let isModifier = text[next] == "."
                if isModifier, !chain { return end }
                if isModifier { next += 1 }
                let start = next
                while next < text.count, text[next].isLetter { next += 1 }
                guard next > start else { return end }
                if isModifier { end = next; continue }
                // A labelled trailing closure: `label: {`.
                guard next < text.count, text[next] == ":", skipSpace(next + 1) < text.count,
                      text[skipSpace(next + 1)] == "{" else { return end }
                end = skipGroup(skipSpace(next + 1))
            }
        }

        func matches(_ pattern: String) -> [(start: Int, after: Int)] {
            let regex = try! NSRegularExpression(pattern: pattern)
            return regex.matches(in: code, range: NSRange(code.startIndex..., in: code)).map {
                let range = Range($0.range, in: code)!
                return (code.distance(from: code.startIndex, to: range.lowerBound),
                        code.distance(from: code.startIndex, to: range.upperBound))
            }
        }

        // AppKit draws what these hold: menus and dialogs, not tinted titles.
        let drawnBySystem = matches(#"\b(Menu|contextMenu|confirmationDialog|alert)\b(?=\s*[({])"#)
            .map { $0.after..<end(of: $0.after, chain: false) }

        return matches(#"\b(Picker|Menu|Button)\b(?=\s*[({])"#).compactMap { match in
            guard !drawnBySystem.contains(where: { $0.contains(match.start) }) else { return nil }
            let call = String(text[match.start..<end(of: match.after)])
            // An icon-only button is a glyph, not text (3:1).
            guard !exempt.contains(where: call.contains),
                  call.range(of: #"label: \{\s*Image\("#, options: .regularExpression) == nil else { return nil }
            return text[..<match.start].filter(\.isNewline).count + 1
        }
    }
}

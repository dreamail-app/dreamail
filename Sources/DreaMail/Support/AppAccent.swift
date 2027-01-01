import AppKit
import os
import SwiftUI

/// The app's accent colour preference (Settings → Appearance): the default
/// (Gmail's light blue), or one colour the user picked. An app preference,
/// not account data: stored in UserDefaults as `#rrggbb`. Missing, empty or
/// malformed means the default, so no arbitrary string ever reaches a colour.
enum AccentPreference {
    static let storageKey = "accentColor"

    /// Gmail web's light blue: what Default means.
    static let defaultAccent = LabelRGB(hex: 0xD3E3FD)

    /// The custom accent, or nil for the default (a stored value equal to
    /// the default is the default).
    static func custom(raw: String?) -> LabelRGB? {
        LabelRGB(hexString: LabelRGB.normalizedHex(raw)).flatMap { $0 == defaultAccent ? nil : $0 }
    }

    /// The value to store for a pick: `#rrggbb`, or "" (the default) for
    /// nil, empty or malformed input.
    static func storedValue(_ hex: String?) -> String {
        LabelRGB.normalizedHex(hex) ?? ""
    }

    /// One-click choices under the colour well: the label palette's hues
    /// that work as an accent (no grey or brown).
    static let presets: [(name: String, hex: String)] = Color.labelPalette.filter {
        $0.name != "Gray" && $0.name != "Brown"
    }
}

/// The one rule for drawing with the accent, for one appearance.
///
/// - `fill`: the accent itself, unmodified (painted selection, badges,
///   washes, the app's own filled buttons).
/// - `onFill`: text and glyphs drawn on the fill: white when it reaches
///   4.5:1, else black (which then always does: white below 4.5:1 means a
///   luminance above 0.183, where black is at least 4.67:1).
/// - `foreground`: the accent as a glyph or a small indicator (dots, rings,
///   switch tracks) on the app's surfaces: the accent when it reaches 3:1
///   on every one of them, else the same hue and saturation with the
///   lightness moved just far enough (darker in light mode, lighter in dark
///   mode) to reach it.
/// - `text`: the accent as text (links, chip and button captions): the same
///   move, to 4.5:1, also against the accent's own chip wash and, in dark, a
///   form's buttons.
/// - `control`: what system controls are tinted with (`.tint`): they draw
///   their own white label on it (bordered-prominent buttons), so it is the
///   accent darkened, same hue, until white reaches 4.5:1 on it.
/// - `selection`, `onSelection`: a selected row's band and its ink. Light:
///   `fill` and `onFill`. Dark: the accent darkened, same hue, until white
///   reaches 10:1 on it, with white ink: a dark band with light text, as
///   Gmail's dark theme has it (DEC-318), never a light block.
/// - `selectionBorder`: the band is below 1.3:1 against a row or sidebar
///   surface (white on white, black on dark): the painted selection then
///   gets a `foreground` outline so it never vanishes.
///
/// A pick with almost no chroma (below 0.05) moves as a grey: #fefeff must
/// not turn into a vivid periwinkle. The default accent goes through the same
/// rule as any pick.
struct AccentPalette: Equatable, Sendable {
    typealias Appearance = LabelPillStyle.Appearance

    let fill: LabelRGB
    let onFill: LabelRGB
    let foreground: LabelRGB
    let text: LabelRGB
    let control: LabelRGB
    let selection: LabelRGB
    let onSelection: LabelRGB
    let selectionBorder: Bool

    static let minimumOnFillContrast = 4.5
    static let minimumForegroundContrast = 3.0
    static let minimumTextContrast = 4.5
    static let minimumSelectionContrast = 1.3
    /// White ink on the dark theme's selection band.
    static let darkSelectionInkContrast = 10.0
    /// Opacity of the accent chip wash (filter chips) that accent text sits on.
    static let chipWashOpacity = 0.22
    /// Below this chroma (max - min channel) a pick is treated as a grey.
    static let greyChroma = 0.05

    static func `default`(_ appearance: Appearance) -> AccentPalette {
        resolve(AccentPreference.defaultAccent, appearance: appearance)
    }

    /// The app surfaces an accent glyph, text or selection sits on: content
    /// and sidebar backgrounds (`Color.mailContent`, `Color.mailSidebar`)
    /// and the read-row wash.
    static func surfaces(_ appearance: Appearance) -> [LabelRGB] {
        let sidebar = appearance == .light ? LabelRGB(hex: 0xF7F7F5) : LabelRGB(hex: 0x232323)
        return [LabelPillStyle.surfaceColor(.content, appearance),
                LabelPillStyle.surfaceColor(.readRow, appearance),
                sidebar]
    }

    /// Surfaces for accent text: the above plus the accent's chip wash and,
    /// in dark, the lightest a bordered button on a grouped form gets (its
    /// wash of the tint over the form's row, measured).
    static func textSurfaces(_ accent: LabelRGB, _ appearance: Appearance) -> [LabelRGB] {
        let content = LabelPillStyle.surfaceColor(.content, appearance)
        let formButton = appearance == .dark ? [LabelRGB(hex: 0x2E2E30)] : []
        return surfaces(appearance) + [content.composited(under: accent, alpha: chipWashOpacity)] + formButton
    }

    /// The palette for a custom accent (nil: the default accent).
    static func resolve(_ accent: LabelRGB?, appearance: Appearance) -> AccentPalette {
        let accent = accent ?? AccentPreference.defaultAccent
        let darken = appearance == .light
        let rows = surfaces(appearance)
        let selection = selection(accent, appearance)
        return AccentPalette(
            fill: accent,
            onFill: onFill(accent),
            foreground: adjusted(accent, on: rows, minimum: minimumForegroundContrast, darken: darken),
            text: adjusted(accent, on: textSurfaces(accent, appearance),
                           minimum: minimumTextContrast, darken: darken),
            control: adjusted(accent, on: [.white], minimum: minimumOnFillContrast, darken: true),
            selection: selection,
            onSelection: onFill(selection),
            selectionBorder: rows.contains { selection.contrast(with: $0) < minimumSelectionContrast })
    }

    /// The selected row's band for `accent`.
    static func selection(_ accent: LabelRGB, _ appearance: Appearance) -> LabelRGB {
        appearance == .light ? accent
            : adjusted(accent, on: [.white], minimum: darkSelectionInkContrast, darken: true)
    }

    /// White or black, whichever the rule picks for text on `fill`.
    static func onFill(_ fill: LabelRGB) -> LabelRGB {
        fill.contrast(with: .white) >= minimumOnFillContrast ? .white : .black
    }

    /// `color` with its lightness moved toward black (`darken`) or white
    /// until it reaches `minimum` on every surface; unchanged when it
    /// already does. Near-greys move as greys.
    static func adjusted(_ color: LabelRGB, on surfaces: [LabelRGB], minimum: Double,
                         darken: Bool) -> LabelRGB {
        func worst(_ c: LabelRGB) -> Double { surfaces.map { c.contrast(with: $0) }.min() ?? 21 }
        if worst(color) >= minimum { return color }
        var hsl = HSL(color)
        if max(color.r, color.g, color.b) - min(color.r, color.g, color.b) < greyChroma {
            hsl = HSL(h: 0, s: 0, l: hsl.l)
        }
        // Lightness only ever moves away from the surfaces, so contrast
        // grows monotonically: bisect for the smallest move that reaches it.
        var near = hsl.l, far = darken ? 0.0 : 1.0
        for _ in 0..<24 {
            let mid = (near + far) / 2
            if worst(hsl.with(l: mid).rgb) >= minimum { far = mid } else { near = mid }
        }
        return hsl.with(l: far).rgb
    }

    /// The opacity for selection ink drawn at a reduced `emphasis` (a
    /// secondary line, a date): the requested one when the blend of
    /// `onSelection` over the band still reaches 4.5:1, else full strength.
    func inkOpacity(_ emphasis: Double) -> Double {
        let blended = selection.composited(under: onSelection, alpha: emphasis)
        return blended.contrast(with: selection) >= Self.minimumOnFillContrast ? emphasis : 1
    }
}

extension LabelRGB {
    /// `#rrggbb` (lowercase), components rounded to the nearest byte.
    var hexString: String {
        func byte(_ c: Double) -> Int { Int((min(1, max(0, c)) * 255).rounded()) }
        return String(format: "#%02x%02x%02x", byte(r), byte(g), byte(b))
    }
}

/// Hue, saturation, lightness (all 0…1) of an sRGB colour.
struct HSL: Equatable {
    let h: Double
    let s: Double
    let l: Double

    init(h: Double, s: Double, l: Double) {
        self.h = h
        self.s = s
        self.l = l
    }

    init(_ c: LabelRGB) {
        let maxC = max(c.r, c.g, c.b), minC = min(c.r, c.g, c.b)
        let l = (maxC + minC) / 2
        let d = maxC - minC
        guard d > 1e-9 else {
            self.init(h: 0, s: 0, l: l)
            return
        }
        let s = l > 0.5 ? d / (2 - maxC - minC) : d / (maxC + minC)
        var h: Double
        if maxC == c.r {
            h = (c.g - c.b) / d + (c.g < c.b ? 6 : 0)
        } else if maxC == c.g {
            h = (c.b - c.r) / d + 2
        } else {
            h = (c.r - c.g) / d + 4
        }
        h /= 6
        self.init(h: h, s: s, l: l)
    }

    func with(l: Double) -> HSL { HSL(h: h, s: s, l: min(1, max(0, l))) }

    var rgb: LabelRGB {
        guard s > 0 else { return LabelRGB(r: l, g: l, b: l) }
        let q = l < 0.5 ? l * (1 + s) : l + s - l * s
        let p = 2 * l - q
        func channel(_ t0: Double) -> Double {
            var t = t0
            if t < 0 { t += 1 }
            if t > 1 { t -= 1 }
            if t < 1.0 / 6 { return p + (q - p) * 6 * t }
            if t < 1.0 / 2 { return q }
            if t < 2.0 / 3 { return p + (q - p) * (2.0 / 3 - t) * 6 }
            return p
        }
        return LabelRGB(r: channel(h + 1.0 / 3), g: channel(h), b: channel(h - 1.0 / 3))
    }
}

/// The accent in effect, as the app-wide provider hands it to views
/// (`EnvironmentValues.mailAccent`, set once per window root by
/// `.mailAccentRoot()`). Views never read the preference themselves. The
/// palettes and colours are resolved once, when the value is made.
struct MailAccent: Equatable, Sendable {
    /// The custom accent, or nil for the default.
    let custom: LabelRGB?
    let light: AccentPalette
    let dark: AccentPalette

    /// Theme-adaptive colours for each role.
    let fill: Color
    let onFill: Color
    let foreground: Color
    let text: Color
    let control: Color
    let selection: Color
    let onSelection: Color

    init(custom: LabelRGB?) {
        self.custom = custom
        let light = AccentPalette.resolve(custom, appearance: .light)
        let dark = AccentPalette.resolve(custom, appearance: .dark)
        self.light = light
        self.dark = dark
        func color(_ role: KeyPath<AccentPalette, LabelRGB>) -> Color {
            Color(nsColor: Self.adaptive(light[keyPath: role], dark[keyPath: role]))
        }
        fill = color(\.fill)
        onFill = color(\.onFill)
        foreground = color(\.foreground)
        text = color(\.text)
        control = color(\.control)
        selection = color(\.selection)
        onSelection = color(\.onSelection)
    }

    static let `default` = MailAccent(custom: nil)

    /// Equal accents resolve to equal palettes.
    static func == (lhs: MailAccent, rhs: MailAccent) -> Bool { lhs.custom == rhs.custom }

    func palette(_ appearance: LabelPillStyle.Appearance) -> AccentPalette {
        appearance == .light ? light : dark
    }

    func palette(scheme: ColorScheme) -> AccentPalette {
        scheme == .dark ? dark : light
    }

    func nsColor(_ role: KeyPath<AccentPalette, LabelRGB>) -> NSColor {
        Self.adaptive(light[keyPath: role], dark[keyPath: role])
    }

    private static func adaptive(_ light: LabelRGB, _ dark: LabelRGB) -> NSColor {
        NSColor(name: nil) { appearance in
            let rgb = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: rgb.r, green: rgb.g, blue: rgb.b, alpha: 1)
        }
    }

    /// For AppKit code with no SwiftUI environment (text views): the accent
    /// last provided by a window root. Such views pick a change up on their
    /// next highlight pass.
    static var current: MailAccent {
        get { currentLock.withLock { $0 } }
        set { currentLock.withLock { $0 = newValue } }
    }

    private static let currentLock = OSAllocatedUnfairLock(initialState: MailAccent.default)
}

private struct MailAccentKey: EnvironmentKey {
    static let defaultValue = MailAccent.default
}

extension EnvironmentValues {
    /// The accent in effect (see `MailAccent`).
    var mailAccent: MailAccent {
        get { self[MailAccentKey.self] }
        set { self[MailAccentKey.self] = newValue }
    }
}

/// The accent as a shape style that resolves from the environment, so a
/// view drawing with it follows the setting without reading it.
struct MailAccentStyle: ShapeStyle {
    enum Role: Sendable { case fill, onFill, foreground, text, control }
    let role: Role

    func resolve(in environment: EnvironmentValues) -> Color {
        let accent = environment.mailAccent
        switch role {
        case .fill: return accent.fill
        case .onFill: return accent.onFill
        case .foreground: return accent.foreground
        case .text: return accent.text
        case .control: return accent.control
        }
    }
}

extension ShapeStyle where Self == MailAccentStyle {
    /// A fill under a white label, as system prominent buttons have it (Send).
    static var accentControl: MailAccentStyle { MailAccentStyle(role: .control) }
    /// The accent as a fill: selection, prominent controls, badges, washes.
    static var accentFill: MailAccentStyle { MailAccentStyle(role: .fill) }
    /// Text or glyphs drawn on `accentFill`.
    static var onAccentFill: MailAccentStyle { MailAccentStyle(role: .onFill) }
    /// The accent as a glyph or small indicator on the app's surfaces (3:1).
    static var accentForeground: MailAccentStyle { MailAccentStyle(role: .foreground) }
    /// The accent as text on the app's surfaces and its chip wash (4.5:1).
    static var accentText: MailAccentStyle { MailAccentStyle(role: .text) }
}

/// Reads the preference once per window root and provides it: the
/// `mailAccent` environment value, and `.tint` for system control fills
/// (bordered-prominent buttons, toggles, pickers, progress) in the palette's
/// `control` role, where their own white labels stay readable. `.tint` is
/// never used as a text or glyph colour: those take `.accentText` or
/// `.accentForeground`. System buttons and menus that draw their title in
/// the tint take `.accentTextTint()`.
private struct MailAccentRoot: ViewModifier {
    @AppStorage(AccentPreference.storageKey) private var raw = ""
    func body(content: Content) -> some View {
        let accent = MailAccent(custom: AccentPreference.custom(raw: raw))
        content
            .environment(\.mailAccent, accent)
            .tint(accent.control)
            .onChange(of: accent, initial: true) { _, new in MailAccent.current = new }
    }
}

extension View {
    /// Provide the accent to everything under a window root.
    func mailAccentRoot() -> some View {
        modifier(MailAccentRoot())
    }

    /// For borderless and bordered buttons and menus, which write their title
    /// in the tint: `control` is below 4.5:1 as text on the dark surfaces, so
    /// there the title takes the accent's `text`. Light keeps `control`.
    func accentTextTint() -> some View {
        modifier(AccentTextTint())
    }
}

private struct AccentTextTint: ViewModifier {
    @Environment(\.mailAccent) private var accent
    @Environment(\.colorScheme) private var colorScheme
    func body(content: Content) -> some View {
        content.tint(colorScheme == .dark ? accent.text : accent.control)
    }
}

// MARK: - Selection highlight

/// A selectable row's `listRowBackground`, painting the selection as a
/// square band over the row's full width.
///
/// AppKit draws a `List`'s selection (the sidebar row, the thread
/// row) in the system accent while the list is focused in the key window,
/// in grey otherwise, and ignores `.tint`. A row's `listRowBackground` is
/// drawn over that highlight, and it still sees the list's own selection
/// state through `backgroundProminence`. The selected row is painted whatever
/// the focus, like Gmail's open conversation and current mailbox: the colour
/// says "this is open". The band is a plain rectangle, as wide as the row
/// background (the sidebar column, edge to edge) and as tall as the row, so
/// it also covers AppKit's own rounded capsule, and nothing moves when the
/// focus changes. The fill is the accent (`AccentPalette.selection`: darkened
/// in the dark theme). `List(selection:)`, keyboard
/// navigation, VoiceOver and drag and drop are untouched: only the paint
/// changes. A fill that would vanish into the surface (`AccentPalette.selectionBorder`) gets an outline.
struct AccentSelectionBackground: View {
    let selected: Bool
    let accent: MailAccent
    var unselected: Color = .clear
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        if selected {
            Rectangle()
                .fill(accent.selection)
                .overlay {
                    if accent.palette(scheme: colorScheme).selectionBorder {
                        Rectangle().strokeBorder(accent.foreground, lineWidth: 1)
                    }
                }
                .accessibilityHidden(true)
        } else {
            unselected
        }
    }
}

/// Ink for a selected row's text and glyphs (`AccentSelectionBackground`),
/// in every state, focused or not, so the row looks the same whatever has
/// the focus: the rule's `onSelection` (white or black). Nil for an unselected
/// row, which draws its usual colours. `prominence` is not needed any more.
enum SelectionInk {
    static func color(selected: Bool, prominence: BackgroundProminence,
                      accent: MailAccent) -> Color? {
        guard selected else { return nil }
        return accent.onSelection
    }
}

/// A sidebar count on a selected row: the selection ink on the band, the
/// secondary label colour elsewhere.
struct SidebarBadgeStyle: ShapeStyle {
    let selected: Bool

    func resolve(in environment: EnvironmentValues) -> Color {
        SelectionInk.color(selected: selected, prominence: environment.backgroundProminence,
                           accent: environment.mailAccent)
            ?? Color(nsColor: .secondaryLabelColor)
    }
}

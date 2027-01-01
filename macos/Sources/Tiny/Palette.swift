import AppKit
import SwiftUI
import TinyEngine

/// Appearance-aware colour tokens (D3 and D4): neutral primary,
/// system Blue for data, system Orange and Red for severity.
/// A view uses a token like any `Color`: `.foregroundStyle(Theme.textSecondary)`.
extension Theme {
    /// Resolves per appearance, so a token follows the system (or a window's `appearance`) without a view reacting.
    static func adaptive(dark: NSColor, light: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light })
    }

    /// An older token re-skinned in the new look (WL-U06): it is the new look's value.
    /// `older` is the value it had before the 0.9.0 cut-over; the dark-only change removes it.
    static func reskin(_ look: Color, _ older: Color) -> Color { look }

    // Surfaces and lines
    /// Charcoal (VX1): the content panel is #1F1F22, app-wide; light keeps its surfaces.
    static let charcoalPanel = NSColor(Look.page)
    /// The window around the panel in dark, the sidebar included: one step darker than the panel (2026-11-10). Light keeps the sidebar glass.
    static let charcoalWindow = NSColor(Look.sidebar)
    static let canvas = adaptive(dark: charcoalPanel, light: canvasLight)
    /// The light canvas: the darkest surface a stage mark sits on in the light appearance.
    static let canvasLight = NSColor(hex: 0xF5F5F5)
    static let tile = reskin(Look.cardBottom, adaptive(dark: NSColor(hex: 0x262629), light: NSColor(hex: 0xFFFFFF)))
    /// A tile that must stand off the panel (Smart Clean's three cards): one step lighter than `tile`, `textSecondary` keeps 6.9:1.
    static let tileRaised = reskin(Look.cardTop, adaptive(dark: NSColor(hex: 0x2C2C30), light: NSColor(hex: 0xFFFFFF)))
    fileprivate static let hairlineOlder = adaptive(dark: NSColor(white: 1, alpha: 0.075), light: NSColor(white: 0, alpha: 0.08))
    /// A divider or a rule. The edge of a card, a field or a control is `Hairline.border`.
    static let hairline = reskin(Look.hairline, hairlineOlder)
    fileprivate static let trackOlder = adaptive(dark: NSColor(white: 1, alpha: 0.08), light: NSColor(white: 0, alpha: 0.075))
    /// Being split by job into `Track` (plan task 05): new code names `Track.bar` and its siblings.
    static let track = Track.bar
    fileprivate static let softOlder = adaptive(dark: NSColor(white: 1, alpha: 0.05), light: NSColor(white: 0, alpha: 0.05))
    /// Being split by job into `Soft` (plan task 05): new code names `Soft.hover` and its siblings.
    static let soft = Soft.hover
    fileprivate static let selectionOlder = adaptive(dark: NSColor(white: 1, alpha: 0.10), light: NSColor(white: 0, alpha: 0.06))
    /// Being split by job into `Selection` (plan task 05): new code names `Selection.pickRow` and its siblings.
    static let selection = Selection.pickNav
    static let shadow = adaptive(dark: NSColor(white: 0, alpha: 0.28), light: NSColor(white: 0, alpha: 0.07))
    /// Popovers, sheets and panels: their surface, the dimmed backdrop behind a sheet and the cast shadow.
    static let panel = reskin(Look.cardBottom, adaptive(dark: NSColor(hex: 0x0A0B0C), light: NSColor(hex: 0xFFFFFF)))
    static let scrim = adaptive(dark: NSColor(white: 0, alpha: 0.62), light: NSColor(white: 0, alpha: 0.22))
    static let panelShadow = adaptive(dark: NSColor(white: 0, alpha: 0.45), light: NSColor(white: 0, alpha: 0.16))

    /// The logo in the app icon's own blue, the same in both appearances (`LogoMark`, spec D263).
    static let logoTileTop = Color(hex: 0x4FA3FF)
    static let logoTileBottom = Color(hex: 0x1A5CF5)
    static let logoInk = Color.white

    // Text and neutral marks
    static let text = reskin(Look.ink, adaptive(dark: NSColor(hex: 0xF1F3F5), light: NSColor(hex: 0x0A0A0A)))
    static let textSecondary = reskin(Look.ink2, adaptive(dark: NSColor(hex: 0xB0B7BE), light: NSColor(hex: 0x3F3F3F)))
    static let textMuted = reskin(Look.ink3, adaptive(dark: NSColor(hex: 0x868E96), light: NSColor(hex: 0x6B6B6B)))
    /// Bars and sparklines.
    static let mark = adaptive(dark: NSColor(hex: 0xAEB5BC), light: NSColor(hex: 0x6B6B6B))
    /// The secondary button's outline: 3.8:1 on a dark tile, 3.3:1 on a white one.
    static let outline = reskin(Look.border, adaptive(dark: NSColor(white: 1, alpha: 0.40), light: NSColor(white: 0, alpha: 0.45)))

    // Primary is neutral (D3): near-white on dark, near-black on light. `accentFill` carries `accentInk`.
    static let accentFill = adaptive(dark: NSColor(hex: 0xF1F3F5), light: NSColor(hex: 0x0A0A0A))
    static let accentInk = adaptive(dark: NSColor(hex: 0x0A0A0A), light: NSColor(hex: 0xFFFFFF))
    /// Neutral icons, strokes and link text: the primary colour used as ink on a tile.
    static let ink = text
    /// Destructive action faces carry white text in both appearances.
    static let destructiveFill = Color(hex: 0xB33A32)
    static let destructivePressed = Color(hex: 0x8E2D27)
    /// The forward action: a near-white face on dark, near-black on light; its symbol ring takes the ink colour.
    static let forwardFill = accentFill
    static let forwardHover = adaptive(dark: NSColor(hex: 0xFFFFFF), light: NSColor(hex: 0x262626))
    static let forwardPressed = adaptive(dark: NSColor(hex: 0xD3D6DA), light: NSColor(hex: 0x000000))
    static let forwardInk = accentInk

    // Data is system Blue (D4); nothing else is blue. Severity below uses system Orange and Red.
    static let data = reskin(Look.data, Color(nsColor: .systemBlue))

    // Status: `fill` behind `text`, `lit` for a meter segment, dot or icon. Always pair with a label or symbol.
    // Each tone mixes a system colour: text toward white (dark) or black (light) for 4.5:1, the fill into the surface.
    static let normal = StatusTone(.systemGreen, darkText: 0.5, lightText: 0.55, darkFill: 0.18, lightFill: 0.16, lightLit: 0.35).reskinned(Look.ok)
    static let warning = StatusTone(.systemOrange, darkText: 0.35, lightText: 0.62, darkFill: 0.18, lightFill: 0.20, lightLit: 0.40).reskinned(Look.warning)
    static let critical = StatusTone(.systemRed, darkText: 0.45, lightText: 0.50, darkFill: 0.18, lightFill: 0.14, lightLit: 0).reskinned(Look.critical)
    /// Neutral news (an info banner) in system Blue.
    static let info = StatusTone(.systemBlue, darkText: 0.55, lightText: 0.50, darkFill: 0.18, lightFill: 0.14, lightLit: 0).reskinned(Look.data)

    /// `color` resolved in the appearance, then mixed `fraction` of the way toward `other`.
    static func mix(_ color: NSColor, toward other: NSColor, _ fraction: CGFloat) -> NSColor {
        color.blended(withFraction: fraction, of: other) ?? color
    }

    /// A system colour resolved for one appearance, as sRGB, so it can be mixed.
    static func resolved(_ color: NSColor, in appearance: NSAppearance) -> NSColor {
        var out = color
        appearance.performAsCurrentDrawingAppearance { out = color.usingColorSpace(.sRGB) ?? color }
        return out
    }

    /// WCAG contrast ratio between two opaque sRGB colours.
    static func contrast(_ first: NSColor, _ second: NSColor) -> CGFloat {
        func luminance(_ color: NSColor) -> CGFloat {
            let c = color.usingColorSpace(.sRGB) ?? color
            func linear(_ v: CGFloat) -> CGFloat { v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
            return 0.2126 * linear(c.redComponent) + 0.7152 * linear(c.greenComponent) + 0.0722 * linear(c.blueComponent)
        }
        let (a, b) = (luminance(first), luminance(second))
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    /// `color` mixed toward `target` in 5% steps until it reaches `ratio` against `background`.
    static func reaching(_ ratio: CGFloat, _ color: NSColor, on background: NSColor, toward target: NSColor) -> NSColor {
        var fraction: CGFloat = 0, out = color
        while contrast(out, background) < ratio && fraction < 1 {
            fraction += 0.05
            out = mix(color, toward: target, fraction)
        }
        return out
    }
}

/// A waiting screen's identity colour (waiting-states spec, W3): the stage object runs from `lead` at its top to
/// `trail`, and the beam and floor pool take a faint tint of `lead`. It never means severity. Each mark reaches 3:1 on
/// the stage: on light it is darkened toward black, the way `StatusTone.lit` darkens orange; text never takes it.
struct StageTone {
    let lead: Color, trail: Color
    /// Near-white with a trace of `lead` on dark, for the beam and the pool; white on light.
    let tint: Color
    /// Half the beam's angle: wider for a wider object.
    let beam: Angle

    init(_ lead: NSColor, _ trail: NSColor, beam: Double) {
        func mark(_ system: NSColor) -> Color {
            Color(nsColor: NSColor(name: nil) { appearance in
                let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                let base = Theme.resolved(system, in: appearance)
                // Against the surface nearest the mark's own lightness: the beam's core on dark; on light, the canvas
                // under the deepest part of the floor's contact shadow, where a ring's lower edge meets it.
                return dark ? Theme.reaching(3, base, on: StageTone.darkLit, toward: .white)
                    : Theme.reaching(3, base, on: StageTone.lightFloor, toward: .black)
            })
        }
        self.lead = mark(lead)
        self.trail = mark(trail)
        tint = Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? Theme.mix(.white, toward: Theme.resolved(lead, in: appearance), 0.22) : .white
        })
        self.beam = .degrees(beam)
    }

    /// The canvas under the beam's brightest stretch on dark.
    static let darkLit = NSColor(white: 0.1, alpha: 1)
    /// The floor's contact shadow on light, at its centre: light enough that a mark at 3:1 stays readable on it.
    static let lightContactShadow: CGFloat = 0.08
    static let lightFloor = Theme.mix(Theme.canvasLight, toward: .black, lightContactShadow)
}

extension Theme {
    static let cleanStage = StageTone(.systemMint, .systemCyan, beam: 18)
    static let storageStage = StageTone(.systemPurple, .systemPink, beam: 20)
    /// Orange alone: a coral second stop would sit too close to system Red, which means critical.
    static let appsStage = StageTone(.systemOrange, .systemOrange, beam: 40)
}

/// The older tokens that did several jobs, by job (WL-U03): each job draws its own
/// new-look value. Renaming each to its `Theme.Look` token is whole-app plan task 19.
extension Theme {
    /// `soft` by job.
    enum Soft {
        /// A row, an item or a tile under the pointer.
        static let hover = reskin(Look.hover, softOlder)
        /// The resting face of a quiet button, a chip, a tab, an icon's well.
        static let quiet = reskin(Look.quiet, softOlder)
        /// An inset callout or well inside a card or a sheet.
        static let sunk = reskin(Look.sunk, softOlder)
        /// A search field, a text field, a tab bar's well.
        static let field = reskin(Look.field, softOlder)
        /// The empty part of a bar.
        static let track = reskin(Look.track, softOlder)
    }

    /// `selection` by job.
    enum Selection {
        /// A picked row or item in a list or a table.
        static let pickRow = reskin(Look.pickRowLeading, selectionOlder)
        /// A picked segment, tab or card.
        static let pickSegment = reskin(Look.pickTop, selectionOlder)
        /// The picked sidebar item.
        static let pickNav = reskin(Look.pickNav, selectionOlder)
        /// A row or control under the pointer, and keyboard focus (NL-U64).
        static let hover = reskin(Look.hover, selectionOlder)
        /// A quiet button under the pointer.
        static let quietHover = reskin(Look.quietHover, selectionOlder)
        /// The resting face of a neutral box.
        static let quiet = reskin(Look.quiet, selectionOlder)
    }

    /// `track` by job.
    enum Track {
        /// The empty part of a bar, a ring or a chart.
        static let bar = reskin(Look.track, trackOlder)
        /// The resting face of a pill, a tab or a quiet button.
        static let quiet = reskin(Look.quiet, trackOlder)
        /// A quiet button or pill under the pointer or pressed.
        static let quietHover = reskin(Look.quietHover, trackOlder)
        /// A thin outline.
        static let hairline = reskin(Look.hairline, trackOlder)
    }

    /// `hairline` where it is an edge, not a divider.
    enum Hairline {
        /// The edge of a card, a panel, a field or a control.
        static let border = reskin(Look.border, hairlineOlder)
    }
}

struct StatusTone {
    let fill: Color, text: Color, lit: Color

    init(fill: Color, text: Color, lit: Color) {
        self.fill = fill; self.text = text; self.lit = lit
    }

    /// The tone in the new look's colour (`Theme.reskin`): one colour for text and for a lit mark, and a wash of it for a fill.
    func reskinned(_ look: Color) -> StatusTone {
        StatusTone(fill: Theme.reskin(look.opacity(StatusTone.lookWash), fill), text: Theme.reskin(look, text), lit: Theme.reskin(look, lit))
    }

    /// How much of a state colour a filled callout or pill shows in the new look.
    static let lookWash = 0.14

    /// A tone built from one system colour. The tile surfaces are `Theme.tile` in both appearances.
    init(_ system: NSColor, darkText: CGFloat, lightText: CGFloat, darkFill: CGFloat, lightFill: CGFloat, lightLit: CGFloat) {
        func token(_ make: @escaping (_ base: NSColor, _ dark: Bool) -> NSColor) -> Color {
            Color(nsColor: NSColor(name: nil) { appearance in
                let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                return make(Theme.resolved(system, in: appearance), dark)
            })
        }
        let darkTile = NSColor(hex: 0x0F1012)
        fill = token { base, dark in dark ? Theme.mix(darkTile, toward: base, darkFill) : Theme.mix(.white, toward: base, lightFill) }
        text = token { base, dark in dark ? Theme.mix(base, toward: .white, darkText) : Theme.mix(base, toward: .black, lightText) }
        lit = token { base, dark in dark ? base : Theme.mix(base, toward: .black, lightLit) }
    }
}

extension NSColor {
    convenience init(hex: UInt32) {
        self.init(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

extension Color {
    init(hex: UInt32) { self.init(nsColor: NSColor(hex: hex)) }
}

/// Which Clean screen a tone belongs to is `CleanCatalog.Screen`; how much of it shows is the strength (VX1).
enum CleanToneStrength: Sendable {
    /// The screen or tile name, data bars.
    case full
    /// About 40% into the surface: the part only a row's own Clean removes.
    case own
    /// About 9% of the tone: a bar's track.
    case track
}

extension Theme {
    /// Appearance traits of a dynamic colour's provider; `bestMatch` must list the Increase Contrast names or they fold into plain dark/light.
    static func traits(_ appearance: NSAppearance) -> (dark: Bool, increased: Bool) {
        let match = appearance.bestMatch(from: [.accessibilityHighContrastDarkAqua, .accessibilityHighContrastAqua, .darkAqua, .aqua])
        let dark = match == .darkAqua || match == .accessibilityHighContrastDarkAqua
        return (dark, dark ? match == .accessibilityHighContrastDarkAqua : match == .accessibilityHighContrastAqua)
    }

    /// Five fixed hues by slot, in VX1's band (RD9), so a screen keeps its hue for good: the three card screens take 0-2 in catalogue
    /// order and a fourth and fifth would take green and violet. `nil` is the Other arc, a plain grey.
    static let cleanHueHex: [(dark: UInt32, light: UInt32)] = [
        (0xC58302, 0xA86D00),  // amber
        (0x3983DE, 0x1F6FCC),  // blue
        (0xD0507E, 0xB8395F),  // pink
        (0x34A56C, 0x1E8A57),  // green
        (0x8F6BDB, 0x7650CE),  // violet
    ]
    private static let cleanOtherHex: (dark: UInt32, light: UInt32) = (0x8A8A92, 0x8E8E93)

    static func cleanTone(_ screen: CleanCatalog.Screen, _ strength: CleanToneStrength = .full) -> Color {
        cleanHue(screen.hueSlot, strength)
    }

    /// Clean tones are fixed values (not system colours), so Increase Contrast is handled here: `full` is lifted toward
    /// white (dark) or black (light) to 4.5:1 on the panel, `own` mixes toward `full` until 3:1, `track` doubles its share.
    static func cleanHue(_ slot: Int?, _ strength: CleanToneStrength = .full) -> Color {
        Color(nsColor: cleanHueColor(slot, strength))
    }

    /// The dynamic colour behind `cleanHue`.
    static func cleanHueColor(_ slot: Int?, _ strength: CleanToneStrength = .full) -> NSColor {
        NSColor(name: nil) { appearance in
            let (dark, increased) = traits(appearance)
            return cleanHueValue(slot, strength, dark: dark, increased: increased)
        }
    }

    /// One hue in one appearance; the checks call it with Increase Contrast on, which a command-line process cannot ask the system for.
    static func cleanHueValue(_ slot: Int?, _ strength: CleanToneStrength, dark: Bool, increased: Bool) -> NSColor {
        let hex = slot.flatMap { cleanHueHex.indices.contains($0) ? cleanHueHex[$0] : nil } ?? cleanOtherHex
        let surface = dark ? charcoalPanel : canvasLight
        var full = NSColor(hex: dark ? hex.dark : hex.light)
        if increased { full = reaching(4.5, full, on: surface, toward: dark ? .white : .black) }
        switch strength {
        case .full: return full
        case .own:
            let own = mix(surface, toward: full, 0.4)
            return increased ? reaching(3, own, on: surface, toward: full) : own
        case .track: return full.withAlphaComponent(increased ? 0.18 : 0.09)
        }
    }
}

extension Theme {
    // The menu bar release's own colours (spec, fourth review round) that have no `Look` token: a drawing's data and faces. They were
    // `Theme.Stats` until the 0.9.0 cut-over, which moved its surfaces, lines and inks to `Theme.Look`.
    /// The used part of the startup disk's bar, and a bar that is full.
    static let diskUsed = Theme.adaptive(dark: NSColor(hex: 0x7F878F), light: NSColor(hex: 0x6B6B6B))
    static let diskUsedCritical = Theme.adaptive(dark: NSColor(hex: 0x8E2D27), light: NSColor(hex: 0xFFC9C2))
    /// A card's surface in each appearance, for the checks and the drawings that resolve one appearance themselves.
    static let tileDark = Theme.charcoalPanel
    static let tileLight = NSColor.white
    /// The menu bar popover's core cells still heat from the tile they were approved on, not from a card's surface.
    static let popoverCellDark = NSColor(hex: 0x131518)
    /// A large bar that belongs to no agent, as the checks measure it, and the white text clipped to it.
    static let laneHex: UInt32 = 0x0A6FC2
    static let laneInk = Color.white
    /// A core at or above the hot load: near-black, because white on data blue stays under 4.5:1.
    static let hotCoreInk = Color(hex: 0x0A0A0A)
    /// Apps, Wired and Compressed, from the mock. Compressed stays under 3:1 on the tile (2.5 dark, 2.6 light); the bar's gaps and the legend tell the parts apart.
    static let ramApps = Theme.adaptive(dark: NSColor(hex: 0x0091FF), light: NSColor(hex: 0x005FB2))
    static let ramWired = Theme.adaptive(dark: NSColor(hex: 0x0377D0), light: NSColor(hex: 0x0074D9))
    static let ramCompressed = Theme.adaptive(dark: NSColor(hex: 0x0660A5), light: NSColor(hex: 0x4DA6F5))
    /// A change for the better and for the worse (stats pages BL5) as the checks measure them; views draw `Look.ok` and `Look.critical`.
    // Light 0x1D7433 since 2026-11-11: 0x23873C fell to 4.08:1 on a tile's soft fill.
    static let changeGoodHex: (dark: UInt32, light: UInt32) = (0x30D158, 0x1D7433)
    static let changeBadHex: (dark: UInt32, light: UInt32) = (0xFF8A8D, 0xA8161C)
    /// Every label chip keeps one neutral look (label and symbol in Ink, no reading hue),
    /// so a chip never disagrees with the data colour beside it.
    static let chipInkHex: (dark: UInt32, light: UInt32) = (0xD6DADF, 0x3A3F45)
    static let chipInk = Theme.adaptive(dark: NSColor(hex: chipInkHex.dark), light: NSColor(hex: chipInkHex.light))
    static let chipTone = StatusTone(fill: Theme.soft, text: chipInk, lit: chipInk)
    /// The detail panel's Quit and Force Quit faces (SP90): muted, white text at 5.2:1 and 5.3:1.
    static let quitFill = Color(hex: 0x3E6DB0)
    static let forceQuitFill = Color(hex: 0xB5463F)
}

/// One blue for every reading's data, a muted tone for a state (stats pages BL11, SP76–SP79, 2026-11-11; it replaced the six
/// reading hues of SP68–SP73 and CPU's Graphite). A page sets its colour once (`View.readingHue`); a block that draws data reads it
/// with `Theme.data` as the default, so Clean, Uninstall and the menu bar popover draw as before.
struct ReadingHue: Equatable, Sendable {
    struct Pair: Equatable, Sendable {
        let dark: UInt32, light: UInt32
        func value(dark isDark: Bool) -> NSColor { NSColor(hex: isDark ? dark : light) }
        var color: Color { Theme.adaptive(dark: NSColor(hex: dark), light: NSColor(hex: light)) }

        /// Each channel kept at `keep` (dark, light) and the rest taken from `toward`, in sRGB, as the mock's `color-mix(in srgb)`.
        func mixed(toward: UInt32, keep: (dark: Double, light: Double)) -> Pair {
            func mix(_ hex: UInt32, _ share: Double) -> UInt32 {
                [16, 8, 0].reduce(UInt32(0)) { result, shift in
                    let channel = Double((hex >> shift) & 0xFF) * share + Double((toward >> shift) & 0xFF) * (1 - share)
                    return result | UInt32(channel.rounded()) << shift
                }
            }
            return Pair(dark: mix(dark, keep.dark), light: mix(light, keep.light))
        }
    }

    let base: Pair
    /// RAM's darker and lighter steps (RA8): Wired and Compressed. A reading without them draws those parts in `base`.
    var lane: Pair?
    var band: Pair?

    /// The data blue (SP77): Battery's blue of 2026-11-10, under the state colours' chroma so a state outshouts it.
    static let blue = Pair(dark: 0x479CF1, light: 0x0073CA)
    /// System Orange and Red at the readings' chroma: they fill large marks (bars, strips) while a reading is in a state; a pill, a
    /// symbol and text keep the system tone (`Theme.warning`, `Theme.critical`).
    static let warningTone = Pair(dark: 0xE99541, light: 0xB3621E)
    static let criticalTone = Pair(dark: 0xE3645E, light: 0xBA3E3C)

    // Look v2 (LV-C2, LV-C3): each reading takes its category's ramp; RAM's Wired and Compressed parts its darkest and lightest steps
    // (mock `PART`), Network's upload step 4 as `band`, Agents the mock's `--work`. Battery has no page in the mock and keeps the blue.
    static var cpu: ReadingHue { ReadingHue(base: step(.cpu, .main)) }
    static var ram: ReadingHue {
        ReadingHue(base: step(.memory, .main), lane: step(.memory, .darkest), band: step(.memory, .lightest))
    }
    static var disk: ReadingHue { ReadingHue(base: step(.storage, .main)) }
    static var network: ReadingHue { ReadingHue(base: step(.network, .main), band: step(.network, .light)) }
    static let battery = ReadingHue(base: blue)
    static var agents: ReadingHue {
        ReadingHue(base: Pair(dark: Theme.Look.workingHex, light: Theme.Look.workingHex))
    }

    /// A ramp's step as a pair: look v2 draws dark only, so both appearances take it.
    private static func step(_ ramp: Theme.Look.Ramp, _ step: Theme.Look.Ramp.Step) -> Pair { Pair(dark: ramp.hex(step), light: ramp.hex(step)) }
    static let warningFill = ReadingHue(base: warningTone)
    static let criticalFill = ReadingHue(base: criticalTone)

    /// A colour with RAM's Wired step (66% of it into black in dark, 62% in light) and Compressed step (52% into white in dark, 58%
    /// in light), so RAM keeps its three parts in the blue and in each state's tone (BL11).
    static func stepped(_ base: Pair) -> ReadingHue {
        ReadingHue(base: base, lane: base.mixed(toward: 0x000000, keep: (0.66, 0.62)), band: base.mixed(toward: 0xFFFFFF, keep: (0.52, 0.58)))
    }

    /// The blue while a reading is fine, the muted orange at warning and the muted red at critical (SP78).
    static func tone(_ severity: Severity) -> Pair {
        switch severity {
        case .normal: blue
        case .warning: warningTone
        case .critical: criticalTone
        }
    }

    /// CPU's data colour for the whole Mac's severity (`Severity.cpu`).
    static func cpu(_ severity: Severity) -> ReadingHue { ReadingHue(base: tone(severity)) }
    /// RAM's, for the pressure macOS reports (`Severity.memory`).
    static func ram(_ severity: Severity) -> ReadingHue { stepped(tone(severity)) }
    /// Disk's, for the startup disk's share used (`Severity.disk`).
    static func disk(_ severity: Severity) -> ReadingHue { ReadingHue(base: tone(severity)) }
    /// Battery's: red only while macOS reports the battery low; it has no warning step.
    static func battery(low: Bool) -> ReadingHue { low ? criticalFill : battery }

    var color: Color { base.color }
    var laneColor: Color { (lane ?? base).color }
    var bandColor: Color { (band ?? base).color }

    /// Ink on a full-strength mark (open question 18): white is under 3:1 on the dark blue and tones, so dark ink there; white in light.
    static let onMarkDark: UInt32 = 0x12160A
    static let onMark = Theme.adaptive(dark: NSColor(hex: onMarkDark), light: .white)
}

/// A coding agent's colours, the same in both appearances except the thin `mark` (spec, Agent colour). Hex values stay
/// readable so the contrast check can measure them.
struct AgentTone: Sendable {
    let fillHex: UInt32, inkHex: UInt32, darkMarkHex: UInt32, lightMarkHex: UInt32

    var fill: Color { Color(hex: fillHex) }
    var ink: Color { Color(hex: inkHex) }
    var mark: Color { Theme.adaptive(dark: NSColor(hex: darkMarkHex), light: NSColor(hex: lightMarkHex)) }
}

extension AgentTool {
    /// The tool's data colour: its limit bars, share bar and warning wash.
    var tone: AgentTone {
        switch self {
        case .claudeCode: AgentTone(fillHex: 0xD97757, inkHex: 0x1A0F0A, darkMarkHex: 0xD97757, lightMarkHex: 0xC15F3C)
        case .codex: AgentTone(fillHex: 0x7A9DFF, inkHex: 0x0A1030, darkMarkHex: 0x7A9DFF, lightMarkHex: 0x4F6BFF)
        case .antigravity: AgentTone(fillHex: 0x3186FF, inkHex: 0x06142E, darkMarkHex: 0x3186FF, lightMarkHex: 0x3186FF)
        case .openCode: AgentTone(fillHex: 0x3A3D45, inkHex: 0xF1F2F4, darkMarkHex: 0xC9CDD4, lightMarkHex: 0x4A4E57)
        }
    }

    /// Accent colour for each tool's logo, kept distinct across appearances.
    var logoInk: Color {
        switch self {
        case .claudeCode: Color(hex: 0xD97757)
        case .codex: Theme.adaptive(dark: NSColor(hex: 0xECECF1), light: NSColor(hex: 0x0D0D0D))
        case .antigravity: Color(hex: 0x3186FF)
        case .openCode: tone.mark
        }
    }
}

extension Theme {
    /// The new look's colours (NL-U61; values from
    /// section 2). The older tokens (`Theme.text`, `Theme.Soft.*`) draw these
    /// values since the 0.9.0 cut-over (`Theme.reskin`). Dark only: its pages and the sidebar draw dark whatever the
    /// Appearance setting says (NL-U66), so each token is one value. Increase Contrast raises `border`, `hairline`, `track`, `ink3`
    /// and `hover` (NL-U54).
    enum Look {
        // Surfaces
        static let page = Color(hex: 0x1C1C1E)
        static let sidebar = Color(hex: 0x262628)
        static let cardTop = Color(hex: 0x28282B)
        static let cardBottom = Color(hex: 0x252528)
        static let field = Color(hex: 0x29292C)
        static let quiet = Color(hex: 0x353538)
        static let quietHover = Color(hex: 0x3C3C3F)
        static let sunk = Color(hex: 0x202022)
        static let well = Color(hex: 0x48484B)

        // Lines and fills that Increase Contrast raises
        static let border = contrasted(NSColor(white: 1, alpha: 0.12), raised: NSColor(white: 1, alpha: 0.32))
        static let hairline = contrasted(NSColor(white: 1, alpha: 0.07), raised: NSColor(white: 1, alpha: 0.22))
        /// The rim of an app icon whose tile is dark (`IconTileRim`): `border` is too faint to outline a black tile on the card.
        static let tileRim = contrasted(NSColor(white: 1, alpha: 0.4), raised: NSColor(white: 1, alpha: 0.6))
        /// A row or item under the pointer, and keyboard focus: tokens.md has no focus token, so focus is this tint (NL-U64).
        static let hover = contrasted(NSColor(white: 1, alpha: 0.04), raised: NSColor(white: 1, alpha: 0.12))
        static let track = contrasted(NSColor(hex: 0x4E4E52), raised: NSColor(hex: 0x6C6C70))

        // Text
        static let ink = Color(hex: 0xF5F6F8)
        static let ink2 = Color(hex: 0xD6D9DF)
        static let ink3 = contrasted(NSColor(hex: 0xA9AEB8), raised: NSColor(hex: 0xC8CCD3))

        // Data and parts of a whole: category hues only, never green, amber or red (DS67, NL-U26)
        static let data = Color(hex: 0x1F8DFB)
        /// The two ends of a bar's or a ticked box's fill, top to bottom.
        static let dataLight = Color(hex: 0x2C97FF)
        static let dataDeep = Color(hex: 0x0A74EE)
        /// The disk-space blue's four steps, main first: the hero strip on every Clean page and Overview's Disk bar.
        static let diskSpaceSteps: [Color] = [0x1F8DFB, 0x5AA8FC, 0x94C4FD, 0xC4DCFE].map { Color(hex: $0) }
        static let memory = Color(hex: 0x9B63FA)
        /// Disk's and Network's lines, upload, and `Files` on Overview's Storage card (DS59).
        static let disk = Color(hex: 0x35D95B)
        /// The parts after `data`, in order: Breakdowns take the first four; Applications and Storage continue through the rest.
        static let parts: [Color] = [0x1F8DFB, 0x9B63FA, 0x22C3D6, 0xF062B0, 0x6F7DFF, 0xE0A8FF, 0x5ED4F0, 0xFF8FC4, 0xA9B6FF].map { Color(hex: $0) }
        /// What is free or idle: a ring's arc and a swatch, then Storage's bar.
        static let rest = Color(hex: 0x97989C)
        static let restBar = Color(hex: 0x626266)

        /// The cast shadow of a floating surface (popover, search card, dialog); the older `Theme.panelShadow` in dark.
        static let shadow = Color(white: 0, opacity: 0.45)
        /// The dim behind a sheet or dialog; the older `Theme.scrim` in dark.
        static let scrim = Color(white: 0, opacity: 0.62)

        /// Text and marks on a filled face: the one filled button, a ticked box.
        static let onFill = Color.white

        // Actions and selection
        /// The one filled button of a page, and a ticked box (NL-U05). Look v2 (LV-C6): `actionHex`, white on it 4.76:1, in place of
        /// `#0A7CFD`, 3.95:1.
        static let action = Color(hex: actionHex)
        static let actionHex: UInt32 = 0x0B6FE4
        // Look v2 controls (mock match, 2026-11-22): the picks are neutral (mock diff S2), `pickStep` and `pickFill` below.
        static let pickTop = Color(hex: pickStepHex)
        /// The older picked row the menu-bar popover's search keeps (look v2 leaves it alone, spec section 7): `popoverPickRow`.
        static let pickRowLeadingToday = Color(hex: 0x1D314E), pickRowTrailingToday = Color(hex: 0x14243A)
        static let pickNav = pickFill
        static let pickRowLeading = pickFill
        static let pickRowTrailing = pickFill
        // End look v2 controls.
        /// Highlights the row just left when returning to a parent level.
        static let litRow = Color(hex: actionHex).opacity(0.28)
        static let litRowEdge = Color(hex: actionHex).opacity(0.75)

        // State: a state icon, a figure in a state, the pressure word
        static let ok = Color(hex: 0x4CC38A)
        /// The count on the picked step of a segmented control (`Installed 16`): white at 75%.
        static let pickedCount = Color.white.opacity(0.75)
        static let warning = Color(hex: 0xF0A33C)
        /// A card that warns (the popover's Disk card when the disk is nearly full): `warning` washed over the card, and its edge.
        static let warningWash = warning.opacity(StatusTone.lookWash)
        static let warningEdge = warning.opacity(0.4)
        static let critical = Color(hex: 0xEF6B5E)

        // A neutral chip (open question 7: Cleanup's `found` chip is neutral, `quiet`); the amber chip values stay for reference
        static let chip = Color(hex: 0x46301B)
        static let chipEdge = Color(hex: 0x7A5326).opacity(0.3)
        static let chipInk = Color(hex: 0xFFDCA6)

        /// Memory by Application, largest first: steps 1 and 2 of Memory's ramp, flat, in the mock's order (`.tmt.k1`, `k2`, `k1`,
        /// `k1`), so white names keep 4.5:1 (LV-C2). `Other` takes `rest`.
        static let areas: [(top: Color, bottom: Color)] = [Ramp.Step.darkest, .dark, .darkest, .darkest].map { step in
            (Ramp.memory(step), Ramp.memory(step))
        }

        // Tool marks
        static let claude = Color(hex: 0xF5773A)
        static let codex = Color(hex: 0x9CC4FF)

        /// `normal`, or `raised` while Increase Contrast is on.
        fileprivate static func contrasted(_ normal: NSColor, raised: NSColor) -> Color {
            Color(nsColor: NSColor(name: nil) { Theme.traits($0).increased ? raised : normal })
        }
    }
}

/// Data has four tones, one per category, each a 5-step ramp; blue is the action only; green, orange and red stay the
/// state colours above.
extension Theme.Look {
    /// One data category's five steps (LV-C8), darkest to lightest, step 3 its main tone. Each step is the main tone moved in OKLCH:
    /// L = L3 + [-0.10, -0.05, 0, +0.075, +0.15], C = C3 × [0.80, 0.92, 1, 0.85, 0.62], H = H3 + [-3, -1.5, 0, +1.5, +3] degrees, the
    /// same in all four ramps, chroma lowered further where sRGB clips. The hex are the mock's `--cpu1..5`, `--mem1..5`, `--net1..5`
    /// and `--stor1..5`; recomputed from the rule, 16 of 20 agree exactly and Memory's and Network's steps 4 and 5 differ by one
    /// level in one channel (`FE` against `FF`), the mock having lowered chroma a hair more where red or blue clips.
    struct Ramp: Equatable, Sendable {
        enum Step: Int, CaseIterable, Sendable { case darkest, dark, main, light, lightest }

        /// Steps 1 to 5.
        let hex: [UInt32]

        func hex(_ step: Step) -> UInt32 { hex[step.rawValue] }
        func callAsFunction(_ step: Step) -> Color { Color(hex: hex(step)) }

        /// The steps the parts of one whole take, in list order (mock `PART`, `P4`): the main tone, the lightest, the darkest, then
        /// step 4 when a fourth part is a real item; a remainder (Free, Idle, Other) is `idle`, never a step.
        static let partSteps: [Step] = [.main, .lightest, .darkest, .light]
        func part(_ slot: Int) -> Color { self(Self.partSteps[slot % Self.partSteps.count]) }

        /// CPU: cyan, main `#22C3D6` (OKLCH 0.749 0.124 207.7).
        static let cpu = Ramp(hex: [0x2FA0AB, 0x22B2C1, 0x22C3D6, 0x68D8EA, 0xA1ECFA])
        /// Memory: purple, main `#9B63FA` (0.634 0.216 296.9), the same as `memory`.
        static let memory = Ramp(hex: [0x7E5AD4, 0x8859E2, 0x9B63FA, 0xB085FE, 0xC5A5FE])
        /// Network: pink, main `#F062B0` (0.698 0.192 349.2).
        static let network = Ramp(hex: [0xBE5492, 0xD859A2, 0xF062B0, 0xFE88C2, 0xFEB4D3])
        /// Storage: indigo, main `#6F7DFF` (0.644 0.191 275.1).
        static let storage = Ramp(hex: [0x586CD4, 0x6071E5, 0x6F7DFF, 0x8D9AFF, 0xACB5FF])
    }

    /// Login Items' three state cards and the folded line's counts (spec 2026-12-04-login-items-page, D10, D11): running the state
    /// green, waiting the readings' info blue, off the readings' red (kept although red is critical elsewhere, owner 2026-12-05).
    static let loginRunning = ok
    static let loginWaiting = Color(hex: ReadingHue.blue.dark)
    static let loginOff = Color(hex: ReadingHue.criticalTone.dark)
    /// An item that is off: its logo, name and second line at half strength (mock `.row.off`).
    static let offShare = 0.5
    /// The white forward button of a hero that leaves TinySift (Login Items' `System Settings`, mock `.fwd`): near-white with dark ink,
    /// one step down while pressed.
    static let forwardFace = ink
    static let forwardFacePressed = ink2
    static let forwardFaceInk = page
    /// The mid-depth category tones (DESIGN.md "Cards", rule 5, owner 2026-12-08): as deep as the landing's tiles, none of them blue, green,
    /// orange or red, which mean ready to clean or a state. Every category tile in the app takes its tone from this set.
    enum CategoryTone {
        static let violet = Color(hex: 0x9B4FD0)
        static let indigo = Color(hex: 0x5458D6)
        static let lavender = Color(hex: 0x7A62C9)
        static let magenta = Color(hex: 0xB054C8)
        static let rose = Color(hex: 0xD9406A)
        static let teal = Color(hex: 0x2FA89A)
        static let sea = Color(hex: 0x2C9C8C)
        static let cyan = Color(hex: 0x2394A6)
        static let brown = Color(hex: 0xA67C4E)
        static let amberBrown = Color(hex: 0xB07A3E)
        static let oliveBrown = Color(hex: 0x8A7350)
        static let slate = Color(hex: 0x6E7687)
        /// The set in the order neighbours differ most: a list takes it in turn.
        static let all: [Color] = [violet, teal, rose, indigo, brown, cyan, magenta, oliveBrown, lavender, amberBrown, sea, slate]
    }

    /// A Smart Clean category's tile tone (DESIGN.md "Each category tile has its own tone"): one fixed tone per category on every page it
    /// appears on, taken in turn from `CategoryTone.all` so neighbours differ. The set holds twelve tones, so a list of more repeats
    /// from the thirteenth.
    static func categoryTile(_ id: String) -> Color {
        let order = ["user-caches", "browser-caches", "chat", "logs", "font-quicklook-caches", "adv", "pkg", "out", "recent", "ed", "xc",
                     "xcode-previews", "homebrew", "models", "agent-versions", "tools", "agent-transcripts", "installers", "android-sdk", "docker",
                     "downloads-old", "screenshots-old", "mail-attachments", "browser-offline-data", "trash", "test-browsers", "group-caches", "app-offline-data",
                     "simulators", "unknown-caches", "npx-packages", "pnpm"]
        let index = order.firstIndex(of: id) ?? order.count
        return CategoryTone.all[index % CategoryTone.all.count]
    }
    /// A Storage group's tile tone: Documents, Developer and System Data as approved on the mock (2026-12-05); the other groups take
    /// the next free tones of the band.
    static func storageTile(_ group: FfiDiskGroup) -> Color {
        switch group {
        case .documents: CategoryTone.indigo
        case .applications: CategoryTone.cyan
        case .developer: CategoryTone.teal
        case .otherUsers: CategoryTone.violet
        case .macOs: CategoryTone.rose
        case .systemData: CategoryTone.slate
        case .iCloudDrive: CategoryTone.lavender
        }
    }
    /// The disk's tile where its own icon cannot be read, and Mail Attachments' envelope.
    static let diskTile = CategoryTone.slate
    /// The Browsers profile's four part cards, each head's tile in its own tone from the band (DESIGN.md "Each category tile has its own
    /// tone"): Space, Offline site data, Privacy and Extensions, in the profile's panel.
    static let browserSpaceTile = CategoryTone.indigo
    static let browserOfflineTile = CategoryTone.cyan
    static let browserPrivacyTile = CategoryTone.lavender
    static let browserExtensionsTile = CategoryTone.magenta
    /// The one icon-tile style (DESIGN.md "Cards" rule 5, owner 2026-12-08): the tone at the top, the tone mixed with 28% black at the foot,
    /// and a 1 pt highlight of 25% white on the top edge.
    static let tileFootShade = Color.black.opacity(0.28)
    static let tileHighlight = Color.white.opacity(0.25)
    /// A tile with no category or page of its own (a folder, a branch): the set's slate.
    static let tileNeutral = CategoryTone.slate

    /// A page's hub in its identity tone before and during a scan: the sidebar icon's tone on the mark and on what turns,
    /// and its two strengths on the page, mixed in OKLab with no new hue.
    struct HubTone {
        /// The mark, the turning stretch and a lit tick: the tone itself (mock `--t-glyph`).
        let mark: Color
        /// The ring's track before a scan: the tone 36% into `track` (`--t-track`).
        let track: Color
        /// Smart Clean's ticks before a scan: the tone 56% over `page` (`--t-soft`).
        let tick: Color

        /// The still glow behind the ring, from its core to nothing (mock `.glow`): the tone at 22%.
        var glow: [Color] { [mark.opacity(0.22), mark.opacity(0)] }
        /// The glow's strength at rest; full while Start Scan is under the pointer.
        static let glowRest = 0.62
        /// The glow's side around the 140 pt ring.
        static let glowSide: CGFloat = 320

        static let smartClean = HubTone(mark: Color(hex: 0xD3AB54), track: Color(hex: 0x716957), tick: Color(hex: 0x74623C))
        static let largeFiles = HubTone(mark: Color(hex: 0x4AC9B4), track: Color(hex: 0x4A7272), tick: Color(hex: 0x337169))
        static let projects = HubTone(mark: Color(hex: 0xA659B8), track: Color(hex: 0x5E4A68), tick: Color(hex: 0x6C4579))
        /// Duplicates' olive (0x8C9B3A), its track and tick mixed the same way as the others.
        static let duplicates = HubTone(mark: Color(hex: 0x8C9B3A), track: Color(hex: 0x646A49), tick: Color(hex: 0x5B632E))
        static let browsers = HubTone(mark: Color(hex: 0x6FB8F5), track: Color(hex: 0x526C88), tick: Color(hex: 0x43688A))
    }

    /// A remainder of a whole (Free, Idle, Other) and an idle session: neutral (mock `--idle`).
    static let idle = Color(hex: 0x666D7C)
    /// A working agent session's dot and part (mock `--work`): pale indigo, the Agents page's one data tone.
    static let workingHex: UInt32 = 0xA9B6FF

    // A category's tone (LV-C2 to LV-C4). `network` and `download` are the same value.
    /// CPU's line, bars and marks.
    static let cpu = Ramp.cpu(.main)
    /// Network's reading line.
    static let network = Ramp.network(.main)
    /// Network's download marks (solid line, arrow).
    static let download = Ramp.network(.main)
    /// Network's upload marks (dashed line, arrow): step 4 of its ramp.
    static let upload = Ramp.network(.light)
    /// The startup disk's reading.
    static let storage = Ramp.storage(.main)

    /// Part `slot` of a whole of `ramp`'s category (LV-C2: parts of one whole are steps of that tone). A remainder is `idle`.
    static func part(_ slot: Int, of ramp: Ramp) -> Color { ramp.part(slot) }

    /// A row's bar whose figure belongs to no category (an app's size, an agent's allowance): `ink2` (mock `.nbar.neu`, `.nbar.lim`).
    static let neutralMark = ink2

    /// The action blue's steps (LV-C3, mock `BAR_TONES`): Smart Clean's bar cuts what Clean takes into one segment per ticked category,
    /// largest first, in these four; each at least 1.49:1 from its neighbour on the card, the lightest 15.9:1 against it.
    static let actionSteps: [Color] = [actionHex, 0x5AA0F3, 0xA9CDFA, 0xEEF5FE].map { Color(hex: $0) }
    /// Blue text: a link, a picked count, the figure a Clean takes (mock `--acttx`), 7.6:1 on a card.
    static let actionText = Color(hex: 0x6FAEFF)
}

extension Theme.Look {
    /// The stripes over `well` on Storage's `N smaller items` part of the capacity bar, and that row's dot (the mock's `#6B7180`).
    static let hatch = Color(hex: 0x6B7180)
    /// The pale core of a line chart's live dot (`LookLiveDot`), inside its ring in the line's colour.
    static let liveDotCore = Color(hex: 0xDFE3EA)

    /// Liquid Glass's own values (section 8), only where a solid value breaks on glass;
    /// the colours above stay one set. The glass draws its own edge and shadow, so a surface on glass has no `border` and no
    /// `shadow` (`LookSurface.swift`). Read only where `lookMaterial` is `glass`; the values follow the approved mock.
    enum Glass {
        /// The shade over the window's glass: `sidebar` at 52%, so the sidebar's text keeps its contrast over a bright desktop (mock
        /// `.winbg`). The system glass's own tint barely darkens it, so the shade sits over the glass, under the content.
        static let shell = Color(hex: 0x262628).opacity(0.52)
        /// The content panel on glass: `page` at 40% over the shell's glass, with no glass of its own (mock `.panel::before`). A shade,
        /// not a glass tint: a tint only lightens the glass, even a dark one (plan task 6, DESIGN.md).
        static let panel = Color(hex: 0x1C1C1E).opacity(0.4)
        /// The shade over a sheet's or a popover's whole background, which sits on the system's own glass, unshaded: the panel's
        /// shade, as unshaded glass measured far below the panel's contrast (plan task 6).
        static let floating = panel
        /// The shade over a card's glass: `page` at 20%, the least that keeps `memory`'s bar at 3:1 with margin over the owner's
        /// wallpaper (3.3:1; 10% gave 3.06). Untinted, the card's glass is lighter than the panel's and `memory` fell to 2.1:1.
        static let card = Color(hex: 0x1C1C1E).opacity(0.2)
        /// A sticky row over content scrolling under it on the glass panel: `page` at 72% (mock `.hd::before`).
        static let sticky = Color(hex: 0x1C1C1E).opacity(0.72)
        /// A well sunk in a glass card or sheet: a shade, never a second glass.
        static let well = Color.black.opacity(0.18)
        /// The selected sidebar row on glass. Look v2 controls (mock match, 2026-11-22): `pickFill`, the same as Default's.
        static let pickNav = pickFill
        /// A control's hover step, and keyboard focus, on glass: white at 8%, in place of `hover`'s 4%, which glass washes out; 16%
        /// under Increase Contrast, as `Look.hover` is raised on a solid page.
        static let hover = Theme.Look.contrasted(NSColor(white: 1, alpha: 0.08), raised: NSColor(white: 1, alpha: 0.16))
        /// A text field's fill on glass (`LookField`): white at 8%, a step under a picked tab's 14%, so the field reads as a quiet step
        /// of the glass and never as a pick. Solid `field` sat on the glass as an opaque slab (the maintainer, 2026-11-29).
        static let field = Color.white.opacity(0.08)
    }

    /// A text field's fill in `material`.
    static func field(_ material: LookMaterial) -> Color { material == .glass ? Glass.field : field }

    /// The selected sidebar row's fill in `material`.
    static func pickNav(_ material: LookMaterial) -> Color { material == .glass ? Glass.pickNav : pickNav }

    /// A control's hover step and keyboard focus in `material`.
    static func hover(_ material: LookMaterial) -> Color { material == .glass ? Glass.hover : hover }

    /// A floating surface's cast shadow in `material`: none on glass, which casts its own.
    static func shadow(_ material: LookMaterial) -> Color { material == .glass ? .clear : shadow }
}

extension Theme {
    /// The older floating shadow (`panelShadow`) in `material`: none on glass, which casts its own.
    static func panelShadow(_ material: LookMaterial) -> Color { material == .glass ? .clear : panelShadow }
}

extension Theme {
    /// Settings › Menu Bar's preview strip (BR10, GN2): a strip drawn like the macOS menu bar
    /// in the menu bar's own appearance, not the app's, so each appearance has its own ink, its dimmer ink and the backdrop a menu bar
    /// sits on (the wallpaper under its tint). Values are the approved mock's.
    struct MenuBarStrip {
        let ink: Color
        let dim: Color
        let backdropTop: Color
        let backdropBottom: Color
        /// The menu bar's own tint over the wallpaper.
        let tint: Color
        let appearance: NSAppearance.Name

        static let dark = MenuBarStrip(ink: Color(hex: 0xFFFFFF), dim: Color(white: 1, opacity: 0.65), backdropTop: Color(hex: 0x2C323B),
                                       backdropBottom: Color(hex: 0x15171B), tint: Color(white: 0, opacity: 0.33), appearance: .darkAqua)
        static let light = MenuBarStrip(ink: Color(hex: 0x000000), dim: Color(white: 0, opacity: 0.6), backdropTop: Color(hex: 0xB9C6D6),
                                        backdropBottom: Color(hex: 0xE6EBF1), tint: Color(white: 1, opacity: 0.44), appearance: .aqua)

        static func of(light: Bool) -> MenuBarStrip { light ? Self.light : Self.dark }
    }
}

// Look v2 blocks A (task 07; spec LV-G1, LV-G2, LV-C3, the audit line on keyboard focus).
extension Theme.Look {
    /// Keyboard focus: white at `focusAlpha` over the control, so a focused control or row differs from its unfocused self
    /// by at least 3:1 on the page (3.09), a card (3.11, its top 3.09) and a field (3.06), and its ink stays at least 4.5:1 (4.51 on
    /// `quiet`, where the step is 2.99). Unlike `hover` (4%) and the picked fills; no ring (DESIGN.md, `statsActivatable`).
    static let focusAlpha = 0.34
    /// Focus in `material`: the same tint in every material, built once, so equal reads compare equal.
    static func focus(_ material: LookMaterial) -> Color { focusTint }
    private static let focusTint = Color.white.opacity(focusAlpha)
    /// A text field's edge while it holds keyboard focus (`LookField`): a soft ring, white at `focusAlpha`, 4:1 on the popover's strip
    /// and 3.2:1 on the field. A focus fill over the field read as a grey slab with its prompt at 2.2:1, and the popover's search holds
    /// focus whenever the popover is open.
    static let fieldFocusEdge = contrasted(NSColor(white: 1, alpha: focusAlpha), raised: NSColor(white: 1, alpha: 0.6))
    /// The picked row's second cue (BM8): a bar at its leading edge in `ink`, since the fill's step alone is faint and is colour only.
    static let pickBar = ink
    /// A disabled icon control's symbol: `ink3`, like a button that cannot act.
    static let iconOff = ink3
    /// A card's edge: none (the mock's `.g` parts by a background step, never a line) unless Increase Contrast is on.
    static let cardEdge = contrasted(NSColor(white: 1, alpha: 0), raised: NSColor(white: 1, alpha: 0.32))
    /// The filled button's hover and pressed steps: the mock's `.npri` at `brightness(1.1)` and `(.92)` of `actionHex`; white on them
    /// 4.04:1 and 5.46:1.
    static let actionLitHex: UInt32 = 0x0C7AFB, actionPressedHex: UInt32 = 0x0A66D2
    static let actionLit = Color(hex: actionLitHex)
    static let actionPressed = Color(hex: actionPressedHex)
    /// A ticked box's fill from top to bottom: flat `action` (mock `.chk.on`).
    static let tickTop = action
    /// Smart Clean's filled button (`LookSurfaceRole.primary(.deep)`) from top to bottom: the flat action fill (LV-C3).
    static let deepTop = action
    static let deepBottom = action
}

// The board on Liquid Glass (D336).
extension Theme.Look.Glass {
    /// The window behind the strips: a standard material, not glass, as Apple's guidelines ask of an app's background, under `page` at
    /// 80%, so the wallpaper only leans it a little warm or cool.
    static let boardWindow = Color(hex: boardWindowHex).opacity(boardWindowShare)
    static let boardWindowHex: UInt32 = 0x1C1C1E
    static let boardWindowShare = 0.8
    static let boardMaterial: NSVisualEffectView.Material = .underWindowBackground
    /// A strip: a step down from the window, no shadow, which would show through it.
    static let boardStrip = Color.black.opacity(0.26)
    /// A sheet's and a popover's shade over the system's glass: thick, so the blue tile behind a sheet does not colour its list.
    static let boardFloating = Color(hex: boardFloatingHex).opacity(boardFloatingShare)
    static let boardFloatingHex: UInt32 = 0x232325
    static let boardFloatingShare = 0.72
}

extension Theme.Look.Glass {
    /// The content panel's shade on Liquid Glass: `page` at 88% (mock `.mat`, `#1C1C1Ee0`), a standard material, never glass (LV-G2).
    static let content = Color(hex: 0x1C1C1E).opacity(0.88)
    /// The shade over the blur under look v2's floating sidebar card on Liquid Glass: `#14161A` at 60%, which reads RGB 55, 56, 59 at
    /// every point of the column (measured over the owner's wallpaper, 2026-11-22), an even cool neutral grey. The blur below it
    /// (`LookBackdropBlur`, the system's sidebar material, desaturated) carries the other 40%, so the wallpaper shows as a soft colourless
    /// sheen, not a colour patch; at the earlier `#272A2E`/92% the shade hid the blur. Reference app: sidebar
    /// 50-60, 53-64, 55-65, panel 30, card 50. With no glass over it and no edge; `ink2` rows on it
    /// measure 8.3:1 and `ink3` 5.3:1, and the picked row (`pickFill`) reads 77, 78, 81.
    static let sidebarCard = Color(hex: 0x14161A).opacity(0.6)
    /// The blur's material: `.sidebar`, as a native macOS sidebar draws it. `.underWindowBackground` measured the same here.
    static let sidebarMaterial: NSVisualEffectView.Material = .sidebar
    /// A card on Liquid Glass: a solid plate one step lighter than the panel (LV-G1), white at 5% (mock `.g` on glass:
    /// `#ffffff0d`).
    static let plate = Color.white.opacity(0.05)
    /// No edge on glass (owner, 2026-11-22); under Increase Contrast white at 32%, as a solid card's (`Look.cardEdge`).
    static let plateEdge = Theme.Look.contrasted(NSColor(white: 1, alpha: 0), raised: NSColor(white: 1, alpha: 0.32))
}

// Controls palette tokens.
extension Theme.Look {
    /// A picked row's fill, in both looks: a table's, a list's and the sidebar's (mock `.tr.sel`, `.ar2.rw.sel`, `.fr.sel`,
    /// `.nnav.on`: `#ffffff1c`, index.html:367, :409, :421, :237). The leading `pickBar` is its second cue.
    static let pickFill = Color.white.opacity(0.11)
    /// The picked step of a segmented control in Default (mock `.nseg b.on`, `#555B68`, :259).
    static let pickStepHex: UInt32 = 0x555B68
    /// The picked step of a segmented control on Liquid Glass (mock `.desk[data-look=glass] .nseg b.on`, `#ffffff47`, :260).
    static let pickStepGlass = Color.white.opacity(0.28)
    /// The picked step in `material`.
    static func pickStep(_ material: LookMaterial) -> Color { material == .glass ? pickStepGlass : Color(hex: pickStepHex) }
    /// An unpicked step's label: `ink3` in Default, `ink2` on Liquid Glass (mock `.nseg b`, :258, :260).
    static func stepInk(_ material: LookMaterial) -> Color { material == .glass ? ink2 : ink3 }
    /// The tick box's edge while off.
    static let tickBoxEdge = contrasted(NSColor(white: 1, alpha: 0.35), raised: NSColor(white: 1, alpha: 0.6))
    /// The neutral switch's knob while on, and its track's colour then (mock `.sw.on`, `var(--ink)` with a `var(--page)` knob, :442).
    static let switchKnobOn = page, switchOn = ink
    /// A quiet control's edge: none (mock `.nc`, :248-249) unless Increase Contrast is on, as a card's.
    static let controlEdge = cardEdge
}
// End look v2 controls.

// Look v2 pages (mock match, 2026-11-22; S5, S9, S10, S14): the mock's fills the pages draw.
extension Theme.Look {
    /// The odd row of a table, list or Smart Clean's results (mock `.tr:nth-child(odd)`, `.ar2.rw:nth-child(odd)`, `.fr:nth-child(odd)`,
    /// `#ffffff07`, index.html:308, :409, :421): white at 3%, in both looks.
    static let stripe = Color.white.opacity(0.03)
    /// A faint tile behind a mark (mock `.sum.mk .idm.bx`, `#ffffff12`, :491): white at 7%.
    static let tile = Color.white.opacity(0.07)
    /// A kind chip's edge (mock `.lgchip`, `box-shadow:inset 0 0 0 1px #ffffff1f`, :576): white at 12%, pressed or not.
    static let kindChipEdge = Color.white.opacity(0.12)
}
// End look v2 pages.

// Overview's Disk map (spec 2026-12-08-overview-dashboard D3, D8, D12; DESIGN.md "Cards" rules 1 and 5): the card's shell and the blocks' fills.
extension Theme.Look {
    enum DiskMap {
        /// The card's radius (rule 1: 14 pt) and its inner line (8% white).
        static let cardRadius: CGFloat = 14
        static let cardRim = Color.white.opacity(0.08)
        /// The gap between blocks: each block is inset half of it on every side.
        static let gap: CGFloat = 3
        /// A category block runs from 74% to 46% of its tone over the card's fill (rule 5).
        static let toneTop: CGFloat = 0.74
        static let toneBottom: CGFloat = 0.46
        /// The tone's strength in the 1 pt highlight along a block's top edge, and the white added to it.
        static let highlightTone: CGFloat = 0.5
        static let highlightWhite = Color.white.opacity(0.25)
        /// The folded `N more` block's tone, a neutral grey (mock `#5A5A5F`).
        static let more = Color(hex: 0x5A5A5F)
        /// A ready-to-clean block's top highlight.
        static let readyHighlight = Color.white.opacity(0.35)
        /// The hatched block of places not read yet: its stripes and its edge.
        static let hatch = Color.white.opacity(0.05)
        static let hatchEdge = Color.white.opacity(0.10)
        /// The empty state's block.
        static let emptyFill = Color.white.opacity(0.03)
        static let emptyEdge = Color.white.opacity(0.07)
        /// The white laid over a clickable block under the pointer: hover lifts the face.
        static let hoverLift = Color.white.opacity(0.08)
        /// The never-scanned preview (spec D18): a block runs from 30% to 18% of its tone over the card fill, a muted picture of the map
        /// to come with no highlight, and its name in the quiet ink.
        static let previewTop: CGFloat = 0.30
        static let previewBottom: CGFloat = 0.18
        static let previewInk = Theme.Look.ink3

        /// `tone` mixed `share` of the way from the card's fill: the block's colour at the top or foot.
        static func blend(_ tone: Color, share: CGFloat) -> Color {
            Color(nsColor: Theme.mix(NSColor(Theme.Look.cardBottom), toward: NSColor(tone), share))
        }
    }
}
// End Overview's Disk map.

// Overview's card dashboard (spec 2026-12-08-overview-dashboard D2, D6, D15; DESIGN.md "Cards"): the names the cards take from the colours above.
extension Theme.Look {
    enum Dashboard {
        /// Smart Clean's title dot: the ready-to-clean blue. Monitor's dot is `Theme.Look.cpu`.
        static let cleanDot = Theme.Look.dataLight
        /// A list row's size bar and the Startup disk's bar: the track behind, the found part, and the used part of the disk (neutral).
        static let barTrack = Theme.Look.tile
        static let barRest = Theme.Look.restBar
        static let diskUsed = Theme.Look.rest
        /// A row whose figure is still being read: a placeholder bar.
        static let skeleton = Theme.Look.tile
        /// The size of a title dot and of a row's tile (rule 4: 46 pt rows with a 30 pt tile).
        static let dot: CGFloat = 8
        static let tile: CGFloat = 30
    }
}
// End Overview's card dashboard.

// The widget board (spec 2026-12-13-widget-board, D5, D40; DESIGN.md "Board"): Stitch's colours as tokens, dark only.
// Depth is an order of lightness: strip, then window, then tile.
extension Theme.Look {
    enum Board {
        /// The window behind the strips: `page`, the value Stitch draws (`#1C1C1E`).
        static let window = Theme.Look.page
        /// A strip: near black under its tiles, floating on the window with a deep shadow (Stitch `0 24 60`, 55% black).
        static let strip = Color(hex: 0x050505)
        static let stripShadow = Color(white: 0, opacity: 0.55)
        static let stripShadowY: CGFloat = 24
        /// SwiftUI's shadow radius is about half a CSS blur: Stitch's 60.
        static let stripShadowRadius: CGFloat = 30
        /// A tile: the lightest layer. Its 1 pt rim at 12% white (`border`, which Increase Contrast raises) shows only with that setting (D366).
        static let tile = Color(hex: 0x2A2A2C)
        static let tileRim = Theme.Look.border
        /// A sheet's and a popover's fill (later steps).
        static let sheet = Color(hex: 0x161618)
        /// A tile's track: the free dots, the unfilled bar and the ring's track, a gray at 3.2:1 on `tile` so every part of a mark reaches
        /// 3:1 (white on it 4.5:1). The 10% and 14% whites it replaces read 1.4:1 and 1.6:1 (contrast review, 2026-12-21).
        static let tileTrack = Color(hex: 0x767678)
        /// The startup disk's dots: used white, free `tileTrack` (Stitch's `#2A2A2A` vanished on the tile).
        static let usedDot = Color.white
        static let freeDot = tileTrack
        /// 10% white: a popover's round close button and the Processes sheet's idle part. Below it, the ring glyph's arcs for CPU and
        /// Memory (Stitch's cyan and purple), drawn over `tileTrack`.
        static let ringTrack = Color.white.opacity(0.10)
        /// The CPU cyan as a hex, for a mark that takes a `ReadingHue` (the level's 5-minute strip) and must stay `cpu`.
        static let cpuHex: UInt32 = 0x3CD3FE
        static let cpu = Color(hex: cpuHex)
        static let memory = Color(hex: 0xAF52DE)
        /// Green marks only the Smart Clean total and a cleanable dot (D8); blue is the board's buttons and selection (D40).
        static let cleanable = Color(nsColor: .systemGreen)
        /// The dot of what runs now (an app, a login item) and its part of a bar (D364): never a figure or words.
        static let running = Color(nsColor: .systemGreen)
        /// The app's action blue, so a sheet's button, its picked segment and Smart Clean's tile are one blue and white on it holds
        /// 4.76:1 (D296).
        static let action = Theme.Look.action
        /// A link's words: System Blue, the lighter of the two, since the action blue as text reads under 4.5:1 on the board.
        static let actionInk = Color(nsColor: .systemBlue)
        /// The words on `action`: pure white, since `value` reads 4.4:1 on it (D296).
        static let onAction = Theme.Look.onFill
        /// Smart Clean's tile while there is something to clean (D271): the app's own action blue, which holds white text at 4.76:1 where
        /// System Blue holds it at 4.0:1. Its focused rim is lighter than `focusRim`, which reads 2.3:1 on it.
        static let readyFill = action
        /// Its words, bar and arrow's circle: pure white, since `value` (`#F5F6F8`) reads 4.4:1 on it.
        static let readyInk = Color.white
        static let readyFocusRim = Color.white.opacity(0.8)
        /// A clean's flight (D277): what was deleted for good in blues, light to deep, and what was moved to the Trash in white; and the
        /// light on a tile it lands on.
        static let flightFreed = [Color(hex: 0xD6E6FF), Color(hex: 0x6DB2FF), Color(hex: 0x2F7DFF)]
        static let flightMoved = Color(hex: 0xEBEEF5)
        static let glowRim = flightFreed[1]
        static let glow = flightFreed[2]
        static let glowRadius: CGFloat = 16
        /// A tile's `Scan failed` triangle (D38).
        static let warning = Color(nsColor: .systemOrange)
        /// The Review sheet's "Can't undo" pill, red text (D30): the app's critical red.
        static let danger = Theme.Look.critical
        /// A hovered tile's brighter rim (DESIGN.md "Board › Tiles").
        static let tileRimHover = Color.white.opacity(0.24)
        /// The Processes sheet's idle part: 10% white on `sheet` (a tile's bar takes `tileTrack`).
        static let barTrack = ringTrack
        /// The words: a value in `ink`, a label (`ink` on a tile, `tileLabel`), a caption and a strip's label. The caption is a step
        /// lighter than Stitch's `#959595`, and Increase Contrast raises it.
        static let value = Theme.Look.ink
        /// Both are neutral grays, which take no side with the wallpaper's colours around them (D296).
        static let label = Color(hex: 0xD9D9DB)
        static let caption = Theme.Look.contrasted(NSColor(hex: captionHex), raised: NSColor(hex: 0xCCCCCE))
        static let captionHex: UInt32 = 0xAEAEB0
        /// A tile's label on the board: `value`'s ink, so the name that tells tiles apart reads before its caption (spec D69, 13.3:1 on
        /// `tile`). The released menu bar popover keeps `label` (10.1:1) until the board is on for release.
        static let tileLabel = value
        /// A disabled control, and the scrim's share: drawn at this opacity.
        static let dimmed = 0.45
        /// The part of Smart Clean's bar that is found and not ready to clean, beside the solid part that is.
        static let fadedPart = 0.4
        /// A last figure kept while a rescan runs or after a scan failed (D35, D38): text, so at 4.7:1 on `tile` (at `dimmed` it read
        /// 3.9:1; at 0.50, 4.49:1).
        static let dimmedFigure = 0.52
        /// A focused tile's or the top bar chip's rim (D59): keyboard focus lightens the edge only, at 4.7:1 on `tile`, and leaves the text
        /// as it is. The focus tint over the whole tile dropped its caption to 2.9:1 (contrast review, 2026-12-21).
        static let focusRim = Color.white.opacity(0.5)
        /// Radii (`rounded` tokens of the board, D264): a tile 12, a strip 22 (the tile's plus the strip's 10 pt padding), a row 10.
        static let tileRadius: CGFloat = 12
        static let stripRadius: CGFloat = 22
        static let rowRadius: CGFloat = 10
        /// A popover (step 3, D27): the sheet's fill at 96% (Stitch's `#161618` at 96% with blur), radius 20 in a scene only. A scene,
        /// where macOS's popover window is not drawn, adds a 12% white rim and a soft shadow like that window's; Stitch's `0 24 64` at
        /// 65% black reached 28 pt up into the tile the popover hangs from and dimmed its figure.
        static let popover = sheet.opacity(0.96)
        static let popoverRadius: CGFloat = 20
        static let popoverRim = Theme.Look.border
        static let popoverShadow = Color(white: 0, opacity: 0.5)
        static let popoverShadowY: CGFloat = 8
        static let popoverShadowRadius: CGFloat = 12
        /// A popover row under the pointer (5% white), its Quit pill (15% white, 25% under the pointer or with keyboard focus) and the
        /// round close button (the ring's 10% white).
        static let popoverRowHover = Color.white.opacity(0.05)
        static let quitFill = Color.white.opacity(0.15)
        static let quitFillHover = Color.white.opacity(0.25)
        static let closeFill = ringTrack
        /// Smart Clean's round Stop while its scan runs: the scanning draft's 15% white, the Quit pill's fill.
        static let stopFill = quitFill
        /// Memory's "Where it went" (D53): apps in the Memory purple, compressed and macOS in two lighter tints of it, each over 3:1 on the
        /// popover (Stitch's fainter 70% and 45% shades read 2.8:1 and 1.8:1); 2 pt gaps and the legend's words tell them apart too.
        static let memoryParts: [Color] = [memory, Color(hex: 0xCB8FEA), Color(hex: 0xE3C2F3)]
        /// CPU's breakdown on the Processes sheet (D224): apps in the CPU cyan, agents and macOS in two lighter solid tints of it, as Memory's
        /// parts are, each over 3:1 on the sheet; never the faded opacities `StatsCategory.shade` drew. Idle keeps the track's fill.
        static let cpuParts: [Color] = [cpu, Color(hex: 0x94E7FE), Color(hex: 0xCEF4FE)]

        /// A sheet row's 8 pt swatch and its summary bar's ends: 2 pt and half the 10 pt bar.
        static let swatchRadius: CGFloat = 2
        static let barRadius: CGFloat = 5

        // A sheet (DESIGN.md "Board › Interaction recipes"; the Startup disk sheet, D31): `sheet` at 96% over the dimmed board, a 10%
        // white inner rim, a shadow cast upward, and a grab handle.
        static let sheetFill = sheet.opacity(0.96)
        static let sheetRim = Color.white.opacity(0.10)
        static let sheetShadow = Color(white: 0, opacity: 0.65)
        static let sheetShadowY: CGFloat = -24
        static let sheetShadowRadius: CGFloat = 32
        /// The board behind a sheet: black at the board's `dimmed` share.
        static let sheetScrim = Color(white: 0, opacity: dimmed)
        /// What an onboarding card dims: the board behind it stays readable as a place.
        static let guideScrim = Color(white: 0, opacity: 0.62)
        static let grabHandle = Color.white.opacity(0.25)
        /// A sheet's card and rows (5% white), a hovered row (8%), a round button (10%, 16% hovered).
        static let row = Color.white.opacity(0.05)
        static let rowHover = Color.white.opacity(0.08)
        static let button = Color.white.opacity(0.10)
        static let buttonHover = Color.white.opacity(0.16)
        /// The disk sheet's line to the tool for a group (D300): the action blue thin enough that `value` and `caption` keep their contrast.
        static let toolLine = action.opacity(0.16)
        static let toolLineRim = action.opacity(0.5)
        /// Over the blue button under the pointer and while pressed (D299): darker, so its white label only gains contrast.
        static let actionHoverShade = Color.black.opacity(0.10)
        static let actionPressedShade = Color.black.opacity(0.20)
        /// An item's tile on the Startup disk sheet (D331), sampled from the group tiles of macOS 27's Storage: one light gray, nearly flat,
        /// top to foot, with a faint rim. Colour is left to the icon of a real app.
        static let itemTile: [Color] = [0x9B9AA1, 0x87868C].map { Color(hex: $0) }
        static let itemTileRim = Color.white.opacity(0.22)
        /// The startup disk's groups, largest first: white down to a gray that still reaches 3:1 on the sheet (`#6B6B6B`, 3.4:1), so every
        /// bar part does (DESIGN.md "Board › Colour roles"); Stitch's last `#5B5B5B` (2.7:1) is lifted.
        static let diskShades: [Color] = [0xFFFFFF, 0xE0E0E0, 0xC2C2C2, 0xA3A3A3, 0x8C8C8C, 0x7A7A7A, 0x6B6B6B].map { Color(hex: $0) }
        /// The groups in their own colours (D323): macOS's Storage colours where it shows the same group, the two system groups in grays.
        /// Each reaches 3:1 on a tile and on the sheet.
        static let diskApplications = Color(hex: 0xFF4245)
        static let diskDocuments = Color(hex: 0xFF9330)
        static let diskDeveloper = Color(hex: 0xFFD60A)
        static let diskICloud = Color(hex: 0x40C8E0)
        static let diskOtherUsers = Color(hex: 0xA78BFA)
        static let diskMacOS = Color(hex: 0x8E8E93)
        static let diskSystemData = Color(hex: 0xC7C7CC)
        /// `Not measured`'s stripes on the bar and its swatch.
        static let hatch = Color.white.opacity(0.30)
        /// What is free on a sheet's bar: 14% white on `sheet` (the tile's free dots take `tileTrack`).
        static let free = Color.white.opacity(0.14)
        /// What stands in for a figure not read yet (D356), and how far it fades as it breathes.
        static let loading = Color.white.opacity(0.17)
        static let loadingFaded = 0.45

        /// The Monitor tab in grains (D362): one colour a reading, on its chart, its bars and its dots alone.
        enum Grain {
            static let cpu = Color(hex: 0xC98A1E)
            static let memory = Color(hex: 0x7F86F2)
            static let battery = Color(hex: 0x79AD45)
            static let network = Color(hex: 0x1FA595)
            static let heat = Color(hex: 0xD67BB3)
            static let ports = Color(hex: 0x5B9FD6)
            /// What needs a look, and nothing else.
            static let warning = Color(hex: 0xFF7F66)
            /// A popover's one solid surface; its buttons and the row under the pointer are the only fills on it.
            static let popover = Color(hex: 0x232323)
            static let raised = Color(hex: 0x383838)
            static let raisedHover = Color(hex: 0x444444)
            /// An unlit dot and the empty part of a bar.
            static let track = Color.white.opacity(0.12)
            /// A column's four shades from its top down, and the loose grains over the newest columns.
            static let shades = [1, 0.85, 0.7, 0.55]
            static let loose = 0.55
        }
    }
}
// End of the widget board.

extension Theme {
    /// The menu bar item's colours (spec 2026-12-14-menubar-board, M12, M19, M27): everything in the menu bar's ink but a reading in
    /// warning, whose icon, value and corner dot take the warning or critical tone. On a dark bar the tones are the system orange and
    /// red; on a light bar they darken to reach 4.5:1 there (orange 4.59:1, red 4.88:1), where the raw system orange is 1.9:1.
    enum MenuBarItem {
        static let warningOnLight = NSColor(hex: 0xB24A00)
        static let criticalOnLight = NSColor(hex: 0xC4261D)
        static let warningOnDark = NSColor.systemOrange
        static let criticalOnDark = NSColor.systemRed
    }
}

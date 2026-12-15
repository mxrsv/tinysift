import Foundation

/// What the status item draws, as one comparable value (BR2, BR4, MB1, SE-54): the style,
/// the readings it shows, and whether the startup disk is almost full. The controller redraws when this changes and not otherwise;
/// `MenuBarItemImage` draws it. Pure rules only.
struct MenuBarItemState: Hashable, Sendable {
    let style: MenuBarStyle
    let values: [MenuBarReadingValue]
    let warning: Bool

    /// `Numbers` with nothing to show is the logo, as `Logo` is.
    init(style: MenuBarStyle, values: [MenuBarReadingValue], warning: Bool) {
        let shown = Array(values.prefix(MenuBarReadingsModel.limit))
        self.style = shown.isEmpty ? .logo : style
        self.values = self.style == .logo ? [] : shown
        self.warning = warning
    }

    /// The logo image (alone; with the warning dot on its corner while the disk is almost full).
    var usesLogo: Bool { style == .logo }

    /// The reading whose glyph carries the startup disk's warning dot (owner, 2026-12-15): the first glyph with no warning of its
    /// own, so the disk's dot is never hidden under a reading's (inferred), else the first glyph, or a lone Network. `nil` without the
    /// warning, and while Free disk is one of the readings, which says it itself by its colour and its own dot (SE-54).
    var diskWarningReading: MenuBarReading? {
        guard warning, !usesLogo, !values.contains(where: { $0.reading == .freeDisk }) else { return nil }
        let glyphs = values.filter { MenuBarItemImage.hasGlyph($0.reading) }
        return (glyphs.first { $0.severity == .normal } ?? glyphs.first ?? values.first)?.reading
    }

    /// A template image tints for every appearance and wallpaper; it is used while nothing is coloured: no warning dot and every
    /// reading at its normal state. Otherwise the image is drawn for one appearance and redrawn when it changes.
    var isTemplate: Bool {
        if usesLogo { return !warning }
        return diskWarningReading == nil && values.allSatisfy { $0.severity == .normal }
    }

    /// What VoiceOver says for the item (BR4): its name, then each reading with its name and value.
    var accessibilityLabel: String {
        if usesLogo { return MenuBarGlyph.label(warning: warning) }
        var parts = ["TinySift"] + values.map(Self.spoken)
        if warning { parts.append("startup disk almost full") }
        return parts.joined(separator: ", ")
    }

    /// The status item's tooltip, one reading a line: a ring and its figure carry no word (menu bar spec M12, M20).
    var toolTip: String {
        if usesLogo { return MenuBarGlyph.label(warning: warning) }
        var lines = values.map(Self.shown)
        if warning { lines.append("Startup disk almost full") }
        return lines.joined(separator: "\n")
    }

    private static func shown(_ value: MenuBarReadingValue) -> String {
        switch value.reading {
        case .network: return "Network ↓ \(value.displayValue) ↑ \(value.displaySecondary ?? MenuBarReadingValue.dash)"
        case .agentLimit:
            let window = (value.label ?? "").lowercased()
            return "\(value.tool?.displayName ?? "Agent") \(window) limit: \(value.value.map { $0 + " left" } ?? MenuBarReadingValue.dash)"
        case .battery: return "Battery \(value.displayValue)" + (value.charging && value.value != nil ? ", charging" : "")
        default: return "\(value.reading.title) \(value.displayValue)"
        }
    }

    /// One reading in words: `CPU 23 percent`, `Network, download 2.4 megabytes per second, upload 120 kilobytes per second`.
    static func spoken(_ value: MenuBarReadingValue) -> String {
        // The colour is not the only sign of a warning (WCAG 1.4.1): the state is said after the figure. Thermal's word is its state.
        let state = value.reading == .thermal ? "" : value.severity == .critical ? ", critical" : value.severity == .warning ? ", high" : ""
        return plain(value) + state
    }

    private static func plain(_ value: MenuBarReadingValue) -> String {
        func say(_ text: String?) -> String { text.map(words) ?? "not measured" }
        switch value.reading {
        case .network: return "Network, download \(say(value.value)), upload \(say(value.secondary))"
        case .agentLimit:
            let window = (value.label ?? "").lowercased()
            return "\(value.tool?.displayName ?? "Agent") \(window) limit, \(value.value.map { words($0) + " left" } ?? "not measured")"
        case .battery: return "Battery \(say(value.value))" + (value.charging && value.value != nil ? ", charging" : "")
        default: return "\(value.reading.title) \(say(value.value))"
        }
    }

    /// A figure with its unit written out, longest unit first so `GB/s` is never read as `GB`.
    static func words(_ text: String) -> String {
        let units: [(String, String)] = [
            (" bytes/s", " bytes per second"), (" TB/s", " terabytes per second"), (" GB/s", " gigabytes per second"), (" MB/s", " megabytes per second"),
            (" KB/s", " kilobytes per second"), (" Gbps", " gigabits per second"), (" Mbps", " megabits per second"),
            (" Kbps", " kilobits per second"), (" bps", " bits per second"), (" TB", " terabytes"), (" GB", " gigabytes"),
            (" MB", " megabytes"), (" KB", " kilobytes"), ("%", " percent")
        ]
        guard text != MenuBarReadingValue.dash else { return "not measured" }
        for (unit, spoken) in units where text.hasSuffix(unit) { return String(text.dropLast(unit.count)) + spoken }
        return text
    }
}

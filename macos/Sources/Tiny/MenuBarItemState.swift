import Foundation

/// What the status item draws, as one comparable value (BR2, BR4, MB1, SE-54): the style,
/// the readings it shows, and whether the startup disk is almost full. The controller redraws when this changes and not otherwise;
/// `MenuBarItemImage` draws it. Pure rules only.
struct MenuBarItemState: Equatable, Sendable {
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

    /// Today's logo image (alone, or with the triangle beside it).
    var usesLogo: Bool { style == .logo }

    /// The orange triangle is drawn: while the disk is almost full (MB1), except where Free disk is one of the readings, which says it
    /// itself and by its colour (SE-54).
    var showsTriangle: Bool { warning && !values.contains { $0.reading == .freeDisk } }

    /// A template image tints for every appearance and wallpaper; it is used while nothing is coloured: no triangle and every reading
    /// at its normal state. Otherwise the image is drawn for one appearance and redrawn when it changes.
    var isTemplate: Bool { !showsTriangle && values.allSatisfy { $0.severity == .normal } }

    /// What VoiceOver says for the item (BR4): its name, then each reading with its name and value.
    var accessibilityLabel: String {
        if usesLogo { return MenuBarGlyph.label(warning: warning) }
        var parts = ["TinySift"] + values.map(Self.spoken)
        if warning { parts.append("startup disk almost full") }
        return parts.joined(separator: ", ")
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

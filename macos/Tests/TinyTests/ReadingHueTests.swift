import AppKit

/// The reading colours (stats pages BL11, SP76–SP78, AC-S21; look v2 LV-C2): each reading's own colour, a muted orange and red for a
/// state, RAM's steps of the warning tone, each mark against its panel, and each chip's ink against its fill composited over the card,
/// dark and light. Prints the lowest ratios for the plan's log.
enum ReadingHueTests {
    static func run() throws {
        let hues: [(String, ReadingHue)] = [
            ("CPU", .cpu), ("RAM", .ram), ("Disk", .disk), ("Network", .network), ("Battery", .battery), ("Agents", .agents),
            ("Warning", .warningFill), ("Critical", .criticalFill),
        ]
        try check(ReadingHue.cpu(.warning) == .warningFill && ReadingHue.cpu(.critical) == .criticalFill, "CPU takes the warning or critical fill while busy")
        try check(ReadingHue.disk(.warning) == .warningFill && ReadingHue.disk(.critical) == .criticalFill, "Disk follows its severity like CPU")
        try check(ReadingHue.ram(.critical).base == ReadingHue.criticalTone, "RAM follows the pressure")
        try check(ReadingHue.battery(low: false) == .battery && ReadingHue.battery(low: true) == .criticalFill, "Battery is red only while low")
        try check(Severity.cpu(69.9) == .normal && Severity.cpu(70) == .warning && Severity.cpu(90) == .critical, "the busy thresholds are 70% and 90%")
        try check(ReadingHue.ram(.warning).lane == .init(dark: 0x9A622B, light: 0x6F3D13), "RAM's Wired step of the warning tone")
        var lowest: [String: CGFloat] = [:]
        for (name, hue) in hues {
            // The app is dark-only (DS91), so look v2 needs no light value (spec R1).
            let mark = Theme.contrast(hue.base.value(dark: true), Theme.charcoalPanel)
            try check(mark >= 3, "\(name) dark is \(mark):1 on its card, 3:1 or more")
            lowest["mark dark"] = min(lowest["mark dark"] ?? .infinity, mark)
        }
        // Every chip's Ink on its faint fill (`Theme.soft`: 5% white or black over the card).
        for isDark in [true, false] {
            let card = isDark ? Theme.charcoalPanel : NSColor.white
            let fill = Theme.mix(card, toward: isDark ? .white : .black, 0.05)
            let ink = Theme.contrast(NSColor(hex: isDark ? Theme.chipInkHex.dark : Theme.chipInkHex.light), fill)
            try check(ink >= 4.5, "chip Ink \(isDark ? "dark" : "light") is \(ink):1 on its fill, 4.5:1 or more")
            lowest["chip ink \(isDark ? "dark" : "light")"] = ink
        }
        // Look v2 (LV-C6, LV-C8, A2).
        let ramps: [(String, Theme.Look.Ramp, UInt32)] = [("CPU", .cpu, 0x22C3D6), ("Memory", .memory, 0x9B63FA),
                                                           ("Network", .network, 0xF062B0), ("Storage", .storage, 0x6F7DFF)]
        let surfaces: [(String, NSColor)] = [("page", NSColor(hex: 0x0F1117)), ("card", NSColor(hex: 0x161A21))]
        for (name, ramp, main) in ramps {
            try check(ramp.hex.count == 5 && ramp.hex(.main) == main, "\(name)'s ramp has five steps around its main tone")
            let lightness = ramp.hex.map { Theme.contrast(NSColor(hex: $0), .black) }
            try check(zip(lightness, lightness.dropFirst()).allSatisfy { $0 < $1 }, "\(name)'s steps run darkest to lightest")
            for step in Theme.Look.Ramp.Step.allCases {
                for (surface, color) in surfaces {
                    let mark = Theme.contrast(NSColor(hex: ramp.hex(step)), color)
                    try check(mark >= 3, "\(name) step \(step.rawValue + 1) is \(mark):1 on the \(surface), 3:1 or more")
                    lowest["v2 mark"] = min(lowest["v2 mark"] ?? .infinity, mark)
                }
            }
        }
        let onAction = Theme.contrast(.white, NSColor(hex: Theme.Look.actionHex))
        try check(onAction >= 4.5, "white on the action blue is \(onAction):1, 4.5:1 or more")
        lowest["v2 white on action"] = onAction
        try check(Theme.contrast(NSColor(Theme.Look.action), NSColor(hex: Theme.Look.actionHex)) < 1.01, "the action blue draws `actionHex`")
        let floors = lowest.sorted { $0.key < $1.key }.map { "\($0.key) \(String(format: "%.1f", $0.value)):1" }.joined(separator: ", ")
        print("PASS: 66 reading colour checks (states, RAM's warning step, marks 3:1, chip Ink 4.5:1, look v2 ramps 3:1 and white on its action 4.5:1; lowest \(floors))")
    }
}

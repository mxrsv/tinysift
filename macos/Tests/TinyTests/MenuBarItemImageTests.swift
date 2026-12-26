import AppKit
import Foundation
import TinyEngine

/// The status item's picture in `Numbers` (BR2, BR4, BR5; spec 2026-12-14-menubar-board, M12 to M23): each reading a ring or glyph
/// then its value on one line, 8 pt between two and 12 pt at both edges, a warning as a dot on a glyph's corner that never widens the
/// item, the disk's dot on the first glyph, and a template image while nothing is coloured. The image is rendered to pixels; nothing
/// reads the Mac.
@MainActor enum MenuBarItemImageTests {
    static func run() throws {
        try sameDigitsKeepTheWidth()
        try aWarningNeverWidensTheItem()
        try templateOnlyWhileNothingIsColoured()
        try theIconsAreThePagesOwn()
        try theDotSitsOnTheGlyphCorner()
        try theDiskMarkComesFirst()
        try bothEdgesKeepTwelvePoints()
        try nothingIsDrawnBetweenTwoReadings()
        try theLabelNamesEachReading()
        try theTooltipNamesEachReading()
        try imageCacheReusesMatchingStateAndAppearance()
        try renderedImagesAreBackedByRetinaBitmaps()
        print("PASS: 12 menu bar item image checks (one width for values with the same digits, 12 pt from both edges to the ink in every state, no extra width for a warning on the logo or a reading, template vs coloured, each reading wears its page's icon and Battery its charge, the warning dot whole and inside the image on an icon's, the logo's and the disk mark's corner, nothing drawn in the gap between two readings, the disk mark first only while Free disk is not shown, VoiceOver label, one tooltip line per reading, image cache hit/miss rules, Retina bitmap backing)")
    }

    private enum Sample: CaseIterable { case normal, warning, dash, widest }

    private static let memory = "\(LookOverviewModel.gigabytes(Double(ProcessInfo.processInfo.physicalMemory))) GB"

    private static func value(_ reading: MenuBarReading, _ data: Sample) -> MenuBarReadingValue {
        let dash = data == .dash
        func pick<T>(_ normal: T, _ warning: T, _ widest: T) -> T { data == .warning ? warning : data == .widest ? widest : normal }
        switch reading {
        case .cpu:
            return MenuBarReadingValue(reading: .cpu, label: "CPU", value: dash ? nil : pick("23%", "97%", "100%"),
                                       severity: pick(.normal, .critical, .critical))
        case .ram:
            return MenuBarReadingValue(reading: .ram, label: "RAM", value: dash ? nil : pick("13.1 GB", "15.6 GB", memory),
                                       severity: pick(.normal, .warning, .warning))
        case .network:
            return MenuBarReadingValue(reading: .network, label: nil, value: dash ? nil : pick("2.4 MB/s", "18.7 MB/s", "812.4 MB/s"),
                                       secondary: dash ? nil : pick("120 KB/s", "2.1 MB/s", "96.3 MB/s"))
        case .freeDisk:
            return MenuBarReadingValue(reading: .freeDisk, label: "FREE", value: dash ? nil : pick("61 GB", "4.2 GB", "1.84 TB"),
                                       severity: pick(.normal, .critical, .normal))
        case .agentLimit:
            return MenuBarReadingValue(reading: .agentLimit, label: data == .widest ? "WEEKLY" : "5-HOUR", tool: .claudeCode,
                                       value: pick("42%", "6%", "100%"), severity: pick(.normal, .warning, .normal))
        case .battery:
            return MenuBarReadingValue(reading: .battery, label: "BAT", value: dash ? nil : pick("86%", "8%", "100%"),
                                       charging: data != .warning)
        case .thermal:
            return MenuBarReadingValue(reading: .thermal, label: "THERMAL", value: pick("Normal", "Serious", "Critical"),
                                       severity: pick(.normal, .warning, .critical))
        }
    }

    private static let pairs: [[MenuBarReading]] = [[.cpu, .ram], [.network, .freeDisk], [.agentLimit, .battery], [.cpu, .thermal]]

    private static func state(_ pair: [MenuBarReading], _ data: Sample, warning: Bool = false) -> MenuBarItemState {
        MenuBarItemState(style: .numbers, values: pair.map { value($0, data) }, warning: warning)
    }

    /// The image's width, drawn for the current appearance.
    private static func width(_ state: MenuBarItemState) -> CGFloat { MenuBarItemImage.image(state, appearance: nil).size.width }

    private static func sameDigitsKeepTheWidth() throws {
        func pair(_ cpu: String, _ ram: String) -> MenuBarItemState {
            MenuBarItemState(style: .numbers, values: [MenuBarReadingValue(reading: .cpu, label: "CPU", value: cpu),
                                                       MenuBarReadingValue(reading: .ram, label: "RAM", value: ram)], warning: false)
        }
        try check(abs(width(pair("11%", "11.1 GB")) - width(pair("48%", "20.8 GB"))) <= 0.5, "figures are tabular: a changing digit does not move the item")
        try check(width(pair("7%", "15.9 GB")) < width(pair("15%", "15.9 GB")), "M31: a shorter value leaves no empty digit behind")
        for pair in pairs {
            try check(MenuBarItemImage.image(state(pair, .normal), appearance: nil).size.height == MenuBarItemImage.height, "the item is the menu bar's height")
        }
        try check(MenuBarItemImage.readingGap == 8, "M23: 8 pt between two readings")
        try check(MenuBarItemImage.valueFont().pointSize == TypeScale.size(.label), "the value is the label step (12.6 pt), one line under the clock's 13 pt")
        try check(MenuBarItemImage.glyph + 2 * MenuBarItemImage.dotCut < MenuBarItemImage.height, "the glyph and its dot fit the bar's height")
    }

    private static func aWarningNeverWidensTheItem() throws {
        func cpu(_ severity: Severity) -> MenuBarItemState {
            MenuBarItemState(style: .numbers, values: [MenuBarReadingValue(reading: .cpu, label: "CPU", value: "97%", severity: severity)], warning: false)
        }
        try check(abs(width(cpu(.critical)) - width(cpu(.normal))) <= 0.5, "M19: a reading's own warning does not widen the item")
        for pair in pairs {
            let grows = width(state(pair, .normal, warning: true)) - width(state(pair, .normal))
            // The drive icon's own margin differs from the first reading's, so the room it adds is near its box, not equal to it.
            try check(pair.contains(.freeDisk) ? grows == 0 : abs(grows - MenuBarItemImage.diskMarkRoom) <= 3,
                      "M27: the disk's warning adds the drive icon only while Free disk is not shown: \(grows)")
        }
        let logo = MenuBarItemState(style: .logo, values: [], warning: true)
        try check(MenuBarGlyph.image(warning: true).size.width == MenuBarGlyph.image(warning: false).size.width,
                  "M19: the logo's warning is a dot on its corner, so it never grows")
        try check(width(logo) == MenuBarGlyph.height, "the logo is a 16 pt square")
        let empty = MenuBarItemState(style: .numbers, values: [], warning: false)
        try check(empty.usesLogo && empty.style == .logo, "Numbers with nothing to show is the logo")
        try check(MenuBarItemState(style: .numbers, values: pairs[0].map { value($0, .normal) } + [value(.thermal, .normal)], warning: false).values.count == 2,
                  "two readings at most")
    }

    private static func templateOnlyWhileNothingIsColoured() throws {
        let normal = state([.cpu, .ram], .normal)
        try check(normal.isTemplate && MenuBarItemImage.image(normal, appearance: nil).isTemplate, "M12: normal readings are a template image")
        try check(!state([.cpu, .ram], .warning).isTemplate, "a warning or critical reading colours the image")
        try check(!state([.cpu, .ram], .normal, warning: true).isTemplate, "so does the disk's dot")
        try check(state([.network, .freeDisk], .normal, warning: true).isTemplate, "but not while Free disk is shown: it carries the warning itself")
        try check(!MenuBarItemState(style: .logo, values: [], warning: true).isTemplate, "the logo's dot colours it")
        try check(MenuBarItemState(style: .logo, values: [], warning: false).isTemplate, "and the plain logo is a template")
        let dark = pixels(MenuBarItemImage.image(state([.cpu], .warning), appearance: NSAppearance(named: .darkAqua)))
        let light = pixels(MenuBarItemImage.image(state([.cpu], .warning), appearance: NSAppearance(named: .aqua)))
        try check(dark != light, "the tones follow the appearance they were made for")
    }

    /// M27: a reading wears the icon its page wears in the sidebar and Settings, so the bar says which figure is which.
    private static func theIconsAreThePagesOwn() throws {
        try check(MenuBarItemImage.symbolName(value(.cpu, .normal)) == AppState.Screen.cpu.icon, "CPU wears the CPU page's icon")
        try check(MenuBarItemImage.symbolName(value(.ram, .normal)) == AppState.Screen.memory.icon, "RAM wears the Memory page's icon")
        try check(MenuBarItemImage.symbolName(value(.freeDisk, .normal)) == AppState.Screen.storage.icon, "Free disk wears Storage's icon")
        try check(MenuBarItemImage.symbolName(value(.network, .normal)) == nil && MenuBarItemImage.symbolName(value(.agentLimit, .normal)) == nil,
                  "Network keeps its arrows and Agent limit its tool's logo")
        func battery(_ percent: String?) -> String? {
            MenuBarItemImage.symbolName(MenuBarReadingValue(reading: .battery, label: "BAT", value: percent))
        }
        try check(battery("8%") == "battery.0percent" && battery("20%") == "battery.25percent" && battery("86%") == "battery.75percent"
                  && battery("100%") == "battery.100percent" && battery(nil) == "battery.0percent", "Battery's icon fills to its charge in quarters")
        for reading in MenuBarReading.allCases {
            guard let name = MenuBarItemImage.symbolName(value(reading, .normal)) else { continue }
            try check(NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil, "\(reading.title)'s icon \(name) exists on this macOS")
        }
        for name in ["battery.0percent", "battery.25percent", "battery.50percent", "battery.75percent", "battery.100percent"] {
            try check(NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil, "\(name) exists on this macOS")
        }
        // The icon is drawn: ink in the glyph's box of a single CPU reading.
        let drawn = MenuBarItemImage.render(state([.cpu], .normal), appearance: nil)
        let rep = try unwrap(bitmap(drawn.image, scale: 2), "the item renders")
        let top = Int((MenuBarItemImage.height - MenuBarItemImage.glyph) / 2) * 2, side = Int(MenuBarItemImage.glyph) * 2
        let left = max(0, Int(drawn.origin * 2))
        let inked = (top..<top + side).reduce(0) { sum, y in sum + (left..<left + side).filter { alpha(rep, x: $0, y: y) > 0.5 }.count }
        try check(inked > side * side / 10, "CPU's icon is drawn in its box: \(inked) px")
    }

    private static func theDotSitsOnTheGlyphCorner() throws {
        let scale = 2
        let top = (MenuBarItemImage.height - MenuBarItemImage.glyph) / 2
        let origin = MenuBarItemImage.render(state([.cpu], .warning), appearance: NSAppearance(named: .darkAqua)).origin
        let dotCenter = (Int((origin + MenuBarItemImage.glyph - MenuBarItemImage.dot / 2 + MenuBarItemImage.dotCut) * CGFloat(scale)),
                         Int((top - MenuBarItemImage.dotCut + MenuBarItemImage.dot / 2) * CGFloat(scale)))
        let dark = NSAppearance(named: .darkAqua)
        let warned = try unwrap(bitmap(MenuBarItemImage.image(state([.cpu], .warning), appearance: dark), scale: scale), "the item renders")
        let calm = try unwrap(bitmap(MenuBarItemImage.image(state([.cpu], .normal), appearance: dark), scale: scale), "the item renders")
        try check(alpha(warned, x: dotCenter.0, y: dotCenter.1) > 0.9, "M19: a reading in warning has a dot on its glyph's top-right corner")
        try check(alpha(calm, x: dotCenter.0, y: dotCenter.1) == 0, "a calm reading has none")
        let color = try unwrap(warned.colorAt(x: dotCenter.0, y: dotCenter.1)?.usingColorSpace(.deviceRGB), "the dot's colour")
        try check(color.redComponent > color.blueComponent + 0.3, "in the reading's warning tone")
        let logo = try unwrap(bitmap(MenuBarGlyph.image(warning: true, appearance: dark), scale: scale), "the logo renders")
        let corner = (Int((MenuBarGlyph.height - MenuBarItemImage.dot / 2) * CGFloat(scale)), Int(MenuBarItemImage.dot / 2 * CGFloat(scale)))
        let logoDot = try unwrap(logo.colorAt(x: corner.0, y: corner.1)?.usingColorSpace(.deviceRGB), "the logo's dot")
        try check(logoDot.alphaComponent > 0.9 && logoDot.redComponent > logoDot.blueComponent + 0.3, "the logo's warning is the same dot on its corner")
        // The whole dot, not only its centre: a dot drawn past the image's edge loses a side to the clip.
        let whole = Int(MenuBarItemImage.dot) * scale
        let diskMark = try unwrap(bitmap(MenuBarItemImage.image(state([.cpu], .normal, warning: true), appearance: dark), scale: scale), "the item renders")
        for (what, rep) in [("the logo", logo), ("the disk mark", diskMark)] {
            let box = try unwrap(orangeBounds(rep), "\(what) draws an orange dot")
            try check(box.width >= whole - 1 && box.height >= whole - 1, "\(what): the dot is whole, not clipped at the image's edge: \(box.width) × \(box.height) px of \(whole)")
        }
    }

    /// M31: 12 pt from each edge of the item to its ink, the room macOS adds included, whatever the values are. A `7%` had 28 pt before
    /// the CPU icon and 11 pt after the RAM figure.
    private static func bothEdgesKeepTwelvePoints() throws {
        try check(MenuBarItemImage.edge == 12 && MenuBarItemImage.systemPadding + MenuBarItemImage.inset == 12, "the edge is 12 pt, macOS's own room included")
        let one = MenuBarReadingValue(reading: .cpu, label: "CPU", value: "7%")
        let states = pairs.flatMap { pair in Sample.allCases.map { state(pair, $0) } } + [
            MenuBarItemState(style: .numbers, values: [one, value(.ram, .normal)], warning: false),
            MenuBarItemState(style: .numbers, values: [one], warning: false),
            state([.freeDisk], .normal), state([.network], .normal), state([.cpu, .ram], .normal, warning: true)
        ]
        let scale = 2, inset = Int(MenuBarItemImage.inset * 2)
        for item in states {
            let rep = try unwrap(bitmap(MenuBarItemImage.image(item, appearance: nil), scale: scale), "the item renders")
            let inked = (0..<rep.pixelsWide).filter { x in (0..<rep.pixelsHigh).contains { alpha(rep, x: x, y: $0) > 0.1 } }
            let first = try unwrap(inked.first, "ink"), last = try unwrap(inked.last, "ink")
            let trailing = rep.pixelsWide - 1 - last
            try check(first == inset && (inset...inset + 1).contains(trailing), "M31: \(item.toolTip) has \(first) and \(trailing) px at its edges, not \(inset)")
        }
        let wide = width(state([.cpu], .widest)), narrow = MenuBarItemState(style: .numbers, values: [one], warning: false)
        try check(width(narrow) < wide && MenuBarItemImage.image(narrow, appearance: nil, minWidth: wide).size.width == wide,
                  "under an open popover the item does not narrow")
        try check(MenuBarItemImage.image(state([.cpu], .widest), appearance: nil, minWidth: width(narrow)).size.width == wide, "but it grows for a wider value")
    }

    /// The first of two readings charging at its widest: the 8 pt after its bolt stay empty.
    private static func nothingIsDrawnBetweenTwoReadings() throws {
        let scale = 2
        let pair = MenuBarItemState(style: .numbers, values: [value(.battery, .widest), value(.cpu, .normal)], warning: false)
        let drawn = MenuBarItemImage.render(pair, appearance: nil)
        let rep = try unwrap(bitmap(drawn.image, scale: scale), "the item renders")
        let edge = Int(ceil((drawn.origin + MenuBarItemImage.contentWidth(pair.values[0])) * CGFloat(scale)))
        let gap = Int(MenuBarItemImage.readingGap) * scale
        let inked = (edge + 1 ..< edge + gap - 1).filter { x in (0..<rep.pixelsHigh).contains { alpha(rep, x: x, y: $0) > 0.1 } }
        try check(inked.isEmpty, "M23: nothing is drawn in the 8 pt between two readings: ink at px \(inked)")
        let next = (edge + gap - 1 ..< rep.pixelsWide).first { x in (0..<rep.pixelsHigh).contains { alpha(rep, x: x, y: $0) > 0.1 } }
        try check((next ?? .max) <= edge + gap + 3 * scale, "and the next icon starts right after them, its own margin aside: px \(next ?? -1)")
    }

    /// The bounding box, in pixels, of the pixels that read as the warning orange.
    private static func orangeBounds(_ rep: NSBitmapImageRep) -> (minX: Int, minY: Int, maxX: Int, maxY: Int, width: Int, height: Int)? {
        var minX = Int.max, minY = Int.max, maxX = -1, maxY = -1
        for y in 0..<rep.pixelsHigh {
            for x in 0..<rep.pixelsWide {
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB), c.alphaComponent > 0.5,
                      c.redComponent > c.blueComponent + 0.3, c.redComponent > 0.5 else { continue }
                minX = min(minX, x); minY = min(minY, y); maxX = max(maxX, x); maxY = max(maxY, y)
            }
        }
        return maxX < 0 ? nil : (minX, minY, maxX, maxY, maxX - minX + 1, maxY - minY + 1)
    }

    /// M27: with Free disk not shown, the startup disk almost full puts a drive icon with the orange dot before the readings, and no
    /// reading's icon carries the disk's dot.
    private static func theDiskMarkComesFirst() throws {
        try check(state([.cpu, .ram], .normal, warning: true).showsDiskMark, "the warning with Free disk not shown adds the mark")
        try check(MenuBarItemState(style: .numbers, values: [value(.network, .normal)], warning: true).showsDiskMark, "a lone Network too")
        try check(!state([.cpu, .freeDisk], .normal, warning: true).showsDiskMark, "SE-54: none while Free disk is shown")
        try check(!state([.cpu, .ram], .normal).showsDiskMark, "none without the warning")
        try check(!MenuBarItemState(style: .logo, values: [], warning: true).showsDiskMark, "the logo carries its own dot instead")
        let scale = 2
        let dark = NSAppearance(named: .darkAqua)
        let rep = try unwrap(bitmap(MenuBarItemImage.image(state([.cpu, .ram], .normal, warning: true), appearance: dark), scale: scale), "the item renders")
        let box = try unwrap(orangeBounds(rep), "the mark draws an orange dot")
        let start = Int(ceil(MenuBarItemImage.render(state([.cpu, .ram], .normal, warning: true), appearance: dark).origin * CGFloat(scale)))
        try check(box.maxX < start + Int(MenuBarItemImage.glyph) * scale, "the only orange is the mark's dot, inside the drive icon's box: it ends at px \(box.maxX)")
        let top = (MenuBarItemImage.height - MenuBarItemImage.glyph) / 2
        try check(box.minY <= Int((top + MenuBarItemImage.dot / 2) * CGFloat(scale)), "on the icon's top-right corner")
    }

    private static func theLabelNamesEachReading() throws {
        try check(state([.cpu, .ram], .normal).accessibilityLabel == "TinySift, CPU 23 percent, RAM 13.1 gigabytes", "BR4: each reading with its name and value")
        try check(state([.network, .battery], .normal).accessibilityLabel
                  == "TinySift, Network, download 2.4 megabytes per second, upload 120 kilobytes per second, Battery 86 percent, charging",
                  "Network says both ways, Battery its bolt")
        try check(state([.agentLimit, .thermal], .normal).accessibilityLabel == "TinySift, Claude Code 5-hour limit, 42 percent left, Thermal Normal",
                  "the limit names its tool and window")
        try check(state([.cpu, .freeDisk], .dash).accessibilityLabel == "TinySift, CPU not measured, Free disk not measured", "a dash is said as not measured")
        try check(state([.cpu], .normal, warning: true).accessibilityLabel == "TinySift, CPU 23 percent, startup disk almost full",
                  "the disk warning is spoken, not left to the dot's colour")
        try check(MenuBarItemState(style: .logo, values: [], warning: true).accessibilityLabel == MenuBarGlyph.label(warning: true), "Logo keeps its label")
    }

    private static func imageCacheReusesMatchingStateAndAppearance() throws {
        let light = NSAppearance(named: .aqua), dark = NSAppearance(named: .darkAqua)
        let normal = state([.cpu, .ram], .normal)
        try check(MenuBarItemImage.image(normal, appearance: light) === MenuBarItemImage.image(normal, appearance: dark),
                  "template images reuse one cached instance across appearances")
        let warning = state([.cpu, .ram], .warning)
        let warningLight = MenuBarItemImage.image(warning, appearance: light)
        try check(warningLight === MenuBarItemImage.image(warning, appearance: light), "coloured image hits cache for identical state and appearance")
        try check(warningLight !== MenuBarItemImage.image(warning, appearance: dark), "coloured image misses cache when appearance changes")
        try check(warningLight !== MenuBarItemImage.image(normal, appearance: light), "cache misses when severity or value changes")
        let logo = MenuBarItemState(style: .logo, values: [], warning: false), logoWarned = MenuBarItemState(style: .logo, values: [], warning: true)
        try check(MenuBarItemImage.image(logo, appearance: light) === MenuBarItemImage.image(logo, appearance: dark), "template logo hits cache across appearances")
        try check(MenuBarItemImage.image(logoWarned, appearance: light) !== MenuBarItemImage.image(logoWarned, appearance: dark),
                  "warned logo misses cache when appearance changes")
    }

    private static func renderedImagesAreBackedByRetinaBitmaps() throws {
        let dark = NSAppearance(named: .darkAqua)
        let samples: [NSImage] = [
            MenuBarItemImage.image(state([.cpu, .ram], .normal), appearance: dark),
            MenuBarItemImage.image(state([.cpu, .ram], .warning, warning: true), appearance: dark),
            MenuBarItemImage.image(MenuBarItemState(style: .logo, values: [], warning: false), appearance: dark),
            MenuBarItemImage.image(MenuBarItemState(style: .logo, values: [], warning: true), appearance: dark),
        ]
        for rendered in samples {
            let hasBitmap = rendered.representations.contains { $0 is NSBitmapImageRep }
            let hasCustom = rendered.representations.contains { $0 is NSCustomImageRep }
            try check(hasBitmap && !hasCustom, "menu bar image is pre-rasterized as NSBitmapImageRep, not NSCustomImageRep")
        }
    }

    private static func theTooltipNamesEachReading() throws {
        try check(state([.cpu, .ram], .normal).toolTip == "CPU 23%\nRAM 13.1 GB", "M20: one line per reading, its name then its figure")
        try check(state([.network, .battery], .normal).toolTip == "Network ↓ 2.4 MB/s ↑ 120 KB/s\nBattery 86%, charging", "Network both ways, Battery its bolt")
        try check(state([.agentLimit, .thermal], .normal).toolTip == "Claude Code 5-hour limit: 42% left\nThermal Normal", "the limit names its tool and window")
        try check(state([.cpu], .dash, warning: true).toolTip == "CPU —\nStartup disk almost full", "a dash stays a dash and the disk warning gets its line")
        try check(MenuBarItemState(style: .logo, values: [], warning: true).toolTip == MenuBarGlyph.label(warning: true), "the logo keeps its label")
    }

    private static func alpha(_ rep: NSBitmapImageRep, x: Int, y: Int) -> CGFloat { rep.colorAt(x: x, y: y)?.alphaComponent ?? 0 }

    private static func unwrap<T>(_ value: T?, _ what: String) throws -> T {
        guard let value else { throw CheckFailure(message: "expected \(what)") }
        return value
    }

    private static func pixels(_ image: NSImage) -> [UInt8] {
        guard let rep = bitmap(image, scale: 2), let data = rep.bitmapData else { return [] }
        return Array(UnsafeBufferPointer(start: data, count: rep.bytesPerRow * rep.pixelsHigh))
    }

    /// The image drawn into a fresh bitmap. `NSBitmapImageRep.colorAt` counts y from the top, as the item's flipped drawing does.
    private static func bitmap(_ image: NSImage, scale: Int) -> NSBitmapImageRep? {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(image.size.width) * scale, pixelsHigh: Int(image.size.height) * scale,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0), let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        image.draw(in: NSRect(x: 0, y: 0, width: image.size.width * CGFloat(scale), height: image.size.height * CGFloat(scale)))
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }
}

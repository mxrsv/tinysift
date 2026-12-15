import AppKit
import Foundation
import TinyEngine

/// The status item's picture in `Numbers` (BR2, BR4, BR5; spec 2026-12-14-menubar-board, M12 to M23): each reading a ring or glyph
/// then its value on one line, a fixed slot per reading, 8 pt between two, a warning as a dot on a glyph's corner that never widens the
/// item, the disk's dot on the first glyph, and a template image while nothing is coloured. The image is rendered to pixels; nothing
/// reads the Mac.
@MainActor enum MenuBarItemImageTests {
    static func run() throws {
        try slotsDoNotFollowTheNumbers()
        try realFiguresFitTheirSlots()
        try aWarningNeverWidensTheItem()
        try templateOnlyWhileNothingIsColoured()
        try theRingShowsItsLevel()
        try theDotSitsOnTheGlyphCorner()
        try theDiskDotSitsOnTheFirstGlyph()
        try theFirstReadingStaysInItsSlot()
        try theLabelNamesEachReading()
        try theTooltipNamesEachReading()
        try imageCacheReusesMatchingStateAndAppearance()
        try renderedImagesAreBackedByRetinaBitmaps()
        print("PASS: 12 menu bar item image checks (one width across normal, warning, dash and widest values in every pair, slots plus an 8 pt gap, this Mac's memory, free space and rates fit their slots, no extra width for a warning on the logo or a reading, template vs coloured, the ring follows its level, the warning dot whole and inside the image on a glyph's, the logo's and a lone Network's corner, nothing drawn in the gap between two readings, the disk's dot on the first glyph and none while Free disk is shown, VoiceOver label, one tooltip line per reading, image cache hit/miss rules, Retina bitmap backing)")
    }

    private enum Sample: CaseIterable { case normal, warning, dash, widest }

    private static let memory = "\(LookOverviewModel.gigabytes(Double(ProcessInfo.processInfo.physicalMemory))) GB"

    private static func value(_ reading: MenuBarReading, _ data: Sample) -> MenuBarReadingValue {
        let dash = data == .dash
        func pick<T>(_ normal: T, _ warning: T, _ widest: T) -> T { data == .warning ? warning : data == .widest ? widest : normal }
        switch reading {
        case .cpu:
            return MenuBarReadingValue(reading: .cpu, label: "CPU", value: dash ? nil : pick("23%", "97%", "100%"),
                                       severity: pick(.normal, .critical, .critical), level: dash ? nil : pick(0.23, 0.97, 1))
        case .ram:
            return MenuBarReadingValue(reading: .ram, label: "RAM", value: dash ? nil : pick("13.1 GB", "15.6 GB", memory),
                                       severity: pick(.normal, .warning, .warning), level: dash ? nil : pick(0.41, 0.97, 1))
        case .network:
            return MenuBarReadingValue(reading: .network, label: nil, value: dash ? nil : pick("2.4 MB/s", "18.7 MB/s", "812.4 MB/s"),
                                       secondary: dash ? nil : pick("120 KB/s", "2.1 MB/s", "96.3 MB/s"))
        case .freeDisk:
            return MenuBarReadingValue(reading: .freeDisk, label: "FREE", value: dash ? nil : pick("61 GB", "4.2 GB", "1.84 TB"),
                                       severity: pick(.normal, .critical, .normal), level: dash ? nil : pick(0.12, 0.01, 0.92))
        case .agentLimit:
            return MenuBarReadingValue(reading: .agentLimit, label: data == .widest ? "WEEKLY" : "5-HOUR", tool: .claudeCode,
                                       value: pick("42%", "6%", "100%"), severity: pick(.normal, .warning, .normal))
        case .battery:
            return MenuBarReadingValue(reading: .battery, label: "BAT", value: dash ? nil : pick("86%", "8%", "100%"),
                                       charging: data != .warning, level: dash ? nil : pick(0.86, 0.08, 1))
        case .thermal:
            return MenuBarReadingValue(reading: .thermal, label: "THERMAL", value: pick("Normal", "Serious", "Critical"),
                                       severity: pick(.normal, .warning, .critical))
        }
    }

    private static let pairs: [[MenuBarReading]] = [[.cpu, .ram], [.network, .freeDisk], [.agentLimit, .battery], [.cpu, .thermal]]

    private static func state(_ pair: [MenuBarReading], _ data: Sample, warning: Bool = false) -> MenuBarItemState {
        MenuBarItemState(style: .numbers, values: pair.map { value($0, data) }, warning: warning)
    }

    private static func slotsDoNotFollowTheNumbers() throws {
        for pair in pairs {
            let widths = Sample.allCases.map { MenuBarItemImage.image(state(pair, $0), appearance: nil).size.width }
            try check(Set(widths).count == 1, "M23: \(pair.map(\.title)) keeps one width across its values: \(widths)")
            try check(widths[0] == MenuBarItemImage.slot(pair[0]) + MenuBarItemImage.readingGap + MenuBarItemImage.slot(pair[1]),
                      "the item is its two slots and the 8 pt between them")
            try check(MenuBarItemImage.image(state(pair, .normal), appearance: nil).size.height == MenuBarItemImage.height, "the item is the menu bar's height")
        }
        try check(MenuBarItemImage.readingGap == 8, "M23: 8 pt between two readings")
        try check(MenuBarItemImage.width(of: state([.cpu], .normal)) == MenuBarItemImage.slot(.cpu), "one reading is its slot alone")
        try check(MenuBarItemImage.valueFont().pointSize == TypeScale.size(.label), "the value is the label step (12.6 pt), one line under the clock's 13 pt")
        try check(MenuBarItemImage.glyph + 2 * MenuBarItemImage.dotCut < MenuBarItemImage.height, "the glyph and its dot fit the bar's height")
    }

    /// M23 on the formatters' own output: this Mac's memory and every free space the app prints fit their slots.
    private static func realFiguresFitTheirSlots() throws {
        let font = MenuBarItemImage.valueFont()
        func fits(_ text: String, _ reading: MenuBarReading) -> Bool {
            MenuBarItemImage.glyph + MenuBarItemImage.glyphGap + ceil(NSAttributedString(string: text, attributes: [.font: font]).size().width)
                <= MenuBarItemImage.slot(reading)
        }
        try check(fits(memory, .ram), "this Mac's memory \(memory) fits the RAM slot")
        let gigabyte: UInt64 = 1_000_000_000
        for bytes in [0, 999, 4_200_000_000, 61 * gigabyte, 999_990_000_000, 1_840 * gigabyte, 99_990 * gigabyte] as [UInt64] {
            let text = ResourceFormat.fileBytes(bytes)
            try check(fits(text, .freeDisk), "free space \(text) fits its slot")
        }
        try check(fits("Critical", .thermal) && fits("Serious", .thermal), "Thermal's words fit its slot")
        for rate in [0, 512, 999, 120_000, 2_400_000, 812_400_000, 999_900_000] as [Double] {
            for unit in NetworkSpeedUnit.allCases {
                let text = "↓ " + ResourceFormat.rate(rate, unit: unit)
                try check(MenuBarItemImage.fits(text, .network), "rate \(text) fits its slot")
            }
        }
    }

    private static func aWarningNeverWidensTheItem() throws {
        for pair in pairs {
            let warned = state(pair, .normal, warning: true)
            try check(MenuBarItemImage.width(of: warned) == MenuBarItemImage.width(of: state(pair, .normal)),
                      "M19: \(pair.map(\.title)) keeps its width with the disk's warning")
            try check(MenuBarItemImage.width(of: state(pair, .warning)) == MenuBarItemImage.width(of: state(pair, .normal)), "and with its own")
        }
        let logo = MenuBarItemState(style: .logo, values: [], warning: true)
        try check(MenuBarGlyph.image(warning: true).size.width == MenuBarGlyph.image(warning: false).size.width,
                  "M19: the logo's warning is a dot on its corner, so it never grows")
        try check(MenuBarItemImage.width(of: logo) == MenuBarGlyph.height, "the logo is a 16 pt square")
        let empty = MenuBarItemState(style: .numbers, values: [], warning: false)
        try check(empty.usesLogo && empty.style == .logo, "Numbers with nothing to show is the logo")
        try check(MenuBarItemState(style: .numbers, values: pairs[0].map { value($0, .normal) } + [value(.thermal, .normal)], warning: false).values.count == 2,
                  "two readings at most")
        let lone = MenuBarItemState(style: .numbers, values: [value(.network, .normal)], warning: false)
        try check(MenuBarItemImage.width(of: lone) == MenuBarItemImage.slot(.network) + MenuBarItemImage.loneNetworkDotRoom,
                  "a lone Network keeps room for the disk's dot, warning or not")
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

    /// The ring's own pixels: a level of 23% inks the ring's top-right quarter and leaves its bottom-left at the track.
    private static func theRingShowsItsLevel() throws {
        func ring(_ level: Double?) throws -> NSBitmapImageRep {
            let value = MenuBarReadingValue(reading: .cpu, label: "CPU", value: level == nil ? nil : "23%", level: level)
            return try unwrap(bitmap(MenuBarItemImage.image(MenuBarItemState(style: .numbers, values: [value], warning: false), appearance: nil), scale: 2),
                              "the item renders")
        }
        let scale: CGFloat = 2
        let top = (MenuBarItemImage.height - MenuBarItemImage.glyph) / 2, side = MenuBarItemImage.glyph
        let r = side / 2 - MenuBarItemImage.ringLine / 2
        func point(_ degrees: CGFloat) -> (Int, Int) {
            // Clockwise from the top, in a flipped picture: y grows downward.
            let radians = (degrees - 90) * .pi / 180
            return (Int((side / 2 + r * cos(radians)) * scale), Int((top + side / 2 + r * sin(radians)) * scale))
        }
        let empty = try ring(nil), quarter = try ring(0.23)
        let (ax, ay) = point(45), (bx, by) = point(225)
        try check(alpha(quarter, x: ax, y: ay) > alpha(empty, x: ax, y: ay), "the level inks the ring clockwise from the top")
        try check(abs(alpha(quarter, x: bx, y: by) - alpha(empty, x: bx, y: by)) < 0.05, "and the rest stays the track")
        try check(alpha(empty, x: ax, y: ay) > 0, "an unmeasured reading keeps its track")
    }

    private static func theDotSitsOnTheGlyphCorner() throws {
        let scale = 2
        let top = (MenuBarItemImage.height - MenuBarItemImage.glyph) / 2
        let dotCenter = (Int((MenuBarItemImage.glyph - MenuBarItemImage.dot / 2 + MenuBarItemImage.dotCut) * CGFloat(scale)),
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
        let diskOnCPU = try unwrap(bitmap(MenuBarItemImage.image(state([.cpu], .normal, warning: true), appearance: dark), scale: scale), "the item renders")
        for (what, rep) in [("the logo", logo), ("a single reading", diskOnCPU),
                            ("a lone Network", try unwrap(bitmap(MenuBarItemImage.image(MenuBarItemState(style: .numbers, values: [value(.network, .normal)],
                                                                                                          warning: true), appearance: dark), scale: scale), "the item renders"))] {
            let box = try unwrap(orangeBounds(rep), "\(what) draws an orange dot")
            try check(box.width >= whole - 1 && box.height >= whole - 1, "\(what): the dot is whole, not clipped at the image's edge: \(box.width) × \(box.height) px of \(whole)")
        }
    }

    /// The first of two readings charging at its widest: the bolt ends on the slot's edge, so the 8 pt gap stays empty.
    private static func theFirstReadingStaysInItsSlot() throws {
        let scale = 2
        let pair = MenuBarItemState(style: .numbers, values: [value(.battery, .widest), value(.cpu, .normal)], warning: false)
        let rep = try unwrap(bitmap(MenuBarItemImage.image(pair, appearance: nil), scale: scale), "the item renders")
        let edge = Int(MenuBarItemImage.slot(.battery) * CGFloat(scale))
        let gap = Int(MenuBarItemImage.readingGap) * scale
        let inked = (edge + 1 ..< edge + gap - 1).filter { x in (0..<rep.pixelsHigh).contains { alpha(rep, x: x, y: $0) > 0.1 } }
        try check(inked.isEmpty, "M23: nothing is drawn in the 8 pt between two readings: ink at px \(inked)")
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

    /// Owner, 2026-12-15: with Free disk not shown, the startup disk almost full puts the orange dot on the first glyph.
    private static func theDiskDotSitsOnTheFirstGlyph() throws {
        try check(state([.cpu, .ram], .normal, warning: true).diskWarningReading == .cpu, "the first reading's glyph carries it")
        try check(state([.network, .battery], .normal, warning: true).diskWarningReading == .battery, "the first glyph: Network has none")
        try check(MenuBarItemState(style: .numbers, values: [value(.network, .normal)], warning: true).diskWarningReading == .network,
                  "a lone Network carries it after its rates")
        try check(state([.cpu, .freeDisk], .normal, warning: true).diskWarningReading == nil, "SE-54: none while Free disk is shown")
        try check(state([.cpu, .ram], .normal).diskWarningReading == nil, "none without the warning")
        try check(MenuBarItemState(style: .numbers, values: [value(.cpu, .warning), value(.ram, .normal)], warning: true).diskWarningReading == .ram,
                  "a first glyph with its own warning passes the disk's dot to the next")
        let scale = 2
        let top = (MenuBarItemImage.height - MenuBarItemImage.glyph) / 2
        let first = MenuBarItemImage.slot(.cpu) - MenuBarItemImage.glyph - MenuBarItemImage.glyphGap
            - MenuBarItemImage.width("23%", MenuBarItemImage.valueFont())
        let dark = NSAppearance(named: .darkAqua)
        let rep = try unwrap(bitmap(MenuBarItemImage.image(state([.cpu, .ram], .normal, warning: true), appearance: dark), scale: scale), "the item renders")
        // The first reading is set against the middle, so its glyph starts where its words leave room; the dot is on that glyph's corner.
        let hits = (-2...2).contains { shift in
            let x = Int((first + MenuBarItemImage.glyph - MenuBarItemImage.dot / 2 + MenuBarItemImage.dotCut) * CGFloat(scale)) + shift
            let y = Int((top - MenuBarItemImage.dotCut + MenuBarItemImage.dot / 2) * CGFloat(scale))
            guard let color = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { return false }
            return color.alphaComponent > 0.9 && color.redComponent > color.blueComponent + 0.3
        }
        try check(hits, "the dot is drawn orange on the first glyph's top-right corner")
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

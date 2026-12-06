import AppKit
import Foundation
import TinyEngine

/// The status item's picture in `Numbers` (BR2, BR4, BR5, MB1, SE-46 to SE-55; plan task
/// 15): a fixed width whatever the numbers, the triangle's rule, template or coloured, and the words VoiceOver reads. The image is
/// rendered to pixels; nothing reads the Mac.
@MainActor enum MenuBarItemImageTests {
    static func run() throws {
        try widthDoesNotFollowTheNumbers()
        try realFiguresFitTheirColumns()
        try theTriangleRule()
        try templateOnlyWhileNothingIsColoured()
        try theLabelNamesEachReading()
        try theDividerPartsTwoReadings()
        try imageCacheReusesMatchingStateAndAppearance()
        try renderedImagesAreBackedByRetinaBitmaps()
        print("PASS: 8 menu bar item image checks (width fixed across normal, warning, dash and widest values in every pair, the formatters' real memory, free space and rates fit their columns, triangle rule with Free disk, template vs coloured, VoiceOver label, a divider between two readings only with the same air on both sides at every value, image cache hit/miss rules, Retina bitmap backing)")
    }

    private enum Sample { case normal, warning, dash, widest }

    private static func value(_ reading: MenuBarReading, _ data: Sample) -> MenuBarReadingValue {
        var out: MenuBarReadingValue
        let dash = data == .dash
        switch reading {
        case .cpu:
            out = MenuBarReadingValue(reading: .cpu, label: "CPU", value: dash ? nil : data == .widest ? "100%" : data == .warning ? "97%" : "23%",
                                      severity: data == .warning || data == .widest ? .critical : .normal)
        case .ram:
            out = MenuBarReadingValue(reading: .ram, label: "RAM", value: dash ? nil : data == .widest ? "\(LookOverviewModel.gigabytes(Double(ProcessInfo.processInfo.physicalMemory))) GB" : "13.1 GB",
                                      severity: data == .warning ? .warning : .normal)
        case .network:
            out = MenuBarReadingValue(reading: .network, label: nil, value: dash ? nil : data == .widest ? "812.4 MB/s" : "2.4 MB/s",
                                      secondary: dash ? nil : data == .widest ? "96.3 MB/s" : "120 KB/s")
        case .freeDisk:
            out = MenuBarReadingValue(reading: .freeDisk, label: "FREE", value: dash ? nil : data == .widest ? "1.84 TB" : data == .warning ? "4.2 GB" : "61 GB",
                                      severity: data == .warning ? .critical : .normal)
        case .agentLimit:
            out = MenuBarReadingValue(reading: .agentLimit, label: data == .widest ? "WEEKLY" : "5-HOUR", tool: .claudeCode,
                                      value: data == .widest ? "100%" : "42%", severity: data == .warning ? .warning : .normal)
        case .battery:
            out = MenuBarReadingValue(reading: .battery, label: "BAT", value: dash ? nil : data == .widest ? "100%" : "86%",
                                      charging: data != .warning)
        case .thermal:
            out = MenuBarReadingValue(reading: .thermal, label: "THERMAL", value: data == .widest ? "Critical" : "Normal",
                                      severity: data == .widest ? .critical : .normal)
        }
        return out
    }

    /// `NSFontManager`'s number for the regular weight.
    private static let regularWeight = 5

    private static let pairs: [[MenuBarReading]] = [[.cpu, .ram], [.network, .freeDisk], [.agentLimit, .battery], [.cpu, .thermal]]

    private static func state(_ style: MenuBarStyle, _ pair: [MenuBarReading], _ data: Sample, warning: Bool = false) -> MenuBarItemState {
        MenuBarItemState(style: style, values: pair.map { value($0, data) }, warning: warning)
    }

    /// BR5 on the formatters' own output: every free space and rate the app prints fits its column, in every unit.
    private static func realFiguresFitTheirColumns() throws {
        let gigabyte: UInt64 = 1_000_000_000
        let free: [UInt64] = [0, 999, 4_200_000_000, 61 * gigabyte, 245_670_000_000, 999_990_000_000, 1_840 * gigabyte, 99_990 * gigabyte]
        let rates: [Double] = [0, 512, 999, 120_000, 2_400_000, 812_400_000, 999_900_000]
        let memory = Double(ProcessInfo.processInfo.physicalMemory)
        for used in [0, 0.013 * memory, 0.5 * memory, memory] {
            let text = "\(LookOverviewModel.gigabytes(used)) GB"
            try check(MenuBarItemImage.fits(text, .ram), "BR5: memory \(text) fits its column")
        }
        let spare = MenuBarItemImage.textWidth(.ram) - max(
            ceil(NSAttributedString(string: "\(LookOverviewModel.gigabytes(memory)) GB", attributes: [.font: MenuBarItemImage.valueFont()]).size().width),
            ceil(NSAttributedString(string: "RAM", attributes: [.font: MenuBarItemImage.labelFont(), .kern: 0.04 * MenuBarItemImage.labelFont().pointSize]).size().width))
        try check(spare <= 0, "the RAM column is as wide as this Mac's own memory, no wider: \(spare) pt spare")
        for bytes in free {
            let text = ResourceFormat.fileBytes(bytes)
            try check(MenuBarItemImage.fits(text, .freeDisk), "BR5: free space \(text) fits its column")
        }
        for rate in rates {
            for unit in NetworkSpeedUnit.allCases {
                let text = "↓ " + ResourceFormat.rate(rate, unit: unit)
                try check(MenuBarItemImage.fits(text, .network), "BR5: rate \(text) fits its column")
            }
        }
    }

    private static func widthDoesNotFollowTheNumbers() throws {
        for pair in pairs {
            let widths = [Sample.normal, .warning, .dash, .widest].map { MenuBarItemImage.image(state(.numbers, pair, $0), appearance: nil).size.width }
            try check(Set(widths).count == 1, "BR5: \(pair.map(\.title)) keeps one width across its values: \(widths)")
            try check(widths[0] == MenuBarItemImage.width(of: state(.numbers, pair, .normal)), "the image is as wide as the layout says")
            try check(MenuBarItemImage.image(state(.numbers, pair, .normal), appearance: nil).size.height == MenuBarItemImage.height, "the item is the menu bar's height")
        }
        let pairWidth = MenuBarItemImage.textWidth(.cpu) + MenuBarItemImage.readingGap + MenuBarItemImage.textWidth(.ram)
        try check(MenuBarItemImage.width(of: state(.numbers, [.cpu, .ram], .normal)) == pairWidth, "the item is its readings' words and the divider's room between them: no graph")
        let value = MenuBarItemImage.valueFont(), label = MenuBarItemImage.labelFont()
        try check(label.pointSize < value.pointSize && value.pointSize < TypeScale.size(.caption), "the value is under the caption step and its label smaller still")
        try check([value, label, MenuBarItemImage.pairFont()].allSatisfy { NSFontManager.shared.weight(of: $0) == regularWeight }, "every word in the item is regular")
        try check(MenuBarItemImage.image(state(.logo, [.cpu], .normal), appearance: nil).size.width == MenuBarGlyph.image(warning: false).size.width,
                  "Logo is today's image")
    }

    private static func theTriangleRule() throws {
        let warned = state(.numbers, [.cpu, .ram], .normal, warning: true)
        let plain = state(.numbers, [.cpu, .ram], .normal)
        try check(warned.showsTriangle && !plain.showsTriangle, "MB1: the triangle comes with the warning in Numbers")
        let triangle = MenuBarGlyph.triangleSize.width + MenuBarItemImage.gap
        try check(MenuBarItemImage.width(of: warned) == MenuBarItemImage.width(of: plain) + triangle, "and sits first, before the readings")
        let withDisk = state(.numbers, [.network, .freeDisk], .warning, warning: true)
        try check(!withDisk.showsTriangle, "SE-54: no triangle while Free disk is shown")
        try check(MenuBarItemImage.width(of: withDisk) == MenuBarItemImage.width(of: state(.numbers, [.network, .freeDisk], .normal)),
                  "and no room is kept for it")
        let logo = state(.logo, [], .normal, warning: true)
        try check(logo.usesLogo && logo.showsTriangle, "Logo keeps today's triangle beside the logo")
        try check(MenuBarItemImage.width(of: logo) == MenuBarGlyph.image(warning: true).size.width, "at today's width")
        let empty = MenuBarItemState(style: .numbers, values: [], warning: false)
        try check(empty.usesLogo && empty.style == .logo, "Numbers with nothing to show is the logo")
        try check(MenuBarItemState(style: .numbers, values: pairs[0].map { value($0, .normal) } + [value(.thermal, .normal)], warning: false).values.count == 2,
                  "two readings at most")
    }

    private static func templateOnlyWhileNothingIsColoured() throws {
        let normal = state(.numbers, [.cpu, .ram], .normal)
        try check(normal.isTemplate && MenuBarItemImage.image(normal, appearance: nil).isTemplate, "normal readings are a template image")
        try check(!state(.numbers, [.cpu, .ram], .warning).isTemplate, "a warning or critical value colours the image")
        try check(!state(.numbers, [.cpu, .ram], .normal, warning: true).isTemplate, "so does the triangle")
        try check(!MenuBarItemImage.image(state(.numbers, [.cpu, .ram], .warning), appearance: NSAppearance(named: .darkAqua)).isTemplate,
                  "and the image says so")
        try check(!state(.logo, [], .normal, warning: true).isTemplate && state(.logo, [], .normal).isTemplate, "Logo as MB1 had it")
        // Same pair, dark and light: a coloured image is drawn for its appearance.
        let dark = pixels(MenuBarItemImage.image(state(.numbers, [.cpu], .warning), appearance: NSAppearance(named: .darkAqua)))
        let light = pixels(MenuBarItemImage.image(state(.numbers, [.cpu], .warning), appearance: NSAppearance(named: .aqua)))
        try check(dark != light, "the ink follows the appearance it was made for")
    }

    private static func theLabelNamesEachReading() throws {
        try check(MenuBarItemState(style: .numbers, values: [value(.cpu, .normal), value(.ram, .normal)], warning: false)
            .accessibilityLabel == "TinySift, CPU 23 percent, RAM 13.1 gigabytes", "BR4: each reading with its name and value")
        try check(state(.numbers, [.network, .battery], .normal).accessibilityLabel
                  == "TinySift, Network, download 2.4 megabytes per second, upload 120 kilobytes per second, Battery 86 percent, charging",
                  "Network says both ways, Battery its bolt")
        try check(state(.numbers, [.agentLimit, .thermal], .normal).accessibilityLabel == "TinySift, Claude Code 5-hour limit, 42 percent left, Thermal Normal",
                  "the limit names its tool and window")
        try check(state(.numbers, [.cpu, .freeDisk], .dash).accessibilityLabel == "TinySift, CPU not measured, Free disk not measured", "a dash is said as not measured")
        try check(state(.numbers, [.cpu], .normal, warning: true).accessibilityLabel == "TinySift, CPU 23 percent, startup disk almost full",
                  "the disk warning is spoken")
        try check(state(.logo, [], .normal, warning: true).accessibilityLabel == MenuBarGlyph.label(warning: true), "Logo keeps its label")
    }

    /// A glyph's own side bearing, in pixels at 2x: how far the air on the divider's two sides may differ.
    private static let bearing = 2

    /// Owner, 2026-11-24: a vertical line stands between two readings, with the same air on both sides whatever the values are.
    private static func theDividerPartsTwoReadings() throws {
        let scale = 2
        let middle = Int(MenuBarItemImage.height) * scale / 2
        for pair in pairs {
            let at = MenuBarItemImage.textWidth(pair[0]) + MenuBarItemImage.dividerInset
            let rep = try unwrap(bitmap(MenuBarItemImage.image(state(.numbers, pair, .dash), appearance: nil), scale: scale), "the item renders")
            try check(alpha(rep, x: Int(at) * scale, y: middle) > 0, "\(pair.map(\.title)): the divider is drawn between the two columns")
            try check(alpha(rep, x: Int(at - 1) * scale, y: middle) == 0 && alpha(rep, x: Int(at + MenuBarItemImage.dividerWidth) * scale + 1, y: middle) == 0,
                      "with air on both sides of it")
        }
        try check(MenuBarItemImage.readingGap == MenuBarItemImage.dividerInset * 2 + MenuBarItemImage.dividerWidth, "the same air on each side")
        for pair in pairs {
            for sample in [Sample.normal, .warning, .dash, .widest] {
                let rep = try unwrap(bitmap(MenuBarItemImage.image(state(.numbers, pair, sample), appearance: nil), scale: scale), "the item renders")
                let from = Int(MenuBarItemImage.textWidth(pair[0]) + MenuBarItemImage.dividerInset) * scale
                let to = from + Int(MenuBarItemImage.dividerWidth) * scale
                let left = try unwrap((0..<from).reversed().first { inked(rep, column: $0) }.map { from - 1 - $0 }, "ink left of the divider")
                let right = try unwrap((to..<rep.pixelsWide).first { inked(rep, column: $0) }.map { $0 - to }, "ink right of the divider")
                let inset = Int(MenuBarItemImage.dividerInset) * scale
                try check(abs(left - right) <= bearing && abs(left - inset) <= bearing && abs(right - inset) <= bearing,
                          "\(pair.map(\.title)) \(sample): the first reading ends as far from the divider as the second starts (\(left) and \(right) px, inset \(inset))")
            }
        }
        try check(MenuBarItemImage.dividerHeight() < MenuBarItemImage.height, "the divider is shorter than the menu bar")
        let alone = state(.numbers, [.cpu], .normal)
        try check(MenuBarItemImage.width(of: alone) == MenuBarItemImage.textWidth(.cpu), "one reading is its column alone: no divider, no room for one")
        let warned = try unwrap(bitmap(MenuBarItemImage.image(state(.numbers, [.cpu], .dash, warning: true), appearance: nil), scale: scale), "the item renders")
        let afterTriangle = Int(MenuBarGlyph.triangleSize.width + MenuBarItemImage.gap / 2) * scale
        try check(alpha(warned, x: afterTriangle, y: middle) == 0, "and none between the triangle and the first reading")
    }

    private static func imageCacheReusesMatchingStateAndAppearance() throws {
        let light = NSAppearance(named: .aqua)
        let dark = NSAppearance(named: .darkAqua)
        let normal = state(.numbers, [.cpu, .ram], .normal)
        let firstNormal = MenuBarItemImage.image(normal, appearance: light)
        let secondNormal = MenuBarItemImage.image(normal, appearance: dark)
        try check(firstNormal === secondNormal, "template images reuse one cached instance across appearances")

        let warning = state(.numbers, [.cpu, .ram], .warning)
        let warningLight = MenuBarItemImage.image(warning, appearance: light)
        let warningLightAgain = MenuBarItemImage.image(warning, appearance: light)
        let warningDark = MenuBarItemImage.image(warning, appearance: dark)
        try check(warningLight === warningLightAgain, "coloured image hits cache for identical state and appearance")
        try check(warningLight !== warningDark, "coloured image misses cache when appearance changes")
        try check(warningLight !== firstNormal, "cache misses when severity or value changes")

        let logo = state(.logo, [], .normal)
        let logoWarned = state(.logo, [], .normal, warning: true)
        try check(MenuBarItemImage.image(logo, appearance: light) === MenuBarItemImage.image(logo, appearance: dark),
                  "template logo hits cache across appearances")
        try check(MenuBarItemImage.image(logoWarned, appearance: light) !== MenuBarItemImage.image(logoWarned, appearance: dark),
                  "warned logo misses cache when appearance changes")
    }

    private static func renderedImagesAreBackedByRetinaBitmaps() throws {
        let dark = NSAppearance(named: .darkAqua)
        let samples: [NSImage] = [
            MenuBarItemImage.image(state(.numbers, [.cpu, .ram], .normal), appearance: dark),
            MenuBarItemImage.image(state(.numbers, [.cpu, .ram], .warning, warning: true), appearance: dark),
            MenuBarItemImage.image(state(.logo, [], .normal), appearance: dark),
            MenuBarItemImage.image(state(.logo, [], .normal, warning: true), appearance: dark),
        ]
        for rendered in samples {
            let hasBitmap = rendered.representations.contains { $0 is NSBitmapImageRep }
            let hasCustom = rendered.representations.contains { $0 is NSCustomImageRep }
            try check(hasBitmap && !hasCustom, "menu bar image is pre-rasterized as NSBitmapImageRep, not NSCustomImageRep")
        }
        let firstTriangle = try unwrap(MenuBarGlyph.triangle(appearance: dark), "triangle renders")
        let secondTriangle = try unwrap(MenuBarGlyph.triangle(appearance: dark), "triangle caches")
        try check(firstTriangle === secondTriangle, "warning triangle caches per appearance")
        try check(firstTriangle.representations.contains { $0 is NSBitmapImageRep }, "warning triangle is pre-rasterized")
    }

    private static func alpha(_ rep: NSBitmapImageRep, x: Int, y: Int) -> CGFloat { rep.colorAt(x: x, y: y)?.alphaComponent ?? 0 }

    private static func inked(_ rep: NSBitmapImageRep, column: Int) -> Bool { (0..<rep.pixelsHigh).contains { alpha(rep, x: column, y: $0) > 0 } }

    private static func unwrap<T>(_ value: T?, _ what: String) throws -> T {
        guard let value else { throw CheckFailure(message: "expected \(what)") }
        return value
    }

    private static func pixels(_ image: NSImage) -> [UInt8] {
        guard let rep = bitmap(image, scale: 2), let data = rep.bitmapData else { return [] }
        return Array(UnsafeBufferPointer(start: data, count: rep.bytesPerRow * rep.pixelsHigh))
    }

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

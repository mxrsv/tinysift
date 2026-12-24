import AppKit
import SwiftUI
import os

/// The status item's picture in `Numbers` (spec 2026-12-14-menubar-board, M11, M12, M18 to M20, M23, M25, M27; on for release).
/// The `Logo` style is `MenuBarGlyph`'s image.
///
/// Each reading is one line: its own 14 pt icon, then its value. The icon is the one its page wears in the sidebar and in Settings ›
/// Menu Bar (CPU `cpu`, RAM `memorychip`, Free disk `internaldrive`, Battery a battery filled to its charge, Thermal a thermometer),
/// Agent limit's tool logo, and none for Network, whose two arrows sit over two stacked rates (M18). Owner, 2026-12-15 (M27): a
/// reading shows its own icon, not a ring, so the bar says which figure is which. Everything is the menu bar's ink, so the image is a
/// template while nothing warns (M12). A reading in warning colours its icon and value and puts a dot on its icon's top-right corner
/// (M19). The startup disk almost full, with Free disk not shown, adds a drive icon with the orange dot first: the only time the item
/// grows.
///
/// Spacing (M23, owner 2026-11-24): each reading's slot fits its own widest value, with tabular figures, so changing numbers never
/// change the item's width (BR5); with two, the first is set against the middle and the second starts right after it, 8 pt apart, so
/// the spare width falls on the item's outer edges and neighbours never shift.
///
/// Until 2026-12-15 a reading was a small label over its value, two readings were parted by a thin line and the disk warning was a
/// filled triangle before them; then, briefly, a ring of the reading's share stood in the icon's place.
enum MenuBarItemImage {
    static let height: CGFloat = 22
    static let glyph: CGFloat = 14
    /// Between a glyph and its value.
    static let glyphGap: CGFloat = 4
    /// Between two readings (M23).
    static let readingGap: CGFloat = 8
    /// The warning dot and the ring of the bar's own colour cut around it (M19).
    static let dot: CGFloat = 5
    static let dotCut: CGFloat = 1
    /// Network's two stacked rates (9.9 pt drawn), between the `micro` and `caption` steps: two lines in the menu bar's 22 pt.
    static let pairDesignSize: CGFloat = 11
    static let boltSize = CGSize(width: 7, height: 10)
    private static let boltGap: CGFloat = 2
    private static let pairGap: CGFloat = 4
    /// The menu bar's pixels per point on a Retina display: words set against the middle land on a pixel.
    private static let pixelsPerPoint: CGFloat = 2

    // Immutable `NSFont` instances created once to avoid repeated CoreText descriptor lookups.
    /// The value is the `label` step (12.6 pt drawn): one line in the menu bar's 22 pt beside the clock's 13 pt.
    private nonisolated(unsafe) static let cachedValueFont = NSFont.monospacedDigitSystemFont(ofSize: TypeScale.size(.label), weight: .regular)
    private nonisolated(unsafe) static let cachedPairFont = NSFont.monospacedDigitSystemFont(ofSize: TypeScale.size(fitted: pairDesignSize),
                                                                                               weight: .regular)

    static func valueFont() -> NSFont { cachedValueFont }
    static func pairFont() -> NSFont { cachedPairFont }

    /// Whether the reading draws a glyph before its value (Network's arrows are part of its words).
    static func hasGlyph(_ reading: MenuBarReading) -> Bool { reading != .network }

    // MARK: Widths (BR5)

    /// What each slot is sized for: the widest figure the reading can show, in every unit it can show it in.
    private static func widest(_ reading: MenuBarReading) -> [String] {
        switch reading {
        case .cpu, .agentLimit, .battery: ["100%"]
        case .ram: widestMemoryBytes.map { "\(LookOverviewModel.gigabytes($0)) GB" }
        case .network: ["↓ 999.9 MB/s", "↓ 999.9 GB/s", "↓ 999 Mbps", "↓ 999.9 KB/s"]
            + widestRates.flatMap { rate in NetworkSpeedUnit.allCases.map { "↓ " + ResourceFormat.rate(rate, unit: $0) } }
        case .freeDisk: ["1.84 TB", "999.9 GB"] + widestFreeBytes.map(ResourceFormat.fileBytes)
        case .thermal: ["Critical", "Serious"]
        }
    }

    /// The widest rates the formatter prints in each of its units, `bytes/s` under 1 KB/s included: the slot is measured on the
    /// formatter's own output (in the user's locale), never on figures typed here.
    private static let widestRates: [Double] = [999, 999_949, 999_949_000, 999_949_000_000]
    /// The widest memory the RAM figure prints, through its own formatter (thousands grouped in the user's locale): this Mac's own
    /// memory, which the used figure never passes. Figures are tabular, so the slot fits every value at or under it and never
    /// moves; sizing it for 1.5 TiB left two empty digits beside a 20 GB reading (owner, 2026-11-24).
    private static let widestMemoryBytes: [Double] = [Double(ProcessInfo.processInfo.physicalMemory)]
    /// The widest free space `ResourceFormat.fileBytes` prints at each unit: `999 bytes`, `999 MB`, `999.9 GB`, `100.0 TB`.
    private static let widestFreeBytes: [UInt64] = [999, 999_499_999, 999_949_999_999, 99_994_000_000_000]

    static func width(_ text: String, _ font: NSFont) -> CGFloat {
        ceil(NSAttributedString(string: text, attributes: [.font: font]).size().width)
    }

    /// Whether `text`, in the reading's value font, fits its slot after the glyph.
    static func fits(_ text: String, _ reading: MenuBarReading) -> Bool {
        (hasGlyph(reading) ? glyph + glyphGap : 0) + width(text, reading == .network ? pairFont() : valueFont()) <= slot(reading)
    }

    /// Measured slots by locale and reading: their inputs (fonts, this Mac's memory, the formatter's output in a locale) are fixed
    /// while the app runs, and the item asks on every redraw.
    private static let slotWidths = OSAllocatedUnfairLock<[String: CGFloat]>(initialState: [:])

    /// A reading's slot: its glyph, the gap and its widest value, Battery's bolt included.
    static func slot(_ reading: MenuBarReading) -> CGFloat {
        let key = Locale.autoupdatingCurrent.identifier + "|" + reading.rawValue
        if let known = slotWidths.withLock({ $0[key] }) { return known }
        let glyphRoom = hasGlyph(reading) ? glyph + glyphGap : 0
        let font = reading == .network ? pairFont() : valueFont()
        var words = widest(reading).map { width($0, font) }.max() ?? 0
        if reading == .battery { words += boltGap + boltSize.width }
        let measured = glyphRoom + words
        slotWidths.withLock { $0[key] = measured }
        return measured
    }

    /// The disk mark's room before the readings: its icon and the gap after it.
    static let diskMarkRoom: CGFloat = glyph + readingGap

    /// The image's width for a state: the disk mark if shown, then the slots and the gap between them, whatever the values are.
    static func width(of state: MenuBarItemState) -> CGFloat {
        if state.usesLogo { return MenuBarGlyph.height }
        let readings = state.values.map(\.reading)
        let slots = readings.map(slot).reduce(0, +) + CGFloat(max(0, readings.count - 1)) * readingGap
        return (state.showsDiskMark ? diskMarkRoom : 0) + slots
    }

    /// The SF Symbol a reading wears, its page's own (`AppState.Screen.icon`, `SettingsIcon.reading`); `nil` for Network (its arrows)
    /// and Agent limit (its tool's logo). Battery's fills to its charge, in quarters.
    static func symbolName(_ value: MenuBarReadingValue) -> String? {
        switch value.reading {
        case .cpu: "cpu"
        case .ram: "memorychip"
        case .freeDisk: "internaldrive"
        case .thermal: "thermometer.medium"
        case .battery:
            value.value.flatMap { Int($0.filter(\.isNumber)) }.map { "battery.\(min(max(($0 + 12) / 25, 0), 4) * 25)percent" } ?? "battery.0percent"
        case .network, .agentLimit: nil
        }
    }

    // MARK: Drawing

    private struct ImageCacheKey: Hashable {
        let state: MenuBarItemState
        /// Only relevant while the image has colour; template images tint for every appearance.
        let appearance: NSAppearance.Name?
        let locale: String
    }

    @MainActor private static var imageCache: [ImageCacheKey: NSImage] = [:]
    private static let maxCachedImages = 64

    /// The item's image for `appearance` (the status button's `effectiveAppearance`, which only matters while it is not a template).
    @MainActor static func image(_ state: MenuBarItemState, appearance: NSAppearance?) -> NSImage {
        let appearanceKey = state.isTemplate ? nil : (appearance ?? NSAppearance.currentDrawing()).name
        let key = ImageCacheKey(state: state, appearance: appearanceKey, locale: Locale.autoupdatingCurrent.identifier)
        if let cached = imageCache[key] { return cached }
        let built = render(state, appearance: appearance)
        if imageCache.count >= maxCachedImages { imageCache.removeAll(keepingCapacity: true) }
        imageCache[key] = built
        return built
    }

    /// The colours one image draws with: the ink, and the tones for the bar's appearance.
    struct Paint {
        let ink: NSColor
        let warning: NSColor
        let critical: NSColor

        init(template: Bool, appearance: NSAppearance?) {
            let dark = (appearance ?? NSAppearance.currentDrawing()).bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ink = template ? .black : MenuBarGlyph.resolved(.labelColor, under: appearance)
            warning = dark ? MenuBarGlyph.resolved(Theme.MenuBarItem.warningOnDark, under: appearance) : Theme.MenuBarItem.warningOnLight
            critical = dark ? MenuBarGlyph.resolved(Theme.MenuBarItem.criticalOnDark, under: appearance) : Theme.MenuBarItem.criticalOnLight
        }

        /// The reading's own colour: the warning or critical tone only at warning or critical, else menu bar ink.
        func tone(_ severity: Severity) -> NSColor {
            switch severity {
            case .normal: ink
            case .warning: warning
            case .critical: critical
            }
        }
    }

    @MainActor private static func render(_ state: MenuBarItemState, appearance: NSAppearance?) -> NSImage {
        guard !state.usesLogo else { return MenuBarGlyph.image(warning: state.warning, appearance: appearance) }
        let paint = Paint(template: state.isTemplate, appearance: appearance)
        let size = NSSize(width: width(of: state), height: height)
        let logos = Dictionary(state.values.compactMap { value in
            value.tool.flatMap { logoImage($0, ink: paint.ink) }.map { (value.reading, $0) }
        }, uniquingKeysWith: { first, _ in first })
        let icons = Dictionary(state.values.compactMap { value in
            (value.reading == .agentLimit ? logos[value.reading] : symbolName(value).flatMap { symbol($0, ink: paint.tone(value.severity)) })
                .map { (value.reading, $0) }
        }, uniquingKeysWith: { first, _ in first })
        let drive = state.showsDiskMark ? symbol("internaldrive", ink: paint.ink) : nil
        return MenuBarGlyph.rasterized(size: size, flipped: true, template: state.isTemplate) { context in
            var x: CGFloat = 0
            if state.showsDiskMark {
                let box = CGRect(x: 0, y: (height - glyph) / 2, width: glyph, height: glyph)
                drive?.draw(in: box, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                cornerDot(on: box.offsetBy(dx: -dotCut, dy: 0), fill: paint.warning, context: context)
                x = diskMarkRoom
            }
            for (index, value) in state.values.enumerated() {
                if index > 0 { x += readingGap }
                let trailing = index == 0 && state.values.count > 1
                draw(value, slotX: x, trailing: trailing, paint: paint, icon: icons[value.reading], in: context)
                x += slot(value.reading)
            }
        }
    }

    /// The reading in its slot at `slotX`; `trailing` sets it against the slot's trailing edge (the first of two, M23).
    private static func draw(_ value: MenuBarReadingValue, slotX: CGFloat, trailing: Bool, paint: Paint, icon: NSImage?, in context: CGContext) {
        let tone = paint.tone(value.severity)
        let edge = slotX + slot(value.reading)
        if value.reading == .network {
            let font = pairFont()
            let block = font.capHeight * 2 + pairGap
            let first = (height - block) / 2 + font.capHeight
            let lines = ["↓ " + value.displayValue, "↑ " + (value.displaySecondary ?? MenuBarReadingValue.dash)]
            let wide = lines.map { advance($0, font) }.max() ?? 0
            let x = trailing ? snapped(edge - wide) : slotX
            for (index, line) in lines.enumerated() {
                text(line, font, paint.ink, x: x, baseline: first + CGFloat(index) * (font.capHeight + pairGap))
            }
            return
        }
        let font = valueFont()
        let charging = value.reading == .battery && value.charging && value.value != nil
        let words = advance(value.displayValue, font) + (charging ? boltGap + boltSize.width : 0)
        let start = trailing ? snapped(edge - glyph - glyphGap - words) : slotX
        let box = CGRect(x: start, y: (height - glyph) / 2, width: glyph, height: glyph)
        icon?.draw(in: box, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        if value.severity != .normal { cornerDot(on: box, fill: tone, context: context) }
        let valueX = start + glyph + glyphGap
        let baseline = (height - font.capHeight) / 2 + font.capHeight
        text(value.displayValue, font, tone, x: valueX, baseline: baseline)
        if charging {
            let at = valueX + advance(value.displayValue, font) + boltGap
            bolt(at: CGPoint(x: at, y: (height - boltSize.height) / 2), fill: tone, in: context)
        }
    }

    /// The warning dot on a glyph's top-right corner (M19): a ring of the bar's own colour is cut around it first, so it reads on the
    /// glyph and on the bar alike. `box` is in a flipped context; the dot reaches `dotCut` past its top and right edges, so a box
    /// against the image's edge is moved in by that much first.
    static func cornerDot(on box: CGRect, fill: NSColor, context: CGContext) {
        let dotBox = CGRect(x: box.maxX - dot + dotCut, y: box.minY - dotCut, width: dot, height: dot)
        context.saveGState()
        defer { context.restoreGState() }
        context.setBlendMode(.clear)
        context.fillEllipse(in: dotBox.insetBy(dx: -dotCut, dy: -dotCut))
        context.setBlendMode(.normal)
        context.setFillColor(fill.cgColor)
        context.fillEllipse(in: dotBox)
    }

    /// The room a string takes when it is set against an edge.
    private static func advance(_ text: String, _ font: NSFont) -> CGFloat {
        text.isEmpty ? 0 : NSAttributedString(string: text, attributes: [.font: font]).size().width
    }

    private static func snapped(_ x: CGFloat) -> CGFloat { (x * pixelsPerPoint).rounded() / pixelsPerPoint }

    private static func text(_ string: String, _ font: NSFont, _ color: NSColor, x: CGFloat, baseline: CGFloat) {
        NSAttributedString(string: string, attributes: [.font: font, .foregroundColor: color])
            .draw(at: NSPoint(x: x, y: baseline - font.ascender))
    }

    /// Battery's charging bolt beside its percent.
    private static func bolt(at origin: CGPoint, fill: NSColor, in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: origin.x, y: origin.y)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 4.2, y: 0))
        path.addLine(to: CGPoint(x: 0, y: 5.6))
        path.addLine(to: CGPoint(x: 2.8, y: 5.6))
        path.addLine(to: CGPoint(x: 2.4, y: 10))
        path.addLine(to: CGPoint(x: 7, y: 4.2))
        path.addLine(to: CGPoint(x: 4.1, y: 4.2))
        path.closeSubpath()
        context.setFillColor(fill.cgColor)
        context.addPath(path)
        context.fillPath()
    }

    /// An SF Symbol as a glyph-sized mask in `ink`.
    private static func symbol(_ name: String, ink: NSColor) -> NSImage? {
        guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil) else { return nil }
        let rect = NSRect(origin: .zero, size: NSSize(width: glyph, height: glyph))
        return MenuBarGlyph.rasterized(size: rect.size, flipped: false) { _ in
            let fitted = symbol.size.width > 0 ? symbol.size : rect.size
            let scale = min(rect.width / fitted.width, rect.height / fitted.height)
            let drawn = NSSize(width: fitted.width * scale, height: fitted.height * scale)
            symbol.draw(in: NSRect(x: (rect.width - drawn.width) / 2, y: (rect.height - drawn.height) / 2, width: drawn.width, height: drawn.height))
            ink.set()
            rect.fill(using: .sourceIn)
        }
    }

    // MARK: Agent logo

    /// The tool's logo as a glyph-sized mask the item tints with its ink; `nil` if the vector cannot be decoded (the value alone is
    /// drawn).
    private static func logoImage(_ tool: AgentTool, ink: NSColor) -> NSImage? {
        guard let svg = decodedLogos[tool] else { return nil }
        let rect = NSRect(origin: .zero, size: NSSize(width: glyph, height: glyph))
        return MenuBarGlyph.rasterized(size: rect.size, flipped: false) { _ in
            svg.draw(in: rect)
            ink.set()
            rect.fill(using: .sourceIn)
        }
    }

    /// Decoded once per tool: the image is rebuilt on every redraw while Agent limit is shown.
    private static let decodedLogos: [AgentTool: NSImage] = AgentTool.allCases.reduce(into: [:]) { logos, tool in
        logos[tool] = NSImage(data: Data(tool.logoSVG.utf8))
    }
}

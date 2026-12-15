import AppKit
import SwiftUI
import os

/// The status item's picture in `Numbers`, in the board's language (spec 2026-12-14-menubar-board, M8, M11, M12, M18 to M20, M23;
/// on for release, owner 2026-12-15). The `Logo` style is `MenuBarGlyph`'s image.
///
/// Each reading is one line, the board's 14 pt ring or a 14 pt glyph (M8, M11), then its value. CPU, RAM, Free disk and Battery draw a ring of their own value's share
/// (inferred: a ring and its number never disagree); Agent limit draws its tool's logo, Thermal a thermometer, Network its two arrows
/// over two stacked rates (M18). Everything is the menu bar's ink, so the image stays a template while nothing warns (M12). A reading
/// in warning colours its ring and value and puts a dot on its glyph's top-right corner (M19), so the item never grows. The startup
/// disk almost full, with Free disk not shown, puts the same orange dot on the first glyph (owner, 2026-12-15).
///
/// Spacing (M23, owner 2026-11-24): each reading's slot fits its own widest value, with tabular figures, so changing numbers never
/// change the item's width (BR5); with two, the first is set against the middle and the second starts right after it, 8 pt apart, so
/// the spare width falls on the item's outer edges and neighbours never shift.
///
/// Until 2026-12-15 a reading was a small label over its value, two readings were parted by a thin line and the disk warning was a
/// filled triangle before them; the owner replaced all three with this item.
enum MenuBarItemImage {
    static let height: CGFloat = 22
    static let glyph: CGFloat = 14
    static let ringLine: CGFloat = 2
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
    /// The widest free space `ResourceFormat.fileBytes` prints at each unit, two decimals (`999.99 GB`).
    private static let widestFreeBytes: [UInt64] = [999_994_000, 999_994_000_000, 99_994_000_000_000]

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

    /// Room after a lone Network for the disk warning's dot, which has no glyph to sit on; kept whatever the disk says, so the item
    /// never grows with a warning.
    static let loneNetworkDotRoom: CGFloat = dot + dotCut

    /// The image's width for a state: the slots and the gap between them, whatever the values are.
    static func width(of state: MenuBarItemState) -> CGFloat {
        if state.usesLogo { return MenuBarGlyph.height }
        let readings = state.values.map(\.reading)
        let slots = readings.map(slot).reduce(0, +) + CGFloat(max(0, readings.count - 1)) * readingGap
        return readings == [.network] ? slots + loneNetworkDotRoom : slots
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
        let thermometer = state.values.contains { $0.reading == .thermal } ? symbol("thermometer.medium", ink: paint.ink) : nil
        let diskDot = state.diskWarningReading
        return MenuBarGlyph.rasterized(size: size, flipped: true, template: state.isTemplate) { context in
            var x: CGFloat = 0
            for (index, value) in state.values.enumerated() {
                if index > 0 { x += readingGap }
                let trailing = index == 0 && state.values.count > 1
                draw(value, slotX: x, trailing: trailing, paint: paint, logo: logos[value.reading],
                     thermometer: value.reading == .thermal ? thermometer : nil, diskDot: diskDot == value.reading, in: context)
                x += slot(value.reading)
            }
        }
    }

    /// The reading in its slot at `slotX`; `trailing` sets it against the slot's trailing edge (the first of two, M23). `diskDot`
    /// puts the disk warning's dot on its glyph when the reading has no warning of its own.
    private static func draw(_ value: MenuBarReadingValue, slotX: CGFloat, trailing: Bool, paint: Paint, logo: NSImage?, thermometer: NSImage?,
                             diskDot: Bool, in context: CGContext) {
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
            // A lone Network has no glyph: the disk's dot sits in the room kept after its slot.
            if diskDot {
                let box = CGRect(x: edge + loneNetworkDotRoom - dotCut - glyph, y: (height - glyph) / 2, width: glyph, height: glyph)
                cornerDot(on: box, fill: paint.warning, context: context)
            }
            return
        }
        let font = valueFont()
        let charging = value.reading == .battery && value.charging && value.value != nil
        let words = advance(value.displayValue, font) + (charging ? boltGap + boltSize.width : 0)
        let start = trailing ? snapped(edge - glyph - glyphGap - words) : slotX
        let box = CGRect(x: start, y: (height - glyph) / 2, width: glyph, height: glyph)
        switch value.reading {
        case .agentLimit:
            logo?.draw(in: box, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        case .thermal:
            thermometer?.draw(in: box, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        default:
            ring(in: box, level: value.value == nil ? nil : value.level, ink: paint.ink, tone: tone, context: context)
        }
        if value.severity != .normal {
            cornerDot(on: box, fill: tone, context: context)
        } else if diskDot {
            cornerDot(on: box, fill: paint.warning, context: context)
        }
        let valueX = start + glyph + glyphGap
        let baseline = (height - font.capHeight) / 2 + font.capHeight
        text(value.displayValue, font, tone, x: valueX, baseline: baseline)
        if charging {
            let at = valueX + advance(value.displayValue, font) + boltGap
            bolt(at: CGPoint(x: at, y: (height - boltSize.height) / 2), fill: tone, in: context)
        }
    }

    /// The board's ring (master D18) at menu bar size: the level from the top, clockwise, round caps, over the ink's track.
    private static func ring(in box: CGRect, level: Double?, ink: NSColor, tone: NSColor, context: CGContext) {
        let circle = box.insetBy(dx: ringLine / 2, dy: ringLine / 2)
        context.saveGState()
        defer { context.restoreGState() }
        context.setLineWidth(ringLine)
        context.setStrokeColor(ink.withAlphaComponent(Theme.MenuBarItem.trackAlpha).cgColor)
        context.strokeEllipse(in: circle)
        guard let level, level > 0 else { return }
        let center = CGPoint(x: circle.midX, y: circle.midY), radius = circle.width / 2
        let path = CGMutablePath()
        // Flipped context: the top is -90°, and clockwise on screen is an increasing angle.
        path.addArc(center: center, radius: radius, startAngle: -.pi / 2, endAngle: -.pi / 2 + 2 * .pi * CGFloat(min(level, 1)), clockwise: false)
        context.setLineCap(.round)
        context.setStrokeColor(tone.cgColor)
        context.addPath(path)
        context.strokePath()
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

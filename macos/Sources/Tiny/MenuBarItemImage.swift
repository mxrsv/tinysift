import AppKit
import SwiftUI
import os

/// The status item's picture in `Numbers` (BR2, BR4, BR5, SE-46, SE-47, SE-54, SE-55;
/// reference mock `menu-bar-readings/mock.html`): the triangle while the disk is almost full, then up to two readings, each a small
/// label over its value. The `Logo` style is `MenuBarGlyph`'s image. The item draws numbers only: the small graph the mock put beside a
/// reading (`Numbers & Graphs`) was removed on 2026-11-23, the owner's call.
///
/// Monochrome (SE-47): menu bar ink throughout; a value takes the system orange or red only at warning or critical. Each reading's
/// column is as wide as its widest value, with tabular figures, so changing numbers never change the item's width (BR5).
///
/// Sizes and weight (owner, 2026-11-23: smaller text, regular weight, then one point back up on the running item). A value and
/// Network's two rates are `valueDesignSize` (9.9 pt drawn) and the label `labelDesignSize` (8.1 pt drawn), so the figure leads. Both
/// go through the fitted door: they are the sizes two lines take in the menu bar's 22 pt, and each falls between two steps of the
/// type scale. Everything is regular; the label is quieter by its opacity. Until then the label was `micro` bold and the value `body`
/// semibold (11.7 pt).
///
/// Divider (owner, 2026-11-24): two readings are parted by a thin vertical line in the menu bar's ink, as tall as a reading's two
/// lines. The first reading is set against its column's trailing edge and the second starts at its leading edge, so the air on the
/// two sides of the line is the same whatever the values are; a column's spare width (it is sized for its widest value) falls on the
/// item's outer edge. The triangle and a single reading get no divider, and a single reading starts at its leading edge.
enum MenuBarItemImage {
    static let height: CGFloat = 22
    /// Between the triangle and the first reading.
    static let gap: CGFloat = 8
    static let dividerWidth: CGFloat = 1
    /// On each side of the divider, to the column beside it.
    static let dividerInset: CGFloat = 6
    static let dividerOpacity: CGFloat = 0.3
    /// Between two readings: the divider and the air on both sides of it.
    static let readingGap: CGFloat = dividerInset * 2 + dividerWidth
    static let boltSize = CGSize(width: 7, height: 10)
    static let labelOpacity: CGFloat = 0.65
    private static let logoSide: CGFloat = 8
    private static let logoGap: CGFloat = 2
    /// The menu bar's pixels per point on a Retina display: words set against the divider land on a pixel.
    private static let pixelsPerPoint: CGFloat = 2
    private static let labelTracking: CGFloat = 0.04
    /// The value's design size (9.9 pt drawn), between the `micro` and `caption` steps.
    static let valueDesignSize: CGFloat = 11
    /// The label's design size (8.1 pt drawn), under the type scale's smallest step.
    static let labelDesignSize: CGFloat = 9
    private static let valueGap: CGFloat = 3
    private static let boltGap: CGFloat = 2
    private static let pairGap: CGFloat = 4

    // Immutable `NSFont` instances created once to avoid repeated CoreText descriptor lookups.
    private nonisolated(unsafe) static let cachedLabelFont = NSFont.systemFont(ofSize: TypeScale.size(fitted: labelDesignSize), weight: .regular)
    private nonisolated(unsafe) static let cachedValueFont = NSFont.monospacedDigitSystemFont(ofSize: TypeScale.size(fitted: valueDesignSize), weight: .regular)

    static func labelFont() -> NSFont { cachedLabelFont }
    static func valueFont() -> NSFont { cachedValueFont }
    static func pairFont() -> NSFont { cachedValueFont }

    // MARK: Widths (BR5)

    /// What each column is sized for: the widest figure the reading can show, in every unit it can show it in.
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

    /// The widest rates the formatter prints in each of its units, `bytes/s` under 1 KB/s included: the column is measured on the
    /// formatter's own output (in the user's locale), never on figures typed here.
    private static let widestRates: [Double] = [999, 999_949, 999_949_000, 999_949_000_000]
    /// The widest memory the RAM figure prints, through its own formatter (thousands grouped in the user's locale): this Mac's own
    /// memory, which the used figure never passes. Figures are tabular, so the column fits every value at or under it and never
    /// moves; sizing it for 1.5 TiB left two empty digits beside a 20 GB reading (owner, 2026-11-24).
    private static let widestMemoryBytes: [Double] = [Double(ProcessInfo.processInfo.physicalMemory)]
    /// The widest free space `ResourceFormat.fileBytes` prints at each unit, two decimals (`999.99 GB`).
    private static let widestFreeBytes: [UInt64] = [999_994_000, 999_994_000_000, 99_994_000_000_000]

    /// Whether `text`, drawn in `reading`'s value font, fits its column's words.
    static func fits(_ text: String, _ reading: MenuBarReading) -> Bool {
        width(text, reading == .network ? pairFont() : valueFont()) <= textWidth(reading)
    }

    /// The widest agent limit window the label can name: the windows the tools report (`5-HOUR`, `WEEKLY`) and any other as minutes,
    /// four digits at most (10080 minutes is always named `WEEKLY`).
    private static let windowWords = ["5-HOUR", "WEEKLY", "9999 MIN"]

    private static func width(_ text: String, _ font: NSFont, tracking: CGFloat = 0) -> CGFloat {
        ceil(NSAttributedString(string: text, attributes: attributes(font, kern: tracking * font.pointSize)).size().width)
    }

    private static func attributes(_ font: NSFont, color: NSColor? = nil, kern: CGFloat = 0) -> [NSAttributedString.Key: Any] {
        var out: [NSAttributedString.Key: Any] = [.font: font, .kern: kern]
        if let color { out[.foregroundColor] = color }
        return out
    }

    /// Measured columns by locale and reading: their inputs (fonts, this Mac's memory, the formatter's output in a locale) are fixed
    /// while the app runs, and the item asks on every redraw.
    private static let columnWidths = OSAllocatedUnfairLock<[String: CGFloat]>(initialState: [:])

    /// The width of a reading's column: its value, its label, the bolt after Battery's percent.
    static func textWidth(_ reading: MenuBarReading) -> CGFloat {
        let key = Locale.autoupdatingCurrent.identifier + "|" + reading.rawValue
        if let known = columnWidths.withLock({ $0[key] }) { return known }
        let measured = measuredWidth(reading)
        columnWidths.withLock { $0[key] = measured }
        return measured
    }

    private static func measuredWidth(_ reading: MenuBarReading) -> CGFloat {
        let font = reading == .network ? pairFont() : valueFont()
        var value = widest(reading).map { width($0, font) }.max() ?? 0
        if reading == .battery { value += boltGap + boltSize.width }
        let label: CGFloat = switch reading {
        case .network: 0
        case .agentLimit: logoSide + logoGap + (windowWords.map { width($0, labelFont(), tracking: labelTracking) }.max() ?? 0)
        default: width(reading.label ?? "", labelFont(), tracking: labelTracking)
        }
        return max(value, label)
    }

    /// The image's width for a state: the triangle, then the columns, whatever the values are.
    static func width(of state: MenuBarItemState) -> CGFloat {
        if state.usesLogo { return MenuBarGlyph.width(warning: state.warning) }
        var total: CGFloat = state.showsTriangle ? MenuBarGlyph.triangleSize.width : 0
        for (index, value) in state.values.enumerated() {
            if index > 0 { total += readingGap } else if state.showsTriangle { total += gap }
            total += textWidth(value.reading)
        }
        return total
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

    @MainActor private static func render(_ state: MenuBarItemState, appearance: NSAppearance?) -> NSImage {
        guard !state.usesLogo else { return MenuBarGlyph.image(warning: state.warning, appearance: appearance) }
        let template = state.isTemplate
        let ink = template ? NSColor.black : MenuBarGlyph.resolved(.labelColor, under: appearance)
        let warn = MenuBarGlyph.resolved(.systemOrange, under: appearance)
        let critical = MenuBarGlyph.resolved(.systemRed, under: appearance)
        let triangle = state.showsTriangle ? MenuBarGlyph.triangle(appearance: appearance) : nil
        let logos = Dictionary(state.values.compactMap { value in
            value.tool.flatMap { logoImage($0, ink: ink) }.map { (value.reading, $0) }
        }, uniquingKeysWith: { first, _ in first })
        let paint = Paint(ink: ink, warning: warn, critical: critical)
        let size = NSSize(width: width(of: state), height: height)
        return MenuBarGlyph.rasterized(size: size, flipped: true, template: template) { context in
            var x: CGFloat = 0
            if let triangle {
                let triangleSize = MenuBarGlyph.triangleSize
                triangle.draw(in: NSRect(x: 0, y: (height - triangleSize.height) / 2, width: triangleSize.width, height: triangleSize.height),
                              from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                x = triangleSize.width + gap
            }
            for (index, value) in state.values.enumerated() {
                if index > 0 {
                    divider(at: x + dividerInset, ink: paint.ink, in: context)
                    x += readingGap
                }
                draw(value, at: x, trailing: index == 0 && state.values.count > 1, paint: paint, logo: logos[value.reading], in: context)
                x += textWidth(value.reading)
            }
        }
    }

    /// The colours one image draws with, resolved for its appearance.
    private struct Paint {
        let ink: NSColor
        let warning: NSColor
        let critical: NSColor

        /// The reading's own colour: the system orange or red only at warning or critical, else menu bar ink.
        func tone(_ severity: Severity) -> NSColor {
            switch severity {
            case .normal: ink
            case .warning: warning
            case .critical: critical
            }
        }
    }

    /// Draws a reading in its column at `x`. `trailing` sets its words against the column's trailing edge, the side the divider is on.
    private static func draw(_ value: MenuBarReadingValue, at x: CGFloat, trailing: Bool, paint: Paint, logo: NSImage?, in context: CGContext) {
        let tone = paint.tone(value.severity)
        let label = labelFont(), valueFont = valueFont()
        let edge = x + textWidth(value.reading)
        // Where words `wide` start: at the column's leading edge, or ending on its trailing edge.
        func start(_ wide: CGFloat) -> CGFloat { trailing ? snapped(edge - wide) : x }
        if value.reading == .network {
            let font = pairFont()
            let block = font.capHeight * 2 + pairGap
            let first = (height - block) / 2 + font.capHeight
            let lines = [("↓ ", value.displayValue), ("↑ ", value.displaySecondary ?? MenuBarReadingValue.dash)]
            // Trailing: the two arrows share one x and each rate ends on the edge, so the units line up beside the divider.
            let arrowX = start(lines.map { advance($0.0 + $0.1, font) }.max() ?? 0)
            for (index, line) in lines.enumerated() {
                let baseline = first + CGFloat(index) * (font.capHeight + pairGap)
                if trailing {
                    text(line.0, font, paint.ink, x: arrowX, baseline: baseline)
                    text(line.1, font, paint.ink, x: start(advance(line.1, font)), baseline: baseline)
                } else {
                    text(line.0 + line.1, font, paint.ink, x: x, baseline: baseline)
                }
            }
        } else {
            let block = label.capHeight + valueGap + valueFont.capHeight
            let labelBase = (height - block) / 2 + label.capHeight
            let valueBase = labelBase + valueGap + valueFont.capHeight
            let words = value.label ?? ""
            let logoWide = logo == nil ? 0 : logoSide + logoGap
            let labelX = start(logoWide + advance(words, label, tracking: labelTracking))
            if let logo {
                logo.draw(in: NSRect(x: labelX, y: labelBase - (label.capHeight + logoSide) / 2, width: logoSide, height: logoSide),
                          from: .zero, operation: .sourceOver, fraction: labelOpacity, respectFlipped: true, hints: nil)
            }
            text(words, label, paint.ink.withAlphaComponent(labelOpacity), x: labelX + logoWide, baseline: labelBase, kern: labelTracking)
            let charging = value.reading == .battery && value.charging && value.value != nil
            let valueX = start(advance(value.displayValue, valueFont) + (charging ? boltGap + boltSize.width : 0))
            text(value.displayValue, valueFont, tone, x: valueX, baseline: valueBase)
            if charging {
                let at = trailing ? edge - boltSize.width : x + width(value.displayValue, valueFont) + boltGap
                bolt(at: CGPoint(x: at, y: (height - boltSize.height) / 2), fill: tone, in: context)
            }
        }
    }

    /// The room a string takes when it is set against an edge: its advance, without the tracking after its last letter.
    private static func advance(_ text: String, _ font: NSFont, tracking: CGFloat = 0) -> CGFloat {
        guard !text.isEmpty else { return 0 }
        let kern = tracking * font.pointSize
        return NSAttributedString(string: text, attributes: attributes(font, kern: kern)).size().width - kern
    }

    private static func snapped(_ x: CGFloat) -> CGFloat { (x * pixelsPerPoint).rounded() / pixelsPerPoint }

    private static func text(_ string: String, _ font: NSFont, _ color: NSColor, x: CGFloat, baseline: CGFloat, kern: CGFloat = 0) {
        NSAttributedString(string: string, attributes: attributes(font, color: color, kern: kern * font.pointSize))
            .draw(at: NSPoint(x: x, y: baseline - font.ascender))
    }

    /// The height of a reading's two lines, the label's capitals over the value's: what the divider stands beside.
    static func dividerHeight() -> CGFloat { ceil(labelFont().capHeight + valueGap + valueFont().capHeight) }

    /// The line between two readings, centred on the menu bar's height.
    private static func divider(at x: CGFloat, ink: NSColor, in context: CGContext) {
        let tall = dividerHeight()
        context.setFillColor(ink.withAlphaComponent(dividerOpacity).cgColor)
        context.fill(CGRect(x: x, y: ((height - tall) / 2).rounded(), width: dividerWidth, height: tall))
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

    // MARK: Agent logo

    /// The tool's logo as a small mask the item tints with its ink; `nil` if the vector cannot be decoded (the label alone is drawn).
    private static func logoImage(_ tool: AgentTool, ink: NSColor) -> NSImage? {
        guard let svg = decodedLogo(tool) else { return nil }
        let size = NSSize(width: logoSide, height: logoSide)
        let rect = NSRect(origin: .zero, size: size)
        return MenuBarGlyph.rasterized(size: size, flipped: false) { _ in
            svg.draw(in: rect)
            ink.set()
            rect.fill(using: .sourceIn)
        }
    }

    /// Decoded once per tool: the image is rebuilt on every redraw while Agent limit is shown.
    private static let decodedLogos: [AgentTool: NSImage] = AgentTool.allCases.reduce(into: [:]) { logos, tool in
        logos[tool] = NSImage(data: Data(tool.logoSVG.utf8))
    }

    private static func decodedLogo(_ tool: AgentTool) -> NSImage? { decodedLogos[tool] }
}

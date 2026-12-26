import AppKit
import SwiftUI

/// The status item's picture in `Numbers` (spec 2026-12-14-menubar-board, M11, M12, M18 to M20, M23, M25, M27; on for release).
/// The `Logo` style is `MenuBarGlyph`'s image.
///
/// Each reading is one line: its own 14 pt icon, then its value. The icon is the one its page wears in the sidebar and in Settings ›
/// Menu Bar (CPU `cpu`, RAM `memorychip`, Free disk `internaldrive`, Battery a battery filled to its charge, Thermal a thermometer),
/// Agent limit's tool logo, and none for Network, whose two arrows sit over two stacked rates (M18). Owner, 2026-12-15 (M27): a
/// reading shows its own icon, not a ring, so the bar says which figure is which. Everything is the menu bar's ink, so the image is a
/// template while nothing warns (M12). A reading in warning colours its icon and value and puts a dot on its icon's top-right corner
/// (M19). The startup disk almost full, with Free disk not shown, adds a drive icon with the orange dot first: the only warning
/// that widens the item.
///
/// Spacing (M31, owner 2026-12-26): 12 pt from the item's edge to the first icon's ink and from the last value's ink to the other edge,
/// whatever the values are, and 8 pt between two readings. The item is as wide as what it shows, so it changes width as a value gains
/// or loses a digit; figures are tabular, so a changing digit alone moves nothing.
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
    /// From the edge of the item, as macOS highlights it, to the first and the last ink (M31).
    static let edge: CGFloat = 12
    /// The room macOS itself keeps on each side of a status item's image, worked out from one 2x screenshot (2026-12-26, a 149 pt
    /// highlight around an image of about 129 pt). AppKit names no constant for it, so another macOS version may differ.
    static let systemPadding: CGFloat = 10
    /// What the image adds to it on each side.
    static let inset: CGFloat = edge - systemPadding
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

    // MARK: Widths

    /// What the reading draws, in points: its glyph, the gap, its value and Battery's bolt, or the wider of Network's two rates.
    static func contentWidth(_ value: MenuBarReadingValue) -> CGFloat {
        if value.reading == .network { return networkLines(value).map { advance($0, pairFont()) }.max() ?? 0 }
        return glyph + glyphGap + advance(value.displayValue, valueFont()) + (showsBolt(value) ? boltGap + boltSize.width : 0)
    }

    private static func networkLines(_ value: MenuBarReadingValue) -> [String] {
        ["↓ " + value.displayValue, "↑ " + (value.displaySecondary ?? MenuBarReadingValue.dash)]
    }

    private static func showsBolt(_ value: MenuBarReadingValue) -> Bool {
        value.reading == .battery && value.charging && value.value != nil
    }

    /// The disk mark's room before the readings: its icon and the gap after it.
    static let diskMarkRoom: CGFloat = glyph + readingGap

    /// The drawing's width before its ink is measured: the disk mark if shown, then each reading and the gap between them.
    private static func drawnWidth(_ state: MenuBarItemState) -> CGFloat {
        (state.showsDiskMark ? diskMarkRoom : 0) + state.values.map(contentWidth).reduce(0, +) + CGFloat(max(0, state.values.count - 1)) * readingGap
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
        let minWidth: CGFloat
    }

    @MainActor private static var imageCache: [ImageCacheKey: NSImage] = [:]
    private static let maxCachedImages = 64

    /// The item's image for `appearance` (the status button's `effectiveAppearance`, which only matters while it is not a template).
    /// `minWidth` keeps it from narrowing while a popover hangs from the item; the spare room is split between both ends.
    @MainActor static func image(_ state: MenuBarItemState, appearance: NSAppearance?, minWidth: CGFloat = 0) -> NSImage {
        let appearanceKey = state.isTemplate ? nil : (appearance ?? NSAppearance.currentDrawing()).name
        let key = ImageCacheKey(state: state, appearance: appearanceKey, locale: Locale.autoupdatingCurrent.identifier, minWidth: minWidth)
        if let cached = imageCache[key] { return cached }
        let built = render(state, appearance: appearance, minWidth: minWidth).image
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

    /// The item's image, and where its first glyph's box starts in it. The drawing is made once to find its ink, then again with the ink
    /// `inset` from both edges: an SF Symbol's own margin and a figure's side bearing differ, so counting boxes leaves uneven edges.
    @MainActor static func render(_ state: MenuBarItemState, appearance: NSAppearance?, minWidth: CGFloat = 0) -> (image: NSImage, origin: CGFloat) {
        guard !state.usesLogo else { return (MenuBarGlyph.image(warning: state.warning, appearance: appearance), 0) }
        let paint = Paint(template: state.isTemplate, appearance: appearance)
        let logos = Dictionary(state.values.compactMap { value in
            value.tool.flatMap { logoImage($0, ink: paint.ink) }.map { (value.reading, $0) }
        }, uniquingKeysWith: { first, _ in first })
        let icons = Dictionary(state.values.compactMap { value in
            (value.reading == .agentLimit ? logos[value.reading] : symbolName(value).flatMap { symbol($0, ink: paint.tone(value.severity)) })
                .map { (value.reading, $0) }
        }, uniquingKeysWith: { first, _ in first })
        let drive = state.showsDiskMark ? symbol("internaldrive", ink: paint.ink) : nil
        func draw(at origin: CGFloat, in context: CGContext) {
            var x = origin
            if state.showsDiskMark {
                let box = CGRect(x: x, y: (height - glyph) / 2, width: glyph, height: glyph)
                drive?.draw(in: box, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
                cornerDot(on: box.offsetBy(dx: -dotCut, dy: 0), fill: paint.warning, context: context)
                x += diskMarkRoom
            }
            for value in state.values {
                Self.draw(value, x: snapped(x), paint: paint, icon: icons[value.reading], in: context)
                x += contentWidth(value) + readingGap
            }
        }
        let probe = MenuBarGlyph.rasterized(size: NSSize(width: ceil(drawnWidth(state)) + 2 * inset, height: height), flipped: true) { draw(at: inset, in: $0) }
        let ink = inkSpan(probe) ?? inset...(inset + drawnWidth(state))
        // A whole point, so the menu bar never sets the image between two pixels; at most half a point stays after the last ink.
        let fitted = ceil(ink.upperBound - ink.lowerBound + 2 * inset)
        let size = NSSize(width: max(fitted, minWidth), height: height)
        let origin = 2 * inset - ink.lowerBound + snapped((size.width - fitted) / 2)
        return (MenuBarGlyph.rasterized(size: size, flipped: true, template: state.isTemplate) { draw(at: origin, in: $0) }, origin)
    }

    /// The first and last inked column of a rasterized image, in points; `nil` when nothing is drawn.
    private static func inkSpan(_ image: NSImage) -> ClosedRange<CGFloat>? {
        guard let rep = image.representations.first as? NSBitmapImageRep, let data = rep.bitmapData else { return nil }
        let alpha = rep.samplesPerPixel - 1
        let inked = (0..<rep.pixelsWide).filter { x in
            (0..<rep.pixelsHigh).contains { y in data[y * rep.bytesPerRow + x * rep.samplesPerPixel + alpha] > inkAlpha }
        }
        guard let first = inked.first, let last = inked.last else { return nil }
        return CGFloat(first) / MenuBarGlyph.rasterScale...CGFloat(last + 1) / MenuBarGlyph.rasterScale
    }

    /// Fainter than this (a tenth) is an edge's smoothing, not ink the eye sets the spacing by.
    private static let inkAlpha: UInt8 = 25

    /// The reading, its glyph's leading edge at `start`.
    private static func draw(_ value: MenuBarReadingValue, x start: CGFloat, paint: Paint, icon: NSImage?, in context: CGContext) {
        let tone = paint.tone(value.severity)
        if value.reading == .network {
            let font = pairFont()
            let block = font.capHeight * 2 + pairGap
            let first = (height - block) / 2 + font.capHeight
            for (index, line) in networkLines(value).enumerated() {
                text(line, font, paint.ink, x: start, baseline: first + CGFloat(index) * (font.capHeight + pairGap))
            }
            return
        }
        let font = valueFont()
        let box = CGRect(x: start, y: (height - glyph) / 2, width: glyph, height: glyph)
        icon?.draw(in: box, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
        if value.severity != .normal { cornerDot(on: box, fill: tone, context: context) }
        let valueX = start + glyph + glyphGap
        let baseline = (height - font.capHeight) / 2 + font.capHeight
        text(value.displayValue, font, tone, x: valueX, baseline: baseline)
        if showsBolt(value) {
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

    /// The width a string is drawn at.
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

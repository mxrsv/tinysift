import CoreGraphics

/// The widget board's geometry (spec 2026-12-13-widget-board, D9, D10; DESIGN.md "Board › Geometry"). A tile is always 100 pt tall
/// and one of four widths; the widths include the 10 pt gaps they span, so tiles of any class line up in a strip. The 10 pt strip
/// padding and gap are the board's exception to Visual axes rule 3: the approved widths depend on them. A logic type: no view.
enum BoardLayout {
    /// Every tile's height: more content makes a tile wider, never taller (D9).
    static let tileHeight: CGFloat = 100
    /// The narrowest tile, and the step a wider class adds with its gap.
    static let unit: CGFloat = 100
    /// Between two tiles of a strip, and around them inside the strip.
    static let gap: CGFloat = 10
    static let stripPadding: CGFloat = 10
    /// Between two strips of a row, and between rows.
    static let stripGap: CGFloat = 20
    /// A strip's label above its own left edge, and the room it takes.
    static let labelGap: CGFloat = 8
    /// The top bar: the wordmark, `Board · Agents` and the `…` button (D2).
    static let topBar: CGFloat = 52
    /// The top bar's leading room for the window's close, minimise and zoom buttons.
    static let windowButtons: CGFloat = 84
    /// A tile's inset: the board's 10 pt unit at the top and bottom, 8 pt at the sides (84 pt of room in a 1x tile).
    static let tileInset: CGFloat = 10
    static let tileSideInset: CGFloat = 8
    /// The context row's glyph box: an SF Symbol, a ring or an app icon, one size for all (D12).
    static let glyph: CGFloat = 14
    /// The context row: the glyph, then the label this far after it.
    static let glyphGap: CGFloat = 6
    /// The ring glyph's stroke (D18).
    static let ringLine: CGFloat = 2
    /// The startup disk's dot grid (4x): one dot per hundredth of the disk.
    static let dotColumns = 20
    static let dotRows = 5
    static let dot: CGFloat = 6
    static let dotGap: CGFloat = 4

    /// A tile's width class (D9).
    enum Width: Int, CaseIterable, Sendable {
        case one = 1, two, three, four

        /// 100, 210, 320, 430: `n` units and the `n − 1` gaps between them.
        var points: CGFloat { CGFloat(rawValue) * BoardLayout.unit + CGFloat(rawValue - 1) * BoardLayout.gap }
    }

    /// A strip hugs its tiles (D10): their widths, the gaps between them and its padding on both sides.
    static func stripWidth(_ tiles: [Width]) -> CGFloat {
        guard !tiles.isEmpty else { return 2 * stripPadding }
        return tiles.reduce(0) { $0 + $1.points } + CGFloat(tiles.count - 1) * gap + 2 * stripPadding
    }

    /// A strip's height: one tile and its padding.
    static var stripHeight: CGFloat { tileHeight + 2 * stripPadding }

    /// How many of `total` dots are used, rounded to the nearest dot; a disk with any space used shows at least one.
    static func usedDots(used: UInt64, total: UInt64, dots: Int = dotColumns * dotRows) -> Int {
        guard total > 0 else { return 0 }
        let share = Double(min(used, total)) / Double(total)
        let count = Int((share * Double(dots)).rounded())
        return used > 0 ? max(1, count) : count
    }
}

extension BoardLayout {
    /// A strip's label is tracked 0.04 em (Stitch), upper case.
    static let labelTracking: CGFloat = 0.04
}

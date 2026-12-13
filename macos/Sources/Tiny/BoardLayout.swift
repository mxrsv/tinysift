import AppKit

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
    /// A thin bar (Smart Clean's groups, a scan's progress, a limit), and the gap between Smart Clean's parts (Q21, inferred).
    static let bar: CGFloat = 6
    static let segmentGap: CGFloat = 2
    /// The green dot before a cleanable caption (D8), and the room between a caption's mark (the dot, `Scan failed`'s triangle) and its
    /// words.
    static let cleanableDot: CGFloat = 6
    static let cleanableDotGap: CGFloat = 4
    /// Smart Clean's round System Blue button.
    static let arrow: CGFloat = 40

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

    /// Room on each side of the widest row in the default window (D49: the Stitch frame's 200 pt a side was empty space), and the
    /// least room a row keeps before it wraps (D42).
    static let sideMargin: CGFloat = 40

    /// A row's width: its strips side by side, `stripGap` apart.
    static func rowWidth(_ strips: [CGFloat]) -> CGFloat {
        guard !strips.isEmpty else { return 0 }
        return strips.reduce(0, +) + CGFloat(strips.count - 1) * stripGap
    }

    /// D42: a row's strips in lines for a window `width` wide. Strips stay on one line while it fits the window less the side margins;
    /// the next strip that does not fit starts a new line (APPS drops below TOOLS). A strip never splits and a tile never shrinks, so a
    /// strip wider than the room still takes a line of its own. Each line lists its strips by index.
    static func lines(_ strips: [CGFloat], width: CGFloat) -> [[Int]] {
        let room = width - 2 * sideMargin
        var lines: [[Int]] = []
        var used: CGFloat = 0
        for (index, strip) in strips.enumerated() {
            if let last = lines.indices.last, used + stripGap + strip <= room {
                lines[last].append(index)
                used += stripGap + strip
            } else {
                lines.append([index])
                used = strip
            }
        }
        return lines
    }

    /// A strip label's line: the `caption` step at the value weight, as `BoardStrip` draws it.
    static var labelHeight: CGFloat {
        let font = NSFont.systemFont(ofSize: TypeScale.size(.caption), weight: .medium)
        return (NSLayoutManager().defaultLineHeight(for: font)).rounded(.up)
    }

    /// One row: a strip's label, the gap under it and the strip.
    static var rowHeight: CGFloat { labelHeight + labelGap + stripHeight }

    /// The board's rows at their widest (D49): SYSTEM; CLEAN with Smart Clean, four children and More; TOOLS (Docker while its page is
    /// on) beside APPS. AGENTS is left out: it never grows wider than these (`sessionRoom`).
    static func referenceRows(dockerOn: Bool) -> [[[Width]]] {
        let tools: [Width] = dockerOn ? [.one, .one, .two, .one, .one] : [.one, .one, .two, .one]
        return [[[.one, .one, .two, .four]], [[.three, .one, .one, .one, .one, .one]], [tools, [.two, .one]]]
    }

    /// The widest of those rows: 1030 pt with Docker (TOOLS 670 beside APPS 340).
    static func widestRow(dockerOn: Bool) -> CGFloat {
        referenceRows(dockerOn: dockerOn).map { row in rowWidth(row.map(stripWidth)) }.max() ?? 0
    }

    /// D49: the board window's default size, hugging the board: the widest row and 40 pt on each side, by the top bar and four rows with
    /// their gaps, from the board's own geometry. Only while `WidgetBoardSwitch` is on; the minimums stay the window's (Q22 is open).
    static func defaultWindowSize(dockerOn: Bool = DockerPageSwitch.isOn) -> CGSize {
        let rows: CGFloat = 4
        let height = topBar + stripGap + rows * rowHeight + (rows - 1) * stripGap + stripGap
        return CGSize(width: widestRow(dockerOn: dockerOn) + 2 * sideMargin, height: height.rounded(.up))
    }

    /// How many 1x tiles fit in a strip after `fixed` tiles without the strip growing wider than `widest` (AGENTS' sessions, More
    /// included, never widen the board).
    static func sessionRoom(widest: CGFloat, fixed: [Width]) -> Int {
        let base = fixed.isEmpty ? 2 * stripPadding - gap : stripWidth(fixed)
        return max(1, Int(((widest - base) / (Width.one.points + gap)).rounded(.down)))
    }
}

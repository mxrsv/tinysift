import Foundation

/// The popover's grid (spec 2026-12-05-visual-axis-fixes, P1; the mock's stage CSS): 400 wide, page inset 12 and 12 between blocks;
/// the search field, the Disk card, the CPU / Memory / Agents strip, the Top Processes table and the footer. Every block has a fixed
/// height except the table, which adds whole rows, so the popover's height is known before it shows (`PopoverFrameSize`).
enum PopoverLayout {
    /// The page's inset and the gap between blocks.
    static let inset = Theme.Space.s3
    static let gap = Theme.Space.s3
    /// Inside a card.
    static let cardPad = Theme.Space.s3
    /// The search field and the footer.
    static let search: CGFloat = 32
    static let footer: CGFloat = 32
    /// A card's label line (`Disk`, `CPU`) and the table's column names.
    static let labelLine: CGFloat = 20
    /// Disk: label, figure, bar, the cleanup line with Review cleanup.
    static let diskFigure: CGFloat = 34
    static let diskBar: CGFloat = 8
    static let diskAction: CGFloat = 32
    static let diskStep = Theme.Space.s2
    static var diskCard: CGFloat { 2 * cardPad + labelLine + diskFigure + diskBar + diskAction + 3 * diskStep }
    /// The strip: label, figure, thin bar.
    static let stripFigure: CGFloat = 22
    static let stripBar: CGFloat = 4
    static var stripCard: CGFloat { 2 * cardPad + labelLine + Theme.Space.s1 + stripFigure + Theme.Space.s2 + stripBar }
    /// The table: its title, the column names, then rows of `row` with `rowGap` between them.
    static let tableTitle: CGFloat = 18
    static let row: CGFloat = 32
    static let rowGap = Theme.Space.s1
    static var tableChrome: CGFloat { 2 * cardPad + tableTitle + rowGap + labelLine + rowGap }
    /// The table's columns (mock `.tr`): logo, name, CPU, its bar, Memory.
    static let logo: CGFloat = 20
    static let cpuColumn: CGFloat = 48
    static let cpuBar: CGFloat = 40
    static let memoryColumn: CGFloat = 64
    static let columnGap = Theme.Space.s2
    /// A row's inset inside the table card, which keeps 4 at its sides: the row's text sits on the cards' 12 text edge.
    static let tableSide = Theme.Space.s1
    static let rowSide = Theme.Space.s2

    /// Everything but the rows: what a popover with an empty table needs.
    static var fixed: CGFloat {
        2 * inset + search + diskCard + stripCard + tableChrome + footer + 4 * gap
    }

    /// The table's height for `rows` whole rows.
    static func table(rows: Int) -> CGFloat {
        tableChrome + CGFloat(rows) * row + CGFloat(max(0, rows - 1)) * rowGap
    }

    /// How many whole rows fit under `height`.
    static func rowsFitting(_ height: CGFloat) -> Int {
        let room = height - fixed
        guard room >= row else { return 0 }
        return Int(((room + rowGap) / (row + rowGap)).rounded(.down))
    }
}

/// The popover's size: 400 wide, and as tall as its content up to 660 (owner, 2026-12-05). On a screen whose visible frame is shorter
/// the cap is that frame, less the room the popover's arrow and edge need. Only the table gives up height, a whole row at a time.
enum PopoverFrameSize {
    static let width: CGFloat = 400
    static let maxHeight: CGFloat = 660
    /// What AppKit draws around the content, the arrow under the menu bar and the border: 26 pt tall. Measured 2026-11-30, when a
    /// 480 × 660 content counted it twice and made a 532 × 712 window.
    static let chromeHeight: CGFloat = 26
    /// The gap the popover's window keeps above the screen's bottom edge (the Dock).
    static let bottomGap: CGFloat = 8
    /// The visible height the content gives up, so the whole window, chrome included, ends `bottomGap` above the edge.
    static let screenMargin: CGFloat = chromeHeight + bottomGap

    /// The tallest the popover may be on a screen whose visible frame (menu bar and Dock excluded) is `visible` tall.
    static func cap(visible: CGFloat?) -> CGFloat {
        guard let visible else { return maxHeight }
        return max(0, min(maxHeight, visible - screenMargin))
    }

    /// The table's whole rows: as many as fit under the cap, never more than `rows` (`nil` while the list is not read yet: the room
    /// of a full table, so nothing moves when it arrives).
    static func rows(visible: CGFloat?, rows: Int?) -> Int {
        let fitting = PopoverLayout.rowsFitting(cap(visible: visible))
        return rows.map { min($0, fitting) } ?? fitting
    }

    /// The height of the content for `rows` processes. A frame too short for the fixed parts keeps the cap and ends above the screen's edge.
    static func height(visible: CGFloat?, rows: Int?) -> CGFloat {
        let cap = cap(visible: visible)
        return min(cap, PopoverLayout.fixed + PopoverLayout.table(rows: self.rows(visible: visible, rows: rows)) - PopoverLayout.tableChrome)
    }

    /// The popover's `contentSize`: the content alone. AppKit adds its border and the arrow's room around it and hands them to the content
    /// as the safe area, where the frame's fill runs on (`hasFullSizeContent`). Set before every show, never from the content's own size:
    /// that size counts the safe area already, so the border came twice, and it reached the popover only once it was on screen, which
    /// left the content in the window's corner (2026-11-30: a 532 × 712 window, a 13 pt band above and to the right).
    static func popoverContentSize(visible: CGFloat?, rows: Int?) -> CGSize {
        CGSize(width: width, height: height(visible: visible, rows: rows))
    }
}

/// The footer's state pill: the most severe active warning in its colour, or `Normal` in green. Never a button: the cards above are
/// what the user acts on.
struct PopoverStatePill: Equatable, Sendable {
    /// `.normal` draws the green check.
    let severity: Severity
    let text: String
    /// Every active warning, for VoiceOver and the tooltip.
    let detail: String

    init(_ warnings: ActiveWarnings) {
        guard let worst = warnings.worst, let lead = warnings.all.first(where: { $0.severity == worst }) else {
            severity = .normal
            text = "Normal"
            detail = "Nothing needs attention"
            return
        }
        severity = worst
        text = Self.words(lead)
        detail = warnings.all.map(Self.words).joined(separator: ", ")
    }

    static func words(_ warning: ActiveWarning) -> String {
        switch warning.condition {
        case .disk: "Startup disk getting full"
        case .cpu: "CPU busy"
        case .thermal: "Mac running hot"
        case .memory: "Memory pressure high"
        case .lowLimit(let tool, _): warning.severity == .critical ? "\(tool.displayName) limit used up" : "\(tool.displayName) limit low"
        case .runOut(let tool, _): "\(tool.displayName) limit running out"
        }
    }
}

/// What the popover draws around its cards: the order of the two top cards and the footer's pill.
struct PopoverFrameModel: Equatable, Sendable {
    /// A warning outside the disk while the disk is fine (a Claude limit low, CPU busy): the strip moves above the Disk card, so the
    /// popover opens on what warns (owner, 2026-12-05).
    let stripFirst: Bool
    let pill: PopoverStatePill

    init(_ readings: PopoverReadings) {
        let warnings = readings.alerts()
        stripFirst = readings.diskSeverity == .normal && warnings.count > 0
        pill = PopoverStatePill(warnings)
    }
}

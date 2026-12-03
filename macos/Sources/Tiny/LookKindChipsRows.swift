import CoreGraphics

// How Large Files' kind chips wrap (`LookKindChips`), as logic the native checks run. The details panel narrows the page by its room
// (`StatsDetailPanelLayout.pagePadding`) and turns the chips compact, so at a narrow window the row could take one line closed and two
// open, and the list under it would move (LookLargeFilesBoard: "the list never moves"). The row therefore keeps the height the taller
// of the two states needs: the full chips at the page's width with the panel closed, the compact ones at its width with it open.
//
// Public API
//   LookKindChipsRows.lines(_:width:spacing:)                                  chip indices per line, packed left to right
//   LookKindChipsRows.height(_:width:spacing:lineSpacing:)                     the height those lines take
//   LookKindChipsRows.steadyHeight(full:compact:closed:open:spacing:lineSpacing:)  the taller of the two states
//   LookKindChipsRows.allPressed(shown:) / kindPressed(_:shown:) / next(after:tapped:)  which chip reads pressed, and the filter after a press

enum LookKindChipsRows {
    /// The first chip's word (UR-L3).
    static let allTitle = "All"

    /// `All` reads pressed while no kind filters, and only then.
    static func allPressed<Kind: Equatable>(shown: Kind?) -> Bool { shown == nil }

    /// A kind chip reads pressed only while it is the kind that filters; with every kind shown none does.
    static func kindPressed<Kind: Equatable>(_ kind: Kind, shown: Kind?) -> Bool { shown == kind }

    /// The filter after a kind chip is pressed: its kind alone, or every kind again when it was the one shown. `All` always gives nil
    /// (every kind) and never touches the size filter, which the page keeps apart from the kind.
    static func next<Kind: Equatable>(after shown: Kind?, tapped: Kind) -> Kind? { shown == tapped ? nil : tapped }

    /// The chips of `widths` packed into lines no wider than `width`; a chip wider than the line still gets a line of its own.
    static func lines(_ widths: [CGFloat], width: CGFloat, spacing: CGFloat) -> [[Int]] {
        var lines: [[Int]] = []
        var used: CGFloat = 0
        for (index, chip) in widths.enumerated() {
            if let last = lines.indices.last, used + spacing + chip <= width {
                lines[last].append(index)
                used += spacing + chip
            } else {
                lines.append([index])
                used = chip
            }
        }
        return lines
    }

    /// The height of `sizes` packed at `width`: each line as tall as its tallest chip, `lineSpacing` between lines.
    static func height(_ sizes: [CGSize], width: CGFloat, spacing: CGFloat, lineSpacing: CGFloat) -> CGFloat {
        let packed = lines(sizes.map(\.width), width: width, spacing: spacing)
        let tallest = packed.map { line in line.map { sizes[$0].height }.max() ?? 0 }
        return tallest.reduce(0, +) + lineSpacing * CGFloat(max(packed.count - 1, 0))
    }

    /// The row's height with the panel closed or open alike: the full chips at `closed`, the compact ones at `open`, whichever is taller.
    static func steadyHeight(full: [CGSize], compact: [CGSize], closed: CGFloat, open: CGFloat, spacing: CGFloat,
                             lineSpacing: CGFloat) -> CGFloat {
        max(height(full, width: closed, spacing: spacing, lineSpacing: lineSpacing),
            height(compact, width: open, spacing: spacing, lineSpacing: lineSpacing))
    }
}

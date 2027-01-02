import CoreGraphics

// The board's tiles grow with the window (spec 2026-12-13-widget-board, D378). A logic file: `BoardView` measures the room and hands the
// answer to the tiles as `\.boardTileSize`.
//
// Public API
//   BoardGrowthSwitch                on in development and canary builds only
//   BoardGrowth.size(in:)            how large the tiles are drawn in the room under the top bar
//   BoardGrowth.strip(_:)            how wide a tab's strip, and the search field over it, then are
//   BoardGrowth.openingWindow        the window's size the first time it opens

/// Whether the tiles follow the window: on in development and canary builds, where the Develop menu turns it off and on; off in a release
/// until the owner says it is on. Checks set `override`.
enum BoardGrowthSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.boardGrowth) }
}

enum BoardGrowth {
    /// The most the tiles grow over their size in the least window.
    static let most: CGFloat = 1.6
    /// The most a tile widens past its own proportions, where the window is wider than it is tall.
    static let widest: CGFloat = 1.2
    /// A step of growth, so a drag of the window's edge does not lay out every tile again for a change no one sees.
    static let step: CGFloat = 0.01
    /// The window as it first opens, cut to a smaller screen.
    static let opening = CGSize(width: 960, height: 880)

    static var openingWindow: CGSize { BoardGrowthSwitch.isOn ? opening : BoardLayout.defaultWindow }

    /// The tiles in `area`, the room under the top bar: everything on them grows by the tighter side, until the grid's four rows fill the
    /// height with no scroll or a strip the width. Every tab takes the same answer, whatever it holds. Never smaller than
    /// `BoardTileSize.large`: a low window scrolls (D52).
    static func size(in area: CGSize) -> BoardTileSize {
        let least = BoardTileSize.large
        let room = area.width - 2 * BoardLayout.Tabs.sides
        let wide = room / BoardLayout.Tabs.strip
        let clear = BoardLayout.Search.top + BoardLayout.Tabs.margin
        let tall = (area.height - clear) / (BoardLayout.Search.height + BoardLayout.Search.gap + gridHeight * least.scale)
        let growth = max(1, min(wide, tall, most))
        let whole = (growth / step).rounded(.down) * step
        let scale = least.scale * max(1, whole)
        // From the stepped scale and to a whole point, or the cell would change with every point of the drag.
        let strip = min(room, BoardLayout.Tabs.strip * max(1, whole) * widest)
        let cell = (strip / scale - 2 * BoardLayout.stripPadding - CGFloat(BoardGrid.columns - 1) * BoardLayout.gap) / CGFloat(BoardGrid.columns)
        return BoardTileSize(scale: scale, cell: least.cell + max(0, (cell - least.cell).rounded(.down)), onBoard: true)
    }

    /// A tab's strip at `size`, in the window's points.
    static func strip(_ size: BoardTileSize) -> CGFloat {
        (BoardLayout.Width.four.points(unit: size.cell) + 2 * BoardLayout.stripPadding) * size.scale
    }

    /// The grid's rows with the strip's padding, in the tiles' own points.
    private static var gridHeight: CGFloat {
        CGFloat(BoardGrid.rows) * BoardLayout.tileHeight + CGFloat(BoardGrid.rows - 1) * BoardLayout.gap + 2 * BoardLayout.stripPadding
    }
}

import SwiftUI

// The tabs' grid on the board (spec 2026-12-13-widget-board, D350). Where each tile stands is `BoardGrid`'s; Edit Board draws its own.
//
// Public API
//   BoardGridStrip(strip:tiles:open:...)   a tab's tiles, with the popover each hangs under itself

/// A tab's tiles on one grid (D350). A tile opens what it holds through `open`, or its popover under it as on the strips: CPU's, Memory's, a
/// limit's or the reason a scan failed (D27, D136, D150).
struct BoardGridStrip<Popover: View>: View {
    let strip: BoardStripID
    let tiles: [BoardTileContent]
    let open: (BoardTarget) -> Void
    var asked: Binding<BoardPopoverKind?> = .constant(nil)
    /// A scene's open popover: the tile it hangs from.
    var inline: String? = nil
    @ViewBuilder let popover: (BoardTileContent, _ close: @escaping () -> Void) -> Popover
    /// Off while Settings or an onboarding card stands over the board: a popover is a window of its own and would stay above it.
    @Environment(\.isEnabled) private var enabled
    @Environment(\.boardTileSize) private var size
    @State private var shown: String?

    var body: some View {
        BoardArranged(strip: strip, tiles: tiles) { tiles in
            BoardStrip(label: nil, grid: true) {
                let placed = BoardGrid.place(tiles, unit: size.cell)
                BoardGridTiles(placed: placed) { tile in
                    BoardTile(content: tile, open: press(tile), openFace: tile.faceTarget.map { target in { open(target) } },
                              selected: shown == tile.id || inline == tile.id)
                        .popover(isPresented: presented(tile), attachmentAnchor: .rect(anchor(tile, in: placed)), arrowEdge: .bottom) { popover(tile) { shown = nil }.environment(\.boardTileSize, .standard) }
                        .anchorPreference(key: BoardPopoverAnchor.self, value: .bounds) { inline == tile.id ? $0 : nil }
                }
            }
            .accessibilityLabel(strip.label)
            .onChange(of: asked.wrappedValue, initial: true) { openAsked(in: tiles) }
        }
        // A tile that no longer has a popover, or that left the board, forgets it, so a later failure never reopens it by itself.
        .onChange(of: tiles) { _, now in
            if let open = shown, !now.contains(where: { $0.id == open && hangs($0) }) { shown = nil }
        }
        .onChange(of: enabled) { _, on in if !on { shown = nil } }
    }

    /// The tile opens a popover under itself.
    private func hangs(_ tile: BoardTileContent) -> Bool {
        switch tile.target {
        case .popover, .detail: return true
        default: return tile.opensPopover
        }
    }

    /// A tab's strip is nearly as wide as the window, so a popover at its ends hangs from the tile's inner part (D362, D373).
    private func anchor(_ tile: BoardTileContent, in placed: [BoardGrid.Placed]) -> Anchor<CGRect>.Source {
        guard let place = placed.first(where: { $0.id == tile.id }) else { return .bounds }
        return .rect(BoardGrid.popoverAnchor(place.frame, scale: size.scale, strip: BoardGrowth.strip(size)))
    }

    private func press(_ tile: BoardTileContent) -> (() -> Void)? {
        if hangs(tile) { return { shown = shown == tile.id ? nil : tile.id } }
        return tile.target.map { target in { open(target) } }
    }

    private func openAsked(in shownTiles: [BoardTileContent]) {
        guard let kind = asked.wrappedValue, let tile = shownTiles.first(where: { $0.id == kind.tileKey }) else { return }
        asked.wrappedValue = nil
        shown = tile.id
    }

    private func presented(_ tile: BoardTileContent) -> Binding<Bool> {
        Binding(get: { shown == tile.id && hangs(tile) }, set: { if !$0, shown == tile.id { shown = nil } })
    }
}

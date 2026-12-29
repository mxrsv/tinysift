import SwiftUI

// The tabs' grid on the board (spec 2026-12-13-widget-board, D350). Where each tile stands is `BoardGrid`'s; Edit Board draws its own.
//
// Public API
//   BoardGridStrip(strip:tiles:open:...)   a tab's tiles, with the popover each hangs under itself

/// A tab's tiles on one grid (D350). A tile opens what it holds through `open`, or its popover under it as on the strips: CPU's, Memory's, a
/// limit's or the reason a scan failed (D27, D136, D150). A popover asked from outside the board opens as `BoardSystemStrip`'s does.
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
    @State private var shown: String?

    var body: some View {
        BoardArranged(strip: strip, tiles: tiles) { tiles in
            BoardStrip(label: nil, grid: true) {
                BoardGridTiles(placed: BoardGrid.place(tiles)) { tile in
                    BoardTile(content: tile, open: press(tile), openFace: tile.faceTarget.map { target in { open(target) } },
                              selected: shown == tile.id || inline == tile.id)
                        .popover(isPresented: presented(tile), arrowEdge: .bottom) { popover(tile) { shown = nil }.environment(\.boardTileSize, .standard) }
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
        if case .popover? = tile.target { return true }
        return tile.opensPopover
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

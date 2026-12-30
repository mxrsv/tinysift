import SwiftUI

// Edit Board's views (spec 2026-12-13-widget-board, D24 to D26, D120 to D123; DESIGN.md "Board › Edit Board"): the strips with their
// hide buttons, drag and row arrows, the HIDDEN tray and the top bar while editing. What moves where is `BoardArrangement`'s.
//
// Public API
//   \.boardEditor                 the window's (or a scene's) `BoardEditor`; nil draws the board as derived, with no Edit Board
//   BoardArranged                 a strip's tiles as arranged: the caller's own drawing, or the editing strip
//   BoardTray(tiles:editor:)      the HIDDEN tray
//   BoardEditTopBar(editor:)      `Edit Board`, Reset Board or Undo Reset, and Done

private struct BoardEditorKey: EnvironmentKey {
    static let defaultValue: BoardEditor? = nil
}

extension EnvironmentValues {
    var boardEditor: BoardEditor? {
        get { self[BoardEditorKey.self] }
        set { self[BoardEditorKey.self] = newValue }
    }
}

/// One strip through the board's layout. Outside Edit Board it hands `content` the tiles that are shown, and draws nothing when none is;
/// while editing it draws the editing strip.
struct BoardArranged<Content: View>: View {
    let strip: BoardStripID
    let tiles: [BoardTileContent]
    /// Whether this strip's label carries its row's arrows: one pair of arrows a row, on its first strip (D26).
    var arrows = true
    @ViewBuilder let content: ([BoardTileContent]) -> Content
    @Environment(\.boardEditor) private var editor

    var body: some View {
        let shown = editor?.arrangement.arranged(tiles, in: strip).shown ?? tiles
        Group {
            if let editor, editor.editing {
                BoardEditStrip(strip: strip, tiles: tiles, arrows: arrows, editor: editor)
            } else if !shown.isEmpty {
                content(shown)
            }
        }
        // Every strip keeps a bar's lane under its values, editing or not, so the board's rows read alike (D231, D295). With the tabs only a
        // strip that can show a bar does: a large caption takes the room of the others' (D311).
        .environment(\.boardBarLane, !strip.isGrid && (!BoardTabsSwitch.isOn || tiles.contains(where: \.barLane)))
    }
}

private struct BoardEditStrip: View {
    let strip: BoardStripID
    let tiles: [BoardTileContent]
    let arrows: Bool
    let editor: BoardEditor
    @Environment(\.boardTileSize) private var size

    var body: some View {
        let scale = size.scale
        let shown = editor.arrangement.arranged(tiles, in: strip).shown
        let dragging = editor.drag.map { drag in shown.contains { $0.id == drag.tileID } } ?? false
        let grid = strip.isGrid && !shown.isEmpty
        VStack(alignment: .leading, spacing: BoardLayout.labelGap * scale) {
            // The tab names a grid, which has no other row to move past.
            if !strip.isGrid { label }
            Group {
                if grid {
                    BoardGridTiles(placed: BoardGrid.place(shown)) { editTile($0) }
                } else {
                    BoardTileLine { line(shown) }
                }
            }
            .coordinateSpace(name: BoardEditTile.space)
            // The insertion line stands in a gap and takes no room: the strip reflows on the drop.
            .overlay(alignment: .topLeading) { insertionLine(shown) }
            .padding(BoardLayout.stripPadding * scale)
            .boardStripSurface(scale: scale)
        }
        .fixedSize()
        .zIndex(dragging ? 1 : 0)
        .onAppear { editor.draws(strip, true) }
        .onDisappear { editor.draws(strip, false) }
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private func line(_ shown: [BoardTileContent]) -> some View {
        let scale = size.scale
        if shown.isEmpty {
            // Says what the empty slot is, as the HIDDEN tray does, not only to VoiceOver.
            RoundedRectangle(cornerRadius: Theme.Look.Board.tileRadius * scale, style: .continuous)
                .strokeBorder(Theme.Look.Board.tileRim, style: BoardLayout.Edit.dash)
                .frame(width: BoardLayout.Width.one.points * scale, height: BoardLayout.tileHeight * scale)
                .overlay {
                    Text(BoardEditCopy.emptyStrip).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption)
                        .multilineTextAlignment(.center).padding(.horizontal, Theme.Space.s3)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(BoardEditCopy.emptyStrip)
        }
        ForEach(shown) { tile in
            editTile(tile)
        }
    }

    private func editTile(_ tile: BoardTileContent) -> some View {
        BoardEditTile(tile: tile, strip: strip, tiles: tiles, editor: editor)
            .zIndex(editor.drag?.tileID == tile.id ? 1 : 0)
    }

    private var label: some View {
        HStack(spacing: Theme.Space.s1) {
            Text(strip.label.uppercased())
                .font(.scaled(.caption, .value, by: size.scale))
                .tracking(TypeScale.Step.caption.points * BoardLayout.labelTracking * size.scale)
                .foregroundStyle(Theme.Look.Board.caption)
                .lineLimit(1)
                .accessibilityAddTraits(.isHeader)
                .accessibilityActions {
                    if arrows {
                        if editor.arrangement.canMove(strip.row, by: -1, drawn: editor.drawn) { Button("Move Up") { move(-1) } }
                        if editor.arrangement.canMove(strip.row, by: 1, drawn: editor.drawn) { Button("Move Down") { move(1) } }
                    }
                }
            if arrows {
                HStack(spacing: 0) {
                    arrow("chevron.up", step: -1, words: "Move \(strip.row.name) Up")
                    arrow("chevron.down", step: 1, words: "Move \(strip.row.name) Down")
                }
            }
        }
        // The label line keeps the board's own height, so opening Edit Board moves no strip: the arrows' 20 pt hit area overhangs it.
        .frame(height: BoardLayout.labelLine(size))
        .padding(.leading, BoardLayout.stripPadding * size.scale)
    }

    @ViewBuilder private func arrow(_ symbol: String, step: Int, words: String) -> some View {
        let enabled = editor.arrangement.canMove(strip.row, by: step, drawn: editor.drawn)
        let face = Image(systemName: symbol).font(.icon(.micro, .value))
            .foregroundStyle(enabled ? Theme.Look.Board.value : Theme.Look.Board.caption)
            .opacity(enabled ? 1 : Theme.Look.Board.dimmed)
            .frame(width: BoardLayout.Edit.hit, height: BoardLayout.Edit.hit)
        if enabled {
            face.statsActivatable(cornerRadius: BoardLayout.Edit.hit / 2, focusShown: { editor.keyboardFocus(words, $0) }) { move(step) }
                .onDisappear { editor.keyboardFocus(words, false) }
                .help(words)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(words)
                .accessibilityAddTraits(.isButton)
        } else {
            face.accessibilityHidden(true)
        }
    }

    private func move(_ step: Int) {
        editor.change { $0.move(strip.row, by: step, drawn: editor.drawn) }
    }

    @ViewBuilder private func insertionLine(_ shown: [BoardTileContent]) -> some View {
        let movable = shown.filter { !BoardArrangement.isLocked($0.id) }
        if strip.isGrid {
            if let line = editor.gridDrop(in: strip, tiles: tiles)?.line {
                Capsule().fill(Theme.Look.Board.action)
                    .frame(width: BoardLayout.Edit.line, height: line.height * size.scale)
                    .offset(x: line.midX * size.scale - BoardLayout.Edit.line / 2, y: line.minY * size.scale)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        } else if let drag = editor.drag, let from = movable.firstIndex(where: { $0.id == drag.tileID }),
           let target = editor.dropTarget(in: strip, tiles: tiles),
           let place = BoardDragMath.line(frames: BoardDragMath.frames(ofMovable: shown), from: from, target: target) {
            Capsule().fill(Theme.Look.Board.action)
                .frame(width: BoardLayout.Edit.line, height: BoardLayout.tileHeight * size.scale)
                .offset(x: place.x * size.scale - BoardLayout.Edit.line / 2, y: place.y * size.scale)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }
}

/// A tile while editing: a click selects it and opens nothing. A tile that can move drags within its strip, carries `−`, and offers
/// Move Left, Move Right and Hide on a right click and to VoiceOver; a locked one has none of them (D25, D58).
private struct BoardEditTile: View {
    let tile: BoardTileContent
    let strip: BoardStripID
    let tiles: [BoardTileContent]
    let editor: BoardEditor
    @Environment(\.boardTileSize) private var size
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The strip's tiles: where a drag's pointer is read.
    static let space = "board-edit-strip"

    var body: some View {
        let face = BoardTile(content: tile, selected: editor.selected == tile.id)
            .statsActivatable(cornerRadius: Theme.Look.Board.tileRadius * size.scale) { editor.selected = tile.id }
            .accessibilityAddTraits(editor.selected == tile.id ? .isSelected : [])
        if BoardArrangement.isLocked(tile.id) {
            face
        } else {
            let lifted = editor.drag.map { $0.tileID == tile.id && !$0.cancelled } ?? false
            face
                .accessibilityActions {
                    if can(-1) { Button("Move Left") { move(-1) } }
                    if can(1) { Button("Move Right") { move(1) } }
                    Button("Hide") { hide() }
                }
                .contextMenu {
                    Button("Move Left") { move(-1) }.disabled(!can(-1))
                    Button("Move Right") { move(1) }.disabled(!can(1))
                    Divider()
                    Button("Hide") { hide() }
                }
                .gesture(DragGesture(minimumDistance: BoardLayout.Edit.dragStart, coordinateSpace: .named(Self.space))
                    // The editor counts in the tiles' own points.
                    .onChanged { drag in
                        editor.dragged(tile.id, by: CGSize(width: drag.translation.width / size.scale, height: drag.translation.height / size.scale),
                                       at: CGPoint(x: drag.location.x / size.scale, y: drag.location.y / size.scale))
                    }
                    .onEnded { _ in editor.dropped(tile.id, in: strip, tiles: tiles) })
                .overlay(alignment: .topTrailing) {
                    BoardEditBadge(symbol: "minus", fill: Theme.Look.Board.sheet, label: "Hide \(tile.label)", editor: editor, act: hide)
                        // Hide is the tile's own accessibility action.
                        .accessibilityHidden(true)
                        .offset(x: BoardLayout.Edit.badgeOut, y: -BoardLayout.Edit.badgeOut)
                }
                .scaleEffect(lifted && !reduceMotion ? BoardLayout.Edit.lift : 1)
                .offset(lifted ? carried : .zero)
        }
    }

    /// How far the lifted tile is drawn from its place.
    private var carried: CGSize {
        let translation = editor.drag?.translation ?? .zero
        return CGSize(width: translation.width * size.scale, height: translation.height * size.scale)
    }

    private func can(_ step: Int) -> Bool {
        editor.arrangement.canMove(tile.id, by: step, in: strip, tiles: tiles)
    }

    private func move(_ step: Int) {
        editor.change { $0.move(tile.id, by: step, in: strip, tiles: tiles) }
    }

    private func hide() {
        if editor.selected == tile.id { editor.selected = nil }
        editor.change { $0.hide(tile.id) }
    }
}

/// The round `−` or `+` on a tile's corner: 20 pt, all of it the hit area (D120).
private struct BoardEditBadge: View {
    let symbol: String
    let fill: Color
    let label: String
    let editor: BoardEditor
    let act: () -> Void

    var body: some View {
        Image(systemName: symbol).font(.icon(.micro, .title)).foregroundStyle(Theme.Look.Board.value)
            .frame(width: BoardLayout.Edit.hit, height: BoardLayout.Edit.hit)
            .background(fill, in: Circle())
            .overlay { Circle().strokeBorder(Theme.Look.Board.tileRimHover, lineWidth: 1) }
            .statsActivatable(cornerRadius: BoardLayout.Edit.hit / 2, focusShown: { editor.keyboardFocus(label, $0) }) { act() }
            .onDisappear { editor.keyboardFocus(label, false) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityAddTraits(.isButton)
            .help(label)
    }
}

/// The HIDDEN tray (D24): the hidden tiles at their width classes, by strip, each with `+`. Drawn while editing, empty too.
struct BoardTray: View {
    /// The page's strips' tiles as derived, hidden or not: with the tabs each has its own tray.
    let tiles: [BoardStripID: [BoardTileContent]]
    let editor: BoardEditor
    @Environment(\.boardTileSize) private var size

    var body: some View {
        let scale = size.scale
        let hidden = editor.arrangement.rowOrder.flatMap(\.strips)
            .flatMap { strip in editor.arrangement.arranged(tiles[strip] ?? [], in: strip).hidden }
        let lines = BoardTrayLayout.lines(hidden, room: BoardLayout.Edit.trayRoom)
        let shape = RoundedRectangle(cornerRadius: Theme.Look.Board.stripRadius * scale, style: .continuous)
        VStack(alignment: .leading, spacing: BoardLayout.labelGap * scale) {
            Text(verbatim: "HIDDEN")
                .font(.scaled(.caption, .value, by: scale))
                .tracking(TypeScale.Step.caption.points * BoardLayout.labelTracking * scale)
                .foregroundStyle(Theme.Look.Board.caption)
                .padding(.leading, BoardLayout.stripPadding * scale)
                .accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: BoardLayout.gap * scale) {
                if lines.isEmpty {
                    Text("Tiles you hide wait here").font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption)
                        .frame(width: BoardLayout.Width.one.points * scale, height: BoardLayout.tileHeight * scale)
                }
                ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                    HStack(alignment: .top, spacing: BoardLayout.gap * scale) {
                        ForEach(line) { tile in BoardTrayTile(tile: tile, editor: editor) }
                    }
                }
            }
            .padding(BoardLayout.stripPadding * scale)
            .overlay { shape.strokeBorder(Theme.Look.Board.tileRim, style: BoardLayout.Edit.dash) }
        }
        .fixedSize()
        .accessibilityElement(children: .contain)
    }
}

private struct BoardTrayTile: View {
    let tile: BoardTileContent
    let editor: BoardEditor

    var body: some View {
        BoardTile(content: tile)
            .accessibilityAction(named: "Show") { show() }
            .overlay(alignment: .topLeading) {
                BoardEditBadge(symbol: "plus", fill: Theme.Look.Board.action, label: "Show \(tile.label)", editor: editor, act: show)
                    .accessibilityHidden(true)
                    .offset(x: -BoardLayout.Edit.badgeOut, y: -BoardLayout.Edit.badgeOut)
            }
    }

    private func show() {
        editor.change { $0.show(tile.id) }
    }
}

/// The top bar while editing (D24, D121): the wordmark stays, `Edit Board` takes the middle, and the chip and `…` give way to Reset
/// Board, which reads Undo Reset from a reset until Done, and Done. Esc and Return are Done; Esc first puts a drag back.
struct BoardEditTopBar: View {
    let editor: BoardEditor

    var body: some View {
        ZStack {
            LookWindowDragArea()
            HStack(spacing: Theme.Space.s3) {
                BoardWordmark()
                Spacer(minLength: 0)
                // The board's quiet button face beside Done's blue, so its edge sits a gap from Done's as the chip's does from `…`. It is off,
                // never a press that does nothing, while the board is already in its first order.
                button(editor.beforeReset == nil ? "Reset Board" : "Undo Reset", ink: Theme.Look.Board.value, fill: Theme.Look.Board.button,
                       quiet: true,
                       off: editor.beforeReset == nil && editor.arrangement == .standard ? BoardEditCopy.alreadyReset : nil) {
                    if editor.beforeReset == nil { editor.reset() } else { editor.undoReset() }
                }
                button("Done", ink: Theme.Look.Board.onAction, fill: Theme.Look.Board.action) { editor.done() }
                    .padding(.trailing, Theme.Space.s4)
            }
            Text("Edit Board").font(.scaled(.label, .title)).foregroundStyle(Theme.Look.Board.value)
                .accessibilityAddTraits(.isHeader)
                .allowsHitTesting(false)
        }
        .frame(height: BoardLayout.topBar)
        .background(MenuShortcut(key: .escape, modifiers: [], disabled: false) { editor.escape() })
        // Off while a control holds keyboard focus: a key equivalent would take that control's Return.
        .background(MenuShortcut(key: .return, modifiers: [], disabled: !editor.keyboardFocus.isEmpty) { editor.done() })
    }

    @ViewBuilder private func button(_ title: String, ink: Color, fill: Color?, quiet: Bool = false, off: String? = nil,
                                     act: @escaping () -> Void) -> some View {
        let face = Text(title).font(.scaled(.body, .value)).lineLimit(1).fixedSize()
            .padding(.horizontal, Theme.Space.s4)
            .frame(height: LookToolbarLayout.control)
            .modifier(BoardBarButtonFace(fill: fill, quiet: quiet))
        if let off {
            face.foregroundStyle(Theme.Look.Board.caption).opacity(Theme.Look.Board.dimmed)
                .help(off)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(title)
                .accessibilityHint(off)
                .accessibilityAddTraits(.isButton)
        } else {
            face.foregroundStyle(ink)
                .statsActivatable(cornerRadius: LookToolbarLayout.control / 2, focusShown: { editor.keyboardFocus(title, $0) }) { act() }
                .onDisappear { editor.keyboardFocus(title, false) }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(title)
                .accessibilityAddTraits(.isButton)
        }
    }
}

/// A top bar button's face: its fill, or for the quiet one the bar's glass (D336); Done keeps its solid blue, as every primary button.
private struct BoardBarButtonFace: ViewModifier {
    let fill: Color?
    let quiet: Bool
    @Environment(\.lookMaterial) private var material

    @ViewBuilder func body(content: Content) -> some View {
        if quiet, material == .glass {
            content.lookSurface(.control(.quiet), in: Capsule()).environment(\.lookGlassControls, true)
        } else {
            content.background(fill ?? .clear, in: Capsule())
        }
    }
}

/// Edit Board's own words.
enum BoardEditCopy {
    /// Reset Board's reason for being off: the board is already in its first order.
    static let alreadyReset = "The board is already in its first order."
    /// A strip whose tiles are all hidden: where they went.
    static let emptyStrip = "All hidden. Add them back from Hidden."
}

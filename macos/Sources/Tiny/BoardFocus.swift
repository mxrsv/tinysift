import SwiftUI

// Arrow keys between the board's tiles (spec 2026-12-13-widget-board, D129; DESIGN.md "Board › Tiles"). Every tile that opens something
// takes keyboard focus as one of the board's, shown by the app's tint; the arrows move it where `BoardFocusMove` says, and Return or
// Space opens the tile as before.
//
// Public API
//   View.boardArrowKeys()        on the board's strips: owns the focus and answers the arrows
//   View.boardTileFocus(id:clickArea:rim:open:)  on a tile: one button, focused as the board's where there is a board, on its own elsewhere;
//                                a click counts only in `clickArea` when it has one

private struct BoardFocusKey: EnvironmentKey {
    nonisolated(unsafe) static let defaultValue: FocusState<String?>.Binding? = nil
}

extension EnvironmentValues {
    fileprivate var boardFocus: FocusState<String?>.Binding? {
        get { self[BoardFocusKey.self] }
        set { self[BoardFocusKey.self] = newValue }
    }
}

private struct BoardTileFrames: PreferenceKey {
    static let defaultValue: [String: CGRect] = [:]

    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { _, new in new }
    }
}

private enum BoardFocusSpace {
    static let name = "board-focus"
    /// The strips' own focus, when no tile has it: an arrow from here lands on the first tile. No tile has this id.
    static let strips = "board-strips"
}

private struct BoardArrowKeys: ViewModifier {
    /// The strips take the arrows back once nothing stands over them: the board's own do, a sheet's leave its scroll where it was.
    let takesBack: Bool
    /// The board's tab (D310): its tiles go with it, and the focus stays the tab control's or the open sheet's if either has it.
    let page: BoardPage?
    /// Off while Settings or an onboarding card stands over the board.
    @Environment(\.isEnabled) private var enabled
    @Environment(\.boardOpenTiles) private var openTiles
    @FocusState private var focused: String?
    @State private var frames: [String: CGRect] = [:]
    /// The strips lost the arrows to what covered the board, and have not taken them back.
    @State private var owed = false

    func body(content: Content) -> some View {
        content
            .coordinateSpace(name: BoardFocusSpace.name)
            .onPreferenceChange(BoardTileFrames.self) { frames = $0 }
            .environment(\.boardFocus, $focused)
            .contentShape(Rectangle())
            .focusable()
            .focusEffectDisabled()
            .focused($focused, equals: BoardFocusSpace.strips)
            .onAppear { focused = BoardFocusSpace.strips }
            // Back from Settings the strips take the arrows again, as when the board opens; an open sheet keeps the keys until it closes.
            .onChange(of: enabled) { _, on in
                if !on { owed = takesBack }
                takeBack()
            }
            .onChange(of: openTiles.isEmpty) { takeBack() }
            .onChange(of: page) { if focused != nil { focused = BoardFocusSpace.strips } }
            .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
                guard press.modifiers.isDisjoint(with: [.command, .option, .control, .shift]), let direction = Self.direction(press.key)
                else { return .ignored }
                guard let next = BoardFocusMove.target(from: focused, direction, frames: frames) else { return .handled }
                focused = next
                return .handled
            }
    }

    private func takeBack() {
        guard owed, enabled, openTiles.isEmpty else { return }
        owed = false
        // They are enabled only after this update.
        Task { @MainActor in focused = BoardFocusSpace.strips }
    }

    private static func direction(_ key: KeyEquivalent) -> BoardFocusMove.Direction? {
        switch key {
        case .leftArrow: .left
        case .rightArrow: .right
        case .upArrow: .up
        case .downArrow: .down
        default: nil
        }
    }
}

private struct BoardTileFocus: ViewModifier {
    let id: String
    let clickArea: AnyShape?
    let rim: Color
    let open: () -> Void
    @Environment(\.boardFocus) private var focus
    @Environment(\.boardTileSize) private var size
    /// Keyboard focus shows: the tile lightens its rim, never its face, so its caption keeps 4.5:1 (`Board.focusRim`, or `rim`).
    @State private var focusShown = false

    func body(content: Content) -> some View {
        if let focus {
            content
                .statsActivatable(cornerRadius: Theme.Look.Board.tileRadius * size.scale, focusTint: .clear, focus: focus, id: id,
                                  focusShown: { focusShown = $0 }, clickArea: clickArea) { open() }
                .overlay { focusRim }
                .background {
                    GeometryReader { geometry in
                        Color.clear.preference(key: BoardTileFrames.self, value: [id: geometry.frame(in: .named(BoardFocusSpace.name))])
                    }
                }
        } else {
            content.statsActivatable(cornerRadius: Theme.Look.Board.tileRadius * size.scale, focusTint: .clear, focusShown: { focusShown = $0 },
                                     clickArea: clickArea) { open() }
                .overlay { focusRim }
        }
    }

    @ViewBuilder private var focusRim: some View {
        if focusShown {
            RoundedRectangle(cornerRadius: Theme.Look.Board.tileRadius * size.scale, style: .continuous)
                .strokeBorder(rim, lineWidth: 1)
                .allowsHitTesting(false)
        }
    }
}

extension View {
    func boardArrowKeys(takesBack: Bool = false, page: BoardPage? = nil) -> some View { modifier(BoardArrowKeys(takesBack: takesBack, page: page)) }

    func boardTileFocus(id: String, clickArea: AnyShape? = nil, rim: Color = Theme.Look.Board.focusRim, open: @escaping () -> Void) -> some View {
        modifier(BoardTileFocus(id: id, clickArea: clickArea, rim: rim, open: open))
    }
}

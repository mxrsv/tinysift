import SwiftUI

// A sheet's rows as one block (owner, 2026-12-28: the lists read too big and showed too few): rows stand on each other with a 1 pt line
// between them, and only the block's first and last rows take its round corners. Each row draws its own share of the block, so a lazy list
// needs no container around rows it has not built.

/// Which ends of its block a row stands at. A row nobody placed is a block of one.
struct BoardRowEnds: Equatable {
    var top = true
    var bottom = true

    static let alone = BoardRowEnds()

    var shape: UnevenRoundedRectangle {
        let radius = Theme.Look.Board.rowRadius
        return UnevenRoundedRectangle(topLeadingRadius: top ? radius : 0, bottomLeadingRadius: bottom ? radius : 0,
                                      bottomTrailingRadius: bottom ? radius : 0, topTrailingRadius: top ? radius : 0)
    }
}

/// A plain key, not `@Entry`: the command-line toolchain has no SwiftUI macro plugin.
private struct BoardRowEndsKey: EnvironmentKey {
    static let defaultValue = BoardRowEnds.alone
}

extension EnvironmentValues {
    var boardRowEnds: BoardRowEnds {
        get { self[BoardRowEndsKey.self] }
        set { self[BoardRowEndsKey.self] = newValue }
    }
}

/// The rows of one block, each told where it stands in it. `opens` and `closes` are false where the block goes on above or below these
/// rows (another kind of row in the same block).
struct BoardRows<Value, ID: Hashable, Row: View>: View {
    private struct Placed: Identifiable {
        let id: ID
        let value: Value
        let ends: BoardRowEnds
    }

    private let placed: [Placed]
    private let row: (Value) -> Row

    init(_ values: [Value], id: KeyPath<Value, ID>, opens: Bool = true, closes: Bool = true, @ViewBuilder row: @escaping (Value) -> Row) {
        placed = values.enumerated().map { index, value in
            Placed(id: value[keyPath: id], value: value,
                   ends: BoardRowEnds(top: opens && index == 0, bottom: closes && index == values.count - 1))
        }
        self.row = row
    }

    var body: some View {
        ForEach(placed) { item in row(item.value).environment(\.boardRowEnds, item.ends) }
    }
}

extension BoardRows where Value: Identifiable, ID == Value.ID {
    init(_ values: [Value], opens: Bool = true, closes: Bool = true, @ViewBuilder row: @escaping (Value) -> Row) {
        self.init(values, id: \.id, opens: opens, closes: closes, row: row)
    }
}

/// A row's name with a sentence the app wrote, which is never cut: on one line where both fit, else the sentence under the name, wrapping.
struct BoardRowSentence: View {
    let name: String
    let sentence: String
    var weight = TypeScale.Weight.value

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                title.fixedSize()
                words.fixedSize()
            }
            VStack(alignment: .leading, spacing: BoardLayout.sheetRowLine) {
                title.fixedSize(horizontal: false, vertical: true)
                words.fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var title: some View {
        Text(verbatim: name).font(.scaled(.body, weight)).foregroundStyle(Theme.Look.Board.value).numerals()
    }

    private var words: some View {
        Text(verbatim: sentence).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption)
    }
}

extension View {
    /// A row's face: its fill in its block's shape, and the line to the row under it.
    func boardRowFace(_ fill: Color = Theme.Look.Board.row) -> some View { modifier(BoardRowFace(fill: fill)) }

    /// The same shape for a row that paints its own parts.
    func boardRowClip() -> some View { modifier(BoardRowFace(fill: nil)) }
}

extension View {
    /// A click anywhere on a row's line does `action`, as its chevron does (owner, 2026-12-29); a control on the line keeps its own click.
    /// Pointer only: the chevron, or the row's name in a tool sheet, stays the one control for the keys and VoiceOver. Nil: nothing to open.
    /// A double click acts once, or the row would open and close again.
    func boardRowOpens(_ action: (() -> Void)?) -> some View { modifier(BoardRowOpens(action: action)) }
}

private struct BoardRowOpens: ViewModifier {
    let action: (() -> Void)?

    func body(content: Content) -> some View {
        content.contentShape(Rectangle()).handCursor(action != nil)
            .gesture(TapGesture().onEnded { if !StatsClick.isSecond { action?() } }, including: action == nil ? .subviews : .all)
    }
}

private struct BoardRowFace: ViewModifier {
    /// Nil clips the row's own fills instead of drawing one.
    let fill: Color?
    @Environment(\.boardRowEnds) private var ends

    func body(content: Content) -> some View {
        // Rows inside an open row stand in blocks of their own.
        let inner = content.environment(\.boardRowEnds, .alone)
        Group {
            if let fill { inner.background(fill, in: ends.shape) } else { inner.clipShape(ends.shape) }
        }
        .overlay(alignment: .bottom) {
            if !ends.bottom {
                Rectangle().fill(Theme.Look.Board.sheetRim).frame(height: 1).allowsHitTesting(false).accessibilityHidden(true)
            }
        }
    }
}

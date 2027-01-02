import SwiftUI
import TinyEngine

/// What agent sessions left running, first on the Agents sheet and only when there is something (owner's picture, 2027-01-02): a line for
/// each, its Quit… under the pointer or with keyboard focus, and Quit All. Every Quit asks first.
struct LeftBehindView: View {
    let model: LeftBehindModel
    /// Why nothing can be quit now: another action runs or waits for an answer.
    var held: String?
    var quit: ([ProcessIdentity]) -> Void = { _ in }
    /// A scene's line under the pointer.
    var pointed: ProcessIdentity?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Look.Board.stripRadius, style: .continuous)
        VStack(alignment: .leading, spacing: BoardLayout.labelGap) {
            HStack(spacing: BoardLayout.gap) {
                Text(LeftBehindModel.title).font(.scaled(.body, .value)).foregroundStyle(Theme.Look.Board.value).accessibilityAddTraits(.isHeader)
                Spacer(minLength: BoardLayout.gap)
                Text(verbatim: model.total).font(.scaled(.body)).numerals()
            }
            .padding(.horizontal, BoardLayout.sheetRowInset)
            VStack(spacing: 0) {
                ForEach(model.rows) { row in
                    LeftBehindLine(row: row, held: held, pointed: pointed == row.id) { quit([row.id]) }
                }
            }
            .padding(Theme.Space.s1)
            .lookSurface(.board(.inset), in: shape)
            .overlay { shape.strokeBorder(Theme.Look.Board.sheetRim, lineWidth: 1) }
            HStack(spacing: BoardLayout.gap) {
                Text(LeftBehindModel.evidence).font(.scaled(.label))
                Spacer(minLength: BoardLayout.gap)
                if let all = model.quitAll {
                    BoardPopoverButton(title: all, filled: true) { quit(model.rows.map(\.id)) }
                        .disabled(held != nil).help(held ?? all)
                }
            }
            .padding(.leading, BoardLayout.sheetRowInset)
        }
    }
}

private struct LeftBehindLine: View {
    let row: LeftBehindRow
    let held: String?
    let pointed: Bool
    let quit: () -> Void
    @State private var hovering = false
    @FocusState private var focused: Bool

    var body: some View {
        let lit = hovering || focused || pointed
        HStack(spacing: BoardLayout.gap) {
            ToolLogo(tool: row.tool, size: BoardLayout.glyph).accessibilityHidden(true)
            HStack(alignment: .firstTextBaseline, spacing: BoardLayout.gap) {
                Text(verbatim: row.name).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.value)
                    .lineLimit(1).truncationMode(.middle).mayCutOff().layoutPriority(1)
                Text(verbatim: row.caption).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption)
                    .lineLimit(1).truncationMode(.middle).mayCutOff()
            }
            .help("\(row.name) · \(row.caption)")
            .accessibilityElement(children: .ignore).accessibilityLabel(row.spoken)
            Spacer(minLength: BoardLayout.gap)
            BoardRowButton(title: "Quit…", action: quit)
                .focused($focused)
                .opacity(lit ? 1 : 0)
                .disabled(held != nil).help(held ?? "Quit…")
                .accessibilityLabel("Quit \(row.name)…")
            Text(verbatim: row.memory).font(.scaled(.body, .value)).foregroundStyle(Theme.Look.Board.value).numerals().lineLimit(1).fixedSize()
                .accessibilityHidden(true)
        }
        .padding(.horizontal, BoardLayout.sheetRowInset)
        .frame(height: BoardLayout.sheetRow)
        .background(lit ? Theme.Look.Board.rowHover : Color.clear,
                    in: RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius, style: .continuous))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .accessibilityElement(children: .contain)
    }
}

import SwiftUI

// The gray shapes of `LoadingShapes.swift`, drawn. Decoration to VoiceOver: the view they stand in keeps its words.
//
// Public API
//   LoadingShape(width:height:)      one shape, breathing slowly; still under Reduce Motion
//   LoadingFigure(step:...)          a figure's shape in the height of its line, so nothing moves when the figure comes
//   LoadingRow(index:...)            a list's row: picture, name, figure
//   BoardTileLoadingFoot(foot:)      what stands along a large tile's foot

struct LoadingShape: View {
    /// Nil takes the width there is.
    var width: CGFloat?
    let height: CGFloat
    /// Nil rounds the ends whole.
    var radius: CGFloat?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var faded = false

    var body: some View {
        RoundedRectangle(cornerRadius: radius ?? height / 2, style: .continuous).fill(Theme.Look.Board.loading)
            .frame(width: width, height: height)
            .opacity(faded ? Theme.Look.Board.loadingFaded : 1)
            .animation(faded ? Theme.Motion.breath : nil, value: faded)
            .onAppear { faded = !reduceMotion }
            .onChange(of: reduceMotion) { faded = !reduceMotion }
            .accessibilityHidden(true)
    }
}

/// A figure's shape, or a line of text's, centred in the line the words will take.
struct LoadingFigure: View {
    let step: TypeScale.Step
    var scale: CGFloat = 1
    var width = BoardLayout.Loading.figure

    var body: some View {
        // The capitals' height, about 0.7 of the type size.
        let height = (TypeScale.size(step) * scale * BoardLayout.Loading.capitals).rounded()
        Text(verbatim: "0").font(.scaled(step, .title, by: scale)).hidden()
            .overlay(alignment: .leading) {
                // A line of small text is a plain bar; a figure keeps square enough corners to read as one.
                LoadingShape(width: width * scale, height: height, radius: step.points < TypeScale.Step.title.points ? nil : height * BoardLayout.Loading.corner)
                    .fixedSize()
            }
    }
}

/// One row of a list not read yet.
struct LoadingRow: View {
    let index: Int
    let picture: CGFloat
    let height: CGFloat
    var gap = Theme.Space.s2

    var body: some View {
        HStack(spacing: gap) {
            LoadingShape(width: picture, height: picture, radius: picture * BoardLayout.Loading.corner)
            LoadingShape(width: BoardLayout.Loading.name * LoadingShapes.nameShare(index), height: BoardLayout.Loading.line)
            Spacer(minLength: gap)
            LoadingShape(width: BoardLayout.Loading.rowFigure, height: BoardLayout.Loading.line)
        }
        .frame(height: height)
        .accessibilityHidden(true)
    }
}

struct BoardTileLoadingFoot: View {
    let foot: BoardTileContent.LoadingFoot
    @Environment(\.boardTileSize) private var size

    private var scale: CGFloat { size.scale }

    var body: some View {
        switch foot {
        case .icons:
            // The app icons' own grid. An icon's art stands inside its box, and so does its shape.
            VStack(spacing: BoardLayout.tallIconGap * scale) {
                ForEach(0..<(BoardGrid.detailApps / BoardLayout.tallIconColumns), id: \.self) { _ in
                    HStack(spacing: 0) {
                        ForEach(0..<BoardLayout.tallIconColumns, id: \.self) { column in
                            let side = BoardLayout.Loading.icon * scale
                            LoadingShape(width: side, height: side, radius: side * BoardLayout.Loading.corner)
                                .frame(width: BoardLayout.tallIcon * scale, height: BoardLayout.tallIcon * scale)
                            if column < BoardLayout.tallIconColumns - 1 { Spacer(minLength: 0) }
                        }
                    }
                }
            }
        case .limits:
            VStack(spacing: BoardLayout.gap * scale) {
                ForEach(0..<BoardGrid.detailLimits, id: \.self) { _ in
                    VStack(spacing: BoardLayout.barGap * scale) {
                        HStack(spacing: 0) {
                            LoadingFigure(step: .micro, scale: scale, width: BoardLayout.Loading.caption)
                            Spacer(minLength: 0)
                            LoadingFigure(step: .micro, scale: scale, width: BoardLayout.Loading.rowFigure)
                        }
                        LoadingShape(height: BoardLayout.bar * scale)
                    }
                }
            }
        case .line:
            LoadingShape(height: BoardLayout.Loading.chartLine * scale)
        }
    }
}

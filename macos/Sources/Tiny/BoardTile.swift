import SwiftUI

// The widget board's blocks (spec 2026-12-13-widget-board, build step 1; DESIGN.md "Board › Tiles"). Dark only; drawn only while
// `WidgetBoardSwitch` is on.
//
// Public API
//   BoardTile(content:)              one tile: 100 pt tall, its width class, the context row, then one value and one caption on the
//                                    strip's baseline, and at most one graphic
//   BoardStrip(label:) { tiles }     a strip that hugs its tiles, its label above its left edge, near black with a deep shadow
//   BoardRingGlyph(tone:level:)      the 14 pt ring of CPU and Memory: round caps on a 10% white track

/// One tile. Every tile reserves the same value slot and caption line, so values sit on one baseline across a strip whatever state a
/// tile is in (D14). Not a button yet: SYSTEM's popovers come in step 3.
struct BoardTile: View {
    let content: BoardTileContent

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Theme.Look.Board.tileRadius, style: .continuous) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            contextRow
            Spacer(minLength: 0)
            HStack(alignment: .bottom, spacing: BoardLayout.gap) {
                VStack(alignment: .leading, spacing: 0) {
                    valueSlot
                    captionLine
                }
                Spacer(minLength: 0)
                if let graphic = content.graphic { BoardTileGraphic(graphic: graphic) }
            }
        }
        .padding(.vertical, BoardLayout.tileInset)
        .padding(.horizontal, BoardLayout.tileSideInset)
        .frame(width: content.width.points, height: BoardLayout.tileHeight, alignment: .leading)
        .background(Theme.Look.Board.tile, in: shape)
        .overlay(alignment: .top) {
            // The 1 pt highlight along the top edge, between the corners.
            Theme.Look.Board.tileHighlight.frame(height: 1).padding(.horizontal, Theme.Look.Board.tileRadius)
        }
        .overlay { shape.strokeBorder(Theme.Look.Board.tileRim, lineWidth: 1) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(content.spoken)
    }

    /// The 14 pt glyph, then the label on one line (D11): a label never wraps; a name the app does not choose may cut.
    private var contextRow: some View {
        HStack(spacing: BoardLayout.glyphGap) {
            BoardGlyph(glyph: content.glyph).frame(width: BoardLayout.glyph, height: BoardLayout.glyph)
            Text(content.label).font(.scaled(.caption, .value)).foregroundStyle(Theme.Look.Board.label).lineLimit(1)
                .allowsTightening(true).mayCutOff()
        }
    }

    /// The value, or the `Scan` pill; a hidden figure keeps the slot's height when there is neither.
    private var valueSlot: some View {
        ZStack(alignment: .bottomLeading) {
            Text(verbatim: "0").font(figureFont).hidden()
            if let figure = content.figure {
                figureText(figure)
                    .foregroundStyle(Theme.Look.Board.value)
                    .opacity(content.dimmed ? Theme.Look.Board.dimmed : 1)
                    .lineLimit(1)
                    .fixedSize()
            } else if content.state == .neverScanned {
                Text(BoardTileContent.scan).font(.scaled(.caption, .value)).foregroundStyle(Theme.Look.Board.value)
                    .padding(.horizontal, Theme.Space.s2).padding(.vertical, Theme.Space.s1)
                    .background(Theme.Look.Board.pill, in: Capsule())
                    .padding(.bottom, Theme.Space.s1)
            }
        }
    }

    /// The caption, or the state's words, in Stitch's 10 px fine print (`micro`, D41); `Scan failed` follows a small orange triangle
    /// (D38). One line, so every value sits on the strip's baseline; only a missing tool's words may take a second line, upward,
    /// in a tile with no value.
    private var captionLine: some View {
        ZStack(alignment: .topLeading) {
            Text(verbatim: " ").font(.scaled(.micro)).hidden()
            if let text = content.captionText {
                HStack(spacing: Theme.Space.s1) {
                    if case .failed = content.state {
                        Image(systemName: "exclamationmark.triangle.fill").font(.icon(.micro)).foregroundStyle(Theme.Look.Board.warning)
                    }
                    Text(text).font(.scaled(.micro)).foregroundStyle(Theme.Look.Board.caption)
                        .allowsTightening(true)
                        .lineLimit(content.state.wraps ? 2 : 1)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private var figureFont: Font { .scaled(.figure, .title) }

    /// A number in SF Pro Rounded, a word (`Normal`) in SF Pro (D41).
    private func figureText(_ figure: String) -> Text {
        let text = Text(figure).font(figureFont)
        return figure.contains(where: \.isNumber) ? text.numerals() : text
    }
}

extension BoardTileContent.State {
    /// A tool that is not on this Mac says so in the app's words, which may need two lines in a 1x tile; it has no value to
    /// keep on the baseline.
    var wraps: Bool {
        if case .notInstalled = self { return true }
        return false
    }
}

/// The context row's glyph: a white SF Symbol or the ring (D12, D18).
private struct BoardGlyph: View {
    let glyph: BoardTileContent.Glyph

    var body: some View {
        switch glyph {
        case .symbol(let name):
            Image(systemName: name).font(.icon(.small, .value)).foregroundStyle(Theme.Look.Board.value)
        case .ring(let tone, let level):
            BoardRingGlyph(tone: tone, level: level)
        }
    }
}

/// CPU's and Memory's 14 pt ring (D18): the level in the reading's tone from the top, clockwise, with round caps, over a 10% white
/// track. No value inside it.
struct BoardRingGlyph: View {
    let tone: BoardRingTone
    let level: Double?

    var body: some View {
        let inset = BoardLayout.ringLine / 2
        ZStack {
            Circle().inset(by: inset).stroke(Theme.Look.Board.ringTrack, lineWidth: BoardLayout.ringLine)
            if let level, level > 0 {
                Circle().inset(by: inset).trim(from: 0, to: min(level, 1))
                    .stroke(color, style: StrokeStyle(lineWidth: BoardLayout.ringLine, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
        }
        .frame(width: BoardLayout.glyph, height: BoardLayout.glyph)
        .accessibilityHidden(true)
    }

    private var color: Color {
        switch tone {
        case .cpu: Theme.Look.Board.cpu
        case .memory: Theme.Look.Board.memory
        }
    }
}

/// A tile's one graphic, trailing its value group.
private struct BoardTileGraphic: View {
    let graphic: BoardTileContent.Graphic

    var body: some View {
        switch graphic {
        case .dots(let used):
            BoardDotGrid(used: used)
        }
    }
}

/// The startup disk's dots (4x): one per hundredth of the disk, used ones white first, row by row, the rest at 14% white.
private struct BoardDotGrid: View {
    let used: Int

    var body: some View {
        let columns = BoardLayout.dotColumns, rows = BoardLayout.dotRows
        let step = BoardLayout.dot + BoardLayout.dotGap
        Canvas { context, _ in
            for index in 0..<(columns * rows) {
                let rect = CGRect(x: CGFloat(index % columns) * step, y: CGFloat(index / columns) * step,
                                  width: BoardLayout.dot, height: BoardLayout.dot)
                context.fill(Path(ellipseIn: rect), with: .color(index < used ? Theme.Look.Board.usedDot : Theme.Look.Board.freeDot))
            }
        }
        .frame(width: CGFloat(columns) * step - BoardLayout.dotGap, height: CGFloat(rows) * step - BoardLayout.dotGap)
        .accessibilityHidden(true)
    }
}

/// A strip (D10): it hugs its tiles with 10 pt padding and gaps, near black, its radius the tile's plus that padding, floating on the
/// window with a deep shadow; its label sits above its left edge, level with the first tile, upper case and tracked.
struct BoardStrip<Tiles: View>: View {
    let label: String
    @ViewBuilder let tiles: Tiles

    var body: some View {
        VStack(alignment: .leading, spacing: BoardLayout.labelGap) {
            Text(label.uppercased())
                .font(.scaled(.caption, .value))
                .tracking(TypeScale.Step.caption.points * BoardLayout.labelTracking)
                .foregroundStyle(Theme.Look.Board.caption)
                .lineLimit(1)
                .padding(.leading, BoardLayout.stripPadding)
                .accessibilityAddTraits(.isHeader)
            HStack(alignment: .top, spacing: BoardLayout.gap) { tiles }
                .padding(BoardLayout.stripPadding)
                .background(Theme.Look.Board.strip, in: RoundedRectangle(cornerRadius: Theme.Look.Board.stripRadius, style: .continuous))
                .shadow(color: Theme.Look.Board.stripShadow, radius: Theme.Look.Board.stripShadowRadius, y: Theme.Look.Board.stripShadowY)
        }
        .fixedSize()
        .accessibilityElement(children: .contain)
    }
}

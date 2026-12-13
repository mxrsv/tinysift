import SwiftUI

// The widget board's blocks (spec 2026-12-13-widget-board, build step 1; DESIGN.md "Board › Tiles"). Dark only; drawn only while
// `WidgetBoardSwitch` is on.
//
// Public API
//   BoardTile(content:open:)         one tile: 100 pt tall, its width class, the context row, then one value and one caption on the
//                                    strip's baseline, and at most one graphic
//   BoardStrip(label:) { tiles }     a strip that hugs its tiles, its label above its left edge, near black with a deep shadow
//   BoardRingGlyph(tone:level:)      the 14 pt ring of CPU and Memory: round caps on a 10% white track

/// One tile. Every tile reserves the same value slot and caption line, so values sit on one baseline across a strip whatever state a
/// tile is in (D14); a bar sits above the value group, never under it, for the same reason. With `open` and a destination the tile is one
/// button, named by its label, value and caption (DESIGN.md "Board › Tiles"); keyboard focus tints it, never a ring. Smart Clean's
/// round button is a button of its own, named for what it does (`Review Smart Clean`).
struct BoardTile: View {
    let content: BoardTileContent
    /// What a click opens; nil draws the tile without a click (SYSTEM until step 3, the specimens).
    var open: ((BoardDestination) -> Void)?
    @State private var hovering = false

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Theme.Look.Board.tileRadius, style: .continuous) }
    private var destination: BoardDestination? { open == nil ? nil : content.destination }

    var body: some View {
        face
            .overlay(alignment: .bottomTrailing) {
                if let name = content.arrow, let destination, let open {
                    BoardArrowButton(name: name) { open(destination) }
                        .padding(.bottom, BoardLayout.tileInset)
                        .padding(.trailing, BoardLayout.tileSideInset)
                }
            }
    }

    @ViewBuilder private var face: some View {
        let drawn = VStack(alignment: .leading, spacing: 0) {
            contextRow
            Spacer(minLength: 0)
            if let bar = barGraphic {
                BoardTileBar(graphic: bar).padding(.bottom, Theme.Space.s2)
            }
            // No spacing in the row itself: the value group takes the tile's whole inside, and only a graphic or the round button keeps a
            // gap before it.
            HStack(alignment: .bottom, spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    valueSlot
                    captionLine
                }
                Spacer(minLength: 0)
                if case .dots(let used) = content.graphic { BoardDotGrid(used: used).padding(.leading, BoardLayout.gap) }
                // Room for the round button the overlay draws, so the value never runs under it.
                if content.arrow != nil, destination != nil {
                    Color.clear.frame(width: BoardLayout.arrow, height: BoardLayout.arrow).padding(.leading, BoardLayout.gap)
                }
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
        .overlay { shape.strokeBorder(hovering ? Theme.Look.Board.tileRimHover : Theme.Look.Board.tileRim, lineWidth: 1) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(content.spoken)
        if let destination, let open {
            drawn
                .onHover { hovering = $0 }
                .statsActivatable(cornerRadius: Theme.Look.Board.tileRadius) { open(destination) }
        } else {
            drawn
        }
    }

    /// The bar above the value group: Smart Clean's parts, a scan's progress or a limit's part left.
    private var barGraphic: BoardTileContent.Graphic? {
        switch content.graphic {
        case .bar, .segments: content.graphic
        case .dots, nil: nil
        }
    }

    /// The 14 pt glyph, then the label on one line (D11): a label never wraps; a name the app does not choose may cut.
    private var contextRow: some View {
        HStack(spacing: BoardLayout.glyphGap) {
            BoardGlyph(glyph: content.glyph).frame(width: BoardLayout.glyph, height: BoardLayout.glyph)
            Text(content.label).font(.scaled(.caption, .value)).foregroundStyle(Theme.Look.Board.label).lineLimit(1)
                .allowsTightening(true).mayCutOff()
        }
    }

    /// The value, or the `Scan` pill; a hidden figure keeps the slot's height when there is neither. A figure too wide for its tile at the
    /// figure step (`456.7 GB` in a 1x) takes the title step on the same baseline: a figure never cuts and a tile never widens.
    private var valueSlot: some View {
        ZStack(alignment: .bottomLeading) {
            ZStack(alignment: Alignment(horizontal: .leading, vertical: .lastTextBaseline)) {
                Text(verbatim: "0").font(figureFont).hidden()
                if let figure = content.figure {
                    ViewThatFits(in: .horizontal) {
                        figureText(figure, font: figureFont).fixedSize()
                        figureText(figure, font: Self.narrowFigureFont).fixedSize()
                    }
                    .foregroundStyle(content.cleanable && !content.dimmed ? Theme.Look.Board.cleanable : Theme.Look.Board.value)
                    .opacity(content.dimmed ? Theme.Look.Board.dimmed : 1)
                    .lineLimit(1)
                }
            }
            if content.figure == nil, content.state == .neverScanned {
                Text(BoardTileContent.scan).font(.scaled(.caption, .value)).foregroundStyle(Theme.Look.Board.value)
                    .padding(.horizontal, Theme.Space.s2).padding(.vertical, Theme.Space.s1)
                    .background(Theme.Look.Board.pill, in: Capsule())
                    .padding(.bottom, Theme.Space.s1)
            }
        }
    }

    /// The caption, or the state's words, in Stitch's 10 px fine print (`micro`, D41); `Scan failed` follows a small orange triangle
    /// (D38), a cleanable figure's caption a 6 pt green dot (D8). One line, so every value sits on the strip's baseline; only a missing
    /// tool's words may take a second line, upward, in a tile with no value.
    private var captionLine: some View {
        ZStack(alignment: .topLeading) {
            Text(verbatim: " ").font(.scaled(.micro)).hidden()
            if let text = content.captionText {
                HStack(spacing: BoardLayout.cleanableDotGap) {
                    if case .failed = content.state {
                        Image(systemName: "exclamationmark.triangle.fill").font(.icon(.micro)).foregroundStyle(Theme.Look.Board.warning)
                    } else if content.dot {
                        Circle().fill(Theme.Look.Board.cleanable).frame(width: BoardLayout.cleanableDot, height: BoardLayout.cleanableDot)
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
    private static let narrowFigureFont = Font.scaled(.title, .title)

    /// A number in SF Pro Rounded, a word (`Normal`) in SF Pro (D41); the words around a number a step smaller (`BoardFigure`).
    private func figureText(_ figure: String, font: Font) -> Text {
        guard let parts = BoardFigure.parts(figure) else {
            let text = Text(figure).font(font)
            return figure.contains(where: \.isNumber) ? text.numerals() : text
        }
        let unitFont = Font.scaled(.body, .title)
        return Text(parts.lead).font(unitFont) + Text(parts.number).font(font).numerals() + Text(parts.unit).font(unitFont)
    }
}

/// Smart Clean's round System Blue button (D40): a white arrow, its own accessible name (`Review Smart Clean`, `Scan this Mac`).
private struct BoardArrowButton: View {
    let name: String
    let action: () -> Void

    var body: some View {
        Image(systemName: "arrow.right").font(.icon(.medium, .title)).foregroundStyle(Theme.Look.Board.onAction)
            .frame(width: BoardLayout.arrow, height: BoardLayout.arrow)
            .background(Theme.Look.Board.action, in: Circle())
            .statsActivatable(cornerRadius: BoardLayout.arrow / 2, action: action)
            .accessibilityLabel(name)
            .help(name)
    }
}

/// A tile's thin bar: one part filled to its share in white, or Smart Clean's parts in green with 2 pt gaps, over a 10% white track.
private struct BoardTileBar: View {
    let graphic: BoardTileContent.Graphic

    var body: some View {
        Canvas { context, size in
            let track = Path(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: size.height / 2)
            context.fill(track, with: .color(Theme.Look.Board.barTrack))
            switch graphic {
            case .bar(let share):
                let width = size.width * min(max(share, 0), 1)
                guard width > 0 else { return }
                context.fill(Path(roundedRect: CGRect(x: 0, y: 0, width: max(width, size.height), height: size.height), cornerRadius: size.height / 2),
                             with: .color(Theme.Look.Board.value))
            case .segments(let shares):
                let parts = shares.filter { $0 > 0 }
                let room = size.width - CGFloat(max(parts.count - 1, 0)) * BoardLayout.segmentGap
                var x: CGFloat = 0
                for share in parts {
                    let width = max(room * share, 1)
                    context.fill(Path(roundedRect: CGRect(x: x, y: 0, width: width, height: size.height), cornerRadius: size.height / 2),
                                 with: .color(Theme.Look.Board.cleanable))
                    x += width + BoardLayout.segmentGap
                }
            case .dots:
                break
            }
        }
        .frame(height: BoardLayout.bar)
        .accessibilityHidden(true)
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
        case .tool(let tool):
            ToolLogo(tool: tool, size: BoardLayout.glyph)
        case .app(let bundleID, let symbol):
            if let icon = BoardAppIcon.image(bundleID) {
                Image(nsImage: icon).resizable().interpolation(.high).accessibilityHidden(true)
            } else {
                Image(systemName: symbol).font(.icon(.small, .value)).foregroundStyle(Theme.Look.Board.value)
            }
        }
    }
}

/// The real icon of the one app a tile is about (D12), read once from wherever Launch Services finds it; nil where it is not installed.
@MainActor enum BoardAppIcon {
    private static var read: [String: NSImage?] = [:]

    static func image(_ bundleID: String) -> NSImage? {
        if let known = read[bundleID] { return known }
        let icon = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID).map { NSWorkspace.shared.icon(forFile: $0.path) }
        read[bundleID] = icon
        return icon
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

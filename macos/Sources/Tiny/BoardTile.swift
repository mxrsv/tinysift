import SwiftUI

// The widget board's blocks (spec 2026-12-13-widget-board, build step 1; DESIGN.md "Board › Tiles"). Dark only.
//
// Public API
//   BoardTile(content:)              one tile: 100 pt tall, its width class, the context row, then one value and one caption on the
//                                    strip's baseline, and at most one graphic
//   BoardStrip(label:) { tiles }     a strip that hugs its tiles, its label above its left edge, near black with a deep shadow; with
//                                    no label, the menu bar popover's strip of several rows
//   BoardRingGlyph(tone:level:)      the 12 pt ring of CPU and Memory in the 14 pt box: round caps on a `tileTrack` gray
//   \.boardBarLane                   a strip or row that can show a bar: every tile in it keeps the bar's lane under its value (D231)

private struct BoardBarLaneKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var boardBarLane: Bool {
        get { self[BoardBarLaneKey.self] }
        set { self[BoardBarLaneKey.self] = newValue }
    }
}

private struct BoardOpenTilesKey: EnvironmentKey { static let defaultValue: Set<String> = [] }

extension EnvironmentValues {
    /// The tiles whose sheet covers the board now (`BoardSheet.tiles`).
    var boardOpenTiles: Set<String> {
        get { self[BoardOpenTilesKey.self] }
        set { self[BoardOpenTilesKey.self] = newValue }
    }
}

/// One tile. Every tile reserves the same value slot and caption line, so values sit on one baseline across a strip whatever state a
/// tile is in (D14). With `open` it is one button (click, Return, Space, VoiceOver), its rim brighter under the pointer; keyboard focus is
/// the app's tint, never a ring. While Smart Clean runs, a click counts on its Stop alone (`clicksOnButton`, D265).
struct BoardTile: View {
    let content: BoardTileContent
    var open: (() -> Void)? = nil
    /// What a click beside the round Stop does while a scan runs (`BoardTileContent.faceTarget`, D280); `open` is then the Stop's alone.
    var openFace: (() -> Void)? = nil
    /// The tile's popover is open: the 2 pt System Blue ring of a selected tile (DESIGN.md "Board › Tiles").
    var selected = false
    /// The open sheet's tile shows the same ring behind the dim.
    @Environment(\.boardOpenTiles) private var openTiles
    @State private var hovering = false
    @Environment(\.boardBarLane) private var stripLane
    @Environment(\.boardGlow) private var glow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// A clean just landed here (D278): the rim lights up and the figure moves to its new value.
    @State private var lit = false

    private var ringed: Bool { selected || openTiles.contains(content.id) }

    /// The value group stands `BoardLayout.barLane` higher: in a strip that can show a bar, or on a tile that can (the HIDDEN tray).
    private var lane: Bool {
        stripLane || content.barLane || content.progress != nil || !(content.segments ?? []).isEmpty
            || (content.barShare != nil && BoardLayout.limitCaptionUnder)
    }

    /// The brighter rim says the whole tile takes a click, so a tile that opens nothing, or takes clicks on Stop alone, keeps its own.
    private var rimLit: Bool { hovering && open != nil && !content.clicksOnButton }

    /// Smart Clean has something to clean (D271): the tile is blue, so everything on it is white.
    private var ready: Bool { content.emphasis == .ready }
    /// The tile is blue, Smart Clean's whole one or a tool's share of it (D292): its caption, selected ring and focused rim turn white.
    private var tinted: Bool { ready || content.foundFill != nil }
    private var captionInk: Color { tinted ? Theme.Look.Board.readyInk : Theme.Look.Board.caption }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Theme.Look.Board.tileRadius, style: .continuous) }

    var body: some View {
        control
            .anchorPreference(key: BoardTileAnchors.self, value: .bounds) { [content.id: $0] }
            .onChange(of: glow?.id) {
                guard let glow, glow.tiles.contains(content.id), !reduceMotion else { return }
                withAnimation(Theme.Motion.quick) { lit = true }
                Task {
                    try? await Task.sleep(for: .seconds(1))
                    withAnimation(Theme.Motion.slow) { lit = false }
                }
            }
    }

    @ViewBuilder private var control: some View {
        if let open {
            face
                .overlay {
                    if openFace != nil {
                        // Above the tile's own click, so the Stop never opens the sheet.
                        Color.clear.contentShape(BoardButtonArea()).onTapGesture(perform: open)
                    }
                }
                .boardTileFocus(id: content.id, clickArea: content.clicksOnButton ? AnyShape(BoardButtonArea()) : nil,
                                rim: tinted ? Theme.Look.Board.readyFocusRim : Theme.Look.Board.focusRim, open: openFace ?? open)
                .handCursor(!content.clicksOnButton)
                .onHover { hovering = $0 }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(content.spoken)
                .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
                // On the new element, or VoiceOver would press the tile's middle, where a running tile takes no click (D265).
                .accessibilityAction(.default, openFace ?? open)
                .accessibilityActions {
                    if openFace != nil { Button(BoardTileContent.stop, action: open) }
                }
        } else {
            face
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(content.spoken)
        }
    }

    private var face: some View {
        Group {
            if content.state == .neverScanned { door } else { reading }
        }
        .padding(.vertical, BoardLayout.tileInset)
        .padding(.horizontal, BoardLayout.tileSideInset)
        .frame(width: content.width.points, height: BoardLayout.tileHeight, alignment: .leading)
        .overlay(alignment: .bottomLeading) {
            // A running scan's white bar (D34) on the bottom inset, in the lane its strip keeps under every value (D231), ending
            // before the Stop, its foot level with the Stop's.
            // A result's green bar (D56) takes the same place.
            // A limit's bar takes the same place on the board (D136), across the whole tile, since a limit has no arrow.
            Group {
                if let progress = content.progress {
                    BoardBar(share: progress)
                } else if let segments = content.segments, !segments.isEmpty {
                    BoardSegmentBar(shares: segments, color: ready ? Theme.Look.Board.readyInk : Theme.Look.Board.cleanable)
                }
            }
            .padding(.leading, BoardLayout.tileSideInset)
            // A tile with no round button (a tool at work, D290) gives its bar the whole width.
            .padding(.trailing, BoardLayout.tileSideInset + (content.hasRoundButton ? BoardLayout.goButton + BoardLayout.gap : 0))
            .padding(.bottom, BoardLayout.tileInset)
        }
        .overlay(alignment: .bottomLeading) {
            if let share = content.barShare, BoardLayout.limitCaptionUnder {
                BoardBar(share: share, projected: content.limit?.runsOut != nil)
                    .padding(.horizontal, BoardLayout.tileSideInset)
                    .padding(.bottom, BoardLayout.tileInset)
            }
        }
        // A tool's share of the blue lies over the plain tile (D292).
        .background(Theme.Look.Board.readyFill.opacity(content.foundFill ?? 0), in: shape)
        .background(ready ? Theme.Look.Board.readyFill : Theme.Look.Board.tile, in: shape)
        .overlay(alignment: .top) {
            // The 1 pt highlight along the top edge, between the corners.
            Theme.Look.Board.tileHighlight.frame(height: 1).padding(.horizontal, Theme.Look.Board.tileRadius)
        }
        .overlay {
            shape.strokeBorder(rimLit ? Theme.Look.Board.tileRimHover : Theme.Look.Board.tileRim, lineWidth: 1)
                .animation(BoardMotion.quick(reduceMotion), value: rimLit)
        }
        .overlay { if ringed { shape.strokeBorder(tinted ? Theme.Look.Board.readyInk : Theme.Look.Board.action, lineWidth: BoardLayout.selectedRing) } }
        .overlay {
            shape.strokeBorder(Theme.Look.Board.glowRim, lineWidth: BoardLayout.selectedRing).opacity(lit ? 1 : 0).allowsHitTesting(false)
        }
        .shadow(color: Theme.Look.Board.glow.opacity(lit ? 1 : 0), radius: lit ? Theme.Look.Board.glowRadius : 0)
        .contentShape(shape)
    }

    /// A reading (D11): the context row, then one value and one caption on the strip's baseline, and at most one graphic.
    private var reading: some View {
        VStack(alignment: .leading, spacing: 0) {
            contextRow
            Spacer(minLength: 0)
            // No spacing of its own: only a graphic keeps the board's gap from the value group, so a caption has the tile's whole width.
            HStack(alignment: .bottom, spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    valueSlot
                    captionLine
                }
                // The bar's lane; an arrow or a Stop keeps the bottom inset, its foot level with the bar's.
                .padding(.bottom, lane ? BoardLayout.barLane : 0)
                Spacer(minLength: 0)
                if let graphic = content.graphic, content.barShare == nil {
                    // A dot grid stands on the caption's baseline, so it rises with the caption.
                    BoardTileGraphic(graphic: graphic, emphasis: content.emphasis).padding(.leading, BoardLayout.gap)
                        .padding(.bottom, lane && graphic.isDots ? BoardLayout.barLane : 0)
                }
            }
        }
    }

    /// A door (D251): a tool with no figure to show is no reading. Its glyph large and centred, its label under it, then where it stands
    /// (`not scanned yet`, `scanned 9 days ago`, `scan stopped`); a click opens its sheet, which holds Scan (D94).
    private var door: some View {
        VStack(spacing: Theme.Space.s2) {
            BoardDoorGlyph(glyph: content.glyph)
            VStack(spacing: 0) {
                labelText
                if let text = content.captionText {
                    ViewThatFits(in: .horizontal) {
                        doorCaption(text)
                        if let short = content.shortCaption { doorCaption(short) }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func doorCaption(_ text: String) -> some View {
        Text(text).font(.scaled(.micro)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1).fixedSize()
    }

    /// The 14 pt glyph, then the label on one line (D11): a label never wraps; only a name the app does not choose (`labelMayCut`) is
    /// marked `mayCutOff()`, so `check-scene-text.py` still catches accidental cuts on app-chosen labels.
    private var contextRow: some View {
        HStack(spacing: BoardLayout.glyphGap) {
            BoardGlyph(glyph: content.glyph).frame(width: BoardLayout.glyph, height: BoardLayout.glyph)
            if content.labelMayCut {
                labelText.mayCutOff()
            } else {
                labelText
            }
            if content.low { AgentsSheetWarning() }
            if let age = content.limit?.age {
                Spacer(minLength: 0)
                Text(age).font(.scaled(.micro)).foregroundStyle(Theme.Look.Board.caption).fixedSize()
            }
            // The menu bar keeps its own severity symbols (M14).
            if content.severity != .normal {
                Image(systemName: content.severity.symbol).font(.icon(.micro)).foregroundStyle(content.severity.lookInk)
                    .accessibilityHidden(true)
            }
        }
    }

    private var labelText: some View {
        Text(content.label).font(.scaled(.caption, BoardLayout.labelWeight))
            .foregroundStyle(ready ? Theme.Look.Board.readyInk : Theme.Look.Board.tileLabel).lineLimit(1)
            .allowsTightening(true)
    }

    /// The value, or the `Scan` pill; a hidden figure keeps the slot's height when there is neither.
    private var valueSlot: some View {
        ZStack(alignment: .bottomLeading) {
            Text(verbatim: "0").font(figureFont).hidden()
            if let figure = content.figure, content.barShare != nil, !BoardLayout.limitCaptionUnder {
                // A limit: the caption follows the value on its baseline, and the bar takes the caption's line.
                fitting { step, _ in
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s1) {
                        figureText(figure, step: step).foregroundStyle(valueColor)
                        if let caption = content.captionText {
                            Text(caption).font(.scaled(.micro)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1)
                        }
                    }
                }
            } else if let figure = content.figure {
                fitting { step, compact in
                    figureText(compact ?? figure, step: step)
                        .contentTransition(lit ? .numericText() : .identity)
                        .animation(lit ? Theme.Motion.slow : nil, value: figure)
                        .foregroundStyle(valueColor)
                        .opacity(content.dimmed ? Theme.Look.Board.dimmedFigure : 1)
                        .lineLimit(1)
                }
            }
        }
    }

    /// The caption, or the state's words, in Stitch's 10 px fine print (`micro`, D41); `Scan failed` follows a small orange triangle
    /// (D38). One line, so every value sits on the strip's baseline; only a missing tool's words may take a second line, upward,
    /// in a tile with no value.
    private var captionLine: some View {
        ZStack(alignment: .leading) {
            Text(verbatim: " ").font(.scaled(.micro)).hidden()
            if let share = content.barShare, !BoardLayout.limitCaptionUnder {
                BoardBar(share: share)
            } else if let text = content.captionText {
                // The whole caption when it fits the tile; else its short form (D47: a scan's age goes to the popover); else constrained to the tile's width so a long string never bleeds outside the tile.
                ViewThatFits(in: .horizontal) {
                    captionRow(text)
                    if let middle = content.middleCaption { captionRow(middle) }
                    if let short = content.shortCaption { captionRow(short) }
                    captionRow(content.shortCaption ?? text, naturalWidth: false)
                }
            }
        }
    }

    private func captionRow(_ text: String, naturalWidth: Bool = true) -> some View {
        HStack(spacing: Theme.Space.s1) {
            if case .failed = content.state {
                Image(systemName: Severity.warning.symbol).font(.icon(.micro)).foregroundStyle(Theme.Look.Board.warning)
            }
            Text(text).font(.scaled(.micro)).foregroundStyle(captionInk)
                .lineLimit(content.state.wraps ? 2 : 1)
                .fixedSize(horizontal: naturalWidth && !content.state.wraps, vertical: true)
        }
    }

    private var figureFont: Font { .scaled(.figure, .title) }

    /// White; green for Smart Clean's found total (D8), white on its blue tile (D271), and for what a Clean freed (D272); orange while what
    /// the tile counts down runs low (D259); a reading in warning takes its tone (menu bar spec M14).
    private var valueColor: Color {
        if content.low { return Theme.Look.Board.warning }
        if content.severity != .normal { return content.severity.lookInk }
        if ready { return Theme.Look.Board.readyInk }
        return content.valueTone == .cleanable && !content.dimmed ? Theme.Look.Board.cleanable : Theme.Look.Board.value
    }

    /// The value at the board's figure step (the lead tile's at `hero` first, D258), or a smaller step when it would not fit the tile (`987.6 GB` in a 1x tile), then the figure's
    /// short form at the smallest step (`988 GB max`, D250): a value never runs past the tile's inset and never cuts. Each try keeps its
    /// natural width, so the first that fits is the largest.
    private func fitting<Value: View>(@ViewBuilder _ value: @escaping (TypeScale.Step, String?) -> Value) -> some View {
        ViewThatFits(in: .horizontal) {
            if content.lead { value(BoardFigure.leadStep, nil).fixedSize() }
            value(BoardFigure.steps[0], nil).fixedSize()
            value(BoardFigure.steps[1], nil).fixedSize()
            value(BoardFigure.steps[2], nil).fixedSize()
            if let compact = content.compactFigure { value(BoardFigure.steps[2], compact).fixedSize() }
        }
    }

    /// A number in SF Pro Rounded, a word (`Normal`) in SF Pro (D41). A size's unit (`12.1 GB`) and the words around it (`up to`,
    /// `found`, `max`) take the step's unit step, as every figure with a unit does (`TypeScale.Step.unit`), so only the number is large
    /// and a 1x tile holds it (D250).
    private func figureText(_ figure: String, step: TypeScale.Step) -> Text {
        let font: Font = .scaled(step, .title)
        guard figure.contains(where: \.isNumber) else { return Text(figure).font(font) }
        if let split = BoardFigure.split(figure) {
            // A toned value keeps its words in the label's ink, so the tone marks the number (menu bar spec, round 3 fixes).
            func small(_ words: String) -> Text {
                let text = Text(words).font(.scaled(step.unit, .value))
                return content.severity == .normal && !content.low ? text : text.foregroundColor(Theme.Look.Board.label)
            }
            return small(split.lead) + Text(split.number).font(font).numerals() + small(split.unit)
        }
        return Text(figure).font(font).numerals()
    }
}

/// The round button's own circle, as the area a click counts in (D265).
private struct BoardButtonArea: Shape {
    func path(in rect: CGRect) -> Path {
        Path(ellipseIn: BoardLayout.buttonFrame(in: rect.size).offsetBy(dx: rect.minX, dy: rect.minY))
    }
}

/// A door's glyph (D251): the tile's own, large. A symbol at the large icon step; an app's icon in a box the symbol's size, as the 14 pt
/// box holds it beside a small symbol (D12, D228).
private struct BoardDoorGlyph: View {
    let glyph: BoardTileContent.Glyph

    var body: some View {
        switch glyph {
        case .symbol(let name):
            symbol(name)
        case .app(let bundleID, let fallback):
            if let image = BoardAppIcon.image(bundleID) {
                Image(nsImage: image).resizable().interpolation(.high).frame(width: BoardLayout.doorIcon, height: BoardLayout.doorIcon)
            } else {
                symbol(fallback)
            }
        case .ring, .tool, .broom:
            // No door draws these (CLEAN's tools take a symbol or an app); the 14 pt glyph keeps any other tile honest.
            BoardGlyph(glyph: glyph).frame(width: BoardLayout.glyph, height: BoardLayout.glyph)
        }
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name).font(.icon(.large, .value)).foregroundStyle(Theme.Look.Board.value)
    }
}

/// The context row's glyph: a white SF Symbol, Smart Clean's broom at the same size and weight, or the ring (D12, D18).
private struct BoardGlyph: View {
    let glyph: BoardTileContent.Glyph

    var body: some View {
        switch glyph {
        case .symbol(let name):
            Image(systemName: name).font(.icon(.small, .value)).foregroundStyle(Theme.Look.Board.value)
        case .ring(let tone, let level):
            BoardRingGlyph(tone: tone, level: level)
        case .tool(let tool):
            ToolLogo(tool: tool, size: BoardLayout.glyphMark)
        case .broom:
            BroomGlyph(icon: .small, weight: TypeScale.weight(.value)).foregroundStyle(Theme.Look.Board.value)
        case .app(let bundleID, let fallback):
            if let image = BoardAppIcon.image(bundleID) {
                Image(nsImage: image).resizable().interpolation(.high).frame(width: BoardLayout.glyph, height: BoardLayout.glyph)
            } else {
                Image(systemName: fallback).font(.icon(.small, .value)).foregroundStyle(Theme.Look.Board.value)
            }
        }
    }
}

/// CPU's and Memory's 12 pt ring in the 14 pt glyph box (D18): the level in the reading's tone from the top, clockwise, with round caps,
/// over a `tileTrack` gray. No value inside it.
struct BoardRingGlyph: View {
    let tone: BoardRingTone
    let level: Double?

    var body: some View {
        let inset = BoardLayout.ringLine / 2
        ZStack {
            Circle().inset(by: inset).stroke(Theme.Look.Board.tileTrack, lineWidth: BoardLayout.ringLine)
            if let level, level > 0 {
                Circle().inset(by: inset).trim(from: 0, to: min(level, 1))
                    .stroke(color, style: StrokeStyle(lineWidth: BoardLayout.ringLine, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
        }
        // Drawn at the symbols' optical size, centred in the 14 pt glyph box.
        .frame(width: BoardLayout.glyphMark, height: BoardLayout.glyphMark)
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
    let emphasis: BoardTileContent.Emphasis

    /// The round arrow's fill: blue; white on the blue tile (D271); the Stop's gray once a Clean is over (D272).
    private var goFill: Color {
        switch emphasis {
        case .none: Theme.Look.Board.action
        case .ready: Theme.Look.Board.readyInk
        case .done: Theme.Look.Board.stopFill
        }
    }

    var body: some View {
        switch graphic {
        case .dots(let used):
            BoardDotGrid(used: used).padding(.bottom, BoardLayout.captionDescent)
        case .halfDots(let used):
            BoardDotGrid(used: used, dot: BoardLayout.halfDot, gap: BoardLayout.halfDotGap)
                .padding(.bottom, BoardLayout.captionDescent)
        case .go:
            // Decoration: the whole tile is the button, so the arrow takes no focus of its own.
            Image(systemName: "arrow.right").font(.icon(.small, .value))
                .foregroundStyle(emphasis == .ready ? Theme.Look.Board.readyFill : Theme.Look.Board.value)
                .frame(width: BoardLayout.goButton, height: BoardLayout.goButton)
                .background(goFill, in: Circle())
                .accessibilityHidden(true)
        case .stop:
            // Drawn only: the tile takes the click here and nowhere else (`BoardButtonArea`, D265), and is the one control for the keys.
            Image(systemName: "stop.fill").font(.icon(.small, .value)).foregroundStyle(Theme.Look.Board.value)
                .frame(width: BoardLayout.goButton, height: BoardLayout.goButton)
                .background(Theme.Look.Board.stopFill, in: Circle())
                .accessibilityHidden(true)
        case .bar:
            // Drawn in `captionLine` via `content.barShare`, not trailing the value group.
            EmptyView()
        }
    }
}

/// A white bar over a `tileTrack` gray, round ends: a limit's share left across its tile, a running scan's share done along its tile's
/// foot (D34), and the same scan in its sheet's body (D153).
struct BoardBar: View {
    let share: Double
    var projected = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.Look.Board.tileTrack).frame(height: BoardLayout.bar)
                let end = geometry.size.width * min(max(share, 0), 1)
                Capsule().fill(Theme.Look.Board.value).frame(width: end, height: BoardLayout.bar)
                    .animation(BoardMotion.base(reduceMotion), value: share)
                if projected {
                    // As on the Agents page, the mark is at the share left. Leave 1 pt of clear tile on each side.
                    Theme.Look.Board.warning.frame(width: 2, height: BoardLayout.bar + 4)
                        .padding(.horizontal, BoardLayout.barMarkClear).background(Theme.Look.Board.tile)
                        .offset(x: end - 2)
                }
            }
            .frame(height: BoardLayout.bar)
        }
        .frame(height: BoardLayout.bar)
        .accessibilityHidden(true)
    }
}

/// Smart Clean's found total as one full green bar (D56): a part for each of its largest groups and one for the rest, 2 pt apart, round ends;
/// white on the blue tile (D271).
private struct BoardSegmentBar: View {
    let shares: [Double]
    let color: Color

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: BoardLayout.segmentGap) {
                ForEach(Array(BoardLayout.segmentWidths(shares, width: geometry.size.width).enumerated()), id: \.offset) { _, width in
                    Capsule().fill(color).frame(width: width)
                }
            }
        }
        .frame(height: BoardLayout.bar)
        .accessibilityHidden(true)
    }
}

/// The startup disk's dots: one per 2% of the disk, used ones white first, row by row, the rest at 14% white.
private struct BoardDotGrid: View {
    let used: Int
    var dot = BoardLayout.dot
    var gap = BoardLayout.dotGap

    var body: some View {
        let columns = BoardLayout.dotColumns, rows = BoardLayout.dotRows
        let step = dot + gap
        Canvas { context, _ in
            for index in 0..<(columns * rows) {
                let rect = CGRect(x: CGFloat(index % columns) * step, y: CGFloat(index / columns) * step, width: dot, height: dot)
                context.fill(Path(ellipseIn: rect), with: .color(index < used ? Theme.Look.Board.usedDot : Theme.Look.Board.freeDot))
            }
        }
        .frame(width: CGFloat(columns) * step - gap, height: CGFloat(rows) * step - gap)
        .accessibilityHidden(true)
    }
}

/// A strip (D10): it hugs its tiles with 10 pt padding and gaps, near black, its radius the tile's plus that padding, floating on the
/// window with a deep shadow; its label sits above its left edge, level with the first tile, upper case and tracked.
struct BoardStrip<Tiles: View>: View {
    /// Nil for the menu bar popover's one strip, which has no label and holds several rows (menu bar spec M10): the caller passes the
    /// rows as one view.
    let label: String?
    @ViewBuilder let tiles: Tiles

    var body: some View {
        VStack(alignment: .leading, spacing: BoardLayout.labelGap) {
            if let label {
                Text(label.uppercased())
                    .font(.scaled(.caption, .value))
                    .tracking(TypeScale.Step.caption.points * BoardLayout.labelTracking)
                    .foregroundStyle(Theme.Look.Board.caption)
                    .lineLimit(1)
                    .padding(.leading, BoardLayout.stripPadding)
                    .accessibilityAddTraits(.isHeader)
            }
            HStack(alignment: .top, spacing: BoardLayout.gap) { tiles }
                .padding(BoardLayout.stripPadding)
                .background(Theme.Look.Board.strip, in: RoundedRectangle(cornerRadius: Theme.Look.Board.stripRadius, style: .continuous))
                .shadow(color: Theme.Look.Board.stripShadow, radius: Theme.Look.Board.stripShadowRadius, y: Theme.Look.Board.stripShadowY)
        }
        .fixedSize()
        .accessibilityElement(children: .contain)
    }
}

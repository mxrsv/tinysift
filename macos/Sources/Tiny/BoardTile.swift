import SwiftUI

// The widget board's blocks (spec 2026-12-13-widget-board, build step 1; DESIGN.md "Board › Tiles"). Dark only.
//
// Public API
//   BoardTile(content:)              one tile: 100 pt tall, its width class, the context row, then one value and one caption on the
//                                    strip's baseline, and at most one graphic
//   BoardStrip(label:) { tiles }     a strip that hugs its tiles, its label above its left edge, near black with a deep shadow; with
//                                    no label, the menu bar popover's strip of several rows
//   BoardRingGlyph(tone:level:)      the 12 pt ring of CPU and Memory in the 14 pt box: round caps on a `tileTrack` gray
//   \.boardTileSize                 how large tiles and strips are drawn here (`BoardTileSize`)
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

private struct BoardTileSizeKey: EnvironmentKey { static let defaultValue = BoardTileSize.standard }

extension EnvironmentValues {
    /// `large` on the main window's strips while the board has its tabs (D311); a popover opened from one takes `standard` again.
    var boardTileSize: BoardTileSize {
        get { self[BoardTileSizeKey.self] }
        set { self[BoardTileSizeKey.self] = newValue }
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
/// tile is in (D14); only the Disk over its coloured bar stands higher (D323). With `open` it is one button (click, Return, Space, VoiceOver), its rim brighter under the pointer; keyboard focus is
/// the app's tint, never a ring. While Smart Clean runs, a click counts on its Stop alone (`clicksOnButton`, D265).
struct BoardTile: View {
    let content: BoardTileContent
    var open: (() -> Void)? = nil
    /// What a click beside the round Stop or Scan Again does (`BoardTileContent.faceTarget`, D280, D353); `open` is then that button's alone.
    var openFace: (() -> Void)? = nil
    /// The tile's popover is open: the 2 pt action blue ring of a selected tile (DESIGN.md "Board › Tiles").
    var selected = false
    /// The open sheet's tile shows the same ring behind the dim.
    @Environment(\.boardOpenTiles) private var openTiles
    @State private var hovering = false
    @Environment(\.boardBarLane) private var stripLane
    @Environment(\.boardTileSize) private var size
    @Environment(\.boardGlow) private var glow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// A clean just landed here (D278): the rim lights up and the figure moves to its new value.
    @State private var lit = false

    private var ringed: Bool { selected || openTiles.contains(content.id) }

    /// The value group stands `BoardLayout.barLane` higher: in a strip that can show a bar, or on a tile that can (the HIDDEN tray).
    private var lane: Bool {
        !content.tall && (stripLane || content.barLane || content.progress != nil || !(content.segments ?? []).isEmpty
            || (content.barShare != nil && BoardLayout.limitCaptionUnder))
    }

    /// The brighter rim says the whole tile takes a click, so a tile that opens nothing, or takes clicks on Stop alone, keeps its own.
    private var rimLit: Bool { hovering && open != nil && !content.clicksOnButton }

    /// Smart Clean has something to clean (D271): the tile is blue, so everything on it is white.
    private var ready: Bool { content.emphasis == .ready }
    /// The tile is blue, Smart Clean's whole one or a tool's share of it (D292): its caption, selected ring and focused rim turn white.
    private var tinted: Bool { ready || content.foundFill != nil }
    private var captionInk: Color { tinted ? Theme.Look.Board.readyInk : content.captionDates ? Theme.Look.Board.label : quietInk }
    /// The line under the value; brighter on a large tile, where it holds only what the value does not say (D311), but not under a figure two
    /// rows high, which stands alone (D350).
    private var quietInk: Color { size == .large && !(content.tall && content.figure != nil) ? Theme.Look.Board.label : Theme.Look.Board.caption }
    private var scale: CGFloat { size.scale }

    /// A large tile's lead figure over a bar's lane fills the tile, so the line under it gives up its gap and its largest step (D311).
    private var tight: Bool { size == .large && content.lead && lane }
    private var captionGap: CGFloat { tight ? 0 : size.captionGap }
    private var captionSteps: [TypeScale.Step] {
        // A run's words change with every place or app, so they keep one size. With no figure over it a tall tile's state is what it says.
        if content.tall {
            if content.progress != nil { return [.micro] }
            return content.figure == nil && !content.loads ? [.title, .subfigure, .body] : [.caption, .micro]
        }
        return tight ? Array(size.captionSteps.dropFirst()) : size.captionSteps
    }

    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Theme.Look.Board.tileRadius * scale, style: .continuous) }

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
                        Color.clear.contentShape(BoardButtonArea(scale: scale)).onTapGesture(perform: open)
                    }
                }
                .boardTileFocus(id: content.id, clickArea: content.clicksOnButton ? AnyShape(BoardButtonArea(scale: scale)) : nil,
                                rim: tinted ? Theme.Look.Board.readyFocusRim : Theme.Look.Board.focusRim, open: openFace ?? open)
                .handCursor(!content.clicksOnButton)
                .onHover { hovering = $0 }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(content.spoken)
                .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
                // On the new element, or VoiceOver would press the tile's middle, where a running tile takes no click (D265).
                .accessibilityAction(.default, openFace ?? open)
                .accessibilityActions {
                    if openFace != nil { Button(content.graphic == .rescan ? LastScanLook.scanAgain : BoardTileContent.stop, action: open) }
                }
        } else {
            face
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(content.spoken)
        }
    }

    private var face: some View {
        Group {
            if content.state == .neverScanned { door } else if content.tall { tallReading } else if let bar = content.diskBar { diskReading(bar) } else { reading }
        }
        .padding(.vertical, footInset * scale)
        .padding(.horizontal, sideInset * scale)
        .frame(width: content.width.points * scale, height: BoardGrid.height(tall: content.tall) * scale, alignment: .leading)
        .background(alignment: .bottom) { tallChart }
        .overlay(alignment: .bottomLeading) {
            // A running scan's white bar (D34) on the bottom inset, in the lane its strip keeps under every value (D231), ending
            // before the Stop, its foot level with the Stop's.
            // A result's green bar (D56) takes the same place.
            // A limit's bar takes the same place on the board (D136), across the whole tile, since a limit has no arrow.
            Group {
                if let progress = content.progress {
                    BoardBar(share: progress)
                } else if let segments = content.segments, !segments.isEmpty, !content.tall {
                    BoardSegmentBar(shares: segments, solid: content.solidSegments, color: ready ? Theme.Look.Board.readyInk
                        : content.fromLastScan ? Theme.Look.Board.tileTrack : Theme.Look.Board.cleanable)
                }
            }
            .padding(.leading, sideInset * scale)
            // A tile with no round button (a tool at work, D290) gives its bar the whole width.
            .padding(.trailing, (sideInset + (content.hasRoundButton && !content.tall ? BoardLayout.goButton + BoardLayout.gap : 0)) * scale)
            .padding(.bottom, footInset * scale)
        }
        .overlay(alignment: .bottomLeading) {
            if let share = content.barShare, BoardLayout.limitCaptionUnder, !content.tall {
                BoardBar(share: share, projected: content.limit?.runsOut != nil)
                    .padding(.horizontal, BoardLayout.tileSideInset * scale)
                    .padding(.bottom, BoardLayout.tileInset * scale)
            }
        }
        // A tool's share of the blue lies over the plain tile (D292).
        .background(Theme.Look.Board.readyFill.opacity(content.foundFill ?? 0), in: shape)
        .background(ready ? Theme.Look.Board.readyFill : Theme.Look.Board.tile, in: shape)
        .overlay(alignment: .top) {
            // The 1 pt highlight along the top edge, between the corners.
            Theme.Look.Board.tileHighlight.frame(height: 1).padding(.horizontal, Theme.Look.Board.tileRadius * scale)
        }
        .overlay { shape.strokeBorder(rimLit ? Theme.Look.Board.tileRimHover : Theme.Look.Board.tileRim, lineWidth: 1) }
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
                VStack(alignment: .leading, spacing: captionGap * scale) {
                    valueSlot
                    if let time = content.resetMark {
                        HStack(alignment: .lastTextBaseline, spacing: BoardLayout.gap * scale) {
                            captionLine
                            Spacer(minLength: 0)
                            resetMark(time)
                        }
                    } else {
                        captionLine
                    }
                }
                // The bar's lane; an arrow or a Stop keeps the bottom inset, its foot level with the bar's.
                .padding(.bottom, lane ? BoardLayout.barLane * scale : 0)
                Spacer(minLength: 0)
                if let graphic = content.graphic, content.barShare == nil {
                    // A dot grid stands on the caption's baseline, so it rises with the caption.
                    BoardTileGraphic(graphic: graphic, emphasis: content.emphasis).padding(.leading, BoardLayout.gap * scale)
                        .padding(.bottom, lane && graphic.isDots ? BoardLayout.barLane * scale : 0)
                }
            }
        }
    }

    private var sideInset: CGFloat { content.tall ? BoardLayout.tallInset : BoardLayout.tileSideInset }
    private var footInset: CGFloat { content.tall ? BoardLayout.tallInset : BoardLayout.tileInset }

    /// A reading two rows high (D350): the context row, the figure's row and one caption from the top, then what stands behind the figure along
    /// the foot.
    private var tallReading: some View {
        VStack(alignment: .leading, spacing: 0) {
            contextRow.frame(height: BoardLayout.tallHeader * scale)
            tallFigure.padding(.top, BoardLayout.tallHeaderGap * scale)
            if content.figure != nil || content.loads { captionLine.padding(.top, BoardLayout.tallCaptionGap * scale) }
            Spacer(minLength: 0)
            // The Disk's coloured bar in place of its dots (D323).
            if let bar = content.diskBar { BoardDiskBarView(bar: bar, ink: quietInk, paired: true) } else { tallFoot }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// The figure's row, which ends in Smart Clean's round button. With no figure (a first scan, a failed one) the row says the state.
    private var tallFigure: some View {
        HStack(spacing: BoardLayout.gap * scale) {
            Group {
                if content.figure != nil || content.loads { valueSlot } else { captionLine }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let graphic = content.graphic, content.hasRoundButton { BoardTileGraphic(graphic: graphic, emphasis: content.emphasis) }
        }
        .frame(height: BoardLayout.tallFigure * scale)
    }

    @ViewBuilder private var tallFoot: some View {
        // A figure kept while a scan runs or after one failed has nothing to stand on; one from before this launch is gray with its rows (D353).
        if let foot = content.loadingFoot {
            BoardTileLoadingFoot(foot: foot)
        } else if let detail = content.detail, !content.dimmed || content.fromLastScan {
            BoardTileDetail(detail: detail, ink: tinted ? Theme.Look.Board.readyInk : Theme.Look.Board.label, quiet: captionInk)
                .opacity(content.fromLastScan ? Theme.Look.Board.dimmedFigure : 1)
                .frame(maxWidth: .infinity, alignment: .leading)
                // Over a running measurement's or update's bar.
                .padding(.bottom, content.progress == nil ? 0 : (BoardLayout.bar + BoardLayout.gap) * scale)
        }
    }

    /// The last hour runs from edge to edge along a tall tile's foot, under its corners.
    @ViewBuilder private var tallChart: some View {
        if content.tall, case .chart(let line)? = content.detail, !content.dimmed {
            LookLineChart(line: line, color: Theme.Look.Board.cpu, format: { _ in "" }, showsLiveDot: false)
                // The chart keeps room for its live dot, which is not drawn here.
                .padding(.trailing, -LookLiveDot.size / 2)
                .frame(height: BoardLayout.tallChart * scale)
                .clipShape(UnevenRoundedRectangle(bottomLeadingRadius: Theme.Look.Board.tileRadius * scale,
                                                  bottomTrailingRadius: Theme.Look.Board.tileRadius * scale, style: .continuous))
                .allowsHitTesting(false)
        }
    }

    /// The Disk over its coloured bar (D323): the whole disk's size across from the label, the week's change across from the figure, then
    /// the bar and the names of its largest parts. While a measurement runs its words take the names' place.
    private func diskReading(_ bar: BoardDiskBar) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: BoardLayout.gap * scale) {
                contextRow
                Spacer(minLength: 0)
                if let caption = content.captionText {
                    Text(caption).font(.scaled(.micro, by: scale)).foregroundStyle(quietInk).lineLimit(1).fixedSize()
                }
            }
            HStack(alignment: .lastTextBaseline, spacing: BoardLayout.gap * scale) {
                valueSlot
                Spacer(minLength: 0)
                if let change = bar.change {
                    Text(change).font(.scaled(.micro, .value, by: scale)).foregroundStyle(Theme.Look.Board.value).numerals().lineLimit(1).fixedSize()
                }
            }
            Spacer(minLength: 0)
            BoardDiskBarView(bar: bar, ink: quietInk)
        }
    }

    /// A door (D251): a tool with no figure to show is no reading. Its glyph large and centred, its label under it, then where it stands
    /// (`not scanned yet`, `scanned 9 days ago`, `scan stopped`); a click opens its sheet, which holds Scan (D94).
    private var door: some View {
        VStack(spacing: Theme.Space.s2 * scale) {
            BoardDoorGlyph(glyph: content.glyph)
            VStack(spacing: 0) {
                labelText
                if let text = content.captionText {
                    ViewThatFits(in: .horizontal) {
                        ForEach(BoardCaptionTry.all([text, content.shortCaption], steps: size.captionSteps)) { doorCaption($0.words, step: $0.step) }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func doorCaption(_ text: String, step: TypeScale.Step) -> some View {
        Text(text).font(.scaled(step, by: scale)).foregroundStyle(quietInk).lineLimit(1).fixedSize()
    }

    /// The 14 pt glyph, then the label on one line (D11): a label never wraps; only a name the app does not choose (`labelMayCut`) is
    /// marked `mayCutOff()`, so `check-scene-text.py` still catches accidental cuts on app-chosen labels.
    private var contextRow: some View {
        HStack(spacing: BoardLayout.glyphGap * scale) {
            BoardGlyph(glyph: content.glyph).frame(width: BoardLayout.glyph * scale, height: BoardLayout.glyph * scale)
            if content.labelMayCut {
                labelText.mayCutOff()
            } else {
                labelText
            }
            if content.low { AgentsSheetWarning() }
            if let age = content.limit?.age {
                Spacer(minLength: 0)
                Text(age).font(.scaled(.micro, by: scale)).foregroundStyle(Theme.Look.Board.caption).fixedSize()
            }
            // The menu bar keeps its own severity symbols (M14).
            if content.severity != .normal {
                Image(systemName: content.severity.symbol).font(.icon(.micro, by: scale)).foregroundStyle(content.severity.lookInk)
                    .accessibilityHidden(true)
            }
            if let sessions = content.sessions {
                Spacer(minLength: 0)
                sessionsMark(sessions)
            }
        }
    }

    /// `1 working` beside a green dot, `2 idle` beside an empty one (M32).
    private func sessionsMark(_ mark: BoardTileContent.SessionsMark) -> some View {
        HStack(spacing: Theme.Space.s1) {
            Group {
                if mark.working {
                    Circle().fill(Theme.Look.Board.cleanable)
                } else {
                    Circle().strokeBorder(Theme.Look.Board.caption, lineWidth: 1)
                }
            }
            .frame(width: BoardLayout.captionDot * scale, height: BoardLayout.captionDot * scale)
            Text(mark.words).font(.scaled(.micro, by: scale)).foregroundStyle(Theme.Look.Board.label).fixedSize()
        }
    }

    /// A limit's reset at the end of its caption's line (M32): the arrow stands for "resets", which its tooltip and VoiceOver say.
    private func resetMark(_ time: String) -> some View {
        HStack(spacing: Theme.Space.s1) {
            Image(systemName: "arrow.clockwise").font(.icon(.micro, by: scale))
            Text(time).font(.scaled(.micro, by: scale)).monospacedDigit()
        }
        .foregroundStyle(quietInk).fixedSize()
        .help("Resets \(time)")
    }

    private var labelText: some View {
        Text(content.label).font(.scaled(.caption, BoardLayout.labelWeight, by: scale))
            .foregroundStyle(ready ? Theme.Look.Board.readyInk : Theme.Look.Board.tileLabel).lineLimit(1)
            .allowsTightening(true)
    }

    /// The value, or the `Scan` pill; a hidden figure keeps the slot's height when there is neither.
    private var valueSlot: some View {
        // On a tall tile a figure at any step is centred on its row, as the round button is.
        ZStack(alignment: content.tall ? .leading : .bottomLeading) {
            Text(verbatim: "0").font(content.tall ? .scaled(BoardFigure.leadStep, .title, by: scale) : figureFont).hidden()
            if content.loads {
                LoadingFigure(step: content.tall ? BoardFigure.leadStep : .figure, scale: scale,
                              width: content.tall ? BoardLayout.Loading.tallFigure : BoardLayout.Loading.figure)
            }
            if let figure = content.figure, content.barShare != nil, !BoardLayout.limitCaptionUnder {
                // A limit: the caption follows the value on its baseline, and the bar takes the caption's line.
                fitting { step, _ in
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s1) {
                        figureText(figure, step: step).foregroundStyle(valueColor)
                        if let caption = content.captionText {
                            Text(caption).font(.scaled(.micro, by: scale)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1)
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

    /// The caption, or the state's words, in Stitch's 10 px fine print (`micro`, D41), on a large tile at the largest step that fits (D311); `Scan failed` follows a small orange triangle
    /// (D38). One line, so every value sits on the strip's baseline; only a missing tool's words may take a second line, upward,
    /// in a tile with no value.
    private var captionLine: some View {
        ZStack(alignment: .leading) {
            Text(verbatim: " ").font(.scaled(captionSteps[0], by: scale)).hidden()
            if content.loads {
                LoadingFigure(step: captionSteps[0], scale: scale, width: content.tall ? BoardLayout.Loading.tallCaption : BoardLayout.Loading.caption)
            } else if let share = content.barShare, !BoardLayout.limitCaptionUnder {
                BoardBar(share: share)
            } else if let text = content.captionText {
                // The whole caption when it fits the tile; else its short form (D47: a scan's age goes to the popover); else constrained to the tile's width so a long string never bleeds outside the tile.
                ViewThatFits(in: .horizontal) {
                    ForEach(BoardCaptionTry.all([withChange(text), text, content.middleCaption, content.shortCaption], steps: captionSteps)) { captionRow($0.words, step: $0.step) }
                    captionRow(content.shortCaption ?? text, step: content.state.wraps ? size.wrappedStep : .micro, naturalWidth: false)
                }
            }
        }
    }

    /// A large Disk's caption ends in the week's change (`of 494.4 GB · 18.6 GB used this week`), a step smaller where it is long; VoiceOver has words of its own.
    private func withChange(_ caption: String) -> String? {
        content.tall ? content.diskBar?.change.map { "\(caption) · \($0)" } : nil
    }

    private func captionRow(_ text: String, step: TypeScale.Step, naturalWidth: Bool = true) -> some View {
        HStack(spacing: Theme.Space.s1) {
            if case .failed = content.state {
                Image(systemName: Severity.warning.symbol).font(.icon(.micro, by: scale)).foregroundStyle(Theme.Look.Board.warning)
            }
            if content.captionDates { Image(systemName: "clock").font(.icon(.micro, by: scale)).foregroundStyle(captionInk) }
            Text(text).font(.scaled(step, by: scale)).foregroundStyle(captionInk)
                .lineLimit(content.state.wraps ? 2 : 1)
                .fixedSize(horizontal: naturalWidth && !content.state.wraps, vertical: true)
        }
    }

    private var figureFont: Font { .scaled(.figure, .title, by: scale) }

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
            if content.lead || content.tall { value(BoardFigure.leadStep, nil).fixedSize() }
            value(BoardFigure.steps[0], nil).fixedSize()
            value(BoardFigure.steps[1], nil).fixedSize()
            value(BoardFigure.steps[2], nil).fixedSize()
            // `Nothing to clean` beside the round button.
            if content.tall, content.hasRoundButton { value(.heading, nil).fixedSize() }
            if let compact = content.compactFigure { value(BoardFigure.steps[2], compact).fixedSize() }
        }
    }

    /// A number in SF Pro Rounded, a word (`Normal`) in SF Pro (D41). A size's unit (`12.1 GB`) and the words around it (`up to`,
    /// `found`, `max`) take the step's unit step, as every figure with a unit does (`TypeScale.Step.unit`), so only the number is large
    /// and a 1x tile holds it (D250).
    private func figureText(_ figure: String, step: TypeScale.Step) -> Text {
        let font: Font = .scaled(step, .title, by: scale)
        guard figure.contains(where: \.isNumber) else { return Text(figure).font(font) }
        if let split = BoardFigure.split(figure) {
            // A toned value keeps its words in the label's ink, so the tone marks the number (menu bar spec, round 3 fixes).
            func small(_ words: String) -> Text {
                let text = Text(words).font(.scaled(step.unit, .value, by: scale))
                return content.severity == .normal && !content.low ? text : text.foregroundColor(Theme.Look.Board.label)
            }
            return small(split.lead) + Text(split.number).font(font).numerals() + small(split.unit)
        }
        return Text(figure).font(font).numerals()
    }
}

/// The round button's own circle, as the area a click counts in (D265).
private struct BoardButtonArea: Shape {
    let scale: CGFloat

    func path(in rect: CGRect) -> Path {
        let tile = CGSize(width: rect.width / scale, height: rect.height / scale)
        return Path(ellipseIn: BoardLayout.buttonFrame(in: tile).applying(CGAffineTransform(scaleX: scale, y: scale)).offsetBy(dx: rect.minX, dy: rect.minY))
    }
}

/// A door's glyph (D251): the tile's own, large. A symbol at the large icon step; an app's icon in a box the symbol's size, as the 14 pt
/// box holds it beside a small symbol (D12, D228).
private struct BoardDoorGlyph: View {
    let glyph: BoardTileContent.Glyph
    @Environment(\.boardTileSize) private var size

    var body: some View {
        switch glyph {
        case .symbol(let name):
            symbol(name)
        case .app(let bundleID, let fallback):
            if let image = BoardAppIcon.image(bundleID) {
                Image(nsImage: image).resizable().interpolation(.high).frame(width: BoardLayout.doorIcon * size.scale, height: BoardLayout.doorIcon * size.scale)
            } else {
                symbol(fallback)
            }
        case .ring, .tool, .broom:
            // No door draws these (CLEAN's tools take a symbol or an app); the 14 pt glyph keeps any other tile honest.
            BoardGlyph(glyph: glyph).frame(width: BoardLayout.glyph * size.scale, height: BoardLayout.glyph * size.scale)
        }
    }

    private func symbol(_ name: String) -> some View {
        Image(systemName: name).font(.icon(.large, .value, by: size.scale)).foregroundStyle(Theme.Look.Board.value)
    }
}

/// The context row's glyph: a white SF Symbol, Smart Clean's broom at the same size and weight, or the ring (D12, D18).
private struct BoardGlyph: View {
    let glyph: BoardTileContent.Glyph
    @Environment(\.boardTileSize) private var size

    var body: some View {
        switch glyph {
        case .symbol(let name):
            Image(systemName: name).font(.icon(.small, .value, by: size.scale)).foregroundStyle(Theme.Look.Board.value)
        case .ring(let tone, let level):
            BoardRingGlyph(tone: tone, level: level)
        case .tool(let tool):
            ToolLogo(tool: tool, size: BoardLayout.glyphMark * size.scale)
        case .broom:
            BroomGlyph(icon: .small, weight: TypeScale.weight(.value), by: size.scale).foregroundStyle(Theme.Look.Board.value)
        case .app(let bundleID, let fallback):
            if let image = BoardAppIcon.image(bundleID) {
                Image(nsImage: image).resizable().interpolation(.high).frame(width: BoardLayout.glyph * size.scale, height: BoardLayout.glyph * size.scale)
            } else {
                Image(systemName: fallback).font(.icon(.small, .value, by: size.scale)).foregroundStyle(Theme.Look.Board.value)
            }
        }
    }
}

/// CPU's and Memory's 12 pt ring in the 14 pt glyph box (D18): the level in the reading's tone from the top, clockwise, with round caps,
/// over a `tileTrack` gray. No value inside it.
struct BoardRingGlyph: View {
    let tone: BoardRingTone
    let level: Double?
    @Environment(\.boardTileSize) private var size

    var body: some View {
        let line = BoardLayout.ringLine * size.scale, inset = line / 2
        ZStack {
            Circle().inset(by: inset).stroke(Theme.Look.Board.tileTrack, lineWidth: line)
            if let level, level > 0 {
                Circle().inset(by: inset).trim(from: 0, to: min(level, 1))
                    .stroke(color, style: StrokeStyle(lineWidth: line, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }
        }
        // Drawn at the symbols' optical size, centred in the 14 pt glyph box.
        .frame(width: BoardLayout.glyphMark * size.scale, height: BoardLayout.glyphMark * size.scale)
        .frame(width: BoardLayout.glyph * size.scale, height: BoardLayout.glyph * size.scale)
        .accessibilityHidden(true)
    }

    private var color: Color {
        switch tone {
        case .cpu: Theme.Look.Board.cpu
        case .memory: Theme.Look.Board.memory
        }
    }
}

/// What stands behind a tall tile's figure (D350): decoration to VoiceOver, which hears it in the tile's own words (`spokenDetail`).
private struct BoardTileDetail: View {
    let detail: BoardTileContent.Detail
    /// The words' ink, and the symbols': white on the blue tile.
    let ink: Color
    let quiet: Color
    @Environment(\.boardTileSize) private var size

    private var scale: CGFloat { size.scale }

    var body: some View {
        switch detail {
        case .rows(let rows):
            // Every row takes the smaller step, then the narrower gaps, where one does not fit: a row wider than the tile would push the round
            // button and the sizes past its inset. A name is cut only when nothing else is left to give.
            ViewThatFits(in: .horizontal) {
                list(rows, step: .caption, gap: BoardLayout.tallRowGap)
                list(rows, step: .micro, gap: BoardLayout.tallRowGap)
                list(rows, step: .micro, gap: BoardLayout.barGap)
                list(rows, step: .micro, gap: BoardLayout.barGap, cuts: true)
            }
        case .dots(let used):
            BoardDotGrid(used: used, columns: BoardLayout.tallDotColumns, fills: true)
        case .limits(let limits):
            VStack(alignment: .leading, spacing: BoardLayout.gap * scale) {
                ForEach(Array(limits.enumerated()), id: \.offset) { index, limit in
                    VStack(spacing: BoardLayout.barGap * scale) {
                        HStack(spacing: Theme.Space.s2) {
                            Text(limit.window ?? "")
                            Spacer(minLength: 0)
                            // The first limit's share is the tile's figure, so its row says when it resets. The figure's caption says that
                            // every share here is what is left.
                            if index > 0 {
                                Text("\(limit.percentLeft)%").numerals().fixedSize().help(["\(limit.percentLeft)% left", limit.runsOut.map { "out ~\($0)" }].compactMap { $0 }.joined(separator: ", "))
                            } else {
                                time(limit)
                            }
                        }
                        // The first limit's warning is the figure's own (D259).
                        .font(.scaled(.micro, by: scale)).foregroundStyle(index > 0 && limit.isLow ? Theme.Look.Board.warning : ink).lineLimit(1)
                        BoardBar(share: limit.share, projected: limit.runsOut != nil)
                    }
                }
            }
        case .apps(let paths):
            VStack(alignment: .leading, spacing: BoardLayout.tallIconGap * scale) {
                ForEach(Array(stride(from: 0, to: paths.count, by: BoardLayout.tallIconColumns)), id: \.self) { start in
                    let line = Array(paths[start..<min(start + BoardLayout.tallIconColumns, paths.count)])
                    HStack(spacing: 0) {
                        // Empty places keep a short line's icons in their columns.
                        ForEach(0..<BoardLayout.tallIconColumns, id: \.self) { column in
                            Group {
                                if column < line.count { Image(nsImage: InstalledAppIcons.icon(for: line[column])).resizable().interpolation(.high) } else { Color.clear }
                            }
                            .frame(width: BoardLayout.tallIcon * scale, height: BoardLayout.tallIcon * scale)
                            if column < BoardLayout.tallIconColumns - 1 { Spacer(minLength: 0) }
                        }
                    }
                }
            }
        case .chart:
            // Drawn behind the words (`tallChart`).
            EmptyView()
        }
    }

    /// The reset as its symbol and the clock time; a projected run-out, the rarer and worse news, keeps its word.
    @ViewBuilder private func time(_ limit: BoardAgents.Limit) -> some View {
        if limit.runsOut == nil, let resets = limit.resets {
            HStack(spacing: BoardLayout.barGap * scale) {
                Image(systemName: "arrow.clockwise").font(.icon(.micro, by: scale)).foregroundStyle(quiet)
                Text(resets).numerals().fixedSize()
            }
            .help("Resets \(resets)")
        } else if let time = limit.time {
            Text(time).numerals().fixedSize()
        }
    }

    private func list(_ rows: [BoardTileContent.Row], step: TypeScale.Step, gap: CGFloat, cuts: Bool = false) -> some View {
        VStack(spacing: BoardLayout.tallRowGap * scale) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack(spacing: 0) {
                    Image(systemName: row.symbol).font(.icon(.small, by: scale)).foregroundStyle(quiet)
                        .frame(width: BoardLayout.glyph * scale, height: BoardLayout.glyph * scale)
                        .padding(.trailing, gap * scale)
                    Text(row.name).font(.scaled(step, by: scale)).fixedSize(horizontal: !cuts, vertical: true).mayCutOff()
                    Spacer(minLength: gap * scale)
                    Text(row.amount).font(.scaled(step, .value, by: scale)).numerals().fixedSize()
                }
                .foregroundStyle(ink).lineLimit(1)
            }
        }
    }
}

/// A tile's one graphic, trailing its value group.
private struct BoardTileGraphic: View {
    let graphic: BoardTileContent.Graphic
    let emphasis: BoardTileContent.Emphasis
    @Environment(\.boardTileSize) private var size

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
            BoardDotGrid(used: used).padding(.bottom, BoardLayout.captionDescent(size))
        case .halfDots(let used):
            BoardDotGrid(used: used, dot: BoardLayout.halfDot, gap: BoardLayout.halfDotGap)
                .padding(.bottom, BoardLayout.captionDescent(size))
        case .go:
            // Decoration: the whole tile is the button, so the arrow takes no focus of its own.
            Image(systemName: "arrow.right").font(.icon(.small, .value, by: size.scale))
                .foregroundStyle(emphasis == .ready ? Theme.Look.Board.readyFill : Theme.Look.Board.value)
                .frame(width: BoardLayout.goButton * size.scale, height: BoardLayout.goButton * size.scale)
                .background(goFill, in: Circle())
                .accessibilityHidden(true)
        case .stop:
            // Drawn only: the tile takes the click here and nowhere else (`BoardButtonArea`, D265), and is the one control for the keys.
            Image(systemName: "stop.fill").font(.icon(.small, .value, by: size.scale)).foregroundStyle(Theme.Look.Board.value)
                .frame(width: BoardLayout.goButton * size.scale, height: BoardLayout.goButton * size.scale)
                .background(Theme.Look.Board.stopFill, in: Circle())
                .accessibilityHidden(true)
        case .rescan:
            Image(systemName: "arrow.clockwise").font(.icon(.small, .value, by: size.scale)).foregroundStyle(Theme.Look.Board.value)
                .frame(width: BoardLayout.goButton * size.scale, height: BoardLayout.goButton * size.scale)
                .background(Theme.Look.Board.stopFill, in: Circle())
                .accessibilityHidden(true)
        case .line(let line):
            // A picture of the last hour: the tile says the rates, so the line has no tooltip of its own.
            LookLineChart(line: line, color: Theme.Look.Board.label, format: { _ in "" }, showsLiveDot: false)
                .frame(width: BoardLayout.line.width * size.scale, height: BoardLayout.line.height * size.scale)
                .allowsHitTesting(false)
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
    @Environment(\.boardTileSize) private var size

    var body: some View {
        let bar = BoardLayout.bar * size.scale
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.Look.Board.tileTrack).frame(height: bar)
                let end = geometry.size.width * min(max(share, 0), 1)
                Capsule().fill(Theme.Look.Board.value).frame(width: end, height: bar)
                if projected {
                    // As on the Agents page, the mark is at the share left. Leave 1 pt of clear tile on each side.
                    Theme.Look.Board.warning.frame(width: 2, height: bar + 4)
                        .padding(.horizontal, BoardLayout.barMarkClear).background(Theme.Look.Board.tile)
                        .offset(x: end - 2)
                }
            }
            .frame(height: bar)
        }
        .frame(height: bar)
        .accessibilityHidden(true)
    }
}

/// Smart Clean's found total as one full green bar (D56): a part for each of its largest groups and one for the rest, 2 pt apart, round ends;
/// white on the blue tile (D271).
private struct BoardSegmentBar: View {
    let shares: [Double]
    /// The parts drawn whole; nil for all of them.
    let solid: Int?
    let color: Color
    @Environment(\.boardTileSize) private var size

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: BoardLayout.segmentGap * size.scale) {
                ForEach(Array(BoardLayout.segmentWidths(shares, width: geometry.size.width / size.scale).enumerated()), id: \.offset) { index, width in
                    Capsule().fill(color).frame(width: width * size.scale).opacity(solid.map { index >= $0 } == true ? Theme.Look.Board.fadedPart : 1)
                }
            }
        }
        .frame(height: BoardLayout.bar * size.scale)
        .accessibilityHidden(true)
    }
}

/// The startup disk's dots: one per 2% of the disk, used ones white first, row by row, the rest at 14% white.
private struct BoardDotGrid: View {
    let used: Int
    var dot = BoardLayout.dot
    var gap = BoardLayout.dotGap
    var columns = BoardLayout.dotColumns
    /// The columns spread over the room there is, and the rows keep their gap.
    var fills = false
    @Environment(\.boardTileSize) private var size

    var body: some View {
        let rows = BoardLayout.dotRows
        let dot = dot * size.scale, gap = gap * size.scale
        let step = dot + gap
        Canvas { context, room in
            let across = fills ? (room.width - dot) / CGFloat(columns - 1) : step
            for index in 0..<(columns * rows) {
                let rect = CGRect(x: CGFloat(index % columns) * across, y: CGFloat(index / columns) * step, width: dot, height: dot)
                context.fill(Path(ellipseIn: rect), with: .color(index < used ? Theme.Look.Board.usedDot : Theme.Look.Board.freeDot))
            }
        }
        .frame(width: fills ? nil : CGFloat(columns) * step - gap, height: CGFloat(rows) * step - gap)
        .accessibilityHidden(true)
    }
}

/// The Disk tile's bar (D323), the Disk sheet's own a size smaller, and the names of its largest parts: as many as fit on one line. A picture:
/// the tile takes the click and says the names.
private struct BoardDiskBarView: View {
    let bar: BoardDiskBar
    let ink: Color
    /// The names stand two on a line, on the large tile (D350), which holds all four.
    var paired = false
    @Environment(\.boardTileSize) private var size

    var body: some View {
        let scale = size.scale
        VStack(alignment: .leading, spacing: BoardLayout.barGap * scale) {
            if paired, bar.measuring == nil, let age = bar.age { dated(LastScanLook.breakdown(age), scale: scale) }
            LookStackedBar(segments: bar.parts.map { part in
                LookStackedBar.Segment(name: part.name, value: "", share: part.share, color: BoardDiskSheetView.color(part.fill),
                                       hatched: part.fill == .hatched)
            }, gap: BoardLayout.sheetBarGap * scale)
            .frame(height: BoardLayout.sheetBar * scale)
            .opacity(bar.old ? Theme.Look.Board.dimmedFigure : 1)
            ZStack(alignment: .topLeading) {
                // Its lines stay without a name in them, so nothing over them moves when a first measurement ends.
                VStack(spacing: BoardLayout.barGap * scale) {
                    ForEach(0..<(paired ? 2 : 1), id: \.self) { _ in Text(verbatim: " ").font(.scaled(.micro, by: scale)) }
                }
                .hidden()
                if let words = bar.measuring {
                    Text(words).font(.scaled(.micro, by: scale)).foregroundStyle(ink).numerals().lineLimit(1).fixedSize()
                } else if paired, !bar.legend.isEmpty {
                    ViewThatFits(in: .horizontal) {
                        ForEach(Array((0..<bar.legend.count).reversed()), id: \.self) { last in
                            pairs(bar.legend.prefix(last + 1), scale: scale)
                        }
                    }
                    .opacity(bar.old ? Theme.Look.Board.dimmedFigure : 1)
                } else if !bar.legend.isEmpty {
                    HStack(spacing: BoardLayout.gap * scale) {
                        ViewThatFits(in: .horizontal) {
                            ForEach(Array((0..<bar.legend.count).reversed()), id: \.self) { last in
                                names(bar.legend.prefix(last + 1), scale: scale)
                            }
                        }
                        .opacity(bar.old ? Theme.Look.Board.dimmedFigure : 1)
                        if let age = bar.age {
                            Spacer(minLength: 0)
                            dated(age, scale: scale)
                        }
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// `Not measured` is a square in the bar's stripes, half as wide so they show at this size: a dot of any kind reads as a group.
    @ViewBuilder private func dot(_ fill: BoardDiskSheet.Part.Fill, scale: CGFloat) -> some View {
        if fill == .hatched {
            let shape = RoundedRectangle(cornerRadius: Theme.Radius.swatch / 2 * scale)
            shape.fill(Theme.Look.well).overlay {
                DiagonalHatch(color: BoardDiskSheetView.color(fill), lineWidth: Theme.LookSize.hatchLine / 2 * scale, step: Theme.LookSize.hatchStep / 2 * scale)
                    .clipShape(shape)
            }
        } else {
            Circle().fill(BoardDiskSheetView.color(fill))
        }
    }

    /// When the split was measured, after a clock.
    private func dated(_ words: String, scale: CGFloat) -> some View {
        HStack(spacing: Theme.Space.s1 * scale) {
            Image(systemName: "clock").font(.icon(.micro, by: scale))
            Text(words).font(.scaled(.micro, by: scale)).numerals().lineLimit(1).fixedSize()
        }
        .foregroundStyle(Theme.Look.Board.label)
    }

    private func names(_ parts: ArraySlice<BoardDiskBar.Part>, scale: CGFloat) -> some View {
        HStack(spacing: BoardLayout.gap * scale) {
            ForEach(Array(parts)) { name($0, scale: scale) }
        }
        .fixedSize()
    }

    private func name(_ part: BoardDiskBar.Part, scale: CGFloat) -> some View {
        HStack(spacing: Theme.Space.s1 * scale) {
            dot(part.fill, scale: scale).frame(width: BoardLayout.captionDot * scale, height: BoardLayout.captionDot * scale)
            Text(part.name).font(.scaled(.micro, by: scale)).foregroundStyle(ink).lineLimit(1)
        }
    }

    /// Two columns, half the tile each; a long name (`Other Users & Shared`) moves the second one over, and no name is cut.
    private func pairs(_ parts: ArraySlice<BoardDiskBar.Part>, scale: CGFloat) -> some View {
        let half = (BoardLayout.Width.two.points - 2 * BoardLayout.tallInset - BoardLayout.gap) / 2
        return Grid(alignment: .leading, horizontalSpacing: BoardLayout.gap * scale, verticalSpacing: BoardLayout.barGap * scale) {
            ForEach(Array(stride(from: 0, to: parts.count, by: 2)), id: \.self) { start in
                GridRow {
                    name(parts[start], scale: scale).frame(minWidth: half * scale, alignment: .leading)
                    if start + 1 < parts.count { name(parts[start + 1], scale: scale) }
                }
            }
        }
        .fixedSize()
    }
}

/// A strip (D10): it hugs its tiles with 10 pt padding and gaps, near black, its radius the tile's plus that padding, floating on the
/// window with a deep shadow; its label sits above its left edge, level with the first tile, upper case and tracked.
struct BoardStrip<Tiles: View>: View {
    /// Nil for the menu bar popover's one strip, which has no label and holds several rows (menu bar spec M10): the caller passes the
    /// rows as one view.
    let label: String?
    /// `tiles` is one `BoardGridTiles`, which places them itself.
    var grid = false
    @ViewBuilder let tiles: Tiles
    @Environment(\.boardTileSize) private var size

    var body: some View {
        let scale = size.scale
        VStack(alignment: .leading, spacing: BoardLayout.labelGap * scale) {
            if let label {
                Text(label.uppercased())
                    .font(.scaled(.caption, .value, by: scale))
                    .tracking(TypeScale.Step.caption.points * BoardLayout.labelTracking * scale)
                    .foregroundStyle(Theme.Look.Board.caption)
                    .lineLimit(1)
                    .padding(.leading, BoardLayout.stripPadding * scale)
                    .accessibilityAddTraits(.isHeader)
            }
            Group { if grid { tiles } else { BoardTileLine { tiles } } }
                .padding(BoardLayout.stripPadding * scale)
                .boardStripSurface(scale: scale)
        }
        .fixedSize()
        .accessibilityElement(children: .contain)
    }
}

/// A strip's tiles from the left; with the tabs they go on under the first line where they would pass four units (`BoardLayout.stripRoom`).
struct BoardTileLine<Tiles: View>: View {
    @ViewBuilder let tiles: Tiles
    @Environment(\.boardTileSize) private var size

    var body: some View {
        if size == .large {
            BoardTileFlow(size: size) { tiles }
        } else {
            HStack(alignment: .top, spacing: BoardLayout.gap) { tiles }
        }
    }
}

/// A page's tiles where `BoardGrid.place` put them (D350): `tile` draws each at its size, with its line's lane for a bar.
struct BoardGridTiles<Tile: View>: View {
    let placed: [BoardGrid.Placed]
    @ViewBuilder let tile: (BoardTileContent) -> Tile
    @Environment(\.boardTileSize) private var size

    var body: some View {
        BoardGridLayout(frames: placed.map(\.frame), scale: size.scale) {
            ForEach(placed) { place in tile(place.tile).environment(\.boardBarLane, place.lane) }
        }
    }
}

private struct BoardGridLayout: Layout {
    let frames: [CGRect]
    let scale: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let all = frames.reduce(CGRect.zero) { $0.union($1) }
        return CGSize(width: all.width * scale, height: all.height * scale)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, frames) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX * scale, y: bounds.minY + frame.minY * scale), proposal: .unspecified)
        }
    }
}

private struct BoardTileFlow: Layout {
    let size: BoardTileSize

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let all = frames(subviews).reduce(CGRect.zero) { $0.union($1) }
        return all.size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, frames(subviews)) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: .unspecified)
        }
    }

    private func frames(_ subviews: Subviews) -> [CGRect] {
        BoardLayout.tileFrames(subviews.map { $0.sizeThatFits(.unspecified).width / size.scale }, room: BoardLayout.stripRoom, size: size)
    }
}

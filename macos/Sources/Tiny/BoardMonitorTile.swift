import SwiftUI

// A Monitor tile in grains (spec 2026-12-13-widget-board, D362): a white icon and a name, one rounded figure with a small gray unit and at
// most a few words beside it, and the tile's mark along its foot. What it leaves out shows under the pointer.
// `BoardTile` keeps the click, the focus, the hover, the ring and VoiceOver's words around it.
//
// Public API
//   GrainTileFace(content:)   what stands inside the tile's insets

struct GrainTileFace: View {
    let content: BoardTileContent
    @Environment(\.boardTileSize) private var size

    private var scale: CGFloat { size.scale }
    private var wide: Bool { content.width != .one }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            label
            figureRow.padding(.top, (content.tall ? BoardLayout.tallHeaderGap : Theme.Space.s1) * scale)
            caption
            mark.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading).padding(.top, BoardLayout.Grain.chartGap * scale)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .help(content.aside != nil && content.figure != nil ? content.captionText ?? "" : "")
    }

    private var label: some View {
        HStack(spacing: BoardLayout.glyphGap * scale) {
            glyph.frame(width: BoardLayout.glyph * scale, height: BoardLayout.glyph * scale)
            if content.labelMayCut { name.mayCutOff() } else { name }
            if let age = content.limit?.age {
                Spacer(minLength: 0)
                Text(age).font(.scaled(.micro, by: scale)).foregroundStyle(Theme.Look.Board.caption).fixedSize()
            }
        }
    }

    /// A tool's mark is as white as the symbols beside it (D362).
    @ViewBuilder private var glyph: some View {
        if case .tool(let tool) = content.glyph {
            ToolLogo(tool: tool, size: BoardLayout.glyphMark * scale, tinted: false).foregroundStyle(Theme.Look.Board.value)
        } else {
            BoardGlyph(glyph: content.glyph)
        }
    }

    private var name: some View {
        Text(content.label).font(.scaled(.caption, .title, by: scale)).foregroundStyle(Theme.Look.Board.value).lineLimit(1).allowsTightening(true)
    }

    @ViewBuilder private var figureRow: some View {
        let steps: [TypeScale.Step] = content.tall ? [.hero, .total, .figure, .title] : [.figure, .title, .subfigure, .heading]
        if content.loads {
            LoadingFigure(step: steps[0], scale: scale, width: content.tall ? BoardLayout.Loading.tallFigure : BoardLayout.Loading.figure)
        } else if let figure = content.figure {
            // The number stays white in warning too: the mark beside it says so.
            ViewThatFits(in: .horizontal) {
                // A limit's time is worth a figure one step smaller, before it goes.
                // One list: `ViewThatFits` stops the app when two of its children share an ID.
                ForEach(steps.prefix(2).map { RowTry(step: $0, whole: true) } + steps.map { RowTry(step: $0, whole: false) }, id: \.self) {
                    row(figure, step: $0.step, whole: $0.whole)
                }
            }
        } else if let words = content.captionText {
            Text(words).font(.scaled(.lead, .title, by: scale)).foregroundStyle(Theme.Look.Board.value).lineLimit(2).fixedSize(horizontal: false, vertical: true)
        }
    }

    private struct RowTry: Hashable {
        let step: TypeScale.Step
        let whole: Bool
    }

    /// The figure and what stands beside it, each at its full width: a stack shares its room before it knows what each needs, and cut the
    /// reset where all fit. Without `whole` it leaves out when a limit resets, which its popover says too.
    private func row(_ figure: String, step: TypeScale.Step, whole: Bool) -> some View {
        let aside = content.aside
        return HStack(alignment: .firstTextBaseline, spacing: BoardLayout.gap * scale) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s1 * scale) {
                if aside?.up != nil { arrow("arrow.down") }
                number(figure, step: step)
                if aside?.charges == true {
                    Image(systemName: "bolt.fill").font(.icon(.small, by: scale)).foregroundStyle(Theme.Look.Board.value)
                }
            }
            .fixedSize()
            if let up = aside?.up {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s1 * scale) {
                    arrow("arrow.up")
                    number(up, step: step)
                }
                .fixedSize()
            }
            if content.low { warning.fixedSize() }
            if content.limit != nil, !content.tall, let words = aside?.words { line(words, step: .caption).fixedSize() }
            if whole, !content.tall, aside?.resets != nil || aside?.runsOut != nil {
                Spacer(minLength: 0)
                HStack(spacing: Theme.Space.s1 * scale) {
                    if aside?.resets != nil { Image(systemName: "arrow.clockwise").font(.icon(.micro, by: scale)) }
                    Text(aside?.resets ?? aside?.runsOut ?? "").font(.scaled(.micro, by: scale)).monospacedDigit()
                }
                .foregroundStyle(Theme.Look.Board.caption)
                .fixedSize()
            }
        }
        .lineLimit(1)
        .fixedSize(horizontal: false, vertical: true)
    }

    /// `18.5 of 24 GB`: with its whole beside it, a size does not write its unit twice.
    private func number(_ figure: String, step: TypeScale.Step) -> Text {
        let step = figure.contains(where: \.isNumber) ? step : wordStep(step)
        guard content.limit == nil, let whole = content.aside?.words, let split = BoardFigure.split(figure), whole.hasSuffix(split.unit) else {
            return Self.text(figure, step: step, scale: scale)
        }
        return Self.text(split.number, step: step, scale: scale)
            + Text(" \(whole)").font(.scaled(step.unit, .value, by: scale)).fontDesign(.rounded).foregroundColor(Theme.Look.Board.caption)
    }

    private func arrow(_ symbol: String) -> some View {
        Image(systemName: symbol).font(.icon(.micro, .value, by: scale)).foregroundStyle(Theme.Look.Board.caption)
    }

    /// A sentence (`No limits yet`) reads a step under a number.
    private func wordStep(_ step: TypeScale.Step) -> TypeScale.Step { step == .hero || step == .total || step == .figure ? .title : step }

    private var warning: some View {
        HStack(spacing: Theme.Space.s1 * scale) {
            Image(systemName: "exclamationmark.triangle").font(.icon(.micro, by: scale))
            // Heat runs high, not low, and its line says what that does.
            if wide, content.aside == nil, content.id != BoardMonitor.heatID { Text("Running low").font(.scaled(.micro, .value, by: scale)) }
        }
        .foregroundStyle(Theme.Look.Board.Grain.warning)
    }

    static func text(_ figure: String, step: TypeScale.Step, scale: CGFloat = 1) -> Text {
        let font = Font.scaled(step, .title, by: scale)
        func small(_ words: String) -> Text {
            Text(words).font(.scaled(step.unit, .value, by: scale)).fontDesign(.rounded).foregroundColor(Theme.Look.Board.caption)
        }
        func number(_ words: String) -> Text { Text(words).font(font).numerals().foregroundColor(Theme.Look.Board.value) }
        if let split = BoardMonitor.split(figure) { return small(split.lead) + number(split.number) + small(split.unit) }
        if figure.hasSuffix("%") { return number(String(figure.dropLast())) + small(" %") }
        return Text(figure).font(font).fontDesign(.rounded).foregroundColor(Theme.Look.Board.value)
    }

    @ViewBuilder private var caption: some View {
        if content.loads {
            LoadingFigure(step: .caption, scale: scale, width: BoardLayout.Loading.caption)
        } else if content.figure != nil, content.aside == nil, let words = content.captionText {
            ViewThatFits(in: .horizontal) {
                ForEach(BoardCaptionTry.all([words, content.shortCaption], steps: [.caption, .micro])) { line($0.words, step: $0.step).fixedSize() }
                line(content.shortCaption ?? words, step: .micro)
            }
            .padding(.top, Theme.Space.s1 * scale)
        }
    }

    private func line(_ words: String, step: TypeScale.Step) -> some View {
        Text(words).font(.scaled(step, by: scale)).monospacedDigit().foregroundStyle(Theme.Look.Board.caption).lineLimit(1)
    }

    @ViewBuilder private var mark: some View {
        switch content.grain {
        case .chart(let line, let tone):
            GrainChart(line: line, tone: tone, pitch: (content.tall ? BoardLayout.Grain.tallPitch : BoardLayout.Grain.tilePitch) * scale).equatable()
                .frame(maxHeight: content.tall ? BoardLayout.tallChart * scale : nil)
        case .dots(let dots, let tone): GrainDotRow(dots: dots, tone: tone, scale: scale)
        case .limits(let limits): limitBars(limits)
        case .sessions(let sessions): sessionRows(sessions)
        case .bare, nil: Color.clear
        }
    }

    /// A small tile holds the bar alone, since its figure and line say the rest; a large one names each window over its bar.
    @ViewBuilder private func limitBars(_ limits: [BoardAgents.Limit]) -> some View {
        if content.tall {
            VStack(spacing: BoardLayout.gap * scale) {
                ForEach(Array(limits.enumerated()), id: \.offset) { index, limit in
                    VStack(spacing: BoardLayout.barGap * scale) {
                        HStack(spacing: Theme.Space.s2) {
                            Text(limit.window ?? "").foregroundStyle(Theme.Look.Board.value)
                            Spacer(minLength: 0)
                            // The first limit's share is the tile's figure, so its row says when it resets.
                            Text(index == 0 ? limit.time ?? "" : "\(limit.percentLeft)%").monospacedDigit().foregroundStyle(Theme.Look.Board.caption)
                        }
                        .font(.scaled(.micro, by: scale)).lineLimit(1)
                        GrainBar(share: limit.share, tone: limit.grainTone, scale: scale)
                    }
                }
            }
        } else if let limit = limits.first {
            GrainBar(share: limit.share, tone: limit.grainTone, scale: scale)
        }
    }

    /// Up to three sessions of the tool, the working ones first; a one-row tile has no room for them.
    @ViewBuilder private func sessionRows(_ sessions: [BoardAgents.Session]) -> some View {
        if content.tall {
            VStack(alignment: .leading, spacing: BoardLayout.tallRowGap * scale) {
                ForEach(sessions.filter(\.working).prefix(BoardGrid.detailRows) + sessions.filter { !$0.working }
                    .prefix(max(0, BoardGrid.detailRows - sessions.filter(\.working).count)), id: \.id) { session in
                    GrainSessionRow(session: session, scale: scale).font(.scaled(.caption, by: scale))
                }
            }
        }
    }
}

/// An open session: a dot lit while it works, its folder, and the same in a word.
struct GrainSessionRow: View {
    let session: BoardAgents.Session
    var scale: CGFloat = 1

    var body: some View {
        HStack(spacing: Theme.Space.s2) {
            GrainDotRow(dots: GrainDots(on: session.working ? 1 : 0, of: 1), tone: .plain, scale: scale)
            Text(session.label).foregroundStyle(Theme.Look.Board.value).lineLimit(1).mayCutOff()
            Spacer(minLength: 0)
            Text(session.working ? "Working" : "Idle").foregroundStyle(Theme.Look.Board.caption).fixedSize()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(session.label), \(session.working ? "working" : "idle")")
    }
}

import SwiftUI

/// The limits (AG3): one card for each window a tool reports, side by side, the first a little wider (the mock's `1.25fr 1fr 1fr`). A
/// tool whose limits are off, waiting or unavailable keeps its `LimitTile`, which carries the consent buttons; with no tool at all the
/// row holds one line, so the frame stays (BL6).
struct AgentsLimitsRow: View {
    let sources: [AgentsLimitSource]
    var act: ((AgentLimitTile.Action) -> Void)?

    private static var leadWeight: CGFloat { 1.25 }

    var body: some View {
        if sources.isEmpty {
            Text("No limits read yet").font(.scaled(.body)).foregroundStyle(Theme.Look.ink2)
                .frame(maxWidth: .infinity).frame(height: AgentsBoardGrid.limitsHeight).statsSurface()
        } else {
            WeightedRow(weights: sources.indices.map { $0 == 0 && sources.count > 1 ? Self.leadWeight : 1 }, spacing: AgentsBoardGrid.gap,
                        minimumHeight: AgentsBoardGrid.limitsHeight) {
                ForEach(sources) { cell($0) }
            }
        }
    }

    @ViewBuilder private func cell(_ source: AgentsLimitSource) -> some View {
        switch source {
        case .card(let card): AgentsLimitCard(card: card, turnOff: act.map { act in { act(.turnOff) } })
        case .tile(let tile): LimitTile(limit: tile, act: act)
        }
    }
}

/// Children side by side with widths in the ratio of `weights`, all as tall as the tallest (never under `minimumHeight`): the limits row
/// holds cards of one height, and a tile with a question in it may be taller.
private struct WeightedRow: Layout {
    let weights: [CGFloat]
    let spacing: CGFloat
    let minimumHeight: CGFloat

    private func widths(_ total: CGFloat, count: Int) -> [CGFloat] {
        let unit = (total - spacing * CGFloat(max(count - 1, 0))) / max(weights.reduce(0, +), 1)
        return weights.prefix(count).map { $0 * unit }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let total = proposal.width ?? 0
        let heights = zip(subviews, widths(total, count: subviews.count)).map { $0.sizeThatFits(ProposedViewSize(width: $1, height: nil)).height }
        return CGSize(width: total, height: max(heights.max() ?? 0, minimumHeight))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        for (subview, width) in zip(subviews, widths(bounds.width, count: subviews.count)) {
            subview.place(at: CGPoint(x: x, y: bounds.minY), anchor: .topLeading, proposal: ProposedViewSize(width: width, height: bounds.height))
            x += width + spacing
        }
    }
}

/// One limit window (AG3): the tool's logo and window, what is left (`62%`, BL12), the 6 pt bar with the run-out marker, and one line.
struct AgentsLimitCard: View {
    let card: AgentsLimitCardModel
    var turnOff: (() -> Void)?

    var body: some View {
        StatsCard {
            VStack(alignment: .leading, spacing: 13) {
                HStack(spacing: 10) {
                    ToolLogo(tool: card.tool, size: 22)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(verbatim: card.tool.displayName).font(.scaled(.lead))
                        Text(verbatim: card.windowTitle).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink2)
                    }
                    .lineLimit(1)
                    Spacer(minLength: Theme.Space.s2)
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        Text(verbatim: String(card.percentLeft)).font(.scaled(.total, .title)).numerals().tracking(-0.75)
                        Text(verbatim: AgentsLimitCardModel.figureUnit).font(.scaled(.lead, weight: .semibold)).foregroundStyle(card.isLow ? tone : Theme.Look.ink2)
                    }
                    .foregroundStyle(card.isLow ? tone : Theme.text).lineLimit(1)
                }
                LimitBar(leftShare: card.share, tool: card.tool, low: card.isLow, marker: card.runOut == nil ? nil : card.share, style: .card)
                HStack {
                    Text(verbatim: card.say).font(.scaled(.body)).monospacedDigit()
                        .foregroundStyle(card.runOut == nil ? Theme.Look.ink2 : tone).lineLimit(1)
                    Spacer(minLength: Theme.Space.s2)
                    if card.removable, let turnOff {
                        Button("Turn off", action: turnOff).buttonStyle(.handPlain).font(.scaled(.caption)).foregroundStyle(Theme.textMuted)
                    }
                }
                // Why Turn off or a setup step did not happen, as the look v2 card says it: never a press that fails in silence.
                if let note = card.note {
                    Text(note).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink2).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityElement(children: .contain).accessibilityLabel(card.spoken)
    }

    private var tone: Color { Theme.Look.critical }
}

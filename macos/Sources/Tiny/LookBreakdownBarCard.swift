import SwiftUI

// CPU's and Memory's Breakdown in look v2 (LV-C2, LV-C5, LV-P1;
// item 12). Mock, `partBar` and `legendRows` on `nCpu` and
// `nMemory`: the title with the whole quiet at its right, one stepped bar of the parts in the page's ramp, then a row per part (dot, name,
// figure, share). The parts keep the steps of their place (Apps the main tone, Agents the lightest, macOS the darkest), so one never
// changes tone as the sizes trade places; Idle and Free are `idle`. Hovering a part of the bar or its row names it: name, figure, percent.
//
// Public API
//   LookBreakdownBarCard(title:whole:breakdown:figure:showsShare:ramp:)   the card; no breakdown draws the empty track and no rows
//   LookBreakdownBarCard.steps(_:ramp:)                                   the bar's parts, from the same `LookBreakdown` the rows list

struct LookBreakdownBarCard: View {
    let title: String
    /// `(12 cores)`, `24 GB`: quiet, at the right of the title.
    let whole: String
    let breakdown: LookBreakdown?
    /// A part's figure in the card's unit: `9.8 GB`, `24%`.
    let figure: (LookBreakdown.Part) -> String
    /// Memory shows a share after the figure; CPU's figure is already one.
    var showsShare = true
    /// The category's ramp (LV-C2).
    let ramp: Theme.Look.Ramp
    @State private var lit: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            HStack(spacing: Theme.Space.s2) {
                Text(title).font(.scaled(.groupTitle, .title)).lineLimit(1)
                Spacer(minLength: 0)
                Text(whole).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
            }
            .frame(height: LookCardMetrics.titleLine)
            LookSteppedBar(steps: Self.steps(breakdown, ramp: ramp), format: { value in
                breakdown?.parts.first { $0.value == value }.map(figure) ?? ""
            }, lit: $lit)
            .padding(.vertical, Theme.Space.s1)
            if let breakdown {
                VStack(spacing: 0) {
                    ForEach(breakdown.parts) { part in row(part, in: breakdown) }
                }
            }
        }
        .lookCard(.compact)
        .accessibilityElement(children: .contain).accessibilityLabel("\(title) \(whole)")
    }

    private func row(_ part: LookBreakdown.Part, in breakdown: LookBreakdown) -> some View {
        HStack(spacing: Theme.Space.s2) {
            LookSwatch(color: LookRing.color(of: part, in: breakdown, ramp: ramp), form: .dot)
            Text(part.name).font(.scaled(.base)).foregroundStyle(Theme.Look.ink).lineLimit(1).truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
            Text(figure(part)).font(.scaled(.base, .value)).foregroundStyle(Theme.Look.ink).numerals().lineLimit(1).fixedSize()
            if showsShare {
                Text(ResourceFormat.percent(Double(part.percent))).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).numerals()
                    .lineLimit(1).fixedSize().frame(minWidth: Self.shareWidth, alignment: .trailing)
            }
        }
        .frame(height: Theme.LookSize.breakdownRow)
        .contentShape(Rectangle())
        .opacity(lit == nil || lit == part.id ? 1 : LookRing.dim)
        .onHover { inside in lit = inside ? part.id : (lit == part.id ? nil : lit) }
        .animation(reduceMotion ? nil : Theme.Motion.quick, value: lit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([part.name, figure(part), showsShare ? ResourceFormat.percent(Double(part.percent)) : nil].compactMap { $0 }.joined(separator: ", "))
    }

    /// The width of the share column (mock `.lrow .q`, 34 pt minimum), so the figures end at one edge.
    static let shareWidth: CGFloat = 34

    /// The bar's parts: every part in list order with the step of its place, Idle or Free as the rest (`idle`). A part with nothing
    /// is not drawn, and the others keep their steps.
    static func steps(_ breakdown: LookBreakdown?, ramp: Theme.Look.Ramp) -> LookSteps {
        guard let breakdown else { return LookSteps(parts: [], tones: .ramp(ramp)) }
        let parts = breakdown.parts.filter { !$0.isRest }.map { LookSteps.Part(name: $0.name, value: $0.value) }
        let rest = breakdown.parts.first(where: \.isRest).map { LookSteps.Part(name: $0.name, value: $0.value) }
        return LookSteps(parts: parts, tones: .ramp(ramp), rest: rest, restTone: Theme.Look.idle, keepsOrder: true)
    }
}

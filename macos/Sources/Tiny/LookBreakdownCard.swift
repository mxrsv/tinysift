import SwiftUI

/// A Breakdown card (NL-F21, NL-F26, NL-U25, NL-U26): the title, a list of parts (square swatch, name, figure in bold `ink` right
/// after the name, share quieter) beside a ring that takes the rest of the card, at most 104 pt. Parts take a hue each in list order,
/// free or idle grey (DS67). The list is what VoiceOver reads; the ring is hidden (NL-U52). Before a list read: one grey arc and no
/// figures (NL-F80).
struct LookBreakdownCard: View {
    let title: String
    /// `(32 GB)`, `(12 cores)`: quieter, after the title.
    let whole: String
    let breakdown: LookBreakdown?
    /// A part's figure in the card's unit: `9.8 GB`, `24%`.
    let figure: (LookBreakdown.Part) -> String
    /// Memory shows a share after the figure; CPU's figure is already one.
    var showsShare = true
    /// The page's category: in look v2 its parts are that ramp's steps (LV-C2); nil keeps a hue each.
    var ramp: Theme.Look.Ramp?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            HStack(spacing: Theme.Space.s2) {
                Text(title).font(.scaled(.groupTitle, .title))
                Text(whole).font(.scaled(.groupTitle)).foregroundStyle(Theme.Look.ink2)
            }
            .frame(height: LookCardMetrics.titleLine)
            HStack(alignment: .center, spacing: Theme.Space.s4) {
                VStack(alignment: .leading, spacing: 0) {
                    if let breakdown {
                        // A grid, so every figure starts right after the longest name: no stretch between name and figure (DS56).
                        Grid(alignment: .leading, horizontalSpacing: Theme.Space.s2, verticalSpacing: 0) {
                            ForEach(breakdown.parts) { part in row(part, in: breakdown) }
                        }
                    }
                }
                .fixedSize(horizontal: true, vertical: false)
                LookRing(breakdown: breakdown, figure: figure, ramp: ramp)
                    .frame(maxWidth: .infinity, maxHeight: Self.ringMax)
                    .accessibilityHidden(true)
            }
            .frame(maxHeight: .infinity)
        }
        .padding(.vertical, Theme.Space.s4).padding(.horizontal, Theme.Space.s5)
        .frame(height: LookUsageCard<EmptyView>.height).frame(maxWidth: .infinity)
        .lookCard()
        .accessibilityElement(children: .contain).accessibilityLabel("\(title) \(whole)")
    }

    private func row(_ part: LookBreakdown.Part, in breakdown: LookBreakdown) -> some View {
        GridRow {
            RoundedRectangle(cornerRadius: Theme.Radius.swatch).fill(LookRing.color(of: part, in: breakdown, ramp: ramp))
                .frame(width: Self.swatch, height: Self.swatch)
            Text(part.name).font(.scaled(.base)).foregroundStyle(Theme.Look.ink2).lineLimit(1)
            // The gap between the names and the figures: a cell, because padding on the figure made the grid cut it (`10…`).
            Color.clear.frame(width: Self.nameGap, height: 1)
            Text(figure(part)).font(.scaled(.label, .value)).foregroundStyle(Theme.Look.ink).numerals()
            if showsShare {
                Text(ResourceFormat.percent(Double(part.percent))).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).numerals()
            }
        }
        // Five parts or more share the card's height: a row gives up to a quarter of its 24 pt before anything leaves the card.
        .frame(minHeight: Theme.LookSize.breakdownRow * Self.tightest, maxHeight: Theme.LookSize.breakdownRow)
        .accessibilityElement(children: .combine)
    }

    static let ringMax: CGFloat = 104
    static let tightest: CGFloat = 0.75
    static let swatch: CGFloat = 11
    /// On top of the grid's own spacing on both sides: names and figures sit 20 pt apart.
    static let nameGap: CGFloat = Theme.Space.s1
}

/// The ring of a Breakdown: arcs from twelve o'clock in list order, a hair of space between them; each arc shows its name, figure and
/// share on hover (NL-F39).
struct LookRing: View {
    let breakdown: LookBreakdown?
    let figure: (LookBreakdown.Part) -> String
    var ramp: Theme.Look.Ramp?
    /// The part under the pointer, shared with a legend so hovering either lights the same part (as `LookStackedBar`'s); nil keeps it
    /// to the ring.
    var lit: Binding<String?>?
    /// The ring shows its own tooltip; off where the surface places it (the popover's RAM, FU61).
    var tooltips = true
    @State private var own: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var hovered: String? { lit?.wrappedValue ?? own }

    private func hover(_ id: String?) {
        if let lit { lit.wrappedValue = id } else { own = id }
    }

    var body: some View {
        GeometryReader { geometry in
            let side = min(geometry.size.width, geometry.size.height)
            let width = side * Self.thickness
            ZStack {
                if let breakdown, breakdown.whole > 0 {
                    ForEach(Self.arcs(breakdown)) { arc in
                        Circle().trim(from: arc.from, to: arc.to)
                            .stroke(Self.color(of: arc.part, in: breakdown, ramp: ramp), style: StrokeStyle(lineWidth: width))
                            .rotationEffect(.degrees(-90))
                            .opacity(hovered == nil || hovered == arc.id ? 1 : Self.dim)
                    }
                    if tooltips, let hovered, let part = breakdown.parts.first(where: { $0.id == hovered }) {
                        LookTooltip(swatch: Self.color(of: part, in: breakdown, ramp: ramp), name: part.name, figure: figure(part),
                                    detail: ResourceFormat.percent(Double(part.percent)))
                    }
                } else {
                    Circle().stroke(Theme.Look.rest.opacity(Self.dim), style: StrokeStyle(lineWidth: width))
                }
            }
            .frame(width: side - width, height: side - width)
            .frame(width: geometry.size.width, height: geometry.size.height)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                guard case .active(let location) = phase, let breakdown else { hover(nil); return }
                let center = CGPoint(x: geometry.size.width / 2, y: geometry.size.height / 2)
                hover(Self.part(at: location, center: center, in: breakdown)?.id)
            }
        }
        .animation(reduceMotion ? nil : Theme.Motion.base, value: breakdown)
        .lookTooltipFade(hovered != nil, reduceMotion: reduceMotion)
    }

    struct Arc: Identifiable {
        let part: LookBreakdown.Part
        let from: CGFloat
        let to: CGFloat
        var id: String { part.id }
    }

    static let thickness: CGFloat = 0.15
    static let dim = 0.45
    /// The hair between two arcs, as a share of the circle.
    static let hair: CGFloat = 0.004

    static func arcs(_ breakdown: LookBreakdown) -> [Arc] {
        var start: CGFloat = 0
        return breakdown.parts.compactMap { part in
            let length = CGFloat(part.share)
            defer { start += length }
            guard length > hair * 2 else { return nil }
            return Arc(part: part, from: start + hair, to: start + length - hair)
        }
    }

    static func part(at location: CGPoint, center: CGPoint, in breakdown: LookBreakdown) -> LookBreakdown.Part? {
        // Clockwise from twelve o'clock, 0 to 1.
        var turn = atan2(location.x - center.x, center.y - location.y) / (2 * .pi)
        if turn < 0 { turn += 1 }
        return arcs(breakdown).first { turn >= $0.from - hair && turn <= $0.to + hair }?.part
    }

    /// A part's colour: a hue each in list order, the rest grey; with `ramp`, look v2 draws that ramp's steps and `idle`.
    static func color(of part: LookBreakdown.Part, in breakdown: LookBreakdown, ramp: Theme.Look.Ramp? = nil) -> Color {
        guard let slot = breakdown.slot(of: part) else { return ramp == nil ? Theme.Look.rest : Theme.Look.idle }
        let today = Theme.Look.parts[slot % Theme.Look.parts.count]
        return ramp.map { Theme.Look.part(slot, of: $0) } ?? today
    }
}

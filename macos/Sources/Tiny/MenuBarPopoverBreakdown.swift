import SwiftUI

/// The part of RAM's breakdown under the pointer, and whether the pointer is on the ring (its tooltip sits on the ring) or on a name
/// (above the name) (FU61).
struct PopoverPartHover: Equatable {
    let id: String
    let onRing: Bool
}

/// RAM's hero (FU60, FU61, UG-PO11): the figure at the left, the window's ring at the right, and one row of part names with their
/// swatches under it, right-aligned and without figures. Hovering an arc or a name lights that part, dims the rest to 45% and shows
/// `LookTooltip` with its swatch, name, figure and share, kept inside the card. Before a list read: the grey ring, the names, no hover.
struct PopoverBreakdownHero<Figure: View>: View {
    let breakdown: LookBreakdown?
    @Binding var hover: PopoverPartHover?
    @ViewBuilder var figure: Figure
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            HStack(alignment: .center, spacing: Theme.Space.s4) {
                VStack(alignment: .leading, spacing: 0) { figure }.frame(maxWidth: .infinity, alignment: .leading)
                LookRing(breakdown: breakdown, figure: Self.figure, lit: ringHover, tooltips: false)
                    .frame(width: PopoverMetrics.ring, height: PopoverMetrics.ring)
                    .accessibilityHidden(true)
            }
            .overlay(alignment: .trailing) {
                if let hover, hover.onRing, let breakdown, let part = part(hover.id) { tooltip(part, in: breakdown) }
            }
            .zIndex(1)
            names
        }
        .lookTooltipFade(hover != nil, reduceMotion: reduceMotion)
    }

    private var ringHover: Binding<String?> {
        Binding(get: { hover?.id }, set: { id in hover = id.map { PopoverPartHover(id: $0, onRing: true) } })
    }

    /// The four names (Apps, Agents, macOS, Free) in the ring's colours; before a read, the names the window's Breakdown always lists.
    private var names: some View {
        HStack(spacing: Theme.Space.s4) {
            ForEach(Array(items.enumerated()), id: \.element.name) { _, item in
                HStack(spacing: Theme.Space.s1 + Theme.Space.s1 / 2) {
                    LookSwatch(color: item.color)
                    Text(item.name).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink2).lineLimit(1)
                }
                .fixedSize()
                .opacity(hover == nil || hover?.id == item.name ? 1 : LookRing.dim)
                .contentShape(Rectangle())
                .onHover { inside in
                    guard breakdown != nil else { return }
                    hover = inside ? PopoverPartHover(id: item.name, onRing: false) : (hover?.id == item.name ? nil : hover)
                }
                .overlay(alignment: .top) {
                    // A line of no height on the name's top edge: the tooltip stands on it, its right edge on the name's, so the last name's
                    // tooltip stays inside the card.
                    Color.clear.frame(height: 0).overlay(alignment: .bottomTrailing) {
                        if let hover, !hover.onRing, hover.id == item.name, let breakdown, let part = part(item.name) {
                            tooltip(part, in: breakdown).padding(.bottom, LookTooltipPlacement.gap)
                        }
                    }
                }
                .zIndex(hover?.id == item.name ? 1 : 0)
            }
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
        .accessibilityElement(children: .ignore).accessibilityLabel(spoken)
    }

    private var items: [(name: String, color: Color)] {
        if let breakdown { return breakdown.parts.map { ($0.name, LookRing.color(of: $0, in: breakdown)) } }
        return LookBreakdown.fixed.enumerated().map { ($1.title, Theme.Look.parts[$0 % Theme.Look.parts.count]) } + [(Self.rest, Theme.Look.rest)]
    }

    private var spoken: String {
        guard let breakdown else { return "Memory parts unavailable" }
        return breakdown.parts.map { "\($0.name) \(Self.figure($0)), \(ResourceFormat.percent(Double($0.percent)))" }.joined(separator: "; ")
    }

    private func part(_ id: String) -> LookBreakdown.Part? { breakdown?.parts.first { $0.id == id } }

    private func tooltip(_ part: LookBreakdown.Part, in breakdown: LookBreakdown) -> some View {
        LookTooltip(swatch: LookRing.color(of: part, in: breakdown), name: part.name, figure: Self.figure(part),
                    detail: ResourceFormat.percent(Double(part.percent)))
    }

    /// A part's figure as the window's Memory Breakdown writes it.
    static func figure(_ part: LookBreakdown.Part) -> String { "\(ResourceFormat.decimal(part.value, digits: 1)) GB" }

    /// The free part's name before a read, as `LookBreakdown.memory` names it.
    static var rest: String { "Free" }
}

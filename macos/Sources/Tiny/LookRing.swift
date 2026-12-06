import SwiftUI

/// The ring of a Breakdown: arcs from twelve o'clock in list order, a hair of space between them; each arc shows its name, figure and
/// share on hover (NL-F39).
struct LookRing: View {
    let breakdown: LookBreakdown?
    let figure: (LookBreakdown.Part) -> String
    var ramp: Theme.Look.Ramp?
    /// The part under the pointer, shared with a legend so hovering either lights the same part (as `LookStackedBar`'s); nil keeps it
    /// to the ring.
    var lit: Binding<String?>?
    /// The ring shows its own tooltip; off where the surface places it.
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

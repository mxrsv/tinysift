import SwiftUI

/// A chart's hover tooltip (NL-F39): the part's colour, its name, its figure and its share or time, on a surface lifted off the card
/// (the `quiet` fill, the `border` edge and a short cast shadow), so it never reads as a hole in the card. The figure leads in `ink`;
/// the name sits a step back in `ink2` and the share or time in `ink3`. Every chart builds it from the same parts and places it with
/// `LookTooltipPlacement`, so all of them look and sit alike.
struct LookTooltip: View {
    /// The part's colour; nil for a reading with no part (a line chart's seam).
    var swatch: Color?
    /// The swatch's shape: the one the chart's legend or list draws.
    var form: LookSwatch.Form = .square
    var name: String?
    var figure: String?
    /// The share of the whole, or the sample's time.
    var detail: String?

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.control)
        HStack(spacing: Theme.Space.s2) {
            if swatch != nil || name != nil {
                HStack(spacing: Self.swatchGap) {
                    if let swatch { LookSwatch(color: swatch, form: form) }
                    if let name { Text(name).foregroundStyle(Theme.Look.ink2) }
                }
            }
            if let figure { Text(figure).fontWeight(.value).foregroundStyle(Theme.Look.ink).numerals() }
            if let detail { Text(detail).foregroundStyle(Theme.Look.ink3).monospacedDigit() }
        }
        .font(.scaled(.base)).lineLimit(1).fixedSize()
        .padding(.horizontal, Self.inset).padding(.vertical, Theme.Space.s1 + Self.lift)
        .background {
            shape.fill(Theme.Look.quiet)
                .overlay(shape.strokeBorder(Theme.Look.border))
                .shadow(color: Theme.Look.shadow, radius: Self.shadowRadius, y: Self.shadowOffset)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
        .transition(.opacity)
    }

    /// Between the swatch and the name: closer than between the name and the figure, so the two read as one.
    static let swatchGap: CGFloat = 6
    static let inset: CGFloat = 10
    /// Added to `s1` above and below the text.
    static let lift: CGFloat = 2
    /// A short shadow for a small surface; a panel's is `LookFloating`'s.
    static let shadowRadius: CGFloat = 10, shadowOffset: CGFloat = 4
}

/// Places a tooltip centred over `x`, its bottom `gap` above the top of the space it is laid in, kept inside that space's width so a
/// part at either end never pushes it past the card. It fills the space it is given and takes no clicks.
struct LookTooltipPlacement: Layout {
    let x: CGFloat
    var gap: CGFloat = LookTooltipPlacement.gap

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        proposal.replacingUnspecifiedDimensions()
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for tip in subviews {
            let size = tip.sizeThatFits(.unspecified)
            let left = min(max(x - size.width / 2, 0), max(bounds.width - size.width, 0))
            tip.place(at: CGPoint(x: bounds.minX + left, y: bounds.minY - gap - size.height), proposal: ProposedViewSize(size))
        }
    }

    /// Between the tooltip and the chart it names.
    static let gap = Theme.Space.s2
}

extension View {
    /// Fades a chart's tooltip and dimmed parts in and out over `quick` as the pointer arrives or leaves; moving between parts is
    /// immediate. Reduce Motion shows and hides them at once.
    func lookTooltipFade(_ shown: Bool, reduceMotion: Bool) -> some View {
        animation(reduceMotion ? nil : Theme.Motion.quick, value: shown)
    }
}

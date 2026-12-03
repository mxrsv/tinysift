import SwiftUI

/// Sizes from the approved mock ("Layout").
enum ResourceLayout {
    static let gap = Theme.Space.gap
    static let padding = Theme.Space.card
    /// One app row wherever apps are listed (Overview's ranking, the CPU and RAM lists): its height, a figure's bar
    /// and value, and the two together, so an app reads the same size on every screen.
    static let rowHeight: CGFloat = 44
    static let barHeight: CGFloat = 6
}

extension Theme {
    static let caption = Font.scaled(.caption)
}

/// The ⓘ beside a card caption: a caveat in a popover (and a tooltip), instead of a footnote on screen.
struct InfoButton: View {
    let title: String
    let text: String
    @State private var shown = false

    var body: some View {
        Button { shown.toggle() } label: {
            Image(systemName: "info.circle").font(.icon(.small)).foregroundStyle(Theme.textMuted)
                .frame(width: 20, height: 20).contentShape(Circle())
        }
        .buttonStyle(.handPlain).help(text).accessibilityLabel("About \(title)")
        .popover(isPresented: $shown, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.scaled(.body, weight: .semibold))
                Text(text).font(.scaled(.caption)).foregroundStyle(Theme.textSecondary).fixedSize(horizontal: false, vertical: true)
            }.padding(14).frame(width: 268, alignment: .leading).lookPresentationSurface(.floating(.sheet))
        }
    }
}

/// One capsule split into parts, in order; a non-empty part keeps a visible sliver. Below a larger `total`,
/// the rest stays bare track. `fill` reveals the bar from the leading edge (a hero's entry); 1 shows all of it.
struct SegmentBar: View {
    let parts: [(color: Color, value: Double)]
    var total: Double?
    var height: CGFloat = 10
    var fill: Double = 1
    /// `nil` keeps the capsule.
    var cornerRadius: CGFloat?
    var track: Color = Theme.Track.bar
    /// What each part is, by its index in `parts`: the tooltip of its segment while `lit` is set.
    var hints: [String] = []
    /// The index in `parts` under the pointer, shared with the legend: the other segments dim. `nil` leaves the bar inert.
    var lit: Binding<Int?>?
    private let gap: CGFloat = 2, sliver: CGFloat = 4
    /// The opacity of every part but the one the pointer is on.
    static let dimmed = 0.28

    /// Moves `lit` with the pointer, by `HeroFigures.lit`.
    static func point(_ lit: Binding<Int?>, at index: Int, inside: Bool) {
        lit.wrappedValue = HeroFigures.lit(lit.wrappedValue, pointerAt: index, inside: inside)
    }

    var body: some View {
        let shown = parts.indices.filter { parts[$0].value > 0 }
        let sum = shown.reduce(0) { $0 + parts[$1].value }
        let whole = max(total ?? sum, sum)
        GeometryReader { geometry in
            let width = geometry.size.width - gap * CGFloat(max(0, shown.count - 1))
            HStack(spacing: gap) {
                ForEach(shown, id: \.self) { index in
                    segment(index).frame(width: max(sliver, width * parts[index].value / whole))
                }
            }
        }
        .frame(height: height).background(track)
        .clipShape(cornerRadius.map { AnyShape(RoundedRectangle(cornerRadius: $0)) } ?? AnyShape(Capsule()))
        .mask(alignment: .leading) { GeometryReader { Rectangle().frame(width: $0.size.width * min(1, max(0, fill))) } }
        .animation(Theme.Motion.quick, value: lit?.wrappedValue)
        .accessibilityHidden(true)
    }

    @ViewBuilder private func segment(_ index: Int) -> some View {
        let bar = Rectangle().fill(parts[index].color)
        if let lit {
            bar.opacity(lit.wrappedValue == nil || lit.wrappedValue == index ? 1 : Self.dimmed)
                .help(hints.indices.contains(index) ? hints[index] : "")
                .onHover { Self.point(lit, at: index, inside: $0) }
        } else {
            bar
        }
    }
}

/// Diagonal stripes rising to the right, clipped to their frame.
struct DiagonalHatch: View {
    let color: Color
    let lineWidth: CGFloat
    /// Between stripes, along the width.
    let step: CGFloat

    var body: some View {
        Canvas { context, size in
            var path = Path()
            var x: CGFloat = -size.height
            while x < size.width {
                path.move(to: CGPoint(x: x, y: size.height))
                path.addLine(to: CGPoint(x: x + size.height, y: 0))
                x += step
            }
            context.stroke(path, with: .color(color), lineWidth: lineWidth)
        }
        .clipped()
        .accessibilityHidden(true)
    }
}

/// "87" with a small "%" after it: the hero numeral, rounded (D6). Inside a warning or critical `Tile` it takes that
/// tone's text colour.
struct UnitNumber: View {
    let number: String
    let unit: String
    /// A floor draws a `+` after the unit (after the number when there is no unit); VoiceOver says "at least".
    var mark = CleanSizeMark.exact
    let size: TypeScale.Step
    @Environment(\.severity) private var severity

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(number).font(Theme.number(size)).foregroundStyle(severity.numberColor)
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(unit).padding(.leading, unit.isEmpty ? 0 : 2)
                Text(mark.trail)
            }
            .font(.scaled(size.unit, weight: .medium)).foregroundStyle(severity.tone?.text ?? Theme.textMuted)
        }
        .lineLimit(1).minimumScaleFactor(0.6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel([mark.spokenLead, number, unit].filter { !$0.isEmpty }.joined(separator: " "))
    }
}

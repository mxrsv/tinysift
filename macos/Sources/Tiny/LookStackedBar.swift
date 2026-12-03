import SwiftUI

/// A stacked bar of parts of a whole (NL-F13, NL-F39, NL-U27): each part its hue, side by side in order, rounded at the ends; each part
/// shows its name, figure and share on hover. Overview's Storage card draws it; Applications and Storage will. Hidden from assistive
/// technology: its legend speaks the parts (NL-U52).
struct LookStackedBar: View {
    struct Segment: Identifiable, Equatable {
        let name: String
        let value: String
        /// 0 to 1 of the whole.
        let share: Double
        let color: Color
        /// The legend's dot when it differs from the bar's fill (Free: the bar's darker grey, the legend's `rest`).
        var legend: Color?
        /// Drawn as diagonal stripes over the `well` fill, in `color` (Storage Explorer's `Outside Home`, mock `HATCH`).
        var hatched = false
        var id: String { name }
    }

    let segments: [Segment]
    /// The tooltip's mark: the shape its legend draws.
    var swatch: LookSwatch.Form = .square
    /// The part under the pointer, shared with the legend so hovering either lights the same part; nil keeps it to the bar.
    var lit: Binding<String?>?
    /// Look v2's stepped bar (`LookSteppedBar`, mock `.pbar`): each part its own rounded block, `gap` apart, never thinner than
    /// `minimum` while it has any share. Both 0 draw the parts edge to edge, as before.
    var gap: CGFloat = 0
    var minimum: CGFloat = 0
    @State private var own: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var hovered: String? { lit?.wrappedValue ?? own }

    @ViewBuilder private func part(_ segment: Segment, width: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: gap > 0 ? Theme.Radius.swatch : 0)
        if segment.hatched {
            shape.fill(Theme.Look.well).overlay {
                DiagonalHatch(color: segment.color, lineWidth: Theme.LookSize.hatchLine, step: Theme.LookSize.hatchStep).clipShape(shape)
            }
            .frame(width: width)
        } else {
            shape.fill(segment.color).frame(width: width)
        }
    }

    private func hover(_ id: String?) {
        if let lit { lit.wrappedValue = id } else { own = id }
    }

    var body: some View {
        GeometryReader { geometry in
            let widths = gap > 0 || minimum > 0
                ? LookCapacity.widths(segments.map(\.share), in: geometry.size.width, gap: gap, minimum: minimum)
                : Self.widths(segments, in: geometry.size.width)
            ZStack(alignment: .topLeading) {
                HStack(spacing: gap) {
                    ForEach(Array(zip(segments, widths)).filter { gap == 0 || $0.1 > 0 }, id: \.0.id) { segment, width in
                        part(segment, width: width)
                            .opacity(hovered == nil || hovered == segment.id ? 1 : LookRing.dim)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.control))
                if let hovered, let index = segments.firstIndex(where: { $0.id == hovered }) {
                    let segment = segments[index]
                    let middle = Self.leading(of: index, widths: widths, gap: gap) + widths[index] / 2
                    LookTooltipPlacement(x: middle) {
                        LookTooltip(swatch: segment.legend ?? segment.color, form: swatch, name: segment.name, figure: segment.value,
                                    detail: ResourceFormat.percent(segment.share * 100))
                    }
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                guard case .active(let location) = phase else { hover(nil); return }
                var edge: CGFloat = 0
                hover(zip(segments, widths).first { _, width in
                    guard width > 0 else { return false }
                    edge += width + gap
                    return location.x <= edge
                }?.0.id)
            }
        }
        .animation(reduceMotion ? nil : Theme.Motion.base, value: segments)
        .lookTooltipFade(hovered != nil, reduceMotion: reduceMotion)
        .accessibilityHidden(true)
    }

    /// Where part `index` starts: the parts before it that are drawn, each with its gap.
    static func leading(of index: Int, widths: [CGFloat], gap: CGFloat) -> CGFloat {
        widths.prefix(index).filter { $0 > 0 }.reduce(0) { $0 + $1 + gap }
    }

    /// Each part's width: its share of `total`, the parts filling it whole.
    static func widths(_ segments: [Segment], in total: CGFloat) -> [CGFloat] {
        let sum = segments.reduce(0) { $0 + max($1.share, 0) }
        guard sum > 0 else { return segments.map { _ in 0 } }
        return segments.map { total * CGFloat(max($0.share, 0) / sum) }
    }
}

/// The mark that names a part's colour, the same in a legend, a list and a tooltip so the three read as one: a rounded square, or
/// a round dot where the legend spreads dots (Overview's Storage) and for a line chart's reading.
struct LookSwatch: View {
    enum Form { case square, dot }

    let color: Color
    var form: Form = .square
    /// Stripes in `color` over the `well`, as a hatched bar part draws (`LookStackedBar.Segment.hatched`).
    var hatched = false

    var body: some View {
        switch form {
        case .square where hatched:
            let shape = RoundedRectangle(cornerRadius: Theme.Radius.swatch)
            shape.fill(Theme.Look.well)
                .overlay { DiagonalHatch(color: color, lineWidth: Theme.LookSize.hatchLine, step: Theme.LookSize.hatchStep).clipShape(shape) }
                .frame(width: Theme.LookSize.swatch, height: Theme.LookSize.swatch)
        case .square:
            RoundedRectangle(cornerRadius: Theme.Radius.swatch).fill(color).frame(width: Theme.LookSize.swatch, height: Theme.LookSize.swatch)
        case .dot:
            Circle().fill(color).frame(width: LookLegend.dot, height: LookLegend.dot)
        }
    }
}

/// A legend under a stacked bar: a round dot, the name and the figure per part, spread across the width and wrapping to a second
/// line when the card is narrow, as the mock's legend does. Given the bar's `lit`, hovering an item lights its part and shows the
/// part's tooltip over the bar, and the other items dim with the bar's other parts.
struct LookLegend: View {
    struct Item: Identifiable {
        let name: String
        let value: String
        let color: Color
        var hatched = false
        var id: String { name }
    }

    let items: [Item]
    /// Applications' summary (mock `dd-leg`): square swatches, `caption` type and a bold figure, packed from the left and wrapping;
    /// a name stops at 110 pt (NL-F84). Overview's Storage spreads round dots across the width.
    var packed = false
    /// Look v2's open summary (mock `.sum .lg`, index.html:334-335): round dots, quiet names in `ink3` and the figure beside each in
    /// `ink2`, 18 pt apart, in 10.8 type. `packed` without it keeps the card's legend.
    var summary = false
    /// Look v2's card legend (mock `.lg`, index.html:321-322): two columns, a round dot, the name and the figure at the column's far end,
    /// all 10.8 in `ink3`. Overview's Storage.
    var columns = false
    var lit: Binding<String?>?

    var body: some View {
        if columns {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Theme.LookSize.legendColumnGap, alignment: .leading), count: 2),
                      alignment: .leading, spacing: Theme.Space.s1) {
                ForEach(items) { item in
                    HStack(spacing: Theme.LookSize.captionGap) {
                        LookSwatch(color: item.color, form: .dot)
                        Text(item.name).lineLimit(1).truncationMode(.tail)
                        Spacer(minLength: Theme.Space.s1)
                        Text(item.value).numerals().lineLimit(1).fixedSize()
                    }
                    .font(.scaled(.second)).foregroundStyle(Theme.Look.ink3)
                    .modifier(LookLegendHover(id: item.id, lit: lit))
                }
            }
        } else if packed {
            LookPackedRows(spacing: summary ? Theme.Space.s5 : Theme.Space.s4, lineSpacing: Theme.Space.s1) {
                ForEach(items) { item in
                    HStack(spacing: summary ? Theme.LookSize.captionGap : Theme.Space.s2) {
                        LookSwatch(color: item.color, form: summary && !item.hatched ? .dot : .square, hatched: item.hatched)
                        Text(item.name).foregroundStyle(summary ? Theme.Look.ink3 : Theme.Look.ink2).truncationMode(.tail)
                            .frame(maxWidth: Theme.LookSize.legendName, alignment: .leading)
                        Text(item.value).font(.scaled(.caption, summary ? .text : .value))
                            .foregroundStyle(summary ? Theme.Look.ink2 : Theme.Look.ink).numerals()
                    }
                    .font(.scaled(.caption)).lineLimit(1).fixedSize()
                    .modifier(LookLegendHover(id: item.id, lit: lit))
                }
            }
        } else {
            LookSpreadRows(spacing: Theme.Space.s2, lineSpacing: Theme.Space.s1) {
                ForEach(items) { item in
                    HStack(spacing: Theme.Space.s1) {
                        LookSwatch(color: item.color, form: .dot)
                        Text(item.name).foregroundStyle(Theme.Look.ink2)
                        Text(item.value).foregroundStyle(Theme.Look.ink).numerals()
                    }
                    .font(.scaled(.second)).lineLimit(1).fixedSize()
                    .modifier(LookLegendHover(id: item.id, lit: lit))
                }
            }
        }
    }

    static let dot: CGFloat = 7.5
}

/// A legend item's half of the shared hover: it dims while another part is lit and lights its own part under the pointer.
private struct LookLegendHover: ViewModifier {
    let id: String
    let lit: Binding<String?>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if let lit {
            content
                .opacity(lit.wrappedValue == nil || lit.wrappedValue == id ? 1 : LookRing.dim)
                .contentShape(Rectangle())
                .onHover { inside in lit.wrappedValue = inside ? id : (lit.wrappedValue == id ? nil : lit.wrappedValue) }
                .lookTooltipFade(lit.wrappedValue != nil, reduceMotion: reduceMotion)
        } else {
            content
        }
    }
}

/// Lays children in rows from the left, `spacing` apart, wrapping when the next does not fit: a packed legend.
struct LookPackedRows: Layout {
    let spacing: CGFloat
    let lineSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let spread = LookSpreadRows(spacing: spacing, lineSpacing: lineSpacing)
        return spread.sizeThatFits(proposal: proposal, subviews: subviews, cache: &cache)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in LookSpreadRows(spacing: spacing, lineSpacing: lineSpacing).rows(subviews, width: bounds.width) {
            let sizes = row.map { subviews[$0].sizeThatFits(.unspecified) }
            var x = bounds.minX
            for (index, size) in zip(row, sizes) {
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += (sizes.map(\.height).max() ?? 0) + lineSpacing
        }
    }
}

/// Lays children in rows, each row's children spread to its width (space between), wrapping when the next does not fit.
struct LookSpreadRows: Layout {
    let spacing: CGFloat
    let lineSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        var height: CGFloat = 0
        var natural: CGFloat = 0
        for (number, row) in rows(subviews, width: width).enumerated() {
            let tallest: CGFloat = row.map { sizes[$0].height }.max() ?? 0
            let wide: CGFloat = row.map { sizes[$0].width }.reduce(0, +) + spacing * CGFloat(max(row.count - 1, 0))
            height += tallest + (number > 0 ? lineSpacing : 0)
            natural = max(natural, wide)
        }
        return CGSize(width: width.isFinite ? width : natural, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(subviews, width: bounds.width) {
            let sizes = row.map { subviews[$0].sizeThatFits(.unspecified) }
            let used = sizes.reduce(0) { $0 + $1.width }
            let gap = row.count > 1 ? max(spacing, (bounds.width - used) / CGFloat(row.count - 1)) : 0
            var x = bounds.minX
            for (index, size) in zip(row, sizes) {
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + gap
            }
            y += (sizes.map(\.height).max() ?? 0) + lineSpacing
        }
    }

    func rows(_ subviews: Subviews, width: CGFloat) -> [[Int]] {
        var rows: [[Int]] = [[]]
        var used: CGFloat = 0
        for index in subviews.indices {
            let item = subviews[index].sizeThatFits(.unspecified).width
            if let last = rows.last, !last.isEmpty, used + spacing + item > width {
                rows.append([index])
                used = item
            } else {
                used += (rows[rows.count - 1].isEmpty ? 0 : spacing) + item
                rows[rows.count - 1].append(index)
            }
        }
        return rows
    }
}

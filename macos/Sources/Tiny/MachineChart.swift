import SwiftUI

/// The background record as a line, with a hatched stretch wherever nothing was recorded. The plot redraws only when the record or
/// the range moves, not on each process sample; the pointer's reading sits on top of it.
struct MachineChart: View {
    let model: MachineChartModel
    /// The top of the scale, and the three labels up its side.
    let top: Double
    let scale: [String]
    /// `nil` takes the page's data colour (BT1): Battery's blue on its page, data blue elsewhere.
    var tone: Color?
    /// "CPU", for VoiceOver.
    let name: String
    let range: StatsRange
    let format: (Double) -> String
    /// Room for the scale's labels: "100%" fits the default; "100 KB/s" needs more.
    var scaleWidth: CGFloat = MachinePlotFrame.left
    @State private var pointer: CGFloat?
    @Environment(\.colorScheme) private var scheme
    @Environment(\.readingHue) private var hue

    var body: some View {
        GeometryReader { geometry in
            let plot = MachinePlotFrame(size: geometry.size, domain: model.domain, top: top, left: scaleWidth)
            ZStack(alignment: .topLeading) {
                MachinePlot(model: model, plot: plot, scale: scale, tone: tone ?? hue.data, scheme: scheme).equatable()
                ForEach(model.gaps, id: \.lowerBound) { gap(plot.x(of: $0.lowerBound), plot.x(of: $0.upperBound), plot: plot) }
                if let pointer, let reading = plot.date(at: pointer).flatMap(model.nearest) { readout(reading, plot: plot) }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                if case .active(let at) = phase { pointer = at.x } else { pointer = nil }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel(spoken)
    }

    private var spoken: String {
        guard let latest = model.latest, let peak = model.peak else { return "\(name), \(range.spoken), no readings yet" }
        let gaps = model.gaps.isEmpty ? "" : ", \(model.gaps.count) not recorded"
        return "\(name), \(range.spoken), now \(format(latest)), peak \(format(peak))\(gaps)"
    }

    private func gap(_ start: CGFloat, _ end: CGFloat, plot: MachinePlotFrame) -> some View {
        DiagonalHatch(color: Theme.textMuted.opacity(0.45), lineWidth: 1, step: 6)
            .frame(width: max(end - start, 1), height: plot.height).clipped()
            .overlay {
                if end - start > 84 { Text("Not recorded").font(.scaled(.caption)).foregroundStyle(Theme.textMuted).lineLimit(1) }
            }
            .offset(x: start, y: MachinePlotFrame.top)
    }

    private func readout(_ reading: MachineChartModel.Point, plot: MachinePlotFrame) -> some View {
        let x = plot.x(of: reading.at), y = plot.y(of: reading.value)
        return ZStack(alignment: .topLeading) {
            Circle().fill(tone ?? hue.data).frame(width: 7, height: 7).overlay(Circle().strokeBorder(Theme.Look.page, lineWidth: 1))
                .offset(x: x - 3.5, y: y - 3.5)
            HStack(spacing: 6) {
                Text(reading.at.formatted(MachinePlot.clock)).foregroundStyle(Theme.Look.ink2)
                Text(format(reading.value)).fontWeight(.semibold).foregroundStyle(Theme.text).numerals()
            }
            .font(.scaled(.caption)).monospacedDigit().lineLimit(1).fixedSize()
            .padding(.horizontal, 6).padding(.vertical, 3)
            .background(Theme.Look.page, in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Theme.Hairline.border))
            // The side with room, so it never leaves the plot.
            .alignmentGuide(.leading) { $0.width * (x > plot.size.width / 2 ? 1 : 0) }
            .offset(x: x + (x > plot.size.width / 2 ? -8 : 8), y: MachinePlotFrame.top + 2)
        }
        .allowsHitTesting(false)
    }
}

/// Where a reading lands inside the chart's bounds.
struct MachinePlotFrame: Equatable {
    static let left: CGFloat = 44, right: CGFloat = 4, top: CGFloat = 4, bottom: CGFloat = 18
    let size: CGSize
    let domain: ClosedRange<Date>?
    let top: Double
    var left: CGFloat = MachinePlotFrame.left

    var width: CGFloat { max(size.width - left - Self.right, 1) }
    var height: CGFloat { max(size.height - Self.top - Self.bottom, 1) }
    var baseline: CGFloat { Self.top + height }

    func x(of date: Date) -> CGFloat {
        guard let domain else { return left }
        let span = domain.upperBound.timeIntervalSince(domain.lowerBound)
        return left + width * CGFloat(span > 0 ? date.timeIntervalSince(domain.lowerBound) / span : 1)
    }

    func y(of value: Double) -> CGFloat {
        baseline - height * CGFloat(top > 0 ? min(max(value / top, 0), 1) : 0)
    }

    func date(at x: CGFloat) -> Date? {
        guard let domain, x >= left, x <= left + width else { return nil }
        return domain.lowerBound.addingTimeInterval(domain.upperBound.timeIntervalSince(domain.lowerBound) * Double((x - left) / width))
    }
}

private struct MachinePlot: View, Equatable {
    static let clock = Date.FormatStyle.dateTime.hour(.twoDigits(amPM: .omitted)).minute()
    let model: MachineChartModel
    let plot: MachinePlotFrame
    let scale: [String]
    let tone: Color
    /// A dark or light switch must redraw a plot whose readings did not move.
    let scheme: ColorScheme

    /// The newest reading is the record's only moving part: its time moves the domain, so one comparison covers an append.
    nonisolated static func == (first: Self, second: Self) -> Bool {
        first.plot == second.plot && first.scale == second.scale && first.tone == second.tone && first.scheme == second.scheme
    }

    var body: some View {
        Canvas { context, _ in
            drawGrid(&context)
            for run in model.runs { draw(run, in: &context) }
            drawClock(&context)
        }
    }

    private func drawGrid(_ context: inout GraphicsContext) {
        for (index, label) in scale.enumerated() {
            let y = plot.baseline - plot.height * CGFloat(index) / CGFloat(max(scale.count - 1, 1))
            context.stroke(Path { $0.move(to: CGPoint(x: plot.left, y: y)); $0.addLine(to: CGPoint(x: plot.size.width - MachinePlotFrame.right, y: y)) },
                           with: .color(Theme.hairline), lineWidth: 1)
            context.draw(muted(label), at: CGPoint(x: plot.left - 7, y: y), anchor: .trailing)
        }
    }

    private func drawClock(_ context: inout GraphicsContext) {
        let ticks = model.ticks
        for (index, tick) in ticks.enumerated() {
            let anchor: UnitPoint = index == 0 ? .bottomLeading : index == ticks.count - 1 ? .bottomTrailing : .bottom
            context.draw(muted(tick.formatted(Self.clock)), at: CGPoint(x: plot.x(of: tick), y: plot.size.height - 1), anchor: anchor)
        }
    }

    private func muted(_ text: String) -> Text {
        Text(text).font(.scaled(.micro)).numerals().foregroundColor(Theme.textMuted)
    }

    private func draw(_ run: [MachineChartModel.Point], in context: inout GraphicsContext) {
        let points = run.map { CGPoint(x: plot.x(of: $0.at), y: plot.y(of: $0.value)) }
        guard let first = points.first, let last = points.last else { return }
        guard points.count > 1 else {
            // One reading between two gaps has no line to be part of, and it still happened.
            context.fill(Path(ellipseIn: CGRect(x: first.x - 1.5, y: first.y - 1.5, width: 3, height: 3)), with: .color(tone))
            return
        }
        var line = Path()
        line.addLines(points)
        var area = line
        area.addLine(to: CGPoint(x: last.x, y: plot.baseline))
        area.addLine(to: CGPoint(x: first.x, y: plot.baseline))
        area.closeSubpath()
        context.fill(area, with: .linearGradient(Gradient(colors: [tone.opacity(0.38), tone.opacity(0)]), startPoint: CGPoint(x: 0, y: MachinePlotFrame.top),
                                                 endPoint: CGPoint(x: 0, y: plot.baseline)))
        context.stroke(line, with: .color(tone), style: StrokeStyle(lineWidth: 1.7, lineJoin: .round))
    }
}

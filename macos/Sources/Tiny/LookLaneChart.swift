import Accessibility
import SwiftUI

// Look v2's lane chart (LV-O1, LV-O3, LV-C2, LV-C7; items 2,
// 14), mock, `.lanes`, `lane` (Overview) and `bigLane`
// (CPU, Memory, Network). Several readings as lanes on one time axis, no cards: the figures at the left in one column as wide as the
// widest, each lane's chart starting right after it. Every chart is `LookLineChart` as built (LV-O3); a lane keeps its one data tone in
// a warning, which shows on the figure and the state icon only (LV-C7).
//
// Public API
//   LookLaneChart(lanes:axis:chartHeight:)   the lanes, then the axis labels under the charts
//   LookLaneChart.Lane                       a reading: symbol, name, `LookReading` (figure, second line, state), its series, `open`
//   LookLaneChart.Series                     one line of a lane: the first is filled, the rest overlay it dashed (Network's upload)
// Accessibility: a lane is one VoiceOver element that speaks its reading and carries the chart's audio graph (`LookLaneAudioGraph`);
// with `open` it is a button. Reduce Motion is `LookLineChart`'s own.

struct LookLaneChart: View {
    /// One line of a lane.
    struct Series {
        /// What the line is: "CPU", "Download".
        let name: String
        let line: LookLine
        let tone: Color
        /// The tooltip's and the audio graph's value text, in the reading's unit.
        let format: (Double) -> String
        /// A lane of two rates (Network) draws each with its direction mark and its own figure; one series leaves both nil and the lane
        /// draws its reading's figure.
        var symbol: String?
        var figure: String?
    }

    struct Lane: Identifiable {
        let name: String
        let symbol: String
        /// The figure (or `—` while warming up, `Unavailable`), the quiet line after it and the state.
        let reading: LookReading
        /// The first is drawn filled, each one after it over it as a dashed line.
        let series: [Series]
        /// The unit after the figure, smaller and quiet ("%", "MB/s"); nil when the figure carries it.
        var unit: String?
        /// Opens the reading's page (functions item 2: CPU and Memory open theirs; Network stays display only).
        var open: (() -> Void)?
        /// The figure's size: a page's one big lane (CPU, Memory, Network) draws `total`, Overview's lanes `figure` (mock
        /// `.lane.big .fg`, `.lane .fg`).
        var figureStep = TypeScale.Step.figure
        /// The symbol's own colour where it marks a series (Network's download and upload arrows); nil keeps the name's quiet ink.
        var symbolTone: Color?
        /// A second quiet line under the figures (Network's `Peak 17.1 MB/s · last hour`, mock `.sub2`); nil draws none.
        var note: String?
        /// The figures sit at the top of the lane, beside the chart's top, instead of in the middle (mock `.lane.big>*`, a page's big lane).
        var alignsTop = false
        var id: String { name }

        /// A lane of two rates, each with its own figure.
        var isPair: Bool { series.count > 1 && series.allSatisfy { $0.figure != nil } }
    }

    let lanes: [Lane]
    /// The time labels under the charts, oldest first ("15 min ago", "10", "5", "Now"); empty draws no axis.
    var axis: [String] = []
    /// Each chart's height: the mock's Overview lanes are 60, a page's single big lane taller.
    let chartHeight: CGFloat
    /// The widest head of each lane, measured, so every chart starts at the same x.
    @State private var heads: [String: CGFloat] = [:]

    var body: some View {
        let width = min(heads.values.max() ?? Self.headWidth, Self.headWidth)
        VStack(alignment: .leading, spacing: Theme.Space.s3) {
            ForEach(lanes) { lane in
                LookLaneRow(lane: lane, headWidth: width, chartHeight: chartHeight)
                    .background(alignment: .topLeading) {
                        // The head at its own width, unseen, so the column is as wide as the widest head and no wider.
                        LookLaneHead(lane: lane, animateFigure: false).fixedSize().hidden()
                            .onGeometryChange(for: CGFloat.self, of: \.size.width) { heads[lane.id] = $0 }
                    }
            }
            if !axis.isEmpty {
                HStack(spacing: Self.gap) {
                    Color.clear.frame(width: width, height: 0)
                    LookAxisLabels {
                        ForEach(Array(axis.enumerated()), id: \.offset) { _, label in
                            Text(label).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1).fixedSize()
                        }
                    }
                }
                .accessibilityHidden(true)
            }
        }
    }

    /// Between the figures and the chart (mock `column-gap` 28 px, snapped to `s6`).
    static let gap = Theme.Space.s6
    /// The widest the figures' column grows (the mock's `.lane` column): a longer second line truncates before a chart is squeezed.
    static let headWidth: CGFloat = 208
}

/// The axis labels, each at its tick: the first at the leading edge, the last at the trailing edge, the ones between centred on their
/// share of the width. `10` sits a third of the way along a 15 minute axis whatever the labels' widths; spread by the room left
/// between them, it sat 40 s of the axis to the right of its time.
private struct LookAxisLabels: Layout {
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let sizes = subviews.map { $0.sizeThatFits(.unspecified) }
        return CGSize(width: proposal.width ?? sizes.reduce(0) { $0 + $1.width }, height: sizes.map(\.height).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let last = subviews.count - 1
        for (index, subview) in subviews.enumerated() {
            let share = last > 0 ? CGFloat(index) / CGFloat(last) : 0
            let anchor: UnitPoint = index == 0 ? .leading : index == last ? .trailing : .center
            subview.place(at: CGPoint(x: bounds.minX + bounds.width * share, y: bounds.midY), anchor: anchor, proposal: .unspecified)
        }
    }
}

/// One lane: its head at the column's width, then its charts, as one element.
private struct LookLaneRow: View {
    let lane: LookLaneChart.Lane
    let headWidth: CGFloat
    let chartHeight: CGFloat

    var body: some View {
        HStack(alignment: lane.alignsTop ? .top : .center, spacing: LookLaneChart.gap) {
            LookLaneHead(lane: lane).frame(width: headWidth, alignment: .leading)
            ZStack {
                ForEach(Array(lane.series.enumerated()), id: \.offset) { index, series in
                    LookLineChart(line: series.line, color: series.tone, format: series.format, overlay: index > 0)
                }
            }
            .frame(maxWidth: .infinity).frame(height: chartHeight)
        }
        .contentShape(Rectangle())
        .modifier(LookActivation<Int>(enabled: lane.open != nil, cornerRadius: Theme.Radius.control) { lane.open?() })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(LookLaneAudioGraph.spoken(lane))
        .accessibilityChartDescriptor(LookLaneAudioGraph(lane: lane))
    }
}

/// A lane's figures (mock `.lane .k`, `.lane .v`): symbol, name and state icon, then the figure in the state's colour with its unit and
/// one quiet line. A lane of two rates draws its key (solid and dashed) after the name and each rate with its direction mark.
private struct LookLaneHead: View {
    let lane: LookLaneChart.Lane
    var animateFigure = true

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s1) {
            HStack(spacing: Theme.Space.s1) {
                Image(systemName: lane.symbol).font(.icon(.small)).foregroundStyle(lane.symbolTone ?? Theme.Look.ink3)
                Text(lane.name).lineLimit(1)
                LookStateIcon(severity: lane.reading.unavailable ? .normal : lane.reading.severity)
                if lane.isPair { key }
            }
            .font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                if lane.isPair {
                    ForEach(Array(lane.series.enumerated()), id: \.offset) { _, series in
                        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s1) {
                            if let symbol = series.symbol { Image(systemName: symbol).font(.icon(.small, .title)).foregroundStyle(series.tone) }
                            figure(series.figure ?? "—", step: .subfigure)
                        }
                    }
                    unit
                } else {
                    HStack(alignment: .firstTextBaseline, spacing: Self.unitGap) {
                        figure(lane.reading.figureText, step: lane.figureStep)
                        unit
                    }
                }
                if let second = lane.reading.second, !lane.reading.unavailable {
                    Text(second).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1).truncationMode(.tail)
                        .help(second)
                }
            }
            if let note = lane.note, !lane.reading.unavailable {
                Text(note).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1).truncationMode(.tail).help(note)
            }
        }
    }

    /// The unit after the figure, smaller and quiet (mock `.fg small`).
    @ViewBuilder private var unit: some View {
        if let unit = lane.unit, !lane.reading.unavailable {
            Text(unit).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1).fixedSize()
        }
    }

    /// A figure never wraps or truncates (spec section 5): the quiet line beside it gives way first.
    @ViewBuilder private func figure(_ text: String, step: TypeScale.Step) -> some View {
        let unavailable = lane.reading.unavailable
        let label = Text(text)
            .font(unavailable ? .scaled(.lead, .title) : Theme.number(step))
            .foregroundStyle(unavailable ? Theme.Look.ink3 : lane.reading.severity.lookInk)
            .lineLimit(1).fixedSize().layoutPriority(1)
        if animateFigure {
            label.contentTransition(.numericText())
        } else {
            label
        }
    }

    /// Which line is which: each series' mark in its tone beside a short solid or dashed stroke (mock `.nkey`).
    private var key: some View {
        HStack(spacing: Theme.Space.s2) {
            ForEach(Array(lane.series.enumerated()), id: \.offset) { index, series in
                HStack(spacing: Theme.Space.s1) {
                    if let symbol = series.symbol { Image(systemName: symbol).font(.icon(.micro, .title)) }
                    Path { path in
                        path.move(to: CGPoint(x: 0, y: Self.keyHeight / 2))
                        path.addLine(to: CGPoint(x: Self.keyLength, y: Self.keyHeight / 2))
                    }
                    .stroke(style: index == 0 ? StrokeStyle(lineWidth: LookLineChart.lineWidth)
                        : StrokeStyle(lineWidth: LookLineChart.overlayWidth, dash: Self.keyDash))
                    .frame(width: Self.keyLength, height: Self.keyHeight)
                }
                .foregroundStyle(series.tone)
                .help(series.name)
            }
        }
        .padding(.leading, Theme.Space.s1)
    }

    /// Between a figure and its unit: the mock's 1 to 3 px.
    static let unitGap = Theme.Space.s1 / 2
    /// The key's stroke (mock 14 by 4 px, dashed 3 on 3).
    static let keyLength: CGFloat = 14, keyHeight: CGFloat = 4
    static let keyDash: [CGFloat] = [3, 3]
}

/// A lane's audio graph (spec section 5's build requirement, BM8): each series as a continuous line over time, values in the reading's
/// unit, so VoiceOver's Audio Graph can play and describe the chart the eye reads.
struct LookLaneAudioGraph: AXChartDescriptorRepresentable {
    let lane: LookLaneChart.Lane

    func makeChartDescriptor() -> AXChartDescriptor {
        let points = lane.series.flatMap { $0.line.runs.joined() }
        let start = points.map(\.at).min() ?? Date()
        let span = max((points.map(\.at).max() ?? start).timeIntervalSince(start), 1)
        let top = max(points.map(\.value).max() ?? 0, 1)
        let format = lane.series.first?.format ?? { ResourceFormat.decimal($0, digits: 1) }
        let time = AXNumericDataAxisDescriptor(title: "Time", range: 0...span, gridlinePositions: []) { seconds in
            ResourceFormat.clock(start.addingTimeInterval(seconds))
        }
        let value = AXNumericDataAxisDescriptor(title: lane.name, range: 0...top, gridlinePositions: []) { format($0) }
        let series = Self.seriesNames(lane).map { entry in
            AXDataSeriesDescriptor(name: entry.name, isContinuous: true, dataPoints: entry.run.map {
                AXDataPoint(x: $0.at.timeIntervalSince(start), y: $0.value)
            })
        }
        return AXChartDescriptor(title: lane.name, summary: Self.spoken(lane), xAxis: time, yAxis: value, additionalAxes: [], series: series)
    }

    /// One entry per run of each series, never one across a gap: the chart breaks its line where the record has a gap, so a continuous
    /// series would let Audio Graph play a slope where the eye sees none. A series with several runs names them `Download, part 2`.
    static func seriesNames(_ lane: LookLaneChart.Lane) -> [(name: String, run: [LookLine.Point])] {
        lane.series.flatMap { series -> [(name: String, run: [LookLine.Point])] in
            let runs = series.line.runs.filter { !$0.isEmpty }
            guard runs.count > 1 else { return [(series.name, runs.first ?? [])] }
            return runs.enumerated().map { ("\(series.name), part \($0.offset + 1)", $0.element) }
        }
    }

    /// What VoiceOver says for the lane: its reading (`LookReading.spoken`), or for two rates each with its name.
    static func spoken(_ lane: LookLaneChart.Lane) -> String {
        guard lane.isPair else {
            // The figure alone is "14.8"; with its unit it is "14.8 GB" (`%` follows its number closely).
            var reading = lane.reading
            if let figure = reading.figure, let unit = lane.unit, !reading.unavailable { reading.figure = unit == "%" ? figure + unit : "\(figure) \(unit)" }
            let spoken = reading.spoken(lane.name)
            return lane.note.flatMap { reading.unavailable ? nil : "\(spoken), \($0)" } ?? spoken
        }
        let unit = lane.unit.map { " \($0)" } ?? ""
        var parts = [lane.name] + lane.series.map { "\($0.name) \($0.figure ?? "—")\(unit)" }
        switch lane.reading.severity {
        case .normal: break
        case .warning: parts.append("Warning")
        case .critical: parts.append("Critical")
        }
        return parts.joined(separator: ", ")
    }
}

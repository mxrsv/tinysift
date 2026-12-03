import SwiftUI
import TinyEngine

/// The Network screen: the whole Mac's download and upload, drawn from the same record as CPU and RAM. No list yet; macOS has
/// no public per-process figure, so a per-session table waits for a measured `nettop` route (spec 2026-11-03-network-screen).
struct NetworkStatsScreen: View {
    let state: AppState
    /// `AppState.machine`; without one the charts draw no readings.
    let recorder: MachineRecorder?

    var body: some View {
        NetworkStatsPage(usage: state.currentUsage, record: recorder?.record ?? MachineRecord())
    }
}

/// Network drawn from values, so scenes and the live screen share it: `LookNetworkPage`.
struct NetworkStatsPage: View {
    let usage: FfiSystemUsage?
    let record: MachineRecord

    var body: some View {
        LookNetworkPage(usage: usage, record: record)
    }
}

/// The two series, each with its own name, tone and measure; the label's swatch and the chart's line share the tone.
enum NetworkDirection {
    case download, upload

    var title: String { self == .download ? "Download" : "Upload" }
    /// Download takes the page's hue (NB1: Network's sky on its page, data blue in the popover); Upload takes
    /// step 4 of the network ramp (`ReadingHue.network.band`, LV-C2).
    func tone(_ hue: ReadingHue?) -> Color {
        guard self == .download else { return ReadingHue.network.bandColor }
        return hue.data
    }
    var measure: MachineChartModel.Measure { self == .download ? .networkReceived : .networkSent }
}

/// One direction's lane: the tracked label with its swatch, the figure with its unit in the text face, the peak as a sentence,
/// and the chart. Side by side on the screen, the figure column above the chart when stacked (narrow window, popover).
struct NetworkLane: View {
    @Environment(\.readingHue) private var hue
    let direction: NetworkDirection
    /// "12,4 MB/s", or the dash while there is no reading.
    let figure: String
    let record: MachineRecord
    let range: StatsRange
    var stacked = false
    var figureSize = TypeScale.Step.total
    var showsPeak = true
    /// The popover's plot is narrow: three clock labels instead of six.
    var clockTicks = MachineChartModel.tickCount
    /// A stacked lane keeps its chart at least this tall; side by side the lane's height is the chart's.
    var chartMinimumHeight: CGFloat? = 140
    @Environment(\.appSettings) private var settings

    static let columnWidth: CGFloat = 230
    /// "100 KB/s" is the widest scale label.
    static let scaleWidth: CGFloat = 62

    var body: some View {
        let model = MachineChartModel(record: record, range: range, measure: direction.measure, clockTicks: clockTicks)
        let unit = settings.networkUnit
        let top = MachineReadingText.rateScale(peak: model.peak, unit: unit)
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: Theme.Space.s2)) : AnyLayout(HStackLayout(alignment: .top, spacing: Theme.Space.s4))
        layout {
            VStack(alignment: .leading, spacing: Theme.Space.s2) {
                NetworkLabel(direction: direction)
                NetworkFigure(text: figure, size: figureSize)
                if showsPeak { peak(model, unit: unit) }
            }
            .frame(width: stacked ? nil : Self.columnWidth, alignment: .leading)
            .accessibilityElement(children: .combine)
            MachineChart(model: model, top: top, scale: MachineReadingText.rateLabels(top: top, unit: unit), tone: direction.tone(hue), name: direction.title,
                         range: range, format: { ResourceFormat.rate($0, unit: unit) }, scaleWidth: Self.scaleWidth)
                .frame(minHeight: stacked ? chartMinimumHeight : nil, maxHeight: .infinity)
        }
        .padding(.vertical, Theme.Space.s2)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// "Peak 17,1 MB/s · last hour": the figure in the number face, the rest in text. Without a reading, just "Peak —".
    private func peak(_ model: MachineChartModel, unit: NetworkSpeedUnit) -> some View {
        (Text("Peak ").foregroundStyle(Theme.Look.ink2)
            + Text(model.peak.map { ResourceFormat.rate($0, unit: unit) } ?? PopoverReadings.unavailable).font(.scaled(.caption, weight: .semibold, design: .rounded)).monospacedDigit()
            + Text(model.peak == nil ? "" : " · \(range.spoken)").foregroundStyle(Theme.Look.ink2))
            .font(.scaled(.caption)).foregroundStyle(Theme.text).lineLimit(1).fixedSize()
    }
}

/// A swatch in the series tone and the direction's name, tracked small capitals: the one label each lane carries.
struct NetworkLabel: View {
    @Environment(\.readingHue) private var hue
    let direction: NetworkDirection

    var body: some View {
        HStack(spacing: 7) {
            RoundedRectangle(cornerRadius: Theme.Radius.networkSwatch).fill(direction.tone(hue)).frame(width: 8, height: 8).accessibilityHidden(true)
            Text(direction.title.uppercased()).font(.scaled(.micro, weight: .semibold)).tracking(0.9).foregroundStyle(Theme.Look.ink2)
                .accessibilityLabel(direction.title)
        }
    }
}

/// The figure in the number face with its unit beside it in the text face; the dash alone while there is no reading.
struct NetworkFigure: View {
    let text: String
    let size: TypeScale.Step

    var body: some View {
        let parts = Self.split(text)
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Text(parts.number).font(Theme.number(size))
            if !parts.unit.isEmpty { Text(parts.unit).font(.scaled(size.unit)).foregroundStyle(Theme.textMuted) }
        }
        .lineLimit(1).fixedSize()
        .accessibilityElement(children: .combine)
    }

    /// "12,4 MB/s" into its number and unit; a dash has no unit.
    static func split(_ text: String) -> (number: String, unit: String) {
        guard let space = text.firstIndex(where: \.isWhitespace) else { return (text, "") }
        return (String(text[..<space]), String(text[text.index(after: space)...]))
    }
}

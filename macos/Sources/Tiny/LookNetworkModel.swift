import Foundation
import TinyEngine

// The Network page's content in look v2 (LV-P1, LV-O3, LV-C7, LV-B4;
// items 14 and 15). Mock, `nNetwork`: Download and Upload,
// each its own lane, the figure, its peak under it and a chart on one clock. Derived once from the usage and the record, so a scene and a
// check feed the derivation the window does. A logic type: no view.

struct LookNetworkModel {
    /// One direction's lane: its reading in the rate's own unit, the peak line under it and the chart's line.
    struct Direction: Equatable {
        /// The figure without its unit; nil while the rates warm up (`—`).
        let reading: LookReading
        /// `MB/s`, `Mbps`; nil with no reading.
        let unit: String?
        /// `Peak 17.1 MB/s · last hour`, or `Peak —` with nothing recorded.
        let note: String
        let line: LookLine
    }

    let down: Direction
    let up: Direction
    /// The page's status after its name (LV-B4).
    let status: LookPageStatus?
    /// The span the charts draw, the range or less when the record starts later (DS68), and the labels under them.
    let span: TimeInterval
    let axis: [String]

    /// `record` is the 10 s machine record (six hours since launch): Network reads the record only, not the minutes kept across Quit.
    init(usage: FfiSystemUsage?, record: MachineRecord, range: StatsRange, unit: NetworkSpeedUnit) {
        let history = LookHistory(record)
        let downloads = history.runs(last: range.seconds, of: .download)
        let uploads = history.runs(last: range.seconds, of: .upload)
        let drawn = Self.drawnSpan(downloads + uploads, range: range, newest: history.newest)
        let ready = usage.map { !$0.networkWarmingUp } ?? false
        let rates = ready ? usage?.network : nil
        // Heavy traffic is a state of the page: both figures read in the warning colour while it holds, the lines keep their tones.
        let severity: Severity = rates.map { LookNetworkTraffic.isHeavy(downloadBytesPerSecond: Double($0.receivedBytesPerSecond)) ? .warning : .normal } ?? .normal
        func direction(_ runs: [[(at: Date, value: Double)]], _ rate: UInt64?) -> Direction {
            let text = rate.map { ResourceFormat.rate(Double($0), unit: unit) }
            let parts = text.map { LookFigureParts.split($0) }
            // The record is the 10 s samples; the figure above is the live rate, so the peak under it is never lower than it.
            let peak = (runs.joined().map(\.value) + (rate.map { [Double($0)] } ?? [])).max()
            let note = peak.map { "Peak \(ResourceFormat.rate($0, unit: unit)) · \(range.spoken)" } ?? "Peak \(PopoverReadings.unavailable)"
            let line = LookLine(runs: runs, span: drawn, newest: history.newest, ceiling: LookLine.networkCeiling(runs))
            return Direction(reading: LookReading(figure: parts?.number, severity: parts == nil ? .normal : severity, line: line),
                             unit: parts?.unit, note: note, line: line)
        }
        down = direction(downloads, rates?.receivedBytesPerSecond)
        up = direction(uploads, rates?.sentBytesPerSecond)
        span = drawn
        status = LookRegionStatus.network(usage)
        axis = LookLaneAxis.clock(span: drawn, newest: history.newest)
    }

    /// The range, or from the first recorded sample when that is later than the window's start by more than the record's gap, so a
    /// short history fills the chart's width (as CPU's and Memory's do, `LookHistory.drawnSpan`); never under one sample interval.
    static func drawnSpan(_ runs: [[(at: Date, value: Double)]], range: StatsRange, newest: Date?) -> TimeInterval {
        guard let newest, let first = runs.compactMap({ $0.first?.at }).min() else { return range.seconds }
        let start = newest.addingTimeInterval(-range.seconds)
        guard first.timeIntervalSince(start) > MachineRecord.gapThreshold else { return range.seconds }
        return max(newest.timeIntervalSince(first), MachineRecord.sampleInterval)
    }
}

/// A figure and the unit after it, apart: a lane draws the unit smaller and quiet beside the number (mock `.fg small`). `%` follows
/// its number closely; bytes and rates have a space before their unit. nil number: no reading yet.
struct LookFigureParts: Equatable {
    let number: String?
    let unit: String?

    static func split(_ text: String?) -> LookFigureParts {
        guard let text else { return LookFigureParts(number: nil, unit: nil) }
        if text.hasSuffix("%") { return LookFigureParts(number: String(text.dropLast()), unit: "%") }
        guard let space = text.firstIndex(where: \.isWhitespace) else { return LookFigureParts(number: text, unit: nil) }
        return LookFigureParts(number: String(text[..<space]), unit: String(text[text.index(after: space)...]))
    }
}

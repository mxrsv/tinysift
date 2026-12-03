import Foundation

extension StatsRange {
    var seconds: TimeInterval {
        switch self {
        case .fiveMinutes: 5 * 60
        case .oneHour: 3600
        case .sixHours: 6 * 3600
        }
    }

    var spoken: String {
        switch self {
        case .fiveMinutes: "last 5 minutes"
        case .oneHour: "last hour"
        case .sixHours: "last 6 hours"
        }
    }
}

/// What a chart of the background record draws for one range. It only reads `MachineRecord`: a stretch nobody recorded is a gap
/// between two runs, never a line.
struct MachineChartModel {
    enum Measure: Sendable { case cpu, memoryUsed, networkReceived, networkSent, battery }
    struct Point: Equatable, Sendable {
        let at: Date
        let value: Double
    }

    /// The range, ending at the newest reading. A short record leaves the left side empty rather than stretching. `nil` with no
    /// reading yet.
    let domain: ClosedRange<Date>?
    let runs: [[Point]]
    /// Between two runs, inside the record. The time before the first reading is not a gap, just empty.
    let gaps: [ClosedRange<Date>]
    /// The range's highest reading, whichever point survives thinning.
    let peak: Double?
    let latest: Double?

    /// A line needs no more points than a wide plot has pixels.
    static let pointLimit = 800
    static let tickCount = 6
    /// Clock labels under the plot; a narrow plot asks for fewer so they never touch.
    let clockTicks: Int

    init(record: MachineRecord, range: StatsRange, measure: Measure, pointLimit: Int = MachineChartModel.pointLimit,
         clockTicks: Int = MachineChartModel.tickCount) {
        self.clockTicks = max(clockTicks, 2)
        let raw = record.runs(last: range.seconds) { sample in
            switch measure {
            case .cpu: sample.cpu
            case .memoryUsed: sample.memoryUsed.map { Double($0) }
            case .networkReceived: sample.networkReceived
            case .networkSent: sample.networkSent
            // `nil` on a Mac without a level, and a sample the battery did not answer: a gap in the line, never zero.
            case .battery: sample.batteryPercent
            }
        }.map { $0.map { Point(at: $0.at, value: $0.value) } }
        domain = record.samples.last.map { $0.at.addingTimeInterval(-range.seconds)...$0.at }
        peak = raw.joined().map(\.value).max()
        latest = raw.last?.last?.value
        gaps = zip(raw, raw.dropFirst()).compactMap { before, after in
            guard let start = before.last?.at, let end = after.first?.at, start < end else { return nil }
            return start...end
        }
        let spacing = range.seconds / Double(max(pointLimit, 1))
        runs = raw.map { Self.thinned($0, spacing: spacing) }
    }

    /// One point per `spacing` seconds, the highest of each stretch, so thinning never hides a spike.
    static func thinned(_ run: [Point], spacing: TimeInterval) -> [Point] {
        guard spacing > MachineRecord.sampleInterval, let first = run.first?.at else { return run }
        var kept: [Point] = []
        var bucket = -1
        for point in run {
            let index = Int(point.at.timeIntervalSince(first) / spacing)
            if index != bucket {
                kept.append(point)
                bucket = index
            } else if let last = kept.last, point.value > last.value {
                kept[kept.count - 1] = point
            }
        }
        return kept
    }

    /// The clock labels under the plot, evenly spaced, both ends included.
    var ticks: [Date] {
        guard let domain else { return [] }
        let span = domain.upperBound.timeIntervalSince(domain.lowerBound)
        return (0..<clockTicks).map { domain.lowerBound.addingTimeInterval(span * Double($0) / Double(clockTicks - 1)) }
    }

    /// The reading under the pointer; `nil` where none is close, in a gap or before the record starts.
    func nearest(to date: Date) -> Point? {
        let closest = runs.joined().min { abs($0.at.timeIntervalSince(date)) < abs($1.at.timeIntervalSince(date)) }
        return closest.flatMap { abs($0.at.timeIntervalSince(date)) <= MachineRecord.gapThreshold ? $0 : nil }
    }
}

/// Which logical cores are Performance and which Efficiency. Core's per-core list is in logical CPU order, so the kinds line up with
/// it by index.
enum CoreKind: Equatable, Sendable {
    case performance, efficiency
}

enum MachineReadingText {
    /// "8.8 · 5.4 · 4.1"
    static func load(one: Double, five: Double, fifteen: Double) -> String {
        [one, five, fifteen].map { ResourceFormat.decimal($0, digits: 1) }.joined(separator: " · ")
    }

    /// The top of the memory chart: the Mac's RAM, or while that is unread, the record's own highest, so a line still fits.
    static func memoryScale(total: UInt64?, peak: Double?) -> Double {
        max(total.map { Double($0) } ?? 0, peak ?? 0, 1)
    }

    /// The memory chart's three labels; with nothing read there is no scale to name.
    static func memoryLabels(top: Double) -> [String] {
        top > 1 ? ["0", ResourceFormat.bytes(top / 2), ResourceFormat.bytes(top)] : ["", "", ""]
    }

    /// A network chart has no ceiling of its own, so its top is the range's peak rounded up to 1, 2 or 5 of a decimal unit,
    /// and never under `rateFloor`: a quiet minute still draws against a scale a reader can name.
    static let rateFloor = 100_000.0
    /// The top is rounded in the unit shown and returned in bytes per second, the chart's own, so bit labels read 1, 2 or 5 too.
    static func rateScale(peak: Double?, unit: NetworkSpeedUnit) -> Double {
        let factor = unit == .bits ? 8.0 : 1
        let needed = max(peak ?? 0, rateFloor) * factor
        let magnitude = pow(10, floor(log10(needed)))
        return ([1.0, 2, 5, 10].first { $0 * magnitude >= needed } ?? 10) * magnitude / factor
    }

    static func rateLabels(top: Double, unit: NetworkSpeedUnit) -> [String] {
        ["0", ResourceFormat.rate(top / 2, unit: unit), ResourceFormat.rate(top, unit: unit)]
    }
}

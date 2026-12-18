import Foundation

/// One whole-machine reading from the background recorder.
struct MachineSample: Equatable, Sendable {
    let at: Date
    /// Percent of all cores. `nil` is not measured (warming up or unreadable), never zero.
    let cpu: Double?
    /// `nil` when the kernel refused the read.
    let memoryUsed: UInt64?
    /// 0 to 100. `nil` without a reading or without a battery, never zero.
    var batteryPercent: Double? = nil
    /// Lets `Drain` leave charging stretches out. `nil` when macOS gave no state.
    var onBattery: Bool? = nil
    /// Whole-machine bytes per second over the Mac's ports. `nil` is not measured (warming up or unreadable), never zero.
    var networkReceived: Double? = nil
    var networkSent: Double? = nil
    /// Bytes of swap in use, for RAM's 1 hour change (DA2) and the board's Pressure line. `nil` is not recorded (neither is on) or
    /// unreadable, never zero.
    var swapUsed: UInt64? = nil
}

/// The last six hours of whole-machine CPU, RAM, swap and network, kept in memory only and lost on Quit. A sleep or any other stretch
/// nobody sampled is a gap between two timestamps, never a drawn value.
struct MachineRecord: Equatable, Sendable {
    static let window: TimeInterval = 6 * 3600
    /// Seconds between background reads.
    static let sampleInterval: TimeInterval = 10
    /// Three intervals: a longer silence breaks the line.
    static let gapThreshold: TimeInterval = 3 * sampleInterval
    static let capacity = Int(window / sampleInterval) + 1

    private(set) var samples: [MachineSample] = []

    /// A timestamp at or before the newest is ignored; a wall-clock step back of more than `gapThreshold` starts a new
    /// record instead of freezing this one.
    mutating func append(_ sample: MachineSample) {
        if let last = samples.last {
            if last.at.timeIntervalSince(sample.at) > Self.gapThreshold { samples = [] }
            else if sample.at <= last.at { return }
        }
        samples.append(sample)
        let cutoff = sample.at.addingTimeInterval(-Self.window)
        let stale = samples.prefix { $0.at < cutoff }.count
        let excess = max(samples.count - Self.capacity, 0)
        samples.removeFirst(max(stale, excess))
    }

    /// Readings of the last `span` seconds, newest last.
    func samples(last span: TimeInterval) -> ArraySlice<MachineSample> {
        guard let newest = samples.last?.at else { return [] }
        let cutoff = newest.addingTimeInterval(-span)
        return samples[(samples.firstIndex { $0.at >= cutoff } ?? samples.endIndex)...]
    }

    /// `samples(last:)` for one measure, split wherever a reading is missing or the silence between two exceeds
    /// `gapThreshold`; each run is a line a chart may draw.
    func runs(last span: TimeInterval, of measure: (MachineSample) -> Double?) -> [[(at: Date, value: Double)]] {
        var result: [[(at: Date, value: Double)]] = []
        var current: [(at: Date, value: Double)] = []
        var previous: Date?
        for sample in samples(last: span) {
            let silent = previous.map { sample.at.timeIntervalSince($0) > Self.gapThreshold } ?? false
            previous = sample.at
            guard let value = measure(sample), value.isFinite else {
                if !current.isEmpty { result.append(current); current = [] }
                continue
            }
            if silent && !current.isEmpty { result.append(current); current = [] }
            current.append((sample.at, value))
        }
        if !current.isEmpty { result.append(current) }
        return result
    }
}

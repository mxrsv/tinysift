import Foundation
import os

struct ResourceSample: Equatable, Sendable {
    let at: Date
    /// `nil` is a gap (not measured), never zero.
    let value: Double?
    /// Group members this sample covers; 1 for a whole-machine series.
    let members: Int
    /// False when `value` sums only some members: it is a floor, not a comparable total.
    let complete: Bool

    init(at: Date, value: Double?, members: Int = 1, complete: Bool = true) {
        self.at = at
        self.value = value
        self.members = members
        self.complete = complete
    }

    /// Comparable total for charts and statistics; a partial sum remains available in `value`.
    var completeValue: Double? { complete ? value : nil }
}

/// How far a value moved from the oldest measured sample (`since`) to the newest (`until`).
struct ResourceChange: Equatable, Sendable {
    let delta: Double
    let since: Date
    let until: Date
    /// Members counted at `since` and at `until`; they differ when processes came or went.
    let membersThen: Int
    let membersNow: Int
    var span: TimeInterval { until.timeIntervalSince(since) }
}

enum ResourceChangeState: Equatable, Sendable {
    /// Fewer than `minimumChangeSpan` seconds between the oldest and newest measured samples.
    case collecting
    /// An endpoint is unreadable or sums only some members, so the totals cannot be compared.
    case partial
    case value(ResourceChange)
}

/// Last five minutes of one metric. Timestamps are strictly increasing.
struct ResourceSeries: Equatable, Sendable {
    static let window: TimeInterval = 5 * 60
    /// Room beyond what the window holds at the current pace. The window prunes by time; the count only bounds a flood.
    static let capacityMargin = 50
    /// Samples the window holds at the process pace, plus the margin.
    static var capacity: Int { Int(window / sampleInterval) + capacityMargin }
    /// Seconds between process reads (SP96, DA-core3): the list, the history, the culprits and the streaks advance at this fixed
    /// pace; only the machine's totals follow `Update readings every`. A read also comes at once on opening CPU or RAM, after an
    /// action, and on selecting a process.
    static var sampleInterval: TimeInterval { pace.withLock { $0 } }
    static let processPace: TimeInterval = 25
    private static let pace = OSAllocatedUnfairLock(initialState: processPace)
    #if TINY_LOGIC_CHECKS
    /// Lets the history checks written at a 2 s step run the same pace-relative rules; the app never sets it.
    static func setSampleIntervalForChecks(_ seconds: TimeInterval) { pace.withLock { $0 = seconds } }
    #endif
    /// The rate as a phrase for a sentence about the list: "every 25 seconds".
    static var everyInterval: String { "every \(Int(sampleInterval)) seconds" }
    /// Three process reads: a longer silence breaks the line.
    static var gapThreshold: TimeInterval { 3 * sampleInterval }
    static let minimumChangeSpan: TimeInterval = 60
    /// Width of the buckets a time chart draws; Peak, Avg and the shown value stay on the raw samples.
    static let drawBucket: TimeInterval = 6

    private(set) var samples: [ResourceSample] = []

    /// A sample at or before the newest timestamp replaces the newest sample and keeps its timestamp;
    /// a wall-clock step back of more than `gapThreshold` restarts the series instead of freezing it.
    mutating func append(_ value: Double?, at date: Date, members: Int = 1, complete: Bool = true) {
        let sample = ResourceSample(at: date, value: value.flatMap { $0.isFinite ? $0 : nil },
                                    members: members, complete: complete)
        if let last = samples.last, last.at.timeIntervalSince(date) > Self.gapThreshold {
            samples = [sample]
        } else if let last = samples.last, date <= last.at {
            samples[samples.count - 1] = ResourceSample(at: last.at, value: sample.value,
                                                        members: members, complete: complete)
        } else {
            samples.append(sample)
        }
        let cutoff = samples[samples.count - 1].at.addingTimeInterval(-Self.window)
        samples.removeAll { $0.at < cutoff }
        if samples.count > Self.capacity { samples.removeFirst(samples.count - Self.capacity) }
    }

    var latest: Double? { samples.last?.completeValue }
    /// Newest complete reading, even when the newest sample is missing or partial.
    var latestMeasured: (value: Double, at: Date)? {
        guard let sample = samples.last(where: { $0.completeValue != nil }), let value = sample.completeValue else { return nil }
        return (value, sample.at)
    }
    var measured: [Double] { samples.compactMap(\.completeValue) }
    var peak: Double? { measured.max() }
    var average: Double? { measured.isEmpty ? nil : measured.reduce(0, +) / Double(measured.count) }

    /// Actual first-to-last timestamp distance, `nil` below two samples.
    var span: TimeInterval? {
        guard let first = samples.first, let last = samples.last, samples.count >= 2 else { return nil }
        return last.at.timeIntervalSince(first.at)
    }

    /// Current minus oldest measured value, once they are `minimumChangeSpan` apart and both fully measured.
    var change: ResourceChangeState {
        guard let first = samples.first(where: { $0.value != nil }), let last = samples.last,
              last.at.timeIntervalSince(first.at) >= Self.minimumChangeSpan else { return .collecting }
        guard let from = first.completeValue, let to = last.completeValue else { return .partial }
        return .value(ResourceChange(delta: to - from, since: first.at, until: last.at,
                                     membersThen: first.members, membersNow: last.members))
    }

    /// Complete samples split at missing/partial readings and silences over `gapThreshold`.
    var runs: [[ResourceSample]] {
        var result: [[ResourceSample]] = []
        var current: [ResourceSample] = []
        for sample in samples {
            let broken = sample.completeValue == nil
                || current.last.map { sample.at.timeIntervalSince($0.at) > Self.gapThreshold } == true
            if broken && !current.isEmpty { result.append(current); current = [] }
            if sample.completeValue != nil { current.append(sample) }
        }
        if !current.isEmpty { result.append(current) }
        return result
    }

    /// `runs` averaged into `width`-second buckets, for drawing a smoother line. Each run is bucketed on its own,
    /// so a gap or silence is never bridged. Buckets sit on wall-clock boundaries, so the line does not
    /// reshuffle as the window slides. A run that fills fewer than two buckets is returned raw: averaging
    /// would collapse it to one point (or none) and hide it.
    func bucketedRuns(width: TimeInterval = ResourceSeries.drawBucket) -> [[ResourceSample]] {
        guard width > 0 else { return runs }
        return runs.map { run in
            var buckets: [[ResourceSample]] = []
            var key: Int?
            for sample in run {
                let next = Int((sample.at.timeIntervalSince1970 / width).rounded(.down))
                if next == key { buckets[buckets.count - 1].append(sample) } else { buckets.append([sample]); key = next }
            }
            guard buckets.count >= 2 else { return run }
            // A run keeps its true ends: the line starts at the first sample and reaches the newest one.
            return buckets.enumerated().map { index, bucket in
                let sample = Self.mean(bucket)
                guard index == 0 || index == buckets.count - 1 else { return sample }
                let end = index == 0 ? run[0] : run[run.count - 1]
                return ResourceSample(at: end.at, value: sample.value, members: sample.members, complete: sample.complete)
            }
        }
    }

    /// Every sample passed in has a value: `runs` drops gaps.
    private static func mean(_ samples: [ResourceSample]) -> ResourceSample {
        let count = Double(samples.count)
        let at = samples.reduce(0) { $0 + $1.at.timeIntervalSince1970 } / count
        let value = samples.reduce(0) { $0 + ($1.value ?? 0) } / count
        return ResourceSample(at: Date(timeIntervalSince1970: at), value: value, members: samples.last?.members ?? 1,
                              complete: samples.allSatisfy(\.complete))
    }
}

/// What the stats pages record beyond 0.5.1's series (DA10). `ResourceHistory.record` takes none while their regions are off, so a
/// release keeps no new series.
struct StatsSeriesInput {
    /// Every live session folded into one group (`ResourceTable.agentsUsage`); `nil` without a session.
    var agents: AppGroup?
    /// Compressed memory in bytes; `nil` is unreadable. Recorded only while `recordsCompressed`.
    var compressed: UInt64?
    var recordsCompressed: Bool
}

/// Whole-machine and per-app history, keyed by `AppGroup.id`. Real samples only.
struct ResourceHistory: Equatable, Sendable {
    private(set) var cpu = ResourceSeries()
    private(set) var memoryUsed = ResourceSeries()
    /// Compressed memory, for RAM's growing card (RA4); stays empty while the RAM page is off.
    private(set) var memoryCompressed = ResourceSeries()
    private(set) var appCPU: [String: ResourceSeries] = [:]
    private(set) var appMemory: [String: ResourceSeries] = [:]
    /// Sampling stopped (no window visible, or the Mac asleep) since the last sample.
    private(set) var paused = false

    mutating func pause() { paused = true }

    /// Apps missing from `groups` are dropped. The first sample after a pause longer than `gapThreshold` starts every
    /// series again: a chart shows the stretch since sampling resumed, never an old run, a gap and a lone dot from a
    /// moment the window flashed up. A silence while sampling (a slow refresh) stays a gap.
    /// `extras` adds the stats pages' series: the folded Agents group joins `groups` under its own id, so it is dropped when the last
    /// session ends like any app.
    mutating func record(at date: Date, cpu: Double?, memoryUsed: UInt64?, groups: [AppGroup], extras: StatsSeriesInput? = nil) {
        if paused, let last = self.cpu.samples.last?.at, date.timeIntervalSince(last) > ResourceSeries.gapThreshold {
            self = ResourceHistory()
        }
        paused = false
        self.cpu.append(cpu, at: date)
        self.memoryUsed.append(memoryUsed.map { Double($0) }, at: date)
        if let extras, extras.recordsCompressed { memoryCompressed.append(extras.compressed.map { Double($0) }, at: date) }
        let tracked = groups + (extras?.agents.map { [$0] } ?? [])
        Self.advance(&appCPU, tracked, at: date) { ($0.cpuPercent, $0.measuredCPUCount) }
        Self.advance(&appMemory, tracked, at: date) { ($0.memoryBytes.map { Double($0) }, $0.measuredMemoryCount) }
    }

    /// `measure` returns the summed value and how many members it covers. Appends in place: building a new dictionary while
    /// the old one still held every series copied each app's samples on every tick. The first group with an id wins.
    private static func advance(_ all: inout [String: ResourceSeries], _ groups: [AppGroup], at date: Date,
                                measure: (AppGroup) -> (value: Double?, measured: Int)) {
        let ids = Set(groups.map(\.id))
        for gone in all.keys.filter({ !ids.contains($0) }) { all.removeValue(forKey: gone) }
        var seen = Set<String>()
        for group in groups where seen.insert(group.id).inserted {
            let (value, measured) = measure(group)
            all[group.id, default: ResourceSeries()].append(value, at: date, members: group.members.count,
                                                            complete: measured == group.members.count)
        }
    }
}

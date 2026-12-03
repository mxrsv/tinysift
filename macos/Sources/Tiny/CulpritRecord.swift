import Foundation

/// One group's CPU in one process sample.
struct Culprit: Equatable, Sendable {
    let id: String
    let name: String
    /// Percent of one core, as the CPU list shows it.
    let cpu: Double
}

/// The groups using the most CPU in one process sample.
struct CulpritSample: Equatable, Sendable {
    let at: Date
    let culprits: [Culprit]
}

/// Who used the CPU at each process sample, for the machine chart's hover (DA1, CP5):
/// the top `top` groups of every sample the window took, kept for `MachineRecord.window`, in memory only. The window records only
/// while it is visible, so a stretch nobody sampled has no entry and names nobody; it is never guessed from the samples around it.
struct CulpritRecord: Equatable, Sendable {
    static let top = 5
    static let window = MachineRecord.window
    /// A chart moment names a sample only when one lies this close, one process read; a farther moment was not sampled. The chart's
    /// 10 s moments sit between 25 s reads, so a tighter tolerance would leave most of them nameless.
    static var matchTolerance: TimeInterval { ResourceSeries.sampleInterval }
    /// A flood guard, not the window: time prunes, so on-demand list reads between the 25 s ones do not cut the hour's oldest end. The
    /// margin is the extra reads (opening a page, an action, a selection) the window may hold beyond one per interval.
    static let capacityMargin = ResourceSeries.capacityMargin
    static var capacity: Int { Int(window / ResourceSeries.sampleInterval) + capacityMargin }

    private(set) var samples: [CulpritSample] = []

    /// The `top` groups by CPU, highest first, ties by id. A group with no reading or no CPU is not a culprit.
    static func ranked(_ groups: [AppGroup]) -> [Culprit] {
        let used = groups.compactMap { group -> Culprit? in
            guard let cpu = group.cpuPercent, cpu > 0 else { return nil }
            return Culprit(id: group.id, name: group.name, cpu: cpu)
        }
        return Array(used.sorted { ($0.cpu, $1.id) > ($1.cpu, $0.id) }.prefix(top))
    }

    /// `nil` records nothing (the stats region is off). A timestamp at or before the newest is ignored; a clock stepped back by
    /// more than one refresh gap starts a new record instead of freezing this one.
    mutating func record(_ culprits: [Culprit]?, at date: Date) {
        guard let culprits else { return }
        if let last = samples.last {
            if last.at.timeIntervalSince(date) > ResourceSeries.gapThreshold { samples = [] }
            else if date <= last.at { return }
        }
        samples.append(CulpritSample(at: date, culprits: culprits))
        let cutoff = date.addingTimeInterval(-Self.window)
        let stale = samples.prefix { $0.at < cutoff }.count
        let excess = max(samples.count - Self.capacity, 0)
        samples.removeFirst(max(stale, excess))
    }

    /// The culprits of the sample nearest `date`, or `nil` when none lies within `matchTolerance`.
    func culprits(at date: Date, limit: Int = CulpritRecord.top) -> [Culprit]? {
        let nearest = samples.min { abs($0.at.timeIntervalSince(date)) < abs($1.at.timeIntervalSince(date)) }
        guard let nearest, abs(nearest.at.timeIntervalSince(date)) <= Self.matchTolerance else { return nil }
        return Array(nearest.culprits.prefix(limit))
    }
}

import Foundation

/// The range control of Overview, Memory and CPU (NL-F01 to NL-F03). One value shared by the three pages `[I 6]`; it sets the span of
/// the line charts only `[I 8]`. A logic type, no view: the checks read it.
enum LookRange: String, CaseIterable, Sendable {
    /// `15m`, `1h`, `6h`, `24h` (DS77): `24h` draws from `LookDayRecord`, kept on disk across Quit.
    case quarter = "15m", hour = "1h", sixHours = "6h", day = "24h"

    var title: String { rawValue }

    var span: TimeInterval {
        switch self {
        case .quarter: 15 * 60
        case .hour: 3600
        case .sixHours: MachineRecord.window
        case .day: LookDayRecord.retention
        }
    }

    /// The step before this one; nil for the first.
    var previous: LookRange? {
        let all = Self.allCases
        guard let index = all.firstIndex(of: self), index > 0 else { return nil }
        return all[index - 1]
    }

    /// DS68: a step can be picked once the recorded history is longer than the step before it (`1h` after 15 minutes, `6h` after an
    /// hour). The first step is always open.
    func isOpen(covered: TimeInterval) -> Bool {
        guard let previous else { return true }
        return covered > previous.span
    }

    /// What a dimmed step says on hover `[I 9]`.
    var opensAfter: String? {
        switch previous {
        case nil: nil
        case .quarter: "Available after 15 minutes of running"
        case .hour: "Available after 1 hour of running"
        case .sixHours: "Available after 6 hours of running"
        case .day: "Available after 24 hours of running"
        }
    }

    /// The step a chart draws: the picked one while it is open, else the longest open step under it. The pick itself is kept, so the
    /// control returns to it once the history is long enough.
    static func effective(_ picked: LookRange, covered: TimeInterval) -> LookRange {
        var step = picked
        while !step.isOpen(covered: covered), let previous = step.previous { step = previous }
        return step
    }
}

/// What the line charts of Overview, Memory and CPU draw from (NL-F02, NL-F03). `15m` and `1h`: 10 s samples, `MachineRecord`'s since
/// launch and, before it, the hour `LookDayRecord` kept of the earlier run; minutes only where neither reaches. `6h` and `24h`: the
/// day record's minutes and the newest sample for the live end, so one chart is drawn at one pace. Sleep and Quit are gaps in all of
/// them. A logic type: the checks read it.
struct LookHistory: Equatable {
    /// A measure a line draws.
    enum Measure: Sendable {
        /// `upload` is the popover's Upload chart (UG-PO5) and the dashed line of Overview's Network lane; the minutes kept across Quit
        /// hold it since 2026-11-24.
        case cpu, memoryUsed, download, upload

        func of(_ sample: MachineSample) -> Double? {
            switch self {
            case .cpu: sample.cpu
            case .memoryUsed: sample.memoryUsed.map { Double($0) }
            case .download: sample.networkReceived
            case .upload: sample.networkSent
            }
        }

        func of(_ sample: LookDaySample) -> Double? {
            switch self {
            case .cpu: sample.cpu
            case .memoryUsed: sample.memoryUsed
            case .download: sample.networkReceived
            case .upload: sample.networkSent
            }
        }
    }

    let record: MachineRecord
    let day: LookDayRecord
    let oldest: Date?
    let newest: Date?

    init(_ record: MachineRecord, day: LookDayRecord = LookDayRecord()) {
        self.record = record
        self.day = day
        oldest = [record.samples.first?.at, day.samples.first?.at].compactMap { $0 }.min()
        newest = [record.samples.last?.at, day.samples.last?.at, day.recent.last?.at].compactMap { $0 }.max()
    }

    /// How far back the history reaches, earlier runs included: from its oldest sample to its newest, gaps counted. A step opens on it
    /// (`LookRange.isOpen`, DS68).
    var covered: TimeInterval {
        guard let oldest, let newest else { return 0 }
        return max(0, newest.timeIntervalSince(oldest))
    }

    /// DS68, NL-F03: where the line of the picked step (drawn as `LookRange.effective`) starts. Only the samples inside the step's window
    /// that hold a value of `measure` count (any measure when nil): a sample taken while CPU or the network was still warming up has none,
    /// so the line never starts at a point it cannot draw. When the oldest of them is later than the window's start by more than its
    /// record's gap, the history inside the window begins there, so the line is drawn from it across the full width and `Since` names it;
    /// nil when the window is full. Gaps inside the drawn span stay gaps. "Ran yesterday, relaunched 5 minutes ago" opens every step, and
    /// `1h` draws the 5 minutes from the left.
    func start(for picked: LookRange, of measure: Measure? = nil) -> Date? {
        start(for: picked, holding: measure.map { [$0] } ?? [])
    }

    /// One start for several lines on one time axis (Overview's lanes): the first sample inside the window that holds every one of
    /// `measures`, so each line fills the width from there and a moment sits at one x in all of them. A launch's first sample has
    /// memory but no CPU and no network, so the lines start at the next one. When no sample holds them all (a reading that cannot be
    /// read), the first sample of any measure.
    func start(for picked: LookRange, sharedBy measures: [Measure]) -> Date? {
        let range = LookRange.effective(picked, covered: covered)
        guard let window = window(last: range.span) else { return nil }
        let complete = window.day.contains { sample in measures.allSatisfy { $0.of(sample)?.isFinite == true } }
            || window.machine.contains { sample in measures.allSatisfy { $0.of(sample)?.isFinite == true } }
        return start(for: picked, holding: complete ? measures : [])
    }

    private func start(for picked: LookRange, holding measures: [Measure]) -> Date? {
        let range = LookRange.effective(picked, covered: covered)
        guard let newest, let window = window(last: range.span) else { return nil }
        let windowStart = newest.addingTimeInterval(-range.span)
        let first = window.day.first { sample in measures.allSatisfy { $0.of(sample)?.isFinite == true } }
            .map { (at: $0.at, gap: LookDayRecord.gapThreshold) }
            ?? window.machine.first { sample in measures.allSatisfy { $0.of(sample)?.isFinite == true } }
            .map { (at: $0.at, gap: MachineRecord.gapThreshold) }
        guard let first, first.at.timeIntervalSince(windowStart) > first.gap else { return nil }
        return first.at
    }

    /// `Since HH:MM`'s time for the picked step: where the lines the page draws (`measures`) start, `start(for:sharedBy:)`; nil when
    /// the window is full.
    func since(for picked: LookRange, measures: [Measure] = []) -> Date? { start(for: picked, sharedBy: measures) }

    /// The span the line of `measure` draws for the picked step: its full span, or from `start(for:of:)` to the newest sample, so a window
    /// the history does not fill draws what it holds across the chart's width instead of a stub at the right edge (DS68).
    func drawnSpan(for picked: LookRange, of measure: Measure? = nil) -> TimeInterval {
        span(for: picked, from: start(for: picked, of: measure))
    }

    /// The one span of several lines on one time axis: the step's, or from `start(for:sharedBy:)` to the newest sample.
    func drawnSpan(for picked: LookRange, sharedBy measures: [Measure]) -> TimeInterval {
        span(for: picked, from: start(for: picked, sharedBy: measures))
    }

    private func span(for picked: LookRange, from start: Date?) -> TimeInterval {
        guard let newest, let start else { return LookRange.effective(picked, covered: covered).span }
        return max(0, newest.timeIntervalSince(start))
    }

    /// The samples a chart of `span` ending at the newest sample draws from, oldest first. Up to an hour: what the day record kept from
    /// before the 10 s record (an earlier run of the app), its minutes and then its last hour of 10 s samples, then the record. Beyond:
    /// the minutes and the record's newest sample for the live end, so a long range is one pace from edge to edge, never minutes from
    /// the earlier run beside 10 s samples from this one. Without a day record (a scene, a check) the record draws every range.
    /// Nil with no history.
    private func window(last span: TimeInterval) -> (day: [LookDaySample], machine: [MachineSample])? {
        guard let newest else { return nil }
        let cutoff = newest.addingTimeInterval(-span)
        guard drawsSamples(span) else {
            let live = record.samples.last
            return (day.samples.filter { sample in sample.at >= cutoff && live.map { sample.at < $0.at } ?? true }, live.map { [$0] } ?? [])
        }
        let kept = kept(since: cutoff)
        return (kept, record.samples.filter { $0.at >= cutoff })
    }

    /// Whether a chart of `span` draws 10 s samples (`window(last:)`): up to an hour, or any span without a day record.
    private func drawsSamples(_ span: TimeInterval) -> Bool { span <= LookDayRecord.recentSpan || day.samples.isEmpty }

    /// What the day record holds from `cutoff` to the 10 s record's start: its minutes up to where its 10 s samples begin, then those.
    private func kept(since cutoff: Date) -> [LookDaySample] {
        let recordStart = record.samples.first?.at
        let recent = day.recent.filter { sample in sample.at >= cutoff && recordStart.map { sample.at < $0 } ?? true }
        let recentStart = recent.first?.at ?? recordStart
        return day.samples.filter { sample in sample.at >= cutoff && recentStart.map { sample.at < $0 } ?? true } + recent
    }

    /// The measure over the `span` ending at the newest sample (`window(last:)`), split into runs at every gap. Two runs never join
    /// across a silence longer than the slower record's gap. A launch's first samples, taken before the measure could be read (CPU and
    /// the network warm up), are no reading rather than a missing one: they do not break the line that the minutes on disk began, so a
    /// Quit shorter than the day record's gap joins in every measure, as it always did in memory's. When the window's edge falls
    /// between two samples of one run, the line starts at the edge, at the value the two samples pass through there, not at the first
    /// sample inside it.
    func runs(last span: TimeInterval, of measure: Measure) -> [[(at: Date, value: Double)]] {
        guard let newest, let window = window(last: span) else { return [] }
        let live = window.machine.drop { measure.of($0)?.isFinite != true }
        var points: [(at: Date, value: Double?, gap: TimeInterval)] = window.day.map { ($0.at, measure.of($0), LookDayRecord.gapThreshold) }
            + live.map { ($0.at, measure.of($0), MachineRecord.gapThreshold) }
        let edge = newest.addingTimeInterval(-span)
        if let first = points.first, first.at > edge, let value = first.value, value.isFinite,
           let before = sample(before: edge, of: measure, fine: drawsSamples(span), live: window.machine.count == live.count),
           first.at.timeIntervalSince(before.at) <= max(before.gap, first.gap) {
            let share = edge.timeIntervalSince(before.at) / first.at.timeIntervalSince(before.at)
            points.insert((edge, before.value + (value - before.value) * share, first.gap), at: 0)
        }
        var result: [[(at: Date, value: Double)]] = []
        var current: [(at: Date, value: Double)] = []
        var previous: (at: Date, gap: TimeInterval)?
        for point in points {
            // Between two 10 s samples the record's own threshold; next to a minute sample the minute record's.
            let silent = previous.map { point.at.timeIntervalSince($0.at) > max($0.gap, point.gap) } ?? false
            previous = (point.at, point.gap)
            guard let value = point.value, value.isFinite else {
                if !current.isEmpty { result.append(current); current = [] }
                continue
            }
            if silent && !current.isEmpty { result.append(current); current = [] }
            current.append((point.at, value))
        }
        if !current.isEmpty { result.append(current) }
        return result
    }

    /// The newest sample older than `edge` that the window's first sample follows, when it holds `measure`. On a chart of 10 s samples
    /// (`fine`): one the day record kept from before the 10 s record, or a 10 s sample when the record itself reaches back past the
    /// edge (`live`). On a chart of minutes: the minute before the edge.
    private func sample(before edge: Date, of measure: Measure, fine: Bool, live: Bool) -> (at: Date, value: Double, gap: TimeInterval)? {
        let recordStart = fine ? record.samples.first?.at : nil
        let earlier = { (sample: LookDaySample) in sample.at < edge && recordStart.map { sample.at < $0 } ?? true }
        let kept = [day.samples.last(where: earlier), fine ? day.recent.last(where: earlier) : nil].compactMap { $0 }
            .map { (at: $0.at, value: measure.of($0), gap: LookDayRecord.gapThreshold) }
        let own = fine && live ? record.samples.last { $0.at < edge }.map { (at: $0.at, value: measure.of($0), gap: MachineRecord.gapThreshold) } : nil
        guard let before = (kept + [own].compactMap { $0 }).max(by: { $0.at < $1.at }), let value = before.value, value.isFinite else { return nil }
        return (before.at, value, before.gap)
    }

    /// The stretches inside the `span` ending at the newest sample in which nothing was sampled at all (the app not running, the Mac
    /// asleep), each from the last sample before it to the first after. Lines drawn on one time axis cut these same stretches out of it
    /// (`LookLine`, DS83), whatever each measure holds, so a moment sits at one x in all of them.
    func silences(last span: TimeInterval) -> [(from: Date, until: Date)] {
        guard let window = window(last: span) else { return [] }
        let points: [(at: Date, gap: TimeInterval)] = window.day.map { ($0.at, LookDayRecord.gapThreshold) }
            + window.machine.map { ($0.at, MachineRecord.gapThreshold) }
        return zip(points, points.dropFirst()).compactMap { previous, next in
            next.at.timeIntervalSince(previous.at) > max(previous.gap, next.gap) ? (previous.at, next.at) : nil
        }
    }
}

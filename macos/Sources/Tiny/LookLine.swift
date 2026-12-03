import Foundation

/// A reading's line chart as points in a unit square (NL-F55, NL-F56, `[I 15]`): x from the start of the drawn span (0) to its newest
/// sample (1), y from the scale's floor (0) to its ceiling (1). The scale is fixed per reading, so a quiet Mac draws a quiet line; a
/// stretch nobody sampled (sleep, Quit) is a break between runs, never a bridge and never zero, and is cut out of the x axis (DS83):
/// the runs sit edge to edge with a seam where the time off was, so a day that ran three short stretches is not a wide empty chart.
/// A logic type: the view only strokes it.
struct LookLine: Equatable {
    struct Point: Equatable {
        let x: Double
        let y: Double
        /// The sample behind the point, for the hover tooltip (NL-F39): its time and its value in the reading's unit.
        let at: Date
        let value: Double
    }

    /// Where a silence between two runs was cut out of the axis (DS83): its x, and the time off it stands for, for the hover.
    struct Seam: Equatable {
        let x: Double
        let from: Date
        let until: Date

        var duration: TimeInterval { until.timeIntervalSince(from) }
    }

    /// Each run is a stretch of samples with no gap; the chart strokes each on its own.
    let runs: [[Point]]
    let seams: [Seam]

    /// The live end, where the dot sits (NL-U33): the newest point of the newest run. nil when there is nothing to draw.
    var live: Point? { runs.last?.last }

    /// The point nearest `x` (0 to 1), for the tooltip; nil left of where the history starts (DS11) or with nothing drawn.
    func nearest(to x: Double) -> Point? {
        let points = runs.joined()
        guard let first = points.first, x >= first.x - LookLine.reach else { return nil }
        return points.min { abs($0.x - x) < abs($1.x - x) }
    }

    /// How far left of the first point the pointer still shows it, as a share of the width.
    static let reach = 0.02

    var isEmpty: Bool { runs.allSatisfy(\.isEmpty) }

    static let empty = LookLine(runs: [])

    /// `runs` are `LookHistory.runs(last:of:)` for the drawn span; `ceiling` is the value at the top of the chart (the floor is 0).
    /// The x axis spans `span` seconds ending at `newest`, so a history shorter than the range fills the width (DS68) when the caller
    /// passes `LookHistory.drawnSpan`. The silence between two runs is taken out of the axis (DS83), so the runs that are left share
    /// the width and meet at a seam. The silences are the gaps between this line's runs, or `silences` when given.
    init(runs: [[(at: Date, value: Double)]], span: TimeInterval, newest: Date?, ceiling: Double, silences shared: [(from: Date, until: Date)]? = nil) {
        guard let newest, span > 0, ceiling > 0, ceiling.isFinite else {
            self.init(runs: [])
            return
        }
        let start = newest.addingTimeInterval(-span)
        let kept = runs.filter { !$0.isEmpty }
        // Each silence long enough to be time off (`minimumCut`): from a run's last sample to the next run's first, inside the span. A
        // shorter break (a refused read, a late sample) stays a break on the time axis, as it was before DS83.
        // Lines that share a time axis are given its silences (`LookHistory.silences`), so each cuts the same stretches.
        let between: [(from: Date, until: Date)] = shared ?? zip(kept, kept.dropFirst()).compactMap { previous, next in
            guard let from = previous.last?.at, let until = next.first?.at else { return nil }
            return (from, until)
        }
        let found: [(from: Date, until: Date)] = between.compactMap { silence in
            let clipped = max(silence.from, start)
            return silence.until.timeIntervalSince(clipped) >= Self.minimumCut ? (clipped, silence.until) : nil
        }
        // Runs of single samples alone would leave no width: then nothing is cut, and the axis is the span as before DS83.
        let cutTotal = found.reduce(0) { $0 + $1.until.timeIntervalSince($1.from) }
        let silences = span - cutTotal > 0 ? found : []
        let shown = span - (silences.isEmpty ? 0 : cutTotal)
        // Seconds from `start` with every silence that ended at or before `at` taken out.
        func x(_ at: Date) -> Double {
            let cut = silences.reduce(0.0) { total, silence in
                total + max(0, min(at, silence.until).timeIntervalSince(silence.from))
            }
            return min(max((at.timeIntervalSince(start) - cut) / shown, 0), 1)
        }
        let points = kept.map { run in
            run.map { sample in Point(x: x(sample.at), y: min(max(sample.value / ceiling, 0), 1), at: sample.at, value: sample.value) }
        }
        // Two cuts around a lone sample land on one x: they are one seam, from the first's start to the second's end.
        var seams: [Seam] = []
        for silence in silences {
            let seam = Seam(x: x(silence.until), from: silence.from, until: silence.until)
            if let last = seams.last, abs(last.x - seam.x) < Self.sameSeam {
                seams[seams.count - 1] = Seam(x: seam.x, from: last.from, until: seam.until)
            } else {
                seams.append(seam)
            }
        }
        self.init(runs: points, seams: seams)
    }

    /// DS83: the shortest silence cut out of the axis, the day record's own gap (3 minutes); shorter breaks keep their width.
    static let minimumCut = LookDayRecord.gapThreshold
    static let sameSeam = 1e-9

    init(runs: [[Point]], seams: [Seam] = []) {
        self.runs = runs
        self.seams = seams
    }

    /// The seam within `reach` of `x` (0 to 1), for the hover; nil when the pointer is not on one.
    func seam(near x: Double, reach: Double) -> Seam? {
        seams.filter { abs($0.x - x) <= reach }.min { abs($0.x - x) < abs($1.x - x) }
    }

    /// A seam's hover name (DS83): how long nothing was recorded.
    static func offLength(_ seam: Seam) -> String {
        let minutes = Int((seam.duration / 60).rounded())
        let length = minutes < 60 ? "\(max(minutes, 1)) min" : minutes % 60 == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(minutes % 60) min"
        return "Off \(length)"
    }

    /// A seam's hover time (DS83): from when to when nothing was recorded.
    static func offSpan(_ seam: Seam) -> String { "\(clock(seam.from))–\(clock(seam.until))" }

    private static func clock(_ date: Date) -> String {
        date.formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute())
    }

    /// Network's ceiling (`[I 15]`): 1.15 × the drawn span's peak, so the peak sits under the top edge; 1 when nothing moved.
    static func networkCeiling(_ runs: [[(at: Date, value: Double)]]) -> Double {
        let peak = runs.joined().map(\.value).max() ?? 0
        return peak > 0 ? peak * networkHeadroom : 1
    }

    static let networkHeadroom = 1.15

    /// Disk's line `[I 14]`: `DiskRecord` holds a sample every 600 s, so the line is steps (each sample holds until the next), and a
    /// flat line at the current value when the span holds fewer than two samples. Percent used, on a 0 to 100 scale.
    static func disk(_ record: DiskRecord, span: TimeInterval, now: Date, current: Double?) -> LookLine {
        let start = now.addingTimeInterval(-span)
        let inSpan = record.samples.filter { $0.at >= start && $0.at <= now && $0.total > 0 }
        let used = { (sample: DiskSample) in Double(sample.total - min(sample.free, sample.total)) / Double(sample.total) * 100 }
        guard inSpan.count >= 2 else {
            guard let current else { return .empty }
            let flat: [(at: Date, value: Double)] = [(start, current), (now, current)]
            return LookLine(runs: [flat], span: span, newest: now, ceiling: 100)
        }
        var stepped: [(at: Date, value: Double)] = []
        for (index, sample) in inSpan.enumerated() {
            if index > 0 { stepped.append((sample.at, used(inSpan[index - 1]))) }
            stepped.append((sample.at, used(sample)))
        }
        if let last = inSpan.last { stepped.append((now, current ?? used(last))) }
        return LookLine(runs: [stepped], span: span, newest: now, ceiling: 100)
    }
}

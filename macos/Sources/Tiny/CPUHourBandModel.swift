import Foundation

/// A peak of the machine's CPU in the band, marked with a dot and a label (CP5): its place on the band, the figure, the time, and
/// who was busy then, only when the window recorded it.
struct CPUBandPeak: Equatable {
    /// 0 (the band's start) to 1 (its end).
    let x: Double
    /// Percent of all cores, 0 to 100.
    let value: Double
    let when: String
    /// Names from `CulpritRecord`; empty when nobody was recorded there, never a guess.
    let who: [String]

    /// `91%`, the part of the label that stands out.
    var figure: String { "\(Int(value.rounded()))%" }

    /// ` at 13:16 · Agents · 21 and Xcode`; the names follow only when they were recorded.
    var detail: String {
        let head = " at \(when)"
        return who.isEmpty ? head : head + " · " + who.joined(separator: " and ")
    }

    var label: String { figure + detail }
}

/// What hovering the band shows (CP5, SP5): the moment, the machine's CPU, and the top apps then. `apps` is empty for a moment the
/// window did not sample.
struct CPUBandReadout: Equatable {
    let when: String
    let value: Double
    let apps: [Culprit]

    var text: String {
        let head = "\(when) · \(Int(value.rounded()))%"
        guard !apps.isEmpty else { return head + " · no apps recorded" }
        return head + " · " + apps.map { "\($0.name) \(Int($0.cpu.rounded()))%" }.joined(separator: ", ")
    }
}

/// CP5: the machine's CPU over the last hour from the machine record, thin, with its peaks marked and the culprits named only where
/// `CulpritRecord` has them. With less than an hour on record it says its real span.
struct CPUHourBand {
    /// The window the band covers.
    static let span: TimeInterval = 3_600
    /// Two peaks at most, this far apart, each standing this many points above the hour's mean.
    static let peakCount = 2
    static let peakSeparation: TimeInterval = 600
    static let peakRise = 5.0
    /// A name is given to a peak only when it was at least this share of the load at that moment.
    static let culpritShare = 0.1
    /// The band says `Last hour` from this much on record, `Last N min` below it.
    static let fullEnough: TimeInterval = 3_540
    /// The hover reads the nearest sample, and says nothing of one farther than this from the pointer's moment.
    static let readoutTolerance: TimeInterval = MachineRecord.sampleInterval * 2

    struct Point: Equatable {
        let at: Date
        let value: Double
    }

    let locked: Bool
    /// Unbroken lines, so a gap is never drawn as a line.
    let runs: [[Point]]
    let start: Date?
    let end: Date?
    let peaks: [CPUBandPeak]
    private let culprits: CulpritRecord
    private let locale: Locale
    private let now: Date

    init(record: MachineRecord, culprits: CulpritRecord, cores: Int?, locked: Bool, now: Date, locale: Locale) {
        self.locked = locked
        self.culprits = culprits
        self.locale = locale
        self.now = now
        let lines = locked ? [] : record.runs(last: Self.span, of: \.cpu).map { $0.map { Point(at: $0.at, value: $0.value) } }
        runs = lines
        let all = lines.flatMap { $0 }
        start = all.first?.at
        end = all.last?.at
        peaks = Self.peaks(all, culprits: culprits, cores: cores, now: now, locale: locale)
    }

    /// What the record covers, in seconds; zero below two readings.
    var covered: TimeInterval {
        guard let start, let end else { return 0 }
        return end.timeIntervalSince(start)
    }

    /// Fewer than two readings draw nothing.
    var hasLine: Bool { covered > 0 }

    var title: String {
        guard covered < Self.fullEnough, hasLine else { return "Last hour" }
        return "Last \(max(1, Int((covered / 60).rounded()))) min"
    }

    /// A point's place on the band, 0 to 1 across what the record covers.
    func x(of date: Date) -> Double {
        guard let start, covered > 0 else { return 0 }
        return min(1, max(0, date.timeIntervalSince(start) / covered))
    }

    /// The moment under the pointer, `fraction` of the way across the band.
    func readout(at fraction: Double) -> CPUBandReadout? {
        guard let start, covered > 0 else { return nil }
        let date = start.addingTimeInterval(min(1, max(0, fraction)) * covered)
        guard let nearest = runs.flatMap({ $0 }).min(by: { abs($0.at.timeIntervalSince(date)) < abs($1.at.timeIntervalSince(date)) }),
              abs(nearest.at.timeIntervalSince(date)) <= Self.readoutTolerance else { return nil }
        let apps = culprits.culprits(at: nearest.at, limit: 3) ?? []
        return CPUBandReadout(when: OverviewLimit.clock(nearest.at, now: now, locale: locale), value: nearest.value, apps: apps)
    }

    /// The highest point, then the highest one `peakSeparation` away from it, each only when it stands `peakRise` above the mean.
    static func peaks(_ points: [Point], culprits: CulpritRecord, cores: Int?, now: Date, locale: Locale) -> [CPUBandPeak] {
        guard points.count >= 2, let first = points.first, let last = points.last else { return [] }
        let mean = points.reduce(0) { $0 + $1.value } / Double(points.count)
        let covered = last.at.timeIntervalSince(first.at)
        var chosen: [Point] = []
        for point in points.sorted(by: { ($0.value, $1.at) > ($1.value, $0.at) }) where chosen.count < peakCount {
            guard point.value - mean >= peakRise,
                  chosen.allSatisfy({ abs($0.at.timeIntervalSince(point.at)) >= peakSeparation }) else { continue }
            chosen.append(point)
        }
        return chosen.sorted { $0.at < $1.at }.map { point in
            CPUBandPeak(x: covered > 0 ? point.at.timeIntervalSince(first.at) / covered : 0, value: point.value,
                        when: OverviewLimit.clock(point.at, now: now, locale: locale),
                        who: names(at: point, culprits: culprits, cores: cores))
        }
    }

    /// The recorded top groups at a peak, two at most, each at least `culpritShare` of the load then; none when nobody was recorded.
    private static func names(at point: Point, culprits: CulpritRecord, cores: Int?) -> [String] {
        guard let recorded = culprits.culprits(at: point.at, limit: 2) else { return [] }
        guard let cores, point.value > 0 else { return recorded.map(\.name) }
        let load = point.value * Double(cores)
        return recorded.filter { $0.cpu >= culpritShare * load }.map(\.name)
    }
}

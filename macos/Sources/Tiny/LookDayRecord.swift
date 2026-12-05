import Foundation

/// One minute of the Mac, as the range control's `24h` draws it: the mean of the record's 10 s samples in that minute. A reading that
/// was missing for the whole minute is nil, never zero.
struct LookDaySample: Codable, Equatable, Sendable {
    let at: Date
    let cpu: Double?
    let memoryUsed: Double?
    let networkReceived: Double?
    /// Upload, kept since 2026-11-24: a minute written before then has none, and its line is blank there.
    var networkSent: Double? = nil
}

/// The Mac's history kept across Quit for the new look's `24h` (NL-F01, NL-F02; DS77,
/// DS80): one sample a minute from `MachineRecord`, kept 24 hours, written to disk while the app runs. Nothing samples while the Mac
/// sleeps or the app is not running, so both read as gaps. With it, the last hour at the 10 s record's own pace (`recent`), so a
/// relaunch draws `15m` and `1h` as finely before it as after: with the minutes alone, the earlier run was a smooth line of
/// one-minute means beside this run's 10 s samples, two charts in one. A logic type: the checks read it.
struct LookDayRecord: Equatable, Sendable {
    static let sampleInterval: TimeInterval = 60
    static let retention: TimeInterval = 24 * 3600
    /// Three minutes without a sample break the line: a sleep, a Quit, a refused read.
    static let gapThreshold: TimeInterval = 3 * sampleInterval
    /// How far back `recent` reaches: the longest range a chart draws from 10 s samples (`LookRange.hour`).
    static let recentSpan: TimeInterval = 3600

    private(set) var samples: [LookDaySample] = []
    /// The 10 s samples of the last `recentSpan`, oldest first, as of the newest minute. A launch's warm-up samples, which hold memory
    /// only, are left out: they are no reading, and kept they would break CPU's and the network's line at every earlier launch.
    private(set) var recent: [LookDaySample] = []

    init(samples: [LookDaySample] = [], recent: [LookDaySample] = []) {
        let sorted = samples.sorted { $0.at < $1.at }
        if let newest = sorted.last?.at {
            let cutoff = newest.addingTimeInterval(-Self.retention)
            var kept: [LookDaySample] = []
            kept.reserveCapacity(sorted.count)
            for sample in sorted {
                if let last = kept.last, sample.at.timeIntervalSince(last.at) < Self.sampleInterval { continue }
                kept.append(sample)
            }
            if let firstValid = kept.firstIndex(where: { $0.at >= cutoff }), firstValid > 0 {
                kept.removeFirst(firstValid)
            }
            self.samples = kept
        }
        self.recent = recent.sorted { $0.at < $1.at }
    }

    private init(normalizedSamples: [LookDaySample], normalizedRecent: [LookDaySample]) {
        self.samples = normalizedSamples
        self.recent = normalizedRecent
    }

    /// Keeps `sample` when a minute has passed since the newest; drops what is older than `retention` before it. A clock set back by
    /// more than a minute restarts the record there, as `DiskRecord` does.
    @discardableResult
    mutating func append(_ sample: LookDaySample) -> Bool {
        if let last = samples.last, last.at.timeIntervalSince(sample.at) > Self.sampleInterval {
            samples.removeAll { $0.at > sample.at }
        }
        if let last = samples.last, sample.at.timeIntervalSince(last.at) < Self.sampleInterval { return false }
        samples.append(sample)
        let cutoff = sample.at.addingTimeInterval(-Self.retention)
        samples.removeAll { $0.at < cutoff }
        return true
    }

    /// Adds the minute that ended at `now`: the mean of `record`'s samples since the newest kept minute (at most one minute back). Nothing
    /// is added before a minute has passed, or when the record holds nothing for that minute (asleep, warming up). Returns whether a
    /// sample was added.
    @discardableResult
    mutating func roll(_ record: MachineRecord, now: Date) -> Bool {
        // A clock set back by more than a minute goes on to `append`, which restarts the record there; waiting for the clock to pass the
        // newest kept minute again would stall the record for as long as it was set back.
        let setBack = samples.last.map { $0.at.timeIntervalSince(now) > Self.sampleInterval } ?? false
        if !setBack, let last = samples.last, now.timeIntervalSince(last.at) < Self.sampleInterval { return false }
        // A run's first minute waits until the record holds a minute: at launch the first 10 s sample has no CPU or network yet (they
        // warm up), and a minute rolled from it alone is written without them, a hole in those lines at every launch.
        guard let first = record.samples.first, now.timeIntervalSince(first.at) >= Self.sampleInterval - MachineRecord.sampleInterval else {
            return false
        }
        let start = setBack ? now.addingTimeInterval(-Self.sampleInterval) : max(samples.last?.at ?? .distantPast, now.addingTimeInterval(-Self.sampleInterval))
        let minute = record.samples.filter { $0.at > start && $0.at <= now }
        guard !minute.isEmpty else { return false }
        func mean(_ value: (MachineSample) -> Double?) -> Double? {
            let values = minute.compactMap(value).filter(\.isFinite)
            return values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
        }
        guard append(LookDaySample(at: now, cpu: mean(\.cpu), memoryUsed: mean { $0.memoryUsed.map { Double($0) } },
                                   networkReceived: mean(\.networkReceived), networkSent: mean(\.networkSent))) else { return false }
        keepRecent(record, now: now)
        return true
    }

    /// `recent` as of `now`: what an earlier run left of the last hour, then this run's 10 s samples of it.
    private mutating func keepRecent(_ record: MachineRecord, now: Date) {
        let cutoff = now.addingTimeInterval(-Self.recentSpan)
        let runStart = record.samples.first?.at ?? now
        let earlier = recent.filter { $0.at >= cutoff && $0.at < runStart }
        let own = record.samples.filter { $0.at >= cutoff && $0.at <= now && ($0.cpu != nil || $0.networkReceived != nil) }.map { sample in
            LookDaySample(at: sample.at, cpu: sample.cpu, memoryUsed: sample.memoryUsed.map { Double($0) }, networkReceived: sample.networkReceived,
                          networkSent: sample.networkSent)
        }
        recent = earlier + own
    }

    /// What is left of the record at `now`: samples older than `retention`, or dated after now (a clock that was wrong), are dropped.
    func kept(at now: Date) -> LookDayRecord {
        let sampleMin = now.addingTimeInterval(-Self.retention)
        let recentMin = now.addingTimeInterval(-Self.recentSpan)
        let maxAt = now.addingTimeInterval(Self.sampleInterval)
        return LookDayRecord(
            normalizedSamples: samples.filter { $0.at >= sampleMin && $0.at <= maxAt },
            normalizedRecent: recent.filter { $0.at >= recentMin && $0.at <= maxAt }
        )
    }
}

/// The day record's file: one JSON under the app's Application Support folder, replaced atomically, beside `DiskRecordStore`'s.
struct LookDayRecordStore: Equatable, Sendable {
    static let fileName = "machine-day.json"

    let file: URL

    /// `recent` is absent in a file written before 2026-11-24.
    private struct Contents: Codable {
        let samples: [LookDaySample]
        var recent: [LookDaySample]?
    }

    /// Beside the disk record; nil when the app's folder cannot be named.
    static func standard() -> LookDayRecordStore? {
        DiskRecordStore.standard().map { LookDayRecordStore(file: $0.file.deletingLastPathComponent().appendingPathComponent(fileName)) }
    }

    /// What is on file, kept as of `now`. A missing, unreadable or corrupt file starts an empty record; the next save replaces it.
    func load(now: Date = Date()) -> LookDayRecord {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        guard let data = try? Data(contentsOf: file), let contents = try? decoder.decode(Contents.self, from: data) else { return LookDayRecord() }
        return LookDayRecord(samples: contents.samples, recent: contents.recent ?? []).kept(at: now)
    }

    /// Writes the whole record. A failed write is not shown: the record stays in memory and the next minute saves again.
    @discardableResult
    func save(_ record: LookDayRecord) -> Bool {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try encoder.encode(Contents(samples: record.samples, recent: record.recent)).write(to: file, options: .atomic)
            return true
        } catch {
            return false
        }
    }
}

import Foundation

/// The startup disk at one moment.
struct DiskSample: Codable, Equatable, Sendable {
    let at: Date
    let free: UInt64
    let total: UInt64
}

/// How free space moved from the oldest sample within the last day to the newest reading.
struct DiskChange: Equatable, Sendable {
    /// Bytes: negative when free space fell.
    let delta: Int64
    /// The real distance between the two readings; Overview states it when it is short of a day.
    let span: TimeInterval

    /// The span reaches the full day, within the gap between two samples.
    var coversFullDay: Bool { span >= DiskRecord.changeWindow - DiskRecord.fullDayTolerance }
}

/// Startup-disk samples kept across Quit (DA3, OV5): one about every ten minutes,
/// from the recorder's existing disk reads, for `retention`. The 24 hour change and the days to full are computed here.
struct DiskRecord: Equatable, Sendable {
    static let sampleInterval: TimeInterval = 600
    static let retention: TimeInterval = 7 * 86_400
    static let changeWindow: TimeInterval = 86_400
    /// Under this span there is no change to state.
    static let minimumSpan: TimeInterval = 3_600
    /// Samples are about `sampleInterval` apart, so the oldest one within a day can sit that far inside it.
    static let fullDayTolerance: TimeInterval = 2 * sampleInterval
    /// "Full in ~N days" shows only under this many days.
    static let fullHorizonDays = 30.0
    private static let secondsPerDay: TimeInterval = 86_400

    private(set) var samples: [DiskSample] = []
    /// The newest plausible reading, kept as a sample or not: the change ends here, so a clean shows in it at once. Not on file.
    private(set) var latest: DiskSample?

    /// Keeps `sample` when the disk reading is plausible (a total, no more free than total) and `sampleInterval` has passed since
    /// the newest; one in between only becomes `latest`. Returns whether it was kept. Samples older than `retention` before the newest are dropped.
    @discardableResult
    mutating func append(_ sample: DiskSample) -> Bool {
        guard sample.total > 0, sample.free <= sample.total else { return false }
        // A clock set back by more than a sample interval: what is dated after this sample cannot be right, so the record restarts there.
        if let last = samples.last, last.at.timeIntervalSince(sample.at) > Self.sampleInterval {
            samples.removeAll { $0.at > sample.at }
        }
        latest = sample
        if let last = samples.last, sample.at.timeIntervalSince(last.at) < Self.sampleInterval { return false }
        samples.append(sample)
        samples = Self.pruned(samples)
        return true
    }

    private static func pruned(_ samples: [DiskSample]) -> [DiskSample] {
        guard let newest = samples.last?.at else { return samples }
        let cutoff = newest.addingTimeInterval(-retention)
        return samples.filter { $0.at >= cutoff }
    }

    /// The change over the last day on this disk (another size is another Mac's), or `nil` with less than `minimumSpan` of samples to compare.
    var change: DiskChange? {
        guard let newest = latest else { return nil }
        let cutoff = newest.at.addingTimeInterval(-Self.changeWindow)
        guard let oldest = samples.first(where: { $0.at >= cutoff && $0.total == newest.total }) else { return nil }
        let span = newest.at.timeIntervalSince(oldest.at)
        guard span >= Self.minimumSpan else { return nil }
        // Free space is unsigned and falls as often as it grows, so subtract after converting.
        return DiskChange(delta: Int64(clamping: newest.free) - Int64(clamping: oldest.free), span: span)
    }

    /// Days until free space runs out at the pace of `change`; only while it is falling and the answer is under `fullHorizonDays`.
    var daysToFull: Double? {
        guard let change, change.delta < 0, let newest = latest else { return nil }
        let bytesPerDay = Double(-change.delta) / change.span * Self.secondsPerDay
        let days = Double(newest.free) / bytesPerDay
        return days.isFinite && days < Self.fullHorizonDays ? days : nil
    }
}

extension DiskRecord {
    /// Samples read from a file: sorted, implausible ones and repeats dropped, the oldest pruned. Never trusts the file's order.
    init(normalizing samples: [DiskSample]) {
        let sorted = samples
            .filter { $0.total > 0 && $0.free <= $0.total }
            .sorted { $0.at < $1.at }
        var kept: [DiskSample] = []
        kept.reserveCapacity(sorted.count)
        for sample in sorted {
            if let last = kept.last, sample.at.timeIntervalSince(last.at) < Self.sampleInterval { continue }
            kept.append(sample)
        }
        self.samples = Self.pruned(kept)
        latest = self.samples.last
    }
}

/// The record's file: one small JSON under the app's Application Support folder, replaced atomically.
struct DiskRecordStore: Equatable, Sendable {
    static let fileName = "disk-samples.json"

    let file: URL

    private struct Contents: Codable { let samples: [DiskSample] }

    /// Beside the Clean run reports, in the app's own folder; nil when that folder cannot be named.
    static func standard() -> DiskRecordStore? {
        CleanRunReportStore.standard().map { DiskRecordStore(file: $0.directory.deletingLastPathComponent().appendingPathComponent(fileName)) }
    }

    /// What is on file. A missing, unreadable or corrupt file starts an empty record; the next save replaces it.
    func load(now: Date = Date()) -> DiskRecord {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        guard let data = try? Data(contentsOf: file), let contents = try? decoder.decode(Contents.self, from: data) else {
            return DiskRecord()
        }
        // A sample dated after now (a clock that was wrong when it was written) would silence every later one: it is not kept.
        return DiskRecord(normalizing: contents.samples.filter { $0.at <= now.addingTimeInterval(DiskRecord.sampleInterval) })
    }

    /// Writes the whole record. A failed write is not an error to show: the record stays in memory and the next sample saves again.
    @discardableResult
    func save(_ record: DiskRecord) -> Bool {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try encoder.encode(Contents(samples: record.samples)).write(to: file, options: .atomic)
            return true
        } catch {
            return false
        }
    }
}

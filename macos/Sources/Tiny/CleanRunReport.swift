import Foundation
import Observation
import TinyEngine

// One JSON file per Clean run (RM4, FG2, open question 4). Written from TinySift's own
// process into its Application Support folder and never sent anywhere: the record a person or a maintainer reads when a figure and
// the freed space disagree. Logic only, no SwiftUI.
//
// Public API
//   CleanRunReport                 what one run planned, did and measured, with the free-space readings
//   CleanRunReportStore            the folder, one file per run named by its start time, the last `kept` kept
//   CleanRunRecorder               CleanState's: begins a report at confirmation, fills it from the run, reads free space again later

struct CleanRunReport: Codable, Equatable {
    struct Item: Codable, Equatable {
        let category: String
        let path: String
        /// The scan's size: what was planned, not what was freed.
        let plannedBytes: UInt64
        /// Measured by core: blocks before the removal minus what is still there after it.
        let freedBytes: UInt64
        let freedIsUpperBound: Bool
        /// What of the item stays after a failed removal (core's `bytesLeft`).
        let leftBytes: UInt64
        let outcome: String
        let extent: String?
        let cause: String?
        /// Core's English diagnostic; kept here, never shown on screen (RM2).
        let rawError: String?
    }

    struct Reading: Codable, Equatable {
        let at: Date
        let freeBytes: Int64
    }

    let startedAt: Date
    /// What the confirmed preview promised: freed for good (the button's figure, FG1), moved to the Trash, a prune's ceiling and
    /// runtime requests, each apart.
    let confirmedFreeBytes: UInt64
    let confirmedTrashBytes: UInt64
    let confirmedPruneUpToBytes: UInt64
    let confirmedRequestedBytes: UInt64
    var finishedAt: Date?
    var bytesFreed: UInt64 = 0
    var bytesFreedIsUpperBound = false
    var bytesMovedToTrash: UInt64 = 0
    var bytesRequested: UInt64 = 0
    var bytesLeft: UInt64 = 0
    var stopped: String?
    /// Set when the run threw instead of returning a report: what happened to the items is unknown.
    var error: String?
    var items: [Item] = []
    /// The startup volume's free space: the first reading right before the run, then right after it, then about 30 s later.
    var freeSpace: [Reading] = []

    init(preview: FfiPreview, startedAt: Date) {
        self.startedAt = startedAt
        confirmedFreeBytes = preview.bytesToFree
        confirmedTrashBytes = preview.bytesToTrash
        confirmedPruneUpToBytes = preview.bytesPruneUpTo
        confirmedRequestedBytes = preview.bytesRequested
    }

    /// Fills in what the run did, from its report.
    func finished(by report: FfiRemovalReport, at time: Date) -> CleanRunReport {
        var next = self
        next.finishedAt = time
        next.bytesFreed = report.bytesFreed
        next.bytesFreedIsUpperBound = report.bytesFreedIsUpperBound
        next.bytesMovedToTrash = report.bytesMovedToTrash
        next.bytesRequested = report.bytesRequested
        next.bytesLeft = report.bytesLeft
        next.stopped = report.stopped.map { String(describing: $0) }
        next.items = report.results.map { result in
            Item(category: result.categoryId, path: result.path, plannedBytes: result.sizeBytes, freedBytes: result.bytesFreed,
                 freedIsUpperBound: result.bytesFreedIsUpperBound, leftBytes: result.bytesLeft, outcome: Self.outcome(result.outcome),
                 extent: result.extent.map { String(describing: $0) }, cause: result.cause.map { String(describing: $0) },
                 rawError: result.rawError)
        }
        return next
    }

    /// "deleted", "failed: deleteFailed", "skipped: appRunning": the outcome without core's detail text (that is `rawError`).
    static func outcome(_ outcome: FfiRemovalOutcome) -> String {
        switch outcome {
        case .movedToTrash: "movedToTrash"
        case .deleted: "deleted"
        case .trashEmptied: "trashEmptied"
        case .pruned: "pruned"
        case .removalRequested: "removalRequested"
        case .failed(let reason, _, _): "failed: \(reason)"
        case .skipped(let reason, _): "skipped: \(reason)"
        case .notAttempted: "notAttempted"
        }
    }

    /// How much the free space rose from the reading before the run, the larger rise of the later readings (open question 4: a tool
    /// that finishes in the background can make the first one too early). Nil until there is a reading before and one after.
    var freeRise: Int64? {
        guard let before = freeSpace.first, freeSpace.count > 1 else { return nil }
        return freeSpace.dropFirst().map { $0.freeBytes - before.freeBytes }.max()
    }
}

/// `~/Library/Application Support/<bundle id>/clean-runs/`, one file per run, the newest `kept`.
struct CleanRunReportStore: Equatable {
    static let kept = 20
    static let prefix = "clean-run-"

    let directory: URL

    /// The app's own folder; nil without a bundle ID (a check's process must never write into the
    /// release app's files) or when the Application Support folder cannot be named.
    static func standard(bundleID: String? = Bundle.main.bundleIdentifier) -> CleanRunReportStore? {
        guard let bundleID, let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        let folder = support.appendingPathComponent(bundleID, isDirectory: true)
        return CleanRunReportStore(directory: folder.appendingPathComponent("clean-runs", isDirectory: true))
    }

    /// "clean-run-2026-11-06T12-24-03Z.json": the start time in UTC, no colons, so the names sort by time.
    static func name(for start: Date) -> String { prefix + stamp.string(from: start) + ".json" }

    nonisolated(unsafe) private static let stamp: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = "yyyy-MM-dd'T'HH-mm-ss'Z'"
        return formatter
    }()

    /// Writes `report` atomically under `name`, or under a new name from its start time (a second run in the same second gets
    /// "-2"), then keeps the newest `kept` files of this store. Returns the name it wrote.
    @discardableResult
    func write(_ report: CleanRunReport, as name: String? = nil) throws -> String {
        let manager = FileManager.default
        try manager.createDirectory(at: directory, withIntermediateDirectories: true)
        let chosen = name ?? freshName(for: report.startedAt)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(report).write(to: directory.appendingPathComponent(chosen), options: .atomic)
        // The report is written: a failed prune must not make the caller think otherwise and write the run again under a new name.
        try? prune()
        return chosen
    }

    /// The run reports in this folder, oldest first. Only files this store names: nothing else in the folder is ever touched.
    func names() -> [String] {
        let all = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        // Compared without ".json", so "…Z" sorts before "…Z-2", the second run of the same second.
        return all.filter { $0.hasPrefix(Self.prefix) && $0.hasSuffix(".json") }.sorted { $0.dropLast(5) < $1.dropLast(5) }
    }

    func read(_ name: String) throws -> CleanRunReport {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(CleanRunReport.self, from: Data(contentsOf: directory.appendingPathComponent(name)))
    }

    private func freshName(for start: Date) -> String {
        let base = Self.name(for: start)
        let taken = Set(names())
        guard taken.contains(base) else { return base }
        let stem = base.dropLast(".json".count)
        return (2...).lazy.map { "\(stem)-\($0).json" }.first { !taken.contains($0) } ?? base
    }

    private func prune() throws {
        for name in names().dropLast(Self.kept) {
            try FileManager.default.removeItem(at: directory.appendingPathComponent(name))
        }
    }
}

/// Records each run (RM4) and the free-space readings the done view reads (FG2): one before the run, one right after it, one about
/// `settleDelay` later. One delayed task per run, never a timer.
@MainActor @Observable
final class CleanRunRecorder {
    /// Where reports go; nil writes none. The app sets the standard folder at launch; checks set a temporary one, scenes none.
    @ObservationIgnored var store: CleanRunReportStore?
    /// The startup volume's free bytes; checks pass their own.
    @ObservationIgnored var readFreeSpace: @MainActor () -> Int64? = { CleanDiskReading.startupVolume()?.free }
    @ObservationIgnored var settleDelay: Duration = .seconds(30)

    /// The latest run's report, also after it is written.
    private(set) var current: CleanRunReport?
    @ObservationIgnored private var fileName: String?
    @ObservationIgnored private var settling: Task<Void, Never>?

    /// The person confirmed `preview`; the first reading is taken now, before anything changes.
    func begin(_ preview: FfiPreview, at time: Date) { begin(CleanRunReport(preview: preview, startedAt: time), at: time) }

    /// Any run's report, begun: the first free-space reading is taken now.
    func begin(_ started: CleanRunReport, at time: Date) {
        settling?.cancel()
        fileName = nil
        var report = started
        if let free = readFreeSpace() { report.freeSpace.append(.init(at: time, freeBytes: free)) }
        current = report
    }

    /// The run returned `report`: fill it in, read the free space, write, and read once more later.
    func finish(_ report: FfiRemovalReport, at time: Date) {
        guard let started = current else { return }
        finish(started.finished(by: report, at: time), at: time)
    }

    /// Any run's finished report: read the free space, write, and read once more later.
    func finish(_ finished: CleanRunReport, at time: Date) {
        current = finished
        addReading(at: time)
        settling = Task { [weak self, settleDelay] in
            try? await Task.sleep(for: settleDelay)
            guard !Task.isCancelled, let self else { return }
            self.addReading(at: Date())
        }
    }

    /// The run threw: what happened to its items is unknown, so the report says so and lists none.
    func fail(_ message: String, at time: Date) {
        guard var report = current else { return }
        report.finishedAt = time
        report.error = message
        current = report
        addReading(at: time)
    }

    /// Waits for the later reading; checks use it instead of the delay.
    func settled() async { await settling?.value }

    private func addReading(at time: Date) {
        guard var report = current else { return }
        if let free = readFreeSpace() { report.freeSpace.append(.init(at: time, freeBytes: free)) }
        current = report
        // A report that cannot be written is lost, never retried or shown: the run itself already happened.
        fileName = (try? store?.write(report, as: fileName)) ?? fileName
    }
}

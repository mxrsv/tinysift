import Foundation
import TinyEngine

// What the last week's disk measurements found, one a day, so two of them can say where the disk grew (spec
// 2026-12-13-widget-board, D313).
//
// Public API
//   DiskGrowthEntry                 one finished measurement, reduced to what a comparison needs
//   DiskGrowthHistory.append(_:)    keeps the newest measurement of each day, `retention` back
//   DiskGrowthHistory.pair(_:)      the newest measurement and the one to set it against
//   DiskGrowthStore                 the history's file, beside `DiskBreakdownStore`'s

/// One finished measurement: the disk's own figures and each item with the large folders inside it.
struct DiskGrowthEntry: Codable, Equatable, Sendable {
    struct Folder: Codable, Equatable, Sendable {
        /// Its path below the item (`Xcode/DerivedData`).
        let name: String
        let bytes: UInt64
    }

    struct Place: Codable, Equatable, Sendable {
        enum Kind: String, Codable, Sendable { case folder, file, app, container, volume }

        /// Core's name of it: `~/Library/Caches`, an app's name, a container's identifier, a volume's name.
        let name: String
        let path: String?
        let kind: Kind
        let bytes: UInt64
        let inside: [Folder]

        /// The same item in another measurement: its path, or the name of what has none (a volume).
        var id: String { path ?? "volume:\(name)" }
    }

    /// Items under this are left to `DiskGrowth`'s smaller changes: thousands of preference files would fill the history. Core reports a
    /// folder inside an item from the same size (`MIN_SPOT_BYTES`), so one that is missing holds up to this, not nothing.
    static let minimumBytes: UInt64 = 10_000_000

    let at: Date
    /// How long the measurement took: what a daily one costs, read from the file on a development build.
    let seconds: TimeInterval
    /// Two measurements compare only when both had Full Disk Access or neither had it.
    let withAccess: Bool
    /// The disk's whole size, which tells another disk (a Mac set up from this one's backup); nil in a file from before it was kept.
    let total: UInt64?
    let used: UInt64
    let notMeasured: UInt64
    let places: [Place]

    init(at: Date, seconds: TimeInterval, withAccess: Bool, total: UInt64? = nil, used: UInt64, notMeasured: UInt64, places: [Place]) {
        self.at = at
        self.seconds = seconds
        self.withAccess = withAccess
        self.total = total
        self.used = used
        self.notMeasured = notMeasured
        self.places = places
    }

    init(_ result: DiskBreakdownState.Result, seconds: TimeInterval) {
        self.init(at: result.at, seconds: seconds, withAccess: result.measuredWithAccess, total: result.report.containerBytes, used: result.report.usedBytes,
                  notMeasured: result.report.notMeasuredBytes,
                  places: result.report.groups.flatMap(\.items).filter { $0.bytes >= Self.minimumBytes }.map { item in
                      Place(name: item.name, path: item.path, kind: Self.kind(item.kind), bytes: item.bytes,
                            inside: item.inside.map { Folder(name: $0.name, bytes: $0.bytes) })
                  })
    }

    private static func kind(_ kind: FfiDiskItemKind) -> Place.Kind {
        switch kind {
        case .folder: .folder
        case .file: .file
        case .app: .app
        case .container: .container
        case .volume: .volume
        }
    }
}

/// Which earlier measurement the newest is set against.
enum DiskGrowthSpan: CaseIterable, Equatable, Sendable {
    case day, week

    var length: TimeInterval { self == .day ? 86_400 : 7 * 86_400 }
}

struct DiskGrowthHistory: Equatable, Sendable {
    /// A week and a day, so a week-old measurement is still here when the next one is taken a little late.
    static let retention: TimeInterval = 8 * 86_400
    /// A comparison closer than this says more about the hour than about the day.
    static let minimumSpan: TimeInterval = 18 * 3_600

    /// Oldest first, one a day, or two of one date at least `minimumSpan` apart.
    private(set) var entries: [DiskGrowthEntry] = []

    /// The entries of a file, whose order is not trusted. One dated after `now` (a wrong clock) is dropped.
    init(_ entries: [DiskGrowthEntry] = [], now: Date = .distantFuture, calendar: Calendar = .current) {
        for entry in entries.sorted(by: { $0.at < $1.at }) where entry.at <= now { append(entry, calendar: calendar) }
    }

    /// Adds a finished measurement. The newest of a day replaces that day's earlier one; what is older than `retention`, or dated after
    /// the new one (the clock was set back), goes. Two far enough apart to compare both stay, or a move across time zones would lose one.
    mutating func append(_ entry: DiskGrowthEntry, calendar: Calendar = .current) {
        entries.removeAll {
            $0.at >= entry.at || entry.at.timeIntervalSince($0.at) > Self.retention
                || calendar.isDate($0.at, inSameDayAs: entry.at) && entry.at.timeIntervalSince($0.at) < Self.minimumSpan
        }
        entries.append(entry)
    }

    /// The newest measurement and the earlier one nearest to `span` before it, or nil while there is none to compare with.
    func pair(_ span: DiskGrowthSpan) -> (from: DiskGrowthEntry, to: DiskGrowthEntry)? {
        guard let to = entries.last else { return nil }
        let age = { (entry: DiskGrowthEntry) in to.at.timeIntervalSince(entry.at) }
        return entries.dropLast().filter { $0.withAccess == to.withAccess && ($0.total ?? to.total) == to.total && age($0) >= Self.minimumSpan }
            .min { abs(age($0) - span.length) < abs(age($1) - span.length) }
            .map { ($0, to) }
    }

    /// The spans worth a choice: both only when they compare with different measurements.
    var spans: [DiskGrowthSpan] {
        guard let day = pair(.day), let week = pair(.week) else { return [] }
        return day.from.at == week.from.at ? [.week] : [.day, .week]
    }
}

/// The history's file: one JSON beside the last measurement's, replaced atomically. A missing, corrupt or other-version file is an empty
/// history, which the next measurement starts again.
struct DiskGrowthStore: Equatable, Sendable {
    static let fileName = "disk-history.json"
    /// Raised when the saved shape changes; a file of another version is not read.
    static let version = 1

    let file: URL

    private struct Contents: Codable {
        let version: Int
        let entries: [DiskGrowthEntry]
    }

    static func standard() -> DiskGrowthStore? {
        DiskBreakdownStore.standard().map { DiskGrowthStore(file: $0.file.deletingLastPathComponent().appendingPathComponent(fileName)) }
    }

    func load(now: Date = Date()) -> DiskGrowthHistory {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        guard let data = try? Data(contentsOf: file), let contents = try? decoder.decode(Contents.self, from: data),
              contents.version == Self.version else { return DiskGrowthHistory() }
        return DiskGrowthHistory(contents.entries, now: now)
    }

    /// A failed write is no error to show: the history stays in memory and the next measurement saves again.
    @discardableResult
    func save(_ history: DiskGrowthHistory) -> Bool {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .secondsSince1970
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try encoder.encode(Contents(version: Self.version, entries: history.entries)).write(to: file, options: .atomic)
            return true
        } catch {
            return false
        }
    }
}

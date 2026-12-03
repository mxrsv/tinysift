import Foundation
import TinyEngine

/// What Overview's CPU tile says (OV3): the total, the whole cores' worth left of the machine, the load's direction and one cell
/// per core. Every figure is derived here from the sample, never typed in; an unread sample gives no tile (`nil`), never a zero.
struct OverviewCPU: Equatable {
    /// The whole machine's busy share, 0 to 100.
    let percent: Int
    let cores: Int?
    /// `floor(cores × (1 − busy))` (SP36): a count of whole cores left, not a per-core threshold.
    let coresFree: Int?
    let trend: LoadTrend?
    /// Per core in core's own order, with `nil` for a core that did not report.
    let loads: [Double?]
    let kinds: [CoreKind]?

    /// How loud the whole Mac is (`Severity.cpu`): it colours CPU's data and adds a pill (owner, 2026-11-11).
    var severity: Severity { Severity.cpu(Double(percent)) }

    init?(usage: FfiSystemUsage?, kinds: [CoreKind]? = CoreClusters.kinds) {
        guard let usage, !usage.cpuWarmingUp, let reading = usage.cpuPercent, reading.isFinite else { return nil }
        let busy = min(max(Double(reading), 0), 100)
        percent = Int(busy.rounded())
        let count = usage.logicalCores.map(Int.init) ?? (usage.cpuCores.isEmpty ? nil : usage.cpuCores.count)
        cores = count
        coresFree = count.map { Self.coresFree(busy: busy, cores: $0) }
        trend = usage.loadAverage.flatMap { LoadTrend(one: $0.one, fifteen: $0.fifteen) }
        loads = usage.cpuCores.map { $0.map(Double.init) }
        self.kinds = kinds
    }

    /// Whole cores left of `cores` when `busy` percent of the machine is in use. Integer-safe where `1 − 0.9` is not exactly 0.1.
    static func coresFree(busy: Double, cores: Int) -> Int {
        min(cores, max(0, Int((Double(cores) * (100 - busy) / 100).rounded(.down))))
    }

    /// `7 of 12 cores free`; `nil` when the Mac's core count is unknown.
    var second: String? {
        guard let cores, let coresFree else { return nil }
        return "\(coresFree) of \(cores) cores free"
    }
}

/// The three parts of used memory (OV4), present only when core read all of them together.
struct OverviewMemoryParts: Equatable {
    let apps: UInt64
    let wired: UInt64
    let compressed: UInt64
}

/// macOS's memory pressure as a word and a severity.
enum OverviewPressure: Equatable {
    case normal, warning, critical

    init(_ pressure: FfiMemoryPressure) {
        switch pressure {
        case .normal: self = .normal
        case .warning: self = .warning
        case .critical: self = .critical
        }
    }

    var word: String {
        switch self {
        case .normal: "Normal"
        case .warning: "Warning"
        case .critical: "Critical"
        }
    }

    /// The tone RAM's data takes (SP78), the same cut-offs as `Severity.memory`.
    var severity: Severity {
        switch self {
        case .normal: .normal
        case .warning: .warning
        case .critical: .critical
        }
    }
}

/// What Overview's RAM tile says (OV4): the used total of the whole, the pressure macOS reports, and the composition. macOS gives no
/// byte threshold, so no "room before pressure" is invented; the rest is `free or cached`.
struct OverviewRAM: Equatable {
    let used: UInt64
    let total: UInt64
    let parts: OverviewMemoryParts?
    let pressure: OverviewPressure?

    init?(usage: FfiSystemUsage?) {
        guard let usage, let used = usage.memoryUsedBytes, let total = usage.memoryTotalBytes, total > 0 else { return nil }
        self.used = used
        self.total = total
        parts = if let apps = usage.memoryAppsBytes, let wired = usage.memoryWiredBytes, let compressed = usage.memoryCompressedBytes {
            OverviewMemoryParts(apps: apps, wired: wired, compressed: compressed)
        } else {
            nil
        }
        pressure = usage.memoryPressure.map(OverviewPressure.init)
    }

    /// What the used figure does not hold, never below zero.
    var free: UInt64 { total > used ? total - used : 0 }

    /// `41.2` and `of 64 GB`: the unit of the used figure is dropped when the total says it.
    var lead: (number: String, unit: String) {
        let usedText = StorageText.split(ResourceFormat.bytes(Double(used)))
        let totalText = ResourceFormat.bytes(Double(total))
        let totalUnit = StorageText.split(totalText).unit
        return (usedText.number, usedText.unit == totalUnit ? "of \(totalText)" : "\(usedText.unit) of \(totalText)")
    }

    static func text(_ bytes: UInt64) -> String { ResourceFormat.bytes(Double(bytes)) }
}

/// What Overview's Disk tile says (OV5): free space, how it moved in the last day, and the days left only while it is falling. Text
/// only (SP19). The change comes from the samples kept across Quit (`DiskRecord`) and says its real span when it is short of a day.
struct OverviewDisk: Equatable {
    struct Change: Equatable {
        let arrow: ChangeArrow
        /// `3.2 GB`, or `No change`.
        let amount: String
        /// The span the change covers: 24, or fewer while less than a day is on file.
        let hours: Int
        /// `~19 days`; only while free space is falling and the answer is under a month.
        let daysToFull: String?
        /// A change measured over a whole day: the foot writes it as a pace.
        let perDay: Bool

        /// `in 24 h`, `in 7 h`.
        var span: String { "in \(hours) h" }
        /// What follows the amount on the tile's foot line (OV5, SP103): `/day` for a change over a whole day, the real span
        /// below that (` in 7 h`), so a shorter record is never scaled up to a day. `No change` keeps its span.
        var footSuffix: String { perDay ? "/day" : " \(span)" }
    }

    let free: String
    let total: UInt64
    let freeBytes: UInt64
    let change: Change?
    /// The startup disk's share used against `Severity.disk`'s cut-offs: a pill on the tile while it is getting full (SP78).
    let severity: Severity

    init?(capacity: FfiDiskCapacity?, record: DiskRecord) {
        guard let capacity, capacity.totalBytes > 0 else { return nil }
        free = ResourceFormat.fileBytes(capacity.availableBytes)
        total = capacity.totalBytes
        freeBytes = capacity.availableBytes
        severity = .disk(usedBytes: StorageState.usedBytes(capacity), totalBytes: capacity.totalBytes)
        change = record.change.map { change in
            let arrow = ChangeArrow(.diskFree, delta: Double(change.delta))
            let hours = change.coversFullDay ? Self.hoursPerDay : max(1, Int((change.span / Self.secondsPerHour).rounded()))
            return Change(arrow: arrow, amount: change.delta == 0 ? "No change" : ResourceFormat.fileBytes(UInt64(change.delta.magnitude)),
                          hours: hours, daysToFull: record.daysToFull.map(Self.daysText),
                          // From the hours the tile would state, so a span that rounds to a day never reads `in 24 h` again (SP103).
                          perDay: hours == Self.hoursPerDay && change.delta != 0)
        }
    }

    private static let secondsPerHour: TimeInterval = 3_600
    private static let hoursPerDay = 24

    static func daysText(_ days: Double) -> String {
        let whole = max(1, Int(days.rounded()))
        return whole == 1 ? "~1 day" : "~\(whole) days"
    }
}

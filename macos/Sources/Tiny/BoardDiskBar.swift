import Foundation
import TinyEngine

// The Disk tile's coloured bar (spec 2026-12-13-widget-board, D323), as logic: what fills the disk by the last measurement's groups, in
// the colours the Disk sheet gives them, and how the week changed it. `BoardTile.swift` draws it.
//
// Public API
//   BoardDiskBar(capacity:report:measuredAt:record:now:)   the bar's parts, the names under it and the week's change

struct BoardDiskBar: Equatable {
    struct Part: Equatable, Identifiable {
        let name: String
        /// 0 to 1 of the whole disk.
        let share: Double
        let fill: BoardDiskSheet.Part.Fill
        var id: String { name }
    }

    /// The groups largest first, `Not measured`, then what is free. Before any measurement: used, then free.
    let parts: [Part]
    /// The largest parts, named under the bar in the bar's own order; empty before a measurement.
    let legend: [Part]
    /// `18.6 GB used this week` or `7.7 GB freed in 4 days`, never a sign: beside a free figure `−7.7 GB` reads as space lost. Nil under
    /// `minimumChange` or without a day of samples.
    var change: String?
    /// The change for VoiceOver, with room for `18.6 GB more used this week`.
    let spokenChange: String?
    /// How long ago the split was measured (`2 days ago`): the figure over it is read now, the split is not (D353). Nil before a measurement.
    let age: String?
    /// Measured a day or more ago: the bar and its names are gray.
    let old: Bool
    /// The words of a measurement that runs, in the names' place.
    var measuring: String?

    /// The tile names no more than this many parts; the sheet names the rest.
    static let named = 4
    /// A smaller change is a day's ordinary coming and going.
    static let minimumChange: UInt64 = 1_000_000_000
    static let oldAfter: TimeInterval = 86_400
    /// Under a day of samples there is no week to speak of.
    static let minimumSpan = DiskRecord.changeWindow - DiskRecord.fullDayTolerance

    /// `capacity` is the reading the tile's figure shows. The used part is that reading's; the measurement only says how it is split, so
    /// the bar never disagrees with the figure over it, and it writes no size of its own.
    init(capacity: FfiDiskCapacity, report: FfiDiskBreakdown?, measuredAt: Date? = nil, record: DiskRecord, now: Date) {
        let total = Double(max(capacity.totalBytes, 1))
        let free = min(capacity.availableBytes, capacity.totalBytes)
        let used = Double(capacity.totalBytes - free) / total
        let measured = report.map { BoardDiskSheet.usedParts($0) } ?? []
        let sum = measured.reduce(0.0) { $0 + Double($1.bytes) }
        let split = sum > 0 ? measured.map { Part(name: $0.name, share: Double($0.bytes) / sum * used, fill: $0.fill) }
            : [Part(name: "Used", share: used, fill: .shade(0))]
        parts = (split + [Part(name: BoardDiskSheet.freeName, share: 1 - used, fill: .free)]).filter { $0.share > 0 }
        let largest = Set(split.filter { $0.share > 0 }.sorted { $0.share > $1.share }.prefix(Self.named).map(\.id))
        legend = sum > 0 ? split.filter { largest.contains($0.id) } : []
        let measuredAt = legend.isEmpty ? nil : measuredAt
        age = measuredAt.map { CleanLastScan.age(of: $0, at: now) }
        old = measuredAt.map { now.timeIntervalSince($0) >= Self.oldAfter } ?? false
        let moved = Self.change(free: free, total: capacity.totalBytes, record: record, now: now)
        change = moved.map { "\($0.size) \($0.freed ? "freed" : "used") \($0.when)" }
        spokenChange = moved.map { "\($0.size) \($0.freed ? "freed" : "more used") \($0.when)" }
    }

    /// From the oldest sample of the last week, on this disk (another size is another Mac's), to the figure on the tile: both are free space, so a clean shows in it at once.
    private static func change(free: UInt64, total: UInt64, record: DiskRecord, now: Date) -> (freed: Bool, size: String, when: String)? {
        guard let oldest = record.samples.first(where: { $0.total == total && now.timeIntervalSince($0.at) <= DiskRecord.retention }) else { return nil }
        let span = now.timeIntervalSince(oldest.at)
        let moved = free > oldest.free ? free - oldest.free : oldest.free - free
        guard span >= minimumSpan, moved >= minimumChange else { return nil }
        let days = max(1, Int((span / 86_400).rounded()))
        let when = days >= 6 ? "this week" : days == 1 ? "in a day" : "in \(days) days"
        return (free > oldest.free, BoardSystem.size(moved), when)
    }

    /// What VoiceOver adds to the tile's figure: the change, then the largest parts or the measurement's words.
    var spoken: [String] {
        let most = legend.isEmpty ? nil : "mostly " + legend.map(\.name).joined(separator: ", ")
        return [spokenChange, measuring ?? most, measuring == nil ? age.map { "measured \($0)" } : nil].compactMap { $0 }
    }
}

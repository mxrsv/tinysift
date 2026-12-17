
import SwiftUI
import TinyEngine

/// Done's before/after line (LV-S4, spec section 5): the free space read before the run (`CleanRunReport.freeSpace`) and now (the disk
/// Storage reads when the page appears and when a run ends). The bar is the disk: used now, the part the free space rose by, free before.
/// Nothing when either reading is missing; it never shows a planned figure.
struct LookSmartCleanFreeSpace: Equatable {
    let before: Int64
    let now: Int64
    let capacity: Int64?

    init?(before: Int64?, now: Int64?, capacity: Int64?) {
        guard let before, let now, before >= 0, now >= 0 else { return nil }
        self.before = before
        self.now = now
        self.capacity = capacity.flatMap { $0 >= max(before, now) && $0 > 0 ? $0 : nil }
    }

    static let usedName = "Used now", freedName = "Freed", beforeName = "Free before"

    /// `Free now 251 GB · was 248 GB`.
    var line: String { "Free now \(Self.text(now)) · was \(Self.text(before))" }

    /// What the free space rose by; zero when macOS still holds it.
    var rise: Int64 { max(0, now - before) }

    /// The bar's parts in bar order: used now, the rise, free before; nil without a capacity.
    var parts: [(name: String, bytes: Int64)]? {
        guard let capacity else { return nil }
        return [(Self.usedName, capacity - now), (Self.freedName, rise), (Self.beforeName, min(before, now))]
    }

    private static func text(_ bytes: Int64) -> String { CleanCopy.bytes(UInt64(max(0, bytes))) }
}

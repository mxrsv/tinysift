#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The fixture Mac's disk and the Smart Clean ticks the board's Review and result scenes draw on.
enum LookSmartCleanScene {
    enum Ticked: Equatable {
        case largest(Int)
        case all
        /// Only this card (its id in the page's rows).
        case only(String)
    }

    /// The busy Mac's disk, the same one Overview and Storage draw (`DiskBreakdownSnapshot`: 494.4 GB, 424.9 GB used): 69.5 GB free before a
    /// run and 117.5 GB after it (more than half of what the run frees, so no holds line). One disk across scenes, so the marketing shots agree.
    static let capacity: Int64 = 494_400_000_000
    static let freeBefore: Int64 = 69_500_000_000
    static let freeAfter: Int64 = 117_500_000_000

    /// Clears every tick, then ticks the largest `n` rows (or all), each with its own tick box's click (FG4), as a person would.
    @MainActor static func tick(_ ticked: Ticked, in clean: CleanState) {
        let rows = SmartCleanRefreshResults.make(clean: clean).rows
        for row in rows where row.check != .off { clean.toggle(card: row.id) }
        if case .only(let id) = ticked {
            for row in rows where row.id == id { clean.toggle(card: row.id) }
            return
        }
        let count = if case .largest(let n) = ticked { n } else { rows.count }
        for row in rows.prefix(count) { clean.toggle(card: row.id) }
    }
}
#endif

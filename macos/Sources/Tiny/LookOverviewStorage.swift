import SwiftUI

// The disk's parts as a stacked bar's segments (LV-O2, LV-C2, LV-C4). The Overview page no longer draws a Storage card: the Disk
// tile (`LookOverviewDiskTile`) draws its own bar from `LookOverviewDiskRamp`. The popover's Disk card still reads these parts.
//
// Public API
//   LookOverviewStorage.segments(_:)   Apps, System, Files and Free, or used and free only until Apps and System have been read

enum LookOverviewStorage {
    /// The disk's parts, as the bar and its legend draw them: Apps, System, Files and Free, or used and free only until Apps and System
    /// have been read.
    static func segments(_ storage: LookStorage) -> [LookStackedBar.Segment] {
        guard let parts = storage.parts else {
            return [.init(name: "Used", value: storage.used, share: storage.usedShare, color: storagePart(0)),
                    .init(name: "Free", value: storage.free, share: 1 - storage.usedShare, color: Theme.Look.idle,
                          legend: Theme.Look.idle)]
        }
        return parts.map { part in
            let share = Double(part.drawn) / Double(storage.totalBytes)
            switch part.kind {
            case .apps: return .init(name: part.name, value: part.text, share: share, color: storagePart(0))
            case .system: return .init(name: part.name, value: part.text, share: share, color: storagePart(1))
            case .files: return .init(name: part.name, value: part.text, share: share, color: storagePart(2))
            case .free: return .init(name: part.name, value: part.text, share: share, color: Theme.Look.idle,
                                     legend: Theme.Look.idle)
            }
        }
    }

    /// The disk's parts are steps of Storage's ramp (LV-C2, mock `PART('stor')`).
    private static func storagePart(_ slot: Int) -> Color { Theme.Look.part(slot, of: .storage) }
}

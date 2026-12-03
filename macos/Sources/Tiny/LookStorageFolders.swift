import SwiftUI
import TinyEngine

// Storage Explorer in look v2, as logic (LV-P1, LV-C1, LV-C4, LV-C5, LV-B4;
// items 22, 36 and 38 to 41). Mock, page `storage`:
// `FOLDER_HUES` and `folderHue` (the four largest folders take step 3 of the cyan, purple, pink and indigo ramps, one function for the bar,
// the row dots and the detail card's bar), `nStorage` (the summary bar and its legend, the `Size` column title) and `pageStatus`. A logic
// type: no view, so the native checks compile it; `LookStorageSummary.swift` and `LookStorageCards.swift` draw it.
//
// Public API
//   LookStorageStatus.of(_:unread:)             the toolbar status: the disk's state in the app's words (item 36), nothing for a folder;
//                                               folders left unread in place of `Normal` (R3)
//   LookStorageOrder, LookStorageList.rows(_:order:query:)
//                                               the list sorted by its column titles (item 22): Size largest first, Name A to Z, a second
//                                               click turns the column round; the grouped `N smaller items` row stays last
//   LookFolderHues.color(rank:)                 the hue of the folder of size rank `rank`; nil from the fifth (LV-C5)
//   LookFolderBar(_:)                           the capacity bar's parts and legend: four hued folders, `Other items here`, the rest of
//                                               the disk, what is available

/// The title's status (LV-B4, item 36): `Normal`, `Getting full`, `Almost full` while the figure is the startup disk's. A folder on
/// another volume shows its own total, which says nothing about the disk, and an unread disk says nothing either.
///
/// A scanned folder some of whose folders could not be read (`unread`, the report's `skippedCount`) reads `Some folders couldn’t be read`
/// in place of `Normal` or of nothing, with the count in the tooltip; a disk getting full or full keeps its own word
/// (R3).
enum LookStorageStatus {
    static func of(_ capacity: LookCapacity, unread: UInt64 = 0) -> LookPageStatus? {
        let disk: LookPageStatus? = capacity.total == nil ? nil : .severity(capacity.severity, capacity.severity.word(for: .storage))
        guard unread > 0, capacity.total == nil || capacity.severity == .normal else { return disk }
        return LookPageStatus(.warning, LargeFilesCopy.unreadTitle, help: PermissionCopy.unreadableFolders(unread))
    }
}

/// The list's order (item 22): a click on a column title sorts by it, Size largest first and Name A to Z, and a click on the sorted
/// column turns it round, as the process tables do (`LookTableSort`).
struct LookStorageOrder: Equatable {
    enum Key: Equatable { case name, size }

    var key = Key.size
    var ascending = false

    func picking(_ next: Key) -> LookStorageOrder {
        next == key ? LookStorageOrder(key: key, ascending: !ascending) : LookStorageOrder(key: next, ascending: next == .name)
    }
}

extension LookStorageList {
    /// The rows in `order`; while a search is typed only the entries whose name holds it, and no grouped row. The grouped row is the
    /// last row whatever the order. A row keeps its size rank, so its hue, whatever the order.
    static func rows(_ cells: [StorageCell], order: LookStorageOrder, query: String) -> [StorageCell] {
        let typed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var entries = cells.filter { $0.node != nil }
        if !typed.isEmpty { entries = entries.filter { $0.name.localizedCaseInsensitiveContains(typed) } }
        switch order.key {
        case .size:
            entries.sort { first, second in
                first.bytes != second.bytes
                    ? (order.ascending ? first.bytes < second.bytes : first.bytes > second.bytes)
                    : first.name.localizedStandardCompare(second.name) == .orderedAscending
            }
        case .name:
            entries.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            if !order.ascending { entries.reverse() }
        }
        return entries + (typed.isEmpty ? cells.filter { $0.node == nil } : [])
    }
}

/// The hue of a folder (LV-C5, mock `FOLDER_HUES`): `LookSteps.Tones.folders`, one per size rank among the folders that can be read.
/// Only the largest folders are tinted, so every hue stands for a row listed below the bar.
enum LookFolderHues {
    static var hues: [Color] {
        if case .hues(let hues) = LookSteps.Tones.folders { hues } else { [] }
    }

    /// nil for the fifth folder on, a folder macOS did not open and the grouped row: they carry no hue.
    static func color(rank: Int?) -> Color? {
        guard let rank, rank >= 0 else { return nil }
        let hues = hues
        return rank < hues.count ? hues[rank] : nil
    }

    /// A folder's parts in its detail card: the first three in the hues of the first three folders (mock `ramp`), `Other` neutral.
    static func color(slot: Int?) -> Color { color(rank: slot) ?? Theme.Look.idle }
}

/// The capacity bar of look v2 (LV-C5, mock `.pbar` and its legend): the largest folders each in their hue, the rest of the folder's
/// items as `Other items here`, the used space outside the folder hatched, what is available as the track, never in a state colour
/// (LV-C4; the state shows on the figure and in the toolbar, LV-C7). Before a scan: the used space in `idle`, then what is available.
/// Weights are `LookCapacity`'s (scaled to the disk), so the parts add up to the bar.
struct LookFolderBar: Equatable {
    struct Part: Equatable {
        let name: String
        /// Its figure as the tooltip and the legend say it.
        let size: String
        let weight: Double
        let color: Color
        let hatched: Bool
        /// A folder with its own hue and its own row; the others sit in the legend.
        let isFolder: Bool
        /// The ids of the capacity parts it stands for (a folder's path, or every item `Other items here` holds).
        let members: [String]
    }

    static let otherName = "Other items here"

    let parts: [Part]

    init(_ capacity: LookCapacity) {
        var folders: [Part] = [], tail: [Part] = []
        var other = 0.0, otherMembers: [String] = []
        for segment in capacity.segments {
            switch segment.kind {
            case .entry(let slot):
                if let hue = LookFolderHues.color(rank: slot) {
                    folders.append(Part(name: segment.name, size: segment.size, weight: segment.weight, color: hue, hatched: false,
                                        isFolder: true, members: [segment.id]))
                } else {
                    other += segment.weight
                    otherMembers.append(segment.id)
                }
            case .smaller, .unread:
                other += segment.weight
                otherMembers.append(segment.id)
            case .outside:
                tail.append(Part(name: segment.name, size: segment.size, weight: segment.weight, color: Theme.Look.hatch, hatched: true,
                                 isFolder: false, members: [segment.id]))
            case .used:
                tail.append(Part(name: segment.name, size: segment.size, weight: segment.weight, color: Theme.Look.idle, hatched: false,
                                 isFolder: false, members: [segment.id]))
            case .available:
                tail.append(Part(name: segment.name, size: segment.size, weight: segment.weight, color: Theme.Look.track, hatched: false,
                                 isFolder: false, members: [segment.id]))
            }
        }
        var rest: [Part] = []
        if other > 0 {
            rest.append(Part(name: Self.otherName, size: ResourceFormat.fileBytes(UInt64(other.rounded())), weight: other, color: Theme.Look.idle,
                             hatched: false, isFolder: false, members: otherMembers))
        }
        parts = folders + rest + tail
    }

    /// The parts that have a legend item: everything but the folders, which the rows below name.
    var legend: [Part] { parts.filter { !$0.isFolder } }

    var whole: Double { parts.reduce(0) { $0 + max($1.weight, 0) } }
}

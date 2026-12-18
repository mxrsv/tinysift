
import SwiftUI
import TinyEngine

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

import Foundation
import TinyEngine

/// One row of the Storage list: an entry the report listed, or every smaller entry grouped.
struct StorageCell: Identifiable, Equatable {
    enum Kind: Equatable {
        case entry(FfiSpaceNode)
        /// Entries the report left out plus listed ones too small or past the row limit; all counted in the total.
        case group(count: UInt64, bytes: UInt64)
    }

    let kind: Kind
    /// Order by size among coloured rows, 0 = largest; nil for a neutral row.
    let rank: Int?
    /// Some size at or below is a lower bound (unreadable or not walked completely).
    let lowerBound: Bool
    /// The folder itself could not be opened, so nothing inside it was counted.
    let opaque: Bool

    var id: String {
        switch kind {
        case .entry(let node): node.path
        case .group: "\u{0}smaller-items"
        }
    }
    var bytes: UInt64 {
        switch kind {
        case .entry(let node): node.bytes
        case .group(_, let bytes): bytes
        }
    }
    var node: FfiSpaceNode? { if case .entry(let node) = kind { node } else { nil } }
    var name: String {
        switch kind {
        case .entry(let node): node.name
        case .group(let count, _): count == 1 ? "1 smaller item" : "\(count.formatted()) smaller items"
        }
    }
    var isNeutral: Bool { rank == nil }
    /// Only a folder that could be opened can be scanned on its own.
    var canScanInside: Bool { node?.isDirectory == true && !opaque }
}

/// The strip over the startup disk: each row's segment, the used space outside the rows, then free space.
/// Sizes are space taken on disk, but files that share blocks (clones) each count them, so the rows can still exceed what the disk
/// holds: they are scaled down to the folder's clamped share.
/// Without a disk reading the strip is the rows alone.
struct StorageStrip: Equatable {
    struct Segment: Equatable {
        let id: String
        let weight: Double
    }

    let rows: [Segment]
    let otherBytes: UInt64
    let freeBytes: UInt64

    init(cells: [StorageCell], disk: HeroFigures.Storage.Disk?) {
        let listed = cells.reduce(0.0) { $0 + Double($1.bytes) }
        let scale = disk.map { listed > 0 ? min(1, Double($0.folderBytes) / listed) : 0 } ?? 1
        rows = cells.map { Segment(id: $0.id, weight: Double($0.bytes) * scale) }
        otherBytes = disk?.otherUsedBytes ?? 0
        freeBytes = disk?.freeBytes ?? 0
    }
}

/// Size words of the Storage list.
enum StorageText {
    /// "84.2 GB" → ("84.2", "GB"); the unit follows the last space of the formatter's output.
    static func split(_ text: String) -> (number: String, unit: String) {
        guard let space = text.lastIndex(where: { $0 == " " || $0 == "\u{00A0}" }) else { return (text, "") }
        return (String(text[..<space]), String(text[text.index(after: space)...]))
    }

    /// What a cell says about its size: an exact figure, a lower bound, or that nothing could be read.
    static func size(of cell: StorageCell) -> String {
        if cell.opaque && cell.bytes == 0 { return "Could not be read" }
        let bytes = ResourceFormat.fileBytes(cell.bytes)
        return cell.lowerBound ? "at least \(bytes)" : bytes
    }

    /// Share of the scanned folder; under one percent reads "<1%", and an empty parent has no share.
    static func share(_ bytes: UInt64, of parent: UInt64) -> String {
        guard parent > 0 else { return "—" }
        let percent = Double(bytes) / Double(parent) * 100
        return percent > 0 && percent < 1 ? "<1%" : ResourceFormat.percent(percent)
    }
}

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

/// Which entries the Storage list shows. Pure functions: no view, no file access.
enum StorageRows {
    /// At most this many listed entries get their own row; the rest join the grouped row.
    static let maxRows = 9
    /// A complete entry smaller than this share of the total joins the grouped row.
    static let minShare = 0.003

    /// Largest first; small complete entries fold into one group with the report's omitted entries.
    /// A lower-bound entry keeps its own row while there is room, so its "at least" is never hidden.
    static func cells(for report: FfiStorageReport) -> [StorageCell] { cells(for: report, folding: true) }

    /// Every entry the report holds as its own row, largest first: what a search looks through and what the grouped row opens into.
    /// The grouped row that remains holds only the entries the report itself left out.
    /// A row keeps the size rank it has folded, so the hue of its segment on the capacity bar; an entry the folded list groups has none.
    static func everyCell(for report: FfiStorageReport) -> [StorageCell] {
        let ranks = Dictionary(cells(for: report, folding: true).compactMap { cell in cell.node.map { ($0.path, cell.rank) } },
                               uniquingKeysWith: { first, _ in first })
        return cells(for: report, folding: false).map { cell in
            guard let node = cell.node else { return cell }
            return StorageCell(kind: cell.kind, rank: ranks[node.path] ?? nil, lowerBound: cell.lowerBound, opaque: cell.opaque)
        }
    }

    /// Whether the grouped row of `cells(for:)` folds entries `everyCell(for:)` would list, so opening it shows something.
    static func foldsEntries(_ report: FfiStorageReport) -> Bool {
        cells(for: report).filter { $0.node != nil }.count < report.root.children.count
    }

    private static func cells(for report: FfiStorageReport, folding: Bool) -> [StorageCell] {
        let root = report.root
        let skipped = Set(report.skippedPaths)
        let total = Double(root.bytes)
        let sorted = root.children.sorted { $0.bytes != $1.bytes ? $0.bytes > $1.bytes : $0.name < $1.name }
        var shown: [FfiSpaceNode] = []
        var foldedCount: UInt64 = 0, foldedBytes: UInt64 = 0, foldedLowerBound = false
        for node in sorted {
            let lowerBound = node.unreadable || node.depthLimited
            let small = node.bytes == 0 || (total > 0 && Double(node.bytes) / total < minShare)
            if folding, shown.count >= maxRows || (small && !lowerBound) {
                foldedCount += 1
                foldedBytes = foldedBytes.saturatingAdd(node.bytes)
                foldedLowerBound = foldedLowerBound || lowerBound
            } else {
                shown.append(node)
            }
        }
        var rank = 0
        var cells = shown.map { node -> StorageCell in
            // A folder that failed to open is listed among the skipped paths; one with no bytes counted cannot be anything else.
            let opaque = node.isDirectory && node.unreadable && (skipped.contains(node.path) || node.bytes == 0)
            defer { if !opaque { rank += 1 } }
            return StorageCell(kind: .entry(node), rank: opaque ? nil : rank,
                               lowerBound: node.unreadable || node.depthLimited, opaque: opaque)
        }
        let count = root.omittedCount + foldedCount
        if count > 0 {
            cells.append(StorageCell(kind: .group(count: count, bytes: root.omittedBytes.saturatingAdd(foldedBytes)), rank: nil,
                                     lowerBound: foldedLowerBound || (root.omittedCount > 0 && (root.unreadable || root.depthLimited || report.incomplete)), opaque: false))
        }
        return cells
    }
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


import Foundation
import TinyEngine

/// The capacity card (NL-F50): what is available on the startup disk, of its total, over one bar of the whole disk. After a scan the
/// bar is the listed folders in their hues, `N smaller items` hatched, the used space outside the folder in `well`, then what is
/// available; before one, the used space as one grey part (NL-F85). The figure takes the state colour while the disk is in warning or
/// critical, and so does the available part (`[I 48]`).
struct LookCapacity: Equatable {
    enum Kind: Equatable {
        /// A listed folder or file, the `slot`th hue (its size rank, as the row's dot).
        case entry(slot: Int)
        /// A folder macOS did not let TinySift open: no hue, as its row's dot.
        case unread
        case smaller
        /// The used space outside the scanned folder (`Outside Home`, `Rest of the disk`).
        case outside
        /// The used space before any scan.
        case used
        case available
    }

    struct Segment: Identifiable, Equatable {
        let id: String
        let kind: Kind
        let weight: Double
        /// Its name and size, shown on hover (NL-F39).
        let name: String
        let size: String
        /// Written inside the part when it is wide enough (`Outside Home`).
        var label: String?
    }

    /// `248` of `248 GB available`, or the folder's own total when the folder is not on the startup disk; `—` before the disk is read,
    /// `Unavailable` when it cannot be.
    let number: String
    /// `GB available`, `GB in Home`; empty with no figure.
    let unit: String
    /// The folder's total is a floor (`at least`).
    let lowerBound: Bool
    /// `of 494 GB`; nil when the figure is not the disk's.
    let total: String?
    let severity: Severity
    let segments: [Segment]

    static let outsideID = "\u{0}outside", usedID = "\u{0}used", availableID = "\u{0}available"
    /// `Outside Home` is written inside its part only from this share of the bar up (the mock's 12%).
    static let labelShare = 0.12

    init(capacity: StorageState.Capacity, report: FfiStorageReport?, cells: [StorageCell], sameVolume: Bool, home: String = NSHomeDirectory()) {
        let disk: FfiDiskCapacity? = if case .available(let disk) = capacity { disk } else { nil }
        guard let report else {
            lowerBound = false
            guard let disk, let used = StorageState.usedBytes(disk) else {
                (number, unit, total, severity, segments) = (capacity == .unavailable ? "Unavailable" : "—", "", nil, .normal, [])
                return
            }
            let free = StorageText.split(ResourceFormat.fileBytes(disk.availableBytes))
            number = free.number
            unit = "\(free.unit) available"
            total = "of \(ResourceFormat.fileBytes(disk.totalBytes))"
            severity = Severity.disk(usedBytes: used, totalBytes: disk.totalBytes)
            segments = [Segment(id: Self.usedID, kind: .used, weight: Double(used), name: "Used", size: ResourceFormat.fileBytes(used)),
                        Segment(id: Self.availableID, kind: .available, weight: Double(disk.availableBytes),
                                name: "Available", size: ResourceFormat.fileBytes(disk.availableBytes))]
            return
        }
        let figures = HeroFigures.Storage(report, disk: disk, home: home, sameVolume: sameVolume)
        let strip = StorageStrip(cells: cells, disk: figures.disk)
        var parts = zip(cells, strip.rows).map { cell, row in
            Segment(id: cell.id, kind: Self.kind(of: cell), weight: row.weight, name: cell.name, size: StorageText.size(of: cell))
        }
        guard let whole = figures.disk else {
            // Not on the startup disk, or no disk reading: the folder's own total over a bar of its rows (the old hero's rule).
            let folder = StorageText.split(ResourceFormat.fileBytes(figures.folderBytes))
            (number, unit, lowerBound, total, severity, segments) = (folder.number, "\(folder.unit) in \(figures.folderName)", figures.isLowerBound,
                                                                     nil, .normal, parts)
            return
        }
        let free = StorageText.split(ResourceFormat.fileBytes(whole.freeBytes))
        number = free.number
        unit = "\(free.unit) available"
        lowerBound = false
        total = "of \(ResourceFormat.fileBytes(whole.totalBytes))"
        severity = Severity.disk(usedBytes: whole.totalBytes - whole.freeBytes, totalBytes: whole.totalBytes)
        let outsideName = figures.folderName == "Home" ? "Outside Home" : "Rest of the disk"
        if strip.otherBytes > 0 {
            let wide = whole.totalBytes > 0 && Double(strip.otherBytes) / Double(whole.totalBytes) > Self.labelShare
            parts.append(Segment(id: Self.outsideID, kind: .outside, weight: Double(strip.otherBytes),
                                 name: outsideName, size: ResourceFormat.fileBytes(strip.otherBytes), label: wide ? outsideName : nil))
        }
        if strip.freeBytes > 0 {
            parts.append(Segment(id: Self.availableID, kind: .available, weight: Double(strip.freeBytes),
                                 name: "Available", size: ResourceFormat.fileBytes(strip.freeBytes)))
        }
        segments = parts
    }

    private static func kind(of cell: StorageCell) -> Kind {
        if let rank = cell.rank { return .entry(slot: rank) }
        return cell.node == nil ? .smaller : .unread
    }

    /// Each part's width in a bar `width` wide with `gap` between parts: its share of the whole, never thinner than `minimum` while it
    /// has any weight; the parts above the minimum give up what the thin ones took, so the bar never runs past its width.
    static func widths(_ weights: [Double], in width: CGFloat, gap: CGFloat, minimum: CGFloat) -> [CGFloat] {
        let shown = weights.filter { $0 > 0 }.count
        let total = weights.reduce(0) { $0 + max($1, 0) }
        guard shown > 0, total > 0 else { return weights.map { _ in 0 } }
        let usable = max(0, width - gap * CGFloat(shown - 1))
        let raw = weights.map { $0 > 0 ? CGFloat($0 / total) * usable : 0 }
        let thin = raw.filter { $0 > 0 && $0 < minimum }
        let taken = CGFloat(thin.count) * minimum - thin.reduce(0, +)
        let room = raw.filter { $0 >= minimum }.reduce(0, +)
        let scale = room > 0 ? max(0, room - taken) / room : 1
        return raw.map { $0 <= 0 ? 0 : $0 < minimum ? min(minimum, usable) : $0 * scale }
    }
}


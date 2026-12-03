import Foundation
import TinyEngine

/// Storage in the new look (section 3.6, NL-F50 to NL-F54, NL-F85): what its capacity card,
/// breadcrumb, folder list and detail card show, from `StorageState`'s report and the startup disk. Pure: no view, no file access. The
/// rows are `StorageRows`' (at most nine, the rest folded into `N smaller items`, `[I 50]`); nothing here moves or deletes (NL-F53).
enum LookStorageSort: String, CaseIterable, Sendable {
    case size = "Size", name = "Name"
}

enum LookStorageList {
    /// The rows the list shows: the report's cells in the picked order (`[I 41]`: by size as `StorageRows` ranks them, or by name), the
    /// grouped `N smaller items` last; while a search is typed, only the entries whose name holds it, and no grouped row.
    static func rows(_ cells: [StorageCell], sort: LookStorageSort, query: String) -> [StorageCell] {
        let typed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        var entries = cells.filter { $0.node != nil }
        if !typed.isEmpty { entries = entries.filter { $0.name.localizedCaseInsensitiveContains(typed) } }
        if sort == .name {
            entries.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
        return entries + (typed.isEmpty ? cells.filter { $0.node == nil } : [])
    }

    /// The row the detail card follows (DS65): `id` while it is listed, else the first entry. The grouped row is never picked: it has
    /// no one folder to show.
    static func picked(_ id: String?, in rows: [StorageCell]) -> StorageCell? {
        rows.first { $0.id == id && $0.node != nil } ?? rows.first { $0.node != nil }
    }

    /// The ids Up and Down move among (`LookKeyboard.row`): the entries, never the grouped row.
    static func pickable(_ rows: [StorageCell]) -> [String] { rows.filter { $0.node != nil }.map(\.id) }

    /// Storage's `Find Large Files Here` (NL-F53): a folder that could be opened, inside the home, the only place Large Files looks
    /// (core refuses any other root).
    static func findsLargeFiles(in cell: StorageCell, home: String = NSHomeDirectory()) -> Bool {
        guard let node = cell.node, node.isDirectory, !cell.opaque else { return false }
        return StorageState.contains(home, node.path)
    }
}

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

/// The detail card of the picked row (NL-F52): its name and size, its three largest children and `Other` with a hue each (DS67), or why
/// there are none, and a line from the hand-written table of known folders (DS80).
struct LookFolderDetail: Equatable {
    struct Part: Identifiable, Equatable {
        let name: String
        let bytes: UInt64
        /// The hue's slot, nil for `Other` (`well`).
        let slot: Int?
        let lowerBound: Bool
        var id: String { name }
    }

    let name: String
    let path: String
    let isDirectory: Bool
    /// `57.03 GB`, or `Could not be read` for a folder macOS did not let TinySift open.
    let size: String
    /// `at least` before the size.
    let lowerBound: Bool
    /// Part of the folder could not be read: a lock on its icon.
    let locked: Bool
    let opaque: Bool
    let parts: [Part]
    /// `This folder is empty.`, `Only files inside, no folders.`
    let note: String?
    let description: String?

    static let shownChildren = 3

    init?(_ cell: StorageCell, home: String = NSHomeDirectory()) {
        guard let node = cell.node else { return nil }
        name = node.name
        path = node.path
        isDirectory = node.isDirectory
        opaque = cell.opaque
        locked = node.unreadable
        let unread = cell.opaque && cell.bytes == 0
        size = unread ? "Could not be read" : ResourceFormat.fileBytes(cell.bytes)
        lowerBound = cell.lowerBound && !unread
        description = node.isDirectory ? LookFolderNotes.text(for: node.path, home: home) : nil
        (parts, note) = node.isDirectory && !cell.opaque ? Self.children(of: node) : ([], nil)
    }

    private static func children(of node: FfiSpaceNode) -> ([Part], String?) {
        let children = node.children.sorted { $0.bytes != $1.bytes ? $0.bytes > $1.bytes : $0.name < $1.name }
        if children.isEmpty && node.omittedCount == 0 { return ([], node.bytes == 0 ? "This folder is empty." : nil) }
        if !children.isEmpty && node.omittedCount == 0 && children.allSatisfy({ !$0.isDirectory }) { return ([], "Only files inside, no folders.") }
        let named = children.prefix(shownChildren)
        var parts = named.enumerated().map { slot, child in
            Part(name: child.name, bytes: child.bytes, slot: slot, lowerBound: child.unreadable || child.depthLimited)
        }
        let unnamed = children.dropFirst(shownChildren)
        let rest = UInt64(unnamed.count) + node.omittedCount
        if rest > 0 {
            let namedBytes = named.reduce(UInt64(0)) { $0.saturatingAdd($1.bytes) }
            let bytes = node.bytes > namedBytes ? node.bytes - namedBytes : 0
            let items = rest == 1 ? "1 item" : "\(rest.formatted()) folders and files"
            // The floor sits with what is not named, unless a named child already carries it.
            let floor = unnamed.contains { $0.unreadable || $0.depthLimited }
                || ((node.unreadable || node.depthLimited) && !parts.contains(where: \.lowerBound))
            parts.append(Part(name: parts.isEmpty ? items : "Other (\(items))", bytes: bytes, slot: nil, lowerBound: floor))
        }
        return (parts, nil)
    }

    /// Each part's share of the folder, for the stacked bar.
    var whole: UInt64 { parts.reduce(UInt64(0)) { $0.saturatingAdd($1.bytes) } }
}

/// One step of the breadcrumb (NL-F51): the disk, the folders above the scanned one, then each folder down to the one shown. Only a
/// step between the scanned folder and the one shown opens on click (`StorageState.reopen`, `[I 51]`); the steps above the scanned
/// folder are where it sits.
struct LookCrumb: Identifiable, Equatable {
    enum Kind: Equatable { case disk, volume, home, folder }

    let name: String
    let path: String
    let kind: Kind
    let opens: Bool
    let current: Bool
    var id: String { path }

    /// `diskOpens`: the disk's crumb always opens (look v2, where it is the breakdown of the disk, D9).
    static func trail(root: String, current: String, disk: String, diskOpens: Bool = false, home: String = NSHomeDirectory()) -> [LookCrumb] {
        var parts = current.split(separator: "/").map(String.init)
        var steps: [(name: String, path: String, kind: Kind)] = []
        var path = "/"
        if parts.count >= 2, parts[0] == "Volumes" {
            path = "/Volumes/\(parts[1])"
            steps.append((parts[1], path, .volume))
            parts.removeFirst(2)
        } else {
            steps.append((disk, path, .disk))
        }
        for part in parts {
            path = path == "/" ? "/\(part)" : "\(path)/\(part)"
            steps.append((part, path, path == home ? .home : .folder))
        }
        return steps.map { step in
            LookCrumb(name: step.name, path: step.path, kind: step.kind,
                      opens: (diskOpens && step.kind == .disk)
                          || (step.path != current && StorageState.contains(root, step.path) && StorageState.contains(step.path, current)),
                      current: step.path == current)
        }
    }
}

/// What a known folder holds, in one line (DS80: a hand-written table; an unknown folder has none). Keys are paths inside the home, or
/// whole paths outside it.
enum LookFolderNotes {
    static func text(for path: String, home: String = NSHomeDirectory()) -> String? {
        if path == home { return "Your home folder: your files, and what apps keep for you." }
        if StorageState.contains(home, path) { return inHome[String(path.dropFirst(home.count + 1))] }
        return outside[path]
    }

    static let inHome: [String: String] = [
        "Library": "Includes app support, caches, containers, and developer tools.",
        "Library/Application Support": "What apps keep for themselves: settings, databases and the data they download.",
        "Library/Caches": "Files apps keep to start and load faster. Apps download or rebuild them when needed.",
        "Library/Containers": "The data of apps from the App Store and other apps macOS keeps apart.",
        "Library/Group Containers": "Data that apps from one developer share.",
        "Library/Developer": "Xcode's build data, simulators and device support files.",
        "Library/Developer/Xcode": "Xcode's build products, archives and device support files.",
        "Library/Developer/CoreSimulator": "The simulators Xcode installed, with their apps and data.",
        "Library/Mail": "Your Mail messages and their attachments.",
        "Library/Messages": "Your Messages history and its attachments.",
        "Library/Logs": "Records that apps and macOS write about what they did.",
        "Library/Mobile Documents": "Your iCloud Drive files kept on this Mac.",
        "Library/Group Containers/group.com.apple.notes": "Your notes from the Notes app.",
        "Downloads": "Files you downloaded. Safe to sort through by hand.",
        "Documents": "Your documents, and any project folders kept here.",
        "Desktop": "The files on your desktop.",
        "Movies": "Your videos, and the libraries of video apps such as iMovie.",
        "Music": "Your music, and the libraries of music apps.",
        "Pictures": "Your pictures, and the Photos library.",
        "Public": "Files you share with other users of this Mac.",
        "Applications": "Apps installed for you alone.",
        ".Trash": "Items in the Trash. Emptying the Trash removes them for good.",
        ".cache": "Caches that command-line tools keep.",
        ".npm": "npm's cache of downloaded packages.",
        ".cargo": "Rust's tools and its cache of downloaded crates.",
        ".rustup": "The Rust toolchains rustup installed.",
        ".docker": "Docker's settings and its command-line plugins.",
        ".gradle": "Gradle's caches and downloaded dependencies.",
        ".m2": "Maven's repository of downloaded dependencies.",
        ".bun": "Bun and its cache of downloaded packages.",
        ".claude": "Claude Code's settings, projects and session history.",
        ".codex": "Codex's settings and session history.",
        ".local": "Programs and data that command-line tools installed for you.",
        ".vscode": "Visual Studio Code's extensions.",
    ]

    static let outside: [String: String] = [
        "/Applications": "Apps installed for every user of this Mac.",
        "/Library": "Files that apps and macOS share among every user.",
        "/System": "macOS itself, on a volume nothing can change.",
        "/Users": "Each user's home folder.",
        "/opt/homebrew": "Homebrew and what it installed.",
    ]
}

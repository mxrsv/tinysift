import Foundation

// Where the disk grew between two measurements (spec 2026-12-13-widget-board, D313). The rows never overlap and add up to the change in
// used space: a folder that changed is taken out of the item that holds it, and whatever is too small to name is one last sum.
//
// Public API
//   DiskGrowth(from:to:apps:)     the comparison: `total`, `grew`, `shrank`, `smaller`

struct DiskGrowth: Equatable {
    /// The tool that can clean a row. Opening it scans, ticks and removes nothing.
    enum Tool: Equatable {
        /// Smart Clean at the group that takes this category (`CleanCatalog.card(containing:)`).
        case smartClean(category: String)
        case largeFiles, projects
        /// The Applications sheet, which lists the bundle at this path.
        case applications(String)
    }

    struct Row: Equatable, Identifiable {
        let id: String
        let name: String
        let detail: String?
        var change: Int64
        /// Its size in the newer measurement.
        var now: UInt64
        var tool: Tool?
        /// Where it is, for Show in Finder; nil when it is several places or a volume.
        let path: String?
        /// The bundle of the installed app it is or belongs to, for its icon.
        let app: String?
        /// What it is, for its tile where it has no app's icon; nil draws none.
        let mark: BoardDiskSheet.Mark?
    }

    /// A change under this is not named.
    static let minimumChange: Int64 = 200_000_000

    let from: Date
    let to: Date
    /// The change in used space: `grew`, `shrank` and `smaller` add up to it.
    let total: Int64
    /// Largest change first.
    let grew: [Row]
    let shrank: [Row]
    /// Every change too small to name, together.
    let smaller: Int64

    init(from old: DiskGrowthEntry, to new: DiskGrowthEntry, apps: LookDiskApps = .system) {
        from = old.at
        to = new.at
        total = Self.difference(new.used, old.used)

        var rows: [String: Row] = [:]
        /// Where one row stands for several places, its tool is the one's that changed most the way the row did.
        var parts: [String: [Row]] = [:]
        let before = Dictionary(old.places.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let after = Dictionary(new.places.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for id in Set(before.keys).union(after.keys).sorted() {
            guard let place = after[id] ?? before[id] else { continue }
            for part in Self.parts(of: place, from: before[id], to: after[id]) {
                let row = DiskGrowthNames.row(for: place, folder: part.folder, change: part.change, now: part.now, apps: apps)
                parts[row.id, default: []].append(row)
                if var held = rows[row.id] {
                    held.change += row.change
                    held.now += row.now
                    rows[row.id] = Row(id: held.id, name: held.name, detail: held.detail, change: held.change, now: held.now, tool: held.tool,
                                       path: held.path == row.path ? held.path : nil, app: held.app ?? row.app, mark: held.mark)
                } else {
                    rows[row.id] = row
                }
            }
        }
        for (id, places) in parts where places.count > 1 {
            let shrank = (rows[id]?.change ?? 0) < 0
            rows[id]?.tool = places.max { shrank ? $0.change > $1.change : $0.change < $1.change }?.tool
        }
        rows["not-measured"] = Row(id: "not-measured", name: "Not measured", detail: "Folders TinySift could not read",
                                   change: Self.difference(new.notMeasured, old.notMeasured), now: new.notMeasured, tool: nil, path: nil, app: nil, mark: nil)

        let named = rows.values.filter { $0.change.magnitude >= UInt64(Self.minimumChange) }
            .sorted { $0.change.magnitude != $1.change.magnitude ? $0.change.magnitude > $1.change.magnitude : $0.id < $1.id }
        grew = named.filter { $0.change > 0 }
        shrank = named.filter { $0.change < 0 }
        smaller = total - named.reduce(0) { $0 + $1.change }
    }

    /// An item's change split where it happened: each folder inside it that is its own row (`DiskGrowthNames.depth`), then the rest of the
    /// item. The parts add up to the item's change.
    private static func parts(of place: DiskGrowthEntry.Place, from old: DiskGrowthEntry.Place?,
                              to new: DiskGrowthEntry.Place?) -> [(folder: String?, change: Int64, now: UInt64)] {
        let before = Dictionary((old?.inside ?? []).map { ($0.name, $0.bytes) }, uniquingKeysWith: { first, _ in first })
        let after = Dictionary((new?.inside ?? []).map { ($0.name, $0.bytes) }, uniquingKeysWith: { first, _ in first })
        /// The folders with a row of their own, by the one that holds them.
        let rows = Dictionary(grouping: Set(before.keys).union(after.keys).filter { DiskGrowthNames.isOwnRow($0, of: place) }) { name in
            name.lastIndex(of: "/").map { String(name[..<$0]) } ?? ""
        }

        /// The size of a folder one list leaves out, from its size in the other. Core lists folders from `minimumBytes`, so one near it was
        /// about as large before: a crowd of them crossing it is no change. A larger one is taken as new, or gone.
        func unlisted(_ other: UInt64) -> UInt64 { other < 2 * DiskGrowthEntry.minimumBytes ? min(other, DiskGrowthEntry.minimumBytes) : 0 }

        func split(_ folder: String?, before oldBytes: UInt64, after newBytes: UInt64) -> [(folder: String?, change: Int64, now: UInt64)] {
            var change = difference(newBytes, oldBytes)
            var now = newBytes
            var parts: [(folder: String?, change: Int64, now: UInt64)] = []
            for name in rows[folder ?? ""] ?? [] {
                let was = before[name] ?? unlisted(after[name] ?? 0)
                let holds = after[name] ?? unlisted(was)
                parts += split(name, before: was, after: holds)
                change -= difference(holds, was)
                now -= min(now, holds)
            }
            return parts + [(folder, change, now)]
        }
        return split(nil, before: old?.bytes ?? 0, after: new?.bytes ?? 0)
    }

    private static func difference(_ new: UInt64, _ old: UInt64) -> Int64 { Int64(clamping: new) - Int64(clamping: old) }
}

/// What a changed place is called, in the words the rest of the app uses, and the tool that can clean it.
enum DiskGrowthNames {
    /// Places whose first level is a list of apps or tools, each its own row.
    private static let lists: Set<String> = [
        "~/Library/Developer", "~/Library/Caches", "~/Library/Application Support", "~/.cache", "~/.local", "/private/var",
        "/Library/Caches", "/Library/Application Support", "/Library/Developer", "/opt", "~/.cargo",
    ]
    /// Folders in those lists that hold one folder for each thing in turn.
    private static let nested: Set<String> = ["Xcode", "Google", "JetBrains", "Microsoft"]
    /// Folders of the person's own files: one row each, whatever they hold.
    private static let ownFiles: Set<String> = ["Downloads", "Desktop", "Movies", "Music", "Pictures", "Public"]
    /// The home folders named for projects among those core's Projects scan searches (`project_roots.rs`). It also searches others that hold
    /// a project, which a name cannot tell from files.
    private static let projectRoots: Set<String> = ["Projects", "Code", "Developer", "Workspace"]
    /// Core's names of the space no mounted volume accounts for (`disk_breakdown.rs`).
    private static let unmounted: Set<String> = ["Recovery and other volumes", "Other volumes"]
    /// Core's names of the volumes macOS runs from (`volumes.rs`).
    private static let systemVolumes: Set<String> = ["System volume", "Preboot", "Recovery", "Update", "Hardware", "xarts", "iSCPreboot"]

    /// Where the browsers keep their caches (core's `browsers.rs`, `browser_caches.rs`).
    private static let browserCaches: Set<String> = [
        "Google/Chrome", "Arc", "BraveSoftware", "Microsoft Edge", "Vivaldi", "com.operasoftware.Opera", "com.apple.Safari", "Firefox",
    ]
    /// Caches no category takes: Apple's without its prefix, what nothing rebuilds, and tools that can keep such state in their cache.
    private static let keptCaches: Set<String> = [
        "Animoji", "CloudKit", "FamilyCircle", "familycircled", "GeoServices", "PassKit", "com.spotify.client", "ms-playwright-mcp", "camoufox", "Buzz",
        "llama.cpp", "kitty", "pypoetry", "deno", "org.R-project.R",
    ]

    /// Folders by what they are, wherever Smart Clean's categories take them (`CleanCatalog`).
    private static let known: [String: (name: String, detail: String, category: String, mark: BoardDiskSheet.Mark)] = {
        var known: [String: (name: String, detail: String, category: String, mark: BoardDiskSheet.Mark)] = [
            "~/Library/Developer/Xcode/DerivedData": ("Xcode build files", "Rebuilds itself", "xcode-derived", .tools),
            "~/Library/Developer/Xcode/Archives": ("Xcode app archives", "Review first", "xcode-archives", .tools),
            "~/Library/Developer/Xcode/iOS DeviceSupport": ("Device debugging files", "Copied from your devices", "xcode-devicesupport", .tools),
            "~/Library/Developer/CoreSimulator": ("Simulators", "Devices and their caches", "simulator-devices", .tools),
            "~/Library/Logs": ("Logs", "Only useful for troubleshooting", "user-logs", .logs),
        ]
        for (path, category) in ["~/.cargo/registry": "cargo", "~/.cargo/git": "cargo", "~/.npm": "npm", "~/Library/pnpm": "pnpm",
                                 "~/Library/Caches/pnpm": "pnpm", "~/Library/Caches/Yarn": "yarn", "~/.cache/uv": "uv", "~/.bun": "bun-cache",
                                 "~/Library/Caches/pip": "pip-cache", "~/Library/Caches/go-build": "go-cache", "~/.gradle": "gradle-maven",
                                 "~/.m2": "gradle-maven"] {
            known[path] = ("Downloaded packages", "Downloads again", category, .cache)
        }
        return known
    }()

    /// Whether the folder `name` inside `place` stands as a row of its own rather than in `place`'s.
    static func isOwnRow(_ name: String, of place: DiskGrowthEntry.Place) -> Bool {
        guard place.kind == .folder else { return false }
        let steps = name.split(separator: "/").map(String.init)
        if lists.contains(place.name) { return steps.count == 1 || steps.count == 2 && nested.contains(steps[0]) }
        return steps.count == 1 && isOwnFolder(place.name)
    }

    /// A folder the person made in the home (`~/Developer`): what is in it is named, as its own name says little.
    private static func isOwnFolder(_ name: String) -> Bool {
        guard name.hasPrefix("~/"), !name.hasPrefix("~/."), !name.hasPrefix("~/Library") else { return false }
        return !ownFiles.contains(String(name.dropFirst(2)))
    }

    static func row(for place: DiskGrowthEntry.Place, folder: String?, change: Int64, now: UInt64, apps: LookDiskApps) -> DiskGrowth.Row {
        func row(_ id: String, _ name: String, _ detail: String?, _ tool: DiskGrowth.Tool? = nil, path: String?, app: String? = nil,
                 mark: BoardDiskSheet.Mark = .folder) -> DiskGrowth.Row {
            DiskGrowth.Row(id: id, name: name, detail: detail, change: change, now: now, tool: tool, path: path, app: app, mark: mark)
        }
        let path = place.path.map { base in folder.map { "\(base)/\($0)" } ?? base }
        switch place.kind {
        case .volume:
            if place.name == BoardDiskSheet.Mark.swapVolume { return row("swap", "Swap", "Memory macOS keeps on the disk", path: nil, mark: .swap) }
            // Core's sum of what is not mounted: Recovery, and any volume of the person's that is not mounted now.
            if unmounted.contains(place.name) { return row("unmounted", "Other volumes", "On this disk, not mounted", path: nil, mark: .volume) }
            // Any other volume on the startup disk can be one the person made.
            return systemVolumes.contains(place.name) ? row("macOS", "macOS", "Managed by the system", path: nil, mark: .system)
                : row(place.id, place.name, "A volume on this disk", path: nil, mark: .volume)
        case .app:
            return row("bundle:\(place.id)", place.name, "The app itself", place.path.map(DiskGrowth.Tool.applications), path: path, app: path)
        case .container:
            return appData(place.name, apps: apps).map { row("data:\($0.name.lowercased())", $0.name, "App data", path: path, app: $0.path, mark: .appData) }
                ?? row("container:\(place.name)", UUID(uuidString: place.name) == nil ? place.name : "Unnamed container", "App data", path: path, mark: .missingApp)
        case .file:
            let own = place.name.hasPrefix("~/") && !place.name.hasPrefix("~/.") && !place.name.hasPrefix("~/Library")
            return row("path:\(place.id)", own ? String(place.name.dropFirst(2)) : place.name, nil, own ? .largeFiles : nil, path: path, mark: .file)
        case .folder:
            break
        }

        let full = folder.map { "\(place.name)/\($0)" } ?? place.name
        if let known = known[full] ?? known[place.name] {
            return row("known:\(known.name)", known.name, known.detail, .smartClean(category: known.category), path: path, mark: known.mark)
        }
        if full == "~/.Trash" { return row("trash", "Trash", "Still takes up space until it is emptied", path: path) }
        if full.hasPrefix("/private/var/folders") { return row("temporary", "Temporary files", "Managed by macOS", path: path, mark: .cache) }
        guard let folder else {
            let own = full.hasPrefix("~/") && !full.hasPrefix("~/.") && !full.hasPrefix("~/Library")
            // The rest of a place whose folders have rows of their own.
            let rest = lists.contains(full) || own && isOwnFolder(full)
            return row("path:\(place.id)", rest ? "Other in \(full)" : own ? String(full.dropFirst(2)) : full, nil, own ? .largeFiles : nil, path: path)
        }
        let last = folder.split(separator: "/").last.map(String.init) ?? folder
        switch place.name {
        case "~/Library/Caches", "/Library/Caches":
            let app = appData(last, apps: apps)
            let category = place.name.hasPrefix("~") ? cacheCategory(folder) : nil
            return row("cache:\(full)", app?.name ?? last, "App cache", category.map(DiskGrowth.Tool.smartClean),
                       path: path, app: app?.path, mark: .cache)
        case "~/Library/Application Support", "/Library/Application Support":
            let app = appData(last, apps: apps), name = app?.name ?? last
            return row("data:\(name.lowercased())", name, "App data", path: path, app: app?.path, mark: .appData)
        default:
            return row("path:\(place.id)/\(folder)", last, "In \(place.name)", projectRoots.contains(String(place.name.dropFirst(2))) ? .projects : isOwnFolder(place.name) ? .largeFiles : nil,
                       path: path)
        }
    }

    /// Smart Clean's category for a folder in `~/Library/Caches`, or nil where it takes none: core's `user_caches.rs` leaves out Apple's
    /// folders, those another category takes and those nothing rebuilds (`never_cache.rs`).
    private static func cacheCategory(_ folder: String) -> String? {
        let first = folder.split(separator: "/").first.map(String.init) ?? folder
        if browserCaches.contains(folder) { return "browser-caches" }
        if first == "JetBrains" { return "jetbrains" }
        // Like JetBrains' own, it holds the person's edit history, and no category takes the rest.
        if folder.hasPrefix("Google/AndroidStudio") { return nil }
        if folder == "Cypress" { return "cypress" }
        if folder == "ms-playwright" { return "playwright" }
        return first.lowercased().hasPrefix("com.apple.") || keptCaches.contains(first) ? nil : "user-caches"
    }

    /// The installed app a bundle identifier belongs to, or nil when none claims it.
    private static func appData(_ identifier: String, apps: LookDiskApps) -> (name: String, path: String)? {
        guard identifier.contains("."), let app = apps.app(for: identifier) else { return nil }
        return (FileManager.default.displayName(atPath: app).replacingOccurrences(of: ".app", with: ""), app)
    }
}

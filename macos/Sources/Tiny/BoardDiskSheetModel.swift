import Foundation
import TinyEngine

// The Startup disk sheet (spec 2026-12-13-widget-board, D31, D102; AC11), as logic: opened by the Startup disk tile and the disk chip,
// it shows a summary of the disk, then Measure Disk's seven groups largest first and `Not measured`, in the code's words
// (`LookDiskGroups`, `LookDiskItems`, `LookDiskGap`). Group items sort by size or name, open in Finder, Quick Look, and folder items
// open their own folder level (measuring on click, read-only, with Stop, Back, Search Folders and Choose Folder…). Read-only: opening
// the sheet never starts a measurement; only Measure Disk or clicking a folder does.
// No view, so the native checks compile it; `BoardDiskSheet.swift` draws it.
//
// Public API
//   BoardDiskSheet(inputs:level:)   the sheet at one level: the header's words, the summary, the crumb and the list
//   BoardDiskSheet.Level            the disk, one group, `Not measured`, or one folder (drill-down in place, D31, D102)
//   BoardDiskSheet.Sort             Largest or Name, on a group's items and a folder's entries (D31, D102)
//   BoardDiskSheet.ToolLine         a group's way on: the tools that clean what it holds, or why there is none (D300)
//   BoardDiskSheet.change(_:)       `Last 24 hours: 3.2 GB more used`, from the samples kept across Quit (`DiskRecord`)
//   BoardDiskSheet.fullIn(_:)       `Full in about 21 days`, only while free space is falling and under a month

struct BoardDiskSheet: Equatable {
    /// Where the sheet is: the disk's groups, one group, `Not measured`, or one folder (D31, D102). No stacked sheets: a level replaces
    /// the list in place.
    enum Level: Hashable {
        case disk
        case group(FfiDiskGroup)
        case notMeasured
        case folder(String)
    }

    /// The order of a group's items or a folder's entries (D31): Largest or Name. `N smaller items` always stays last.
    enum Sort: String, CaseIterable, Equatable, Sendable {
        case largest, name

        var title: String {
            switch self {
            case .largest: "Largest"
            case .name: "Name"
            }
        }
    }

    /// What the disk's level lists (D345): what holds the space, or what changed since an earlier measurement.
    enum List: String, CaseIterable, Equatable {
        case used, changed

        var title: String { self == .used ? "Space Used" : "What Changed" }
    }

    /// An earlier measurement to compare with, named by how long before the newest it was (`24 hours`, `7 days`).
    struct Span: Equatable, Identifiable {
        let id: DiskGrowthSpan
        let title: String
    }

    /// A tool a group leads to. Its button only opens the tool's sheet: nothing is scanned, ticked or removed by it.
    enum Tool: CaseIterable, Hashable {
        case applications, largeFiles, duplicates, projects, smartClean

        var title: String {
            switch self {
            case .applications: "Open Applications"
            case .largeFiles: "Large Files"
            case .duplicates: "Duplicates"
            case .projects: "Projects"
            case .smartClean: "Review Smart Clean"
            }
        }
    }

    /// The line over a group's items (D300). With no tool it is one plain sentence.
    struct ToolLine: Equatable {
        let title: String
        var detail: String?
        var tools: [Tool] = []
    }

    /// The apps the Applications sheet lists, once their names are read: how many, and which it will not uninstall and why.
    struct Installed: Equatable {
        let paths: Set<String>
        /// Core's reason by bundle path.
        let blocked: [String: String]

        init(_ apps: [FfiInstalledApp]) {
            paths = Set(apps.map(\.path))
            blocked = Dictionary(apps.compactMap { app in app.blockedReason.map { (app.path, $0) } }, uniquingKeysWith: { first, _ in first })
        }
    }

    /// Everything the sheet reads, as plain values the window already holds.
    struct Inputs: Equatable {
        /// The folder level's state (`StorageState`), beside the disk's breakdown (D102).
        struct Folder: Equatable {
            var phase: StorageState.Phase = .idle
            var progress: FfiProgress?
            var crumbs: [(name: String, path: String)] = []
            var scannedAt: Date?
            /// Why scanning a folder is held (`StorageState.scanHeldReason`).
            var scanHeld: String?
            /// The disk group this folder was opened from; nil when opened from Choose Folder….
            var parentGroup: FfiDiskGroup?
            /// Why `Clean Inside This Folder` is held (`AppState.smartCleanFolderHeldReason`).
            var cleanInsideHeld: String?
            /// Why `Find Large Files Here` is held (`AppState.largeFilesFolderHeldReason`).
            var largeFilesHeld: String?

            static func == (lhs: Folder, rhs: Folder) -> Bool {
                lhs.phase == rhs.phase && lhs.progress == rhs.progress
                    && lhs.crumbs.map(\.name) == rhs.crumbs.map(\.name)
                    && lhs.crumbs.map(\.path) == rhs.crumbs.map(\.path)
                    && lhs.scannedAt == rhs.scannedAt && lhs.scanHeld == rhs.scanHeld
                    && lhs.parentGroup == rhs.parentGroup && lhs.cleanInsideHeld == rhs.cleanInsideHeld
                    && lhs.largeFilesHeld == rhs.largeFilesHeld
            }
        }

        /// The startup disk's name (`Macintosh HD`).
        var diskName: String
        /// The last finished measurement and when it finished; nil before any (and none saved, A16).
        var report: FfiDiskBreakdown?
        var measuredAt: Date?
        var measuredWithAccess = false
        var measuring = false
        /// The walk's count while measuring (`1.3M of 9.5M files`).
        var progress: FfiProgress?
        /// A measurement that failed with no earlier result (`DiskBreakdownState.Phase.failed`).
        var failure: String?
        /// The disk's live reading: the summary before any measurement (the tile's own reading).
        var capacity: FfiDiskCapacity?
        var record = DiskRecord()
        /// Smart Clean's found figure as its tile writes it (`39.92 GB`); nil before a scan or when it found nothing.
        var smartCleanFound: String?
        /// Full Disk Access is observed now: `Not measured`'s action is Measure Again rather than the permission guide.
        var accessObserved = false
        /// Why Measure is held now (`DiskBreakdownState.heldReason`): the status line says it after its own words (D152).
        var measureHeld: String?
        /// When the last clean whose report stands ended (`AppState.boardLastCleanAt`): a measurement from before it says so (D159).
        var cleanedAt: Date?
        var now = Date()
        var folder = Folder()
        var sort: Sort = .largest
        var query = ""
        /// Nil until the app names are in.
        var installed: Installed?
        /// The groups in their own colours, as the Disk tile's bar draws them (D323), instead of shades by rank.
        var coloured = false
        /// The week of measurements What Changed compares (D345); nil keeps the one list and no way to another.
        var history: DiskGrowthHistory?
        var list: List = .used
        var span: DiskGrowthSpan = .week
        var home = NSHomeDirectory()
    }
    static let measuredBeforeClean = "Measured before this clean"

    /// A folder row's folder-scoped actions (D102, D103): whether Clean Inside This Folder and Find Large Files Here can run now, and why
    /// not when disabled (`FolderScopeEntry`).
    struct FolderActions: Equatable {
        let path: String
        let canCleanInside: Bool
        let cleanInsideHelp: String?
        let canFindLargeFiles: Bool
        let largeFilesHelp: String?
    }

    /// An app row's `Uninstall…` (D300): it opens that app's review on the Applications sheet. `held` is why TinySift will not uninstall it.
    struct Uninstall: Equatable {
        let ask: BoardUninstallAsk
        let held: String?
    }

    /// A folder level's own summary, from its one `FfiStorageReport` measurement (AGENTS.md: never mixed with disk breakdown figures).
    struct FolderSummary: Equatable {
        let size: String
        let label: String
        let parts: [Part]
    }

    /// A part of the summary bar: a group in its shade, `Not measured` hatched, then what is free.
    struct Part: Equatable, Identifiable {
        enum Fill: Equatable {
            /// `BoardDiskShades.shade(rank)`: white for the largest group, darker down the ranks.
            case shade(Int)
            /// The group's own colour, the same whatever its rank (D323).
            case group(FfiDiskGroup)
            case hatched
            case free
        }

        let name: String
        let size: String
        let bytes: UInt64
        let fill: Fill
        var id: String { name }
    }

    /// One row of the list: a group, `Not measured`, an item of a group, or a cause of `Not measured`.
    struct Row: Equatable, Identifiable {
        enum Picture: Equatable {
            case symbol(String)
            /// The app's own icon, from its bundle's path.
            case app(String)
            /// A file by its path: its own picture or Finder's icon (`FilePicture`, D333).
            case file(String)
            /// What the item is, on a tile.
            case mark(Mark)
            case none
        }

        let id: String
        let name: String
        /// The line under the name: a group's blurb, an item's place, a cause's folders.
        let detail: String?
        /// The size; nil for a cause.
        let size: String?
        /// The swatch before the row: the bar part it lights (its `Part.name`), nil for no swatch.
        let part: String?
        let fill: Part.Fill?
        let picture: Picture
        /// A size that is not a group's own (`Not measured`, `84 smaller apps`) draws quiet.
        let quietSize: Bool
        /// The level a click opens; nil for a row that does not open.
        let opens: Level?
        /// Show in Finder on hover or keyboard focus; nil when the row is not one place.
        let reveal: String?
        /// The name and place come from the disk, whose length the app does not choose.
        let mayCut: Bool
        /// A cause in the warning state (macOS privacy closed folders Full Disk Access would open, WF12).
        var warning = false
        /// A folder on disk: `Open in Finder` opens the folder itself rather than its parent.
        var isFolder = false
        /// Clean Inside This Folder and Find Large Files Here, for folder rows (D102, D103).
        var folderActions: FolderActions?
        var uninstall: Uninstall?
        var change: Change?

        /// What Changed's side of a row, in place of its size.
        struct Change: Equatable {
            /// `+9.2 GB`, `−2.8 GB`.
            let text: String
            /// Its bar, 0 to 1 of the list's largest change.
            let share: Double
            let grew: Bool
            /// Its size in the newer measurement; nil for a sum of many places.
            let now: String?
            let tool: DiskGrowth.Tool?
            /// `9.2 GB more, 24.6 GB now`.
            let spoken: String
        }
    }

    /// What a level's item is, told apart by its symbol on one gray tile (D293, D331). An installed app shows its own icon instead.
    enum Mark: CaseIterable, Equatable {
        case appData, cache, logs, library, system, tools, swap, volume, folder, file
        /// App data TinySift can tie to no installed app.
        case missingApp
        /// Several small things together.
        case more

        var symbol: String {
            switch self {
            case .appData: "square.stack.3d.up.fill"
            // Smart Clean's own marks for App Caches and Logs (`SmartCleanGroupSymbol.tiles`).
            case .cache: "cube.fill"
            case .logs: "doc.text.fill"
            case .library: "books.vertical.fill"
            case .system: "gearshape.fill"
            case .tools: "terminal.fill"
            case .swap: "memorychip.fill"
            case .volume: "internaldrive.fill"
            case .folder: "folder.fill"
            case .file: "doc.fill"
            // Never the empty `app` square: it read as an unticked tick box (owner, 2026-12-27).
            case .missingApp: "questionmark.app.dashed"
            case .more: "ellipsis"
            }
        }

        /// Core's name for the volume that holds swap (`disk_breakdown.rs`).
        static let swapVolume = "Swap (VM volume)"
        private static let dataVolume = "/System/Volumes/Data"
        private static let places: [String: Mark] = [
            "~/Library/Application Support": .appData, "/Library/Application Support": .appData,
            "~/Library/Caches": .cache, "/Library/Caches": .cache,
            "~/Library/Logs": .logs, "/Library/Logs": .logs, "/private/var": .logs, "/private/tmp": .logs,
            "~/Library": .library, "/Library": .library, "/System": .system,
            "/opt": .tools, "/usr": .tools, "/usr/local": .tools, "/opt/homebrew": .tools,
        ]

        /// A folder by the place it is, never by its name alone: a project's own `Caches` is a folder.
        static func folder(at path: String, home: String) -> Mark {
            var place = path
            if place.hasPrefix(dataVolume + "/") { place.removeFirst(dataVolume.count) }
            if place.hasPrefix(home + "/") { place = "~" + place.dropFirst(home.count) }
            return places[place] ?? .folder
        }
    }

    /// What fills the list's place when there is no list.
    enum Body: Equatable {
        case rows([Row])
        /// Never measured: the intro and the one filled Measure Disk (A17).
        case intro(title: String, text: String)
        /// Measuring: the walk's words and count (`Measuring · 1.3M of 9.5M files`) and, once core knows the volume's count, the share
        /// walked for the white bar (D153); nil keeps a small spinner beside the words. An earlier result waits until the walk ends or
        /// stops, as Storage's rows wait.
        case measuring(String, share: Double?)
        /// The measurement failed with no earlier result.
        case failed(String)
        /// The folder is empty or its scan was stopped with nothing loaded.
        case empty(String)
        /// The search filter matched no row at this level.
        case noMatch(String)
    }

    /// The header's measure button: Measure Disk before any result, Stop while measuring, Measure Again after; Scan Again on a folder.
    enum Measure: Equatable {
        case measure, stop, again, scanAgain

        var title: String {
            switch self {
            case .measure: "Measure Disk"
            case .stop: "Stop"
            case .again: "Measure Again"
            case .scanAgain: "Scan Again"
            }
        }
    }

    /// `Not measured`'s one action (WF12), shown under its causes.
    enum Action: Equatable {
        case grantAccess, measureAgain

        var title: String {
            switch self {
            case .grantAccess: PermissionCopy.allowFullDisk
            case .measureAgain: "Measure Again"
            }
        }
    }

    let level: Level
    let title: String
    /// `Measured 2 days ago`, `Not measured yet`; while Measure is held, its reason after them
    /// (`Measured 2 days ago · Wait for Large Files to finish.`, D152).
    let status: String
    let measure: Measure
    /// `69.5 GB free` over `of 494.4 GB`; nil while the disk has not been read.
    let free: String?
    let total: String?
    /// What stands in the free figure's place when it is nil: `Collecting…` before the first read, `Unavailable` once a read came back
    /// empty, as the Startup disk tile says (D38).
    let missing: String
    /// The bar; empty before any reading.
    let parts: [Part]
    let change: String?
    let fullIn: String?
    /// `Smart Clean found 39.92 GB`, with a way into Review.
    let smartClean: String?
    /// The crumb, hidden at the disk's level where it would only repeat the title (spec, inferred): each step and the level it opens.
    let crumbs: [(name: String, level: Level)]
    let body: Body
    /// `Not measured`'s action and closing line at its level, or a folder scan's lower-bound note.
    let action: Action?
    let footnote: String?
    /// A folder level's own summary from `StorageState.report`; nil on disk levels or while a folder has no loaded scan.
    let folderSummary: FolderSummary?
    /// The measurement running over the one on the sheet; nil while none does, and on a folder's level.
    let rescan: BoardRescan?
    /// The way on from a group's level; nil elsewhere, and on a group no tool cleans.
    let toolLine: ToolLine?
    /// The list shown where there is a choice of two: the disk's level with a measurement to list.
    let list: List?
    /// The measurements What Changed can be set against, where there is a choice; `span` is the one shown.
    let spans: [Span]
    let span: DiskGrowthSpan
    /// `Over 3 days`, where there is no choice of `spans`.
    let over: String?
    /// What Changed's second block; `body` holds what grew.
    let shrank: [Row]
    /// `change` compares two measurements: the summary's lead rather than a quiet line.
    let changeLeads: Bool
    /// True on the disk, group and `Not measured` levels; false on a folder level (so disk breakdown figures never mix with folder sizes).
    var showsDiskSummary: Bool { if case .folder = level { false } else { true } }
    /// A group's items and a folder's entries lead with a tile and, having no part of the bar, no swatch (D293).
    var leadsWithMarks: Bool {
        switch level {
        case .group, .folder: true
        case .disk: list == .changed
        case .notMeasured: false
        }
    }
    /// Sort (Largest / Name) shows on a group's items and a folder's loaded entries (D31, D102).
    var offersSort: Bool {
        switch level {
        case .group: true
        case .folder: if case .rows = body { true } else if case .noMatch = body { true } else { false }
        case .disk, .notMeasured: false
        }
    }

    static func == (lhs: BoardDiskSheet, rhs: BoardDiskSheet) -> Bool {
        lhs.level == rhs.level && lhs.title == rhs.title && lhs.status == rhs.status && lhs.measure == rhs.measure && lhs.free == rhs.free
            && lhs.total == rhs.total && lhs.parts == rhs.parts && lhs.change == rhs.change && lhs.fullIn == rhs.fullIn
            && lhs.smartClean == rhs.smartClean && lhs.crumbs.map(\.name) == rhs.crumbs.map(\.name)
            && lhs.crumbs.map(\.level) == rhs.crumbs.map(\.level) && lhs.body == rhs.body && lhs.action == rhs.action
            && lhs.footnote == rhs.footnote && lhs.rescan == rhs.rescan
            && lhs.folderSummary == rhs.folderSummary && lhs.toolLine == rhs.toolLine
            && lhs.list == rhs.list && lhs.spans == rhs.spans && lhs.span == rhs.span && lhs.over == rhs.over && lhs.shrank == rhs.shrank
            && lhs.changeLeads == rhs.changeLeads
    }

    static let notMeasured = LookDiskBar.gapName
    static let freeName = "Free"
    /// Only that the match failed: a shared group, a UUID or a helper's container may belong to an app that is installed.
    static let missingApp = "No matching app"
    static let gapBlurb = "What TinySift could not read."
    static let introTitle = "See what holds your disk"
    static let incompleteFolderNote = "Sizes are lower bounds: some folders could not be read or were nested too deep."

    @MainActor init(inputs: Inputs, level requested: Level = .disk, apps: LookDiskApps = .system,
                    isPackage: (String) -> Bool = FolderScopePath.isPackage) {
        // D291: a new measurement keeps the last one on the sheet until it finishes.
        let keeps = inputs.measuring && inputs.report != nil
        let report = inputs.measuring && !keeps ? nil : inputs.report
        // A disk-breakdown level below the disk needs a result to show; without one (a new measurement started) the sheet is back at the
        // disk. A folder level carries its own scan and stays even before a disk breakdown has run.
        let level: Level = switch requested {
        case .folder: requested
        case .disk: .disk
        case .group, .notMeasured: report == nil ? .disk : requested
        }
        self.level = level
        title = inputs.diskName
        toolLine = if case .group(let group) = level { Self.toolLine(for: group, installed: inputs.installed) } else { nil }
        let trimmedQuery = inputs.query.trimmingCharacters(in: .whitespacesAndNewlines)

        // One measurement for every number of the summary (AGENTS.md): the result's own capacity beside its groups, the live reading
        // only before any result.
        let freeBytes: UInt64?, totalBytes: UInt64?
        if let report {
            freeBytes = report.availableBytes
            totalBytes = report.containerBytes
        } else if let capacity = inputs.capacity, capacity.totalBytes > 0 {
            freeBytes = min(capacity.availableBytes, capacity.totalBytes)
            totalBytes = capacity.totalBytes
        } else {
            freeBytes = nil
            totalBytes = nil
        }
        free = freeBytes.map { "\(BoardSystem.size($0)) free" }
        missing = report == nil && inputs.capacity != nil && totalBytes == nil ? LookRegionStatus.unavailable : LookRegionStatus.collecting
        total = totalBytes.map { "of \(BoardSystem.size($0))" }
        parts = Self.parts(report: report, free: freeBytes, total: totalBytes, coloured: inputs.coloured)
        // The last day's change and the days to full are today's disk; beside a measurement they show only while it is under an hour
        // old (`DiskRecord.minimumSpan`), so an older figure on screen is never set against today's pace.
        let current = report == nil || inputs.measuredAt.map { inputs.now.timeIntervalSince($0) < DiskRecord.minimumSpan } == true
        // What Changed is this measurement against an earlier one, never one the sheet does not show.
        let history = inputs.history.flatMap { history in
            history.entries.last.flatMap { newest in inputs.measuredAt.map { abs(newest.at.timeIntervalSince($0)) < 1 } } == true ? history : nil
        }
        // `Than 7 days ago` is counted from now, so it needs a measurement of the last day, and none from before a clean.
        let recent = inputs.measuredAt.map { at in
            inputs.now.timeIntervalSince(at) < DiskRecord.changeWindow && inputs.cleanedAt.map { at < $0 } != true
        } == true
        let weekly = report != nil && recent ? history?.pair(.week).map { Self.change(from: $0.from, to: $0.to, now: inputs.now) } : nil
        changeLeads = weekly != nil
        change = weekly ?? (current ? Self.change(inputs.record) : nil)
        list = level == .disk && report != nil && inputs.history != nil ? inputs.list : nil
        let changed = list == .changed ? Self.changed(history, inputs: inputs, query: trimmedQuery, apps: apps) : nil
        spans = changed?.spans ?? []
        span = changed?.span ?? inputs.span
        over = changed?.over
        shrank = changed?.shrank ?? []
        fullIn = current ? Self.fullIn(inputs.record) : nil
        smartClean = inputs.smartCleanFound.map { "Smart Clean found \($0)" }

        var isFolder = false
        if case .folder = level { isFolder = true }
        let walked = inputs.progress.flatMap { progress in
            progress.total.flatMap { $0 > 0 ? min(1, Double(progress.completed) / Double($0)) : nil }
        }
        rescan = keeps && !isFolder ? BoardRescan(words: ["Measuring again", inputs.progress.map(LookDiskRows.walked)].compactMap { $0 }
            .joined(separator: " · "), share: walked) : nil

        if case .folder(let path) = level {
            let folder = inputs.folder
            let scanning: Bool = if case .scanning = folder.phase { true } else { false }
            measure = scanning ? .stop : .scanAgain
            status = Self.folderStatus(path: path, folder: folder, now: inputs.now, home: inputs.home)
            crumbs = Self.folderCrumbs(diskName: inputs.diskName, path: path, folder: folder, home: inputs.home)
            action = nil
            switch folder.phase {
            case .loaded(let folderReport, _):
                folderSummary = Self.makeFolderSummary(folderReport, home: inputs.home)
                footnote = folderReport.incomplete ? Self.incompleteFolderNote : nil
                let rows = Self.folderRows(folderReport, inputs: inputs, query: trimmedQuery, isPackage: isPackage)
                if rows.isEmpty {
                    body = trimmedQuery.isEmpty ? .empty("This folder is empty.") : .noMatch(trimmedQuery)
                } else {
                    body = .rows(rows)
                }
            case .scanning(let scanningPath):
                folderSummary = nil
                footnote = nil
                let share = folder.progress.flatMap { progress in
                    progress.total.flatMap { $0 > 0 ? min(1, Double(progress.completed) / Double($0)) : nil }
                }
                body = .measuring(Self.folderScanningWords(path: scanningPath, progress: folder.progress, home: inputs.home), share: share)
            case .failed(let message):
                folderSummary = nil
                footnote = nil
                body = .failed(StorageState.failureDetail(message))
            case .cancelled:
                folderSummary = nil
                footnote = nil
                body = .empty("Scan stopped. Choose Scan Again to measure this folder.")
            case .idle:
                folderSummary = nil
                footnote = nil
                body = .empty("Choose Scan Again to measure this folder.")
            }
            return
        }

        folderSummary = nil
        measure = inputs.measuring ? .stop : (inputs.report != nil ? .again : .measure)
        status = Self.status(inputs)
        crumbs = level == .disk ? [] : [(inputs.diskName, .disk), (Self.name(of: level, home: inputs.home), level)]
        guard let report else {
            action = nil
            footnote = nil
            if inputs.measuring {
                body = .measuring(Self.measuringWords(inputs.progress), share: walked)
            } else if let failure = inputs.failure {
                body = .failed(DiskBreakdownState.failureDetail(failure))
            } else {
                body = .intro(title: Self.introTitle, text: LookStorageIntro.text(diskName: inputs.diskName))
            }
            return
        }
        switch level {
        case .disk where changed != nil:
            body = changed?.body ?? .rows([])
            action = nil
            footnote = nil
        case .disk:
            let rows = Self.filter(Self.groupRows(report, measuredWithAccess: inputs.measuredWithAccess, coloured: inputs.coloured), query: trimmedQuery)
            body = rows.isEmpty && !trimmedQuery.isEmpty ? .noMatch(trimmedQuery) : .rows(rows)
            action = nil
            footnote = nil
        case .group(let group):
            let items = report.groups.first { $0.group == group }.map { LookDiskItems.items(of: $0, apps: apps) } ?? []
            let rows = Self.groupItemRows(items, of: group, inputs: inputs, query: trimmedQuery, isPackage: isPackage)
            body = rows.isEmpty && !trimmedQuery.isEmpty ? .noMatch(trimmedQuery) : .rows(rows)
            action = nil
            footnote = nil
        case .notMeasured:
            let gap = LookDiskGap(report: report, accessObserved: inputs.accessObserved, measuredWithAccess: inputs.measuredWithAccess)
            body = .rows(gap.causes.map(Self.causeRow))
            action = keeps ? nil : gap.action.map { $0 == .grantAccess ? .grantAccess : .measureAgain }
            footnote = gap.line
        case .folder:
            body = .rows([])
            action = nil
            footnote = nil
        }
    }

    // MARK: What Changed (D345)

    /// `18.6 GB more used than 7 days ago`, from the used space of two measurements.
    private static func change(from old: DiskGrowthEntry, to new: DiskGrowthEntry, now: Date) -> String {
        let moved = new.used > old.used ? new.used - old.used : old.used - new.used
        let ago = "than \(age(now.timeIntervalSince(old.at))) ago"
        guard moved >= 100_000_000 else { return "About as much used as \(age(now.timeIntervalSince(old.at))) ago" }
        return "\(BoardSystem.size(moved)) \(new.used > old.used ? "more" : "less") used \(ago)"
    }

    /// `24 hours`, then whole days.
    private static func age(_ span: TimeInterval) -> String {
        let days = max(1, Int((span / 86_400).rounded()))
        return days == 1 ? "24 hours" : "\(days) days"
    }

    private struct Changed {
        var body: Body
        var shrank: [Row] = []
        var spans: [Span] = []
        var span = DiskGrowthSpan.week
        var over: String?
    }

    private static func changed(_ history: DiskGrowthHistory?, inputs: Inputs, query: String, apps: LookDiskApps) -> Changed {
        guard let history, let week = history.pair(.week) else {
            return Changed(body: .empty(inputs.accessObserved ? firstMeasurement : "\(firstMeasurement) \(allowDaily)"))
        }
        func span(_ id: DiskGrowthSpan, _ from: DiskGrowthEntry) -> Span { Span(id: id, title: age(week.to.at.timeIntervalSince(from.at))) }
        var spans = history.spans.compactMap { id in history.pair(id).map { span(id, $0.from) } }
        // Two that read the same are no choice.
        if Set(spans.map(\.title)).count < 2 { spans = [] }
        let shown = spans.isEmpty ? .week : inputs.span
        let pair = history.pair(shown) ?? week
        let growth = DiskGrowth(from: pair.from, to: pair.to, apps: apps)
        let between = age(pair.to.at.timeIntervalSince(pair.from.at))
        var changed = Changed(body: .rows([]), spans: spans, span: shown, over: spans.isEmpty ? "Over \(between)" : nil)
        guard !growth.grew.isEmpty || !growth.shrank.isEmpty || growth.smaller.magnitude >= UInt64(DiskGrowth.minimumChange) else {
            changed.body = .empty("Nothing grew or shrank by \(BoardSystem.size(UInt64(DiskGrowth.minimumChange))) or more over \(between).")
            return changed
        }
        let largest = max((growth.grew + growth.shrank).map(\.change.magnitude).max() ?? 0, growth.smaller.magnitude)
        func rows(_ list: [DiskGrowth.Row], grew: Bool) -> [Row] {
            var rows = filter(list.map { row($0, largest: largest, showsFiles: inputs.accessObserved) }, query: query)
            // The rest of the change, on the side it falls: with it both lists add up to the difference in used space.
            if query.isEmpty, growth.smaller.magnitude >= 1_000_000, (growth.smaller > 0) == grew {
                rows.append(changeRow(id: "smaller", name: "Smaller changes", detail: "Too small to list one by one", bytes: growth.smaller, now: nil,
                                      largest: largest, tool: nil, picture: .mark(.more), path: nil))
            }
            return rows
        }
        let grew = rows(growth.grew, grew: true)
        changed.shrank = rows(growth.shrank, grew: false)
        changed.body = grew.isEmpty && changed.shrank.isEmpty ? .noMatch(query) : .rows(grew)
        return changed
    }

    static let firstMeasurement = "What changed shows here once there are two measurements to compare, a day or more apart."
    static let allowDaily = "With Full Disk Access TinySift measures by itself about once a day."

    /// `showsFiles`: a file draws as its own picture (D333), which reads it.
    private static func row(_ row: DiskGrowth.Row, largest: UInt64, showsFiles: Bool) -> Row {
        // What is gone has nothing to show in Finder.
        let path = row.now > 0 ? row.path : nil
        let file = row.mark == .file && showsFiles ? path : nil
        // What shrank needs no cleaning.
        return changeRow(id: row.id, name: row.name, detail: row.detail, bytes: row.change, now: row.now, largest: largest, tool: row.change > 0 ? row.tool : nil,
                         picture: row.app.map { .app($0) } ?? file.map { .file($0) } ?? row.mark.map { .mark($0) } ?? .none, path: path,
                         isFolder: path != nil && path?.hasSuffix(".app") != true && row.mark != .file)
    }

    private static func changeRow(id: String, name: String, detail: String?, bytes: Int64, now: UInt64?, largest: UInt64, tool: DiskGrowth.Tool?,
                                  picture: Row.Picture, path: String?, isFolder: Bool = false) -> Row {
        let size = BoardSystem.size(bytes.magnitude), now = now.map(BoardSystem.size)
        let spoken = ["\(size) \(bytes > 0 ? "more" : "less")", now.map { "\($0) now" }].compactMap { $0 }.joined(separator: ", ")
        return Row(id: id, name: name, detail: detail, size: nil, part: nil, fill: nil, picture: picture, quietSize: false, opens: nil, reveal: path,
                   mayCut: true, isFolder: isFolder,
                   change: Row.Change(text: (bytes > 0 ? "+" : "\u{2212}") + size, share: min(1, Double(bytes.magnitude) / Double(max(largest, 1))),
                                      grew: bytes > 0, now: now, tool: tool, spoken: spoken))
    }

    static func name(of level: Level, home: String = NSHomeDirectory()) -> String {
        switch level {
        case .disk: ""
        case .group(let group): LookDiskGroups.name(group)
        case .notMeasured: notMeasured
        case .folder(let path): StorageState.displayName(path, home: home)
        }
    }

    private static func status(_ inputs: Inputs) -> String {
        // The first measurement's words and count stand in the body alone (D153).
        let words: String = if let at = inputs.measuredAt, inputs.report != nil {
            // D159: a measurement from before the clean the Result sheet speaks for says so in place of its age; Measure Again is the
            // button, so the person sees why the free figure and the groups differ from that sheet's `Free now`.
            inputs.cleanedAt.map { at < $0 } == true ? measuredBeforeClean : "Measured \(LookDiskRows.age(of: at, at: inputs.now))"
        } else {
            "Not measured yet"
        }
        // D152: a held Measure says why on the sheet, in the line it already has.
        return [words, inputs.measureHeld].compactMap { $0 }.joined(separator: " · ")
    }

    /// `Measuring · 1.3M of 9.5M files`, or `Measuring` before core's first count.
    static func measuringWords(_ progress: FfiProgress?) -> String {
        ["Measuring", progress.map(LookDiskRows.walked)].compactMap { $0 }.joined(separator: " · ")
    }

    /// The groups largest first, each in its shade, `Not measured` hatched, then what is free (WF10's bar in the board's grays).
    private static func parts(report: FfiDiskBreakdown?, free: UInt64?, total: UInt64?, coloured: Bool) -> [Part] {
        guard let total, total > 0 else { return [] }
        guard let report else {
            // Before a result: what is used, then what is free, from the live reading.
            let freeBytes = free ?? 0
            let used = total - min(freeBytes, total)
            return [Part(name: "Used", size: BoardSystem.size(used), bytes: used, fill: .shade(0)),
                    Part(name: freeName, size: BoardSystem.size(freeBytes), bytes: freeBytes, fill: .free)].filter { $0.bytes > 0 }
        }
        var parts = usedParts(report, coloured: coloured)
        if report.availableBytes > 0 {
            parts.append(Part(name: freeName, size: BoardSystem.size(report.availableBytes), bytes: report.availableBytes, fill: .free))
        }
        return parts
    }

    /// What the measurement found in use: the groups largest first, then `Not measured`.
    static func usedParts(_ report: FfiDiskBreakdown, coloured: Bool) -> [Part] {
        var parts: [Part] = LookDiskRows.rows(report, measuring: false).compactMap { row in
            guard case .group(let group) = row.kind, let bytes = row.bytes, bytes > 0 else { return nil }
            return Part(name: row.name, size: BoardSystem.size(bytes), bytes: bytes, fill: coloured ? .group(group) : .shade(row.rank ?? 0))
        }
        if report.notMeasuredBytes > 0 {
            parts.append(Part(name: notMeasured, size: BoardSystem.size(report.notMeasuredBytes), bytes: report.notMeasuredBytes, fill: .hatched))
        }
        return parts
    }

    private static func groupRows(_ report: FfiDiskBreakdown, measuredWithAccess: Bool, coloured: Bool) -> [Row] {
        LookDiskRows.rows(report, measuring: false, measuredWithAccess: measuredWithAccess).compactMap { row in
            switch row.kind {
            case .group(let group):
                let bytes = row.bytes ?? 0
                return Row(id: row.id, name: row.name, detail: LookDiskGroups.blurb(group), size: BoardSystem.size(bytes),
                           part: bytes > 0 ? row.name : nil, fill: bytes > 0 ? (coloured ? .group(group) : .shade(row.rank ?? 0)) : nil,
                           picture: .symbol(LookDiskGroups.symbol(group)), quietSize: false, opens: .group(group), reveal: nil,
                           mayCut: false)
            case .gap:
                // A disk measured whole has nothing here to show.
                guard let bytes = row.bytes, bytes > 0 else { return nil }
                return Row(id: row.id, name: notMeasured, detail: gapBlurb, size: BoardSystem.size(bytes), part: notMeasured,
                           fill: .hatched, picture: .none, quietSize: true, opens: .notMeasured, reveal: nil, mayCut: false,
                           warning: row.warning)
            }
        }
    }

    private static func groupItemRows(_ items: [LookDiskItem], of group: FfiDiskGroup, inputs: Inputs, query: String,
                                      isPackage: (String) -> Bool) -> [Row] {
        let named = items.filter { $0.picture != .smaller }
        let smaller = items.first { $0.picture == .smaller }
        let filtered: [LookDiskItem] = query.isEmpty ? named : named.filter { item in
            matches(item.name, query: query)
                || item.path.map { matches(($0 as NSString).abbreviatingWithTildeInPath, query: query) } == true
        }
        let ordered = sort(filtered, by: inputs.sort, bytes: \.bytes, name: \.name)
        var rows = ordered.map { Self.itemRow($0, of: group, inputs: inputs, isPackage: isPackage) }
        if query.isEmpty, let smaller {
            rows.append(Self.itemRow(smaller, of: group, inputs: inputs, isPackage: isPackage))
        }
        return rows
    }

    private static func itemRow(_ item: LookDiskItem, of group: FfiDiskGroup, inputs: Inputs, isPackage: (String) -> Bool) -> Row {
        let smaller = item.picture == .smaller
        // The place after the name, unless the name already is it (`~/.cargo`).
        let place = item.path.map { ($0 as NSString).abbreviatingWithTildeInPath }
        // Core reads no folder while it measures: the kept list's folders open again once it has ended. Its apps
        // offer no `Uninstall…` until then either, as the list is only to look at (D291).
        let folder = item.opensFolder && !inputs.measuring ? item.path : nil
        let picture = Self.picture(item, inputs: inputs)
        let detail = place == item.name ? nil : place
        return Row(id: item.id, name: item.name, detail: picture == .mark(.missingApp) ? detail.map { "\(missingApp) · \($0)" } : detail,
                   size: BoardSystem.size(item.bytes), part: nil, fill: nil, picture: picture,
                   quietSize: smaller, opens: folder.map(Level.folder), reveal: item.path, mayCut: !smaller,
                   isFolder: item.picture == .folder,
                   folderActions: folder.flatMap { Self.folderActions(for: $0, opaque: false, inputs: inputs, isPackage: isPackage) },
                   uninstall: group == .applications && !inputs.measuring ? Self.uninstall(item, installed: inputs.installed) : nil)
    }

    /// An app bundle's `Uninstall…`. Before the names are in every bundle has it, and the Applications sheet answers; after, only a listed
    /// app does, off with its reason when TinySift will not uninstall it.
    private static func uninstall(_ item: LookDiskItem, installed: Installed?) -> Uninstall? {
        guard case .app(let path) = item.picture, path.hasSuffix(".app") else { return nil }
        if let installed, !installed.paths.contains(path) { return nil }
        return Uninstall(ask: BoardUninstallAsk(path: path, name: item.name), held: installed?.blocked[path].map(UninstallCopy.blocked))
    }

    static func toolLine(for group: FfiDiskGroup, installed: Installed?) -> ToolLine? {
        switch group {
        case .applications:
            let count = installed.map(\.paths.count) ?? 0
            return ToolLine(title: "Remove apps you don’t use",
                            detail: count > 0 ? "\(count.formatted()) \(count == 1 ? "app" : "apps") on this Mac" : nil, tools: [.applications])
        case .documents:
            return ToolLine(title: "Find what takes the space", detail: "Your files are never ticked for you",
                            tools: [.largeFiles, .duplicates, .projects])
        case .developer:
            return ToolLine(title: "Xcode data and downloaded packages", detail: "Smart Clean finds what can be made again", tools: [.smartClean])
        case .macOs: return ToolLine(title: "macOS needs this space. There is nothing to clean here.")
        case .iCloudDrive, .otherUsers, .systemData: return nil
        }
    }

    private static func picture(_ item: LookDiskItem, inputs: Inputs) -> Row.Picture {
        switch item.picture {
        case .app(let path): .app(path)
        // Apple's own services keep containers no app claims, so theirs show as macOS's.
        case .unknownApp: .mark(item.name.contains("com.apple.") ? .system : .missingApp)
        case .folder: .mark(.folder(at: item.path ?? item.name, home: inputs.home))
        // The measurement may be an earlier launch's: without Full Disk Access, reading the file's icon could raise a permission question.
        case .file: inputs.accessObserved ? item.path.map { .file($0) } ?? .mark(.file) : .mark(.file)
        case .volume: .mark(item.name == Mark.swapVolume ? .swap : .volume)
        case .smaller: .none
        }
    }

    private static func folderStatus(path: String, folder: Inputs.Folder, now: Date, home: String) -> String {
        if case .scanning(let scanningPath) = folder.phase {
            return folderScanningWords(path: scanningPath, progress: folder.progress, home: home)
        }
        let words: String = switch folder.phase {
        case .loaded: folder.scannedAt.map { "Scanned \(LookDiskRows.age(of: $0, at: now))" } ?? "Scanned"
        case .cancelled: "Scan stopped"
        case .failed: "Scan failed"
        case .idle: "Not scanned yet"
        case .scanning: "Scanning"
        }
        return [words, folder.scanHeld].compactMap { $0 }.joined(separator: " · ")
    }

    static func folderScanningWords(path: String, progress: FfiProgress?, home: String = NSHomeDirectory()) -> String {
        let name = StorageState.displayName(path, home: home)
        guard let progress, let total = progress.total, total > 0 else { return "Scanning \(name)" }
        return "Scanning \(name) · \(progress.completed.formatted()) of \(total.formatted()) items"
    }

    private static func folderCrumbs(diskName: String, path: String, folder: Inputs.Folder, home: String) -> [(name: String, level: Level)] {
        var result: [(name: String, level: Level)] = [(diskName, .disk)]
        if let parentGroup = folder.parentGroup {
            result.append((LookDiskGroups.name(parentGroup), .group(parentGroup)))
        }
        let steps = folder.crumbs.isEmpty ? [(StorageState.displayName(path, home: home), path)] : folder.crumbs
        for step in steps {
            result.append((step.name, .folder(step.path)))
        }
        return result
    }

    private static func makeFolderSummary(_ report: FfiStorageReport, home: String) -> FolderSummary {
        let totalBytes = report.root.bytes
        let amount = BoardSystem.size(totalBytes)
        let size = report.incomplete ? "at least \(amount)" : amount
        let name = StorageState.displayName(report.root.path, home: home)
        var parts: [Part] = []
        if totalBytes > 0 {
            let ranked = report.root.children.filter { $0.bytes > 0 }.sorted { $0.bytes > $1.bytes }
            let top = ranked.prefix(4)
            for (rank, child) in top.enumerated() {
                parts.append(Part(name: child.name, size: BoardSystem.size(child.bytes), bytes: child.bytes, fill: .shade(rank)))
            }
            let topBytes = top.reduce(UInt64(0)) { $0 + $1.bytes }
            let otherBytes = totalBytes > topBytes ? totalBytes - topBytes : 0
            if otherBytes > 0 {
                parts.append(Part(name: "Other", size: BoardSystem.size(otherBytes), bytes: otherBytes, fill: .free))
            }
        }
        return FolderSummary(size: size, label: "in \(name)", parts: parts)
    }

    private static func folderRows(_ report: FfiStorageReport, inputs: Inputs, query: String,
                                   isPackage: (String) -> Bool) -> [Row] {
        let children = query.isEmpty ? report.root.children : report.root.children.filter { matches($0.name, query: query) }
        let ordered = sort(children, by: inputs.sort, bytes: \.bytes, name: \.name)
        var rows = ordered.map { node -> Row in
            let opaque = node.unreadable && node.bytes == 0 && node.children.isEmpty
            let lowerBound = (node.unreadable || node.depthLimited) && !opaque
            let size = opaque ? "Could not be read" : (lowerBound ? "at least \(BoardSystem.size(node.bytes))" : BoardSystem.size(node.bytes))
            let picture: Row.Picture = if node.isDirectory {
                node.path.hasSuffix(".app") ? .app(node.path) : .mark(.folder(at: node.path, home: inputs.home))
            } else {
                // The scan has just read this folder, so its files' icons raise no permission question.
                opaque ? .mark(.file) : .file(node.path)
            }
            let opens: Level? = node.isDirectory && !opaque ? .folder(node.path) : nil
            let folderActions = node.isDirectory
                ? Self.folderActions(for: node.path, opaque: opaque, inputs: inputs, isPackage: isPackage) : nil
            return Row(id: node.path, name: node.name, detail: opaque ? FolderScopeCopy.notOpened : nil, size: size,
                       part: nil, fill: nil, picture: picture, quietSize: opaque, opens: opens, reveal: node.path,
                       mayCut: true, warning: opaque, isFolder: node.isDirectory, folderActions: folderActions)
        }
        if query.isEmpty, report.root.omittedCount > 0 {
            let count = report.root.omittedCount
            let label = count == 1 ? "1 smaller item" : "\(count.formatted()) smaller items"
            rows.append(Row(id: "\u{0}smaller-items", name: label, detail: nil, size: BoardSystem.size(report.root.omittedBytes),
                            part: nil, fill: nil, picture: .none, quietSize: true, opens: nil, reveal: nil, mayCut: false))
        }
        return rows
    }

    private static func folderActions(for path: String, opaque: Bool, inputs: Inputs,
                                      isPackage: (String) -> Bool) -> FolderActions? {
        let held: [FolderScopeEntry.Tool: String?] = [.smartClean: inputs.folder.cleanInsideHeld,
                                                      .largeFiles: inputs.folder.largeFilesHeld]
        guard let entry = FolderScopeEntry.of(path: path, isDirectory: true, opaque: opaque, held: held, home: inputs.home,
                                              isPackage: isPackage) else { return nil }
        let smart = entry.rows.first { $0.tool == .smartClean }
        let large = entry.rows.first { $0.tool == .largeFiles }
        return FolderActions(path: path, canCleanInside: smart?.enabled ?? false,
                             cleanInsideHelp: entry.explains ? entry.label : smart?.help,
                             canFindLargeFiles: large?.enabled ?? false,
                             largeFilesHelp: entry.explains ? entry.label : large?.help)
    }

    private static func sort<T>(_ items: [T], by order: Sort, bytes: (T) -> UInt64, name: (T) -> String) -> [T] {
        switch order {
        case .largest:
            items.sorted { lhs, rhs in
                let left = bytes(lhs), right = bytes(rhs)
                if left != right { return left > right }
                return name(lhs).localizedCaseInsensitiveCompare(name(rhs)) == .orderedAscending
            }
        case .name:
            items.sorted { lhs, rhs in
                let cmp = name(lhs).localizedCaseInsensitiveCompare(name(rhs))
                if cmp != .orderedSame { return cmp == .orderedAscending }
                return bytes(lhs) > bytes(rhs)
            }
        }
    }

    private static func filter(_ rows: [Row], query: String) -> [Row] {
        guard !query.isEmpty else { return rows }
        return rows.filter { row in matches(row.name, query: query) || row.detail.map { matches($0, query: query) } == true }
    }

    private static func matches(_ text: String, query: String) -> Bool {
        text.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil
    }

    private static func causeRow(_ cause: LookDiskGap.Cause) -> Row {
        let more = cause.more > 0 ? ["and \(cause.more.formatted()) more"] : []
        return Row(id: cause.id, name: cause.title, detail: (cause.paths + more).joined(separator: ", "), size: nil, part: nil, fill: nil,
                   picture: .symbol(cause.symbol), quietSize: false, opens: nil, reveal: nil, mayCut: true, warning: cause.warning)
    }

    /// `Last 24 hours: 3.2 GB more used`, `Last 7 hours: 1.1 GB freed`, `Last hour: no change`; nil with under an hour of samples. The
    /// span is the record's real one, so a shorter record is never scaled up to a day (Overview's rule, SP103). Words, not `h`
    /// (owner, 2026-12-17).
    static func change(_ record: DiskRecord) -> String? {
        guard let change = record.change else { return nil }
        let hours = change.coversFullDay ? 24 : max(1, Int((change.span / 3_600).rounded()))
        let amount = BoardSystem.size(UInt64(change.delta.magnitude))
        let what = change.delta == 0 ? "no change" : change.delta < 0 ? "\(amount) more used" : "\(amount) freed"
        return "\(hours == 1 ? "Last hour" : "Last \(hours) hours"): \(what)"
    }

    /// `Full in about 21 days`: only while free space is falling and the answer is under a month (`DiskRecord.daysToFull`).
    static func fullIn(_ record: DiskRecord) -> String? {
        record.daysToFull.map { days in
            let whole = max(1, Int(days.rounded()))
            return whole == 1 ? "Full in about 1 day" : "Full in about \(whole) days"
        }
    }
}

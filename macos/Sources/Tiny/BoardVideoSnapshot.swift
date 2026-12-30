#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

// The stills of the 0.17.7 demo video, on a branch of their own and never on `main`: a busy Mac with a nearly full disk, the Startup disk
// sheet over it, What Changed over both spans, and each row the pointer stops on. Sample data only; nothing is measured.
//
// TINY_VIDEO_DIR=<folder> Tiny --snapshot <any>.png board-disk-glass

extension Main {
    static var videoFolder: URL? { ProcessInfo.processInfo.environment["TINY_VIDEO_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) } }

    @MainActor static func renderVideoStills(to folder: URL) async throws {
        // What a release shows: every switch of an unreleased feature off (the Docker tile, blue tiles by size).
        DevFlags.shared = DevFlags(built: false, defaults: nil)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let home = NSHomeDirectory()
        func still(_ name: String, sheet list: BoardDiskSheet.List? = nil, span: DiskGrowthSpan = .week, pointed: String? = nil) async throws {
            let content = VideoFixture.board()
            var sheet: BoardDiskSheet?
            if let list {
                let measuredAt = BoardFixture.now.addingTimeInterval(-600)
                var inputs = BoardDiskSheet.Inputs(diskName: "Macintosh HD", report: VideoFixture.report, measuredAt: measuredAt, measuredWithAccess: true,
                                                   capacity: BoardFixture.disk(freeGB: VideoFixture.freeGB),
                                                   record: BoardDiskFixture.record(freeGB: VideoFixture.freeGB, usedInDayGB: 8.7),
                                                   smartCleanFound: content.clean.foundAmount, accessObserved: true, now: BoardFixture.now)
                inputs.history = VideoFixture.history(to: measuredAt)
                inputs.list = list
                inputs.span = span
                sheet = BoardDiskSheet(inputs: inputs, level: .disk, apps: VideoFixture.apps)
            }
            let view = BoardView(content: content, openSearch: {}, shows: .clean)
                .overlay {
                    if let sheet { BoardSheetFrame(close: {}) { BoardDiskSheetView(sheet: sheet, pointed: pointed) } }
                }
                .ignoresSafeArea(.container, edges: .top).environment(\.colorScheme, .dark)
            // A week's list is longer than the sheet, as on a busy Mac: it scrolls there.
            try await renderInTitledWindow(view, size: BoardLayout.defaultWindow, to: folder.appendingPathComponent("\(name).png"), pageScrolls: true)
        }

        try await still("board")
        try await still("used", sheet: .used)
        for (index, name) in ["System Data", "Developer", "Documents"].enumerated() { try await still("used-\(index)", sheet: .used, pointed: name) }
        let rows = ["\(home)/Library/Developer/Xcode/DerivedData", "\(home)/Library/Developer/CoreSimulator", "\(home)/.npm"]
        try await still("week", sheet: .changed)
        for (index, path) in (rows + ["\(home)/.ollama"]).enumerated() { try await still("week-\(index)", sheet: .changed, pointed: path) }
        try await still("day", sheet: .changed, span: .day)
        for (index, path) in rows.enumerated() { try await still("day-\(index)", sheet: .changed, span: .day, pointed: path) }
        print("Rendered the video's stills to \(folder.path)")
    }
}

enum VideoFixture {
    static let freeGB = 27.4
    private static let gigabyte = 1_000_000_000.0
    private static func bytes(_ gb: Double) -> UInt64 { UInt64((gb * gigabyte).rounded()) }

    /// Apple's own apps, on every Mac, stand for the installed ones.
    static let apps = LookDiskApps { id in
        ["com.apple.Photos": "/System/Applications/Photos.app", "com.apple.podcasts": "/System/Applications/Podcasts.app"][id]
    }

    static let cleanBytes: [(String, UInt64)] = [
        ("xc", 26_300_000_000), ("models", 8_700_000_000), ("pkg", 8_200_000_000), ("user-caches", 6_400_000_000), ("homebrew", 4_400_000_000),
        ("browser-caches", 2_900_000_000), ("trash", 2_800_000_000), ("downloads-old", 1_900_000_000), ("logs", 1_400_000_000),
        ("installers", 800_000_000), ("chat", 400_000_000),
    ]

    static func board() -> BoardContent {
        let disk = BoardFixture.disk(freeGB: freeGB), now = BoardFixture.now
        var week = DiskRecord()
        week.append(DiskSample(at: now.addingTimeInterval(-DiskRecord.retention + 60), free: disk.availableBytes + 43_100_000_000, total: disk.totalBytes))
        let bar = BoardDiskBar(capacity: disk, report: report, measuredAt: now.addingTimeInterval(-600), record: week, now: now)
        var content = BoardFixture.busy()
        content.system = BoardSystem(usage: BoardFixture.usage(cpu: 78, memoryGiB: 20.6, pressure: .warning, swapGiB: 5.7), capacity: disk, sampling: false,
                                     awaitsDisk: false, trash: BoardFixture.trashTile(.holds(bytes: 2_800_000_000, items: 214, mark: .exact)),
                                     extras: BoardFixture.monitorTiles(percent: 34, minutes: 71), diskBar: bar)
        content.clean = BoardClean(phase: .results, cards: BoardFixture.cards(cleanBytes, ticked: ["user-caches", "logs", "homebrew", "pkg"]),
                                   lastScan: BoardFixture.lastScan(cleanBytes, at: now), pills: BoardFixture.pills, cleanable: true, now: now)
        func found(_ bytes: UInt64) -> BoardTools.Found { BoardTools.Found(page: .found(FoundTotal(bytes: bytes, mark: .exact)), kept: BoardFixture.kept(bytes, at: now)) }
        content.tools = BoardTools(listed: BoardFixture.listed, found: [.largeFiles: found(52_300_000_000), .duplicates: found(9_800_000_000),
                                                                       .projects: found(18_900_000_000), .browsers: found(7_400_000_000)],
                                   docker: nil, largeFilesFloor: "100 MB", now: now)
        content.apps = BoardApps(installed: .count(142), updates: 11, loginItemsOn: .count(18), outdated: .count(11))
        content.chip = BoardChip.diskFull(used: StorageState.usedBytes(disk), total: disk.totalBytes, alertOn: true, level: nil)
        return content
    }

    static let report: FfiDiskBreakdown = {
        func item(_ name: String, _ gb: Double, _ kind: FfiDiskItemKind = .folder, path: String? = nil) -> FfiDiskItem {
            let shown = name.hasPrefix("~/") ? NSHomeDirectory() + name.dropFirst(1) : name
            return FfiDiskItem(name: name, path: kind == .volume ? nil : (path ?? shown), bytes: bytes(gb), kind: kind)
        }
        func group(_ group: FfiDiskGroup, _ items: [FfiDiskItem], smaller: UInt64 = 0, _ gb: Double = 0) -> FfiDiskGroupReport {
            FfiDiskGroupReport(group: group, bytes: items.reduce(bytes(gb)) { $0 + $1.bytes }, items: items, smallerCount: smaller, smallerBytes: bytes(gb))
        }
        let groups = [
            group(.applications, [item("Xcode", 12.6, .app, path: "/Applications/Xcode.app")], smaller: 141, 36.3),
            group(.documents, [item("~/Documents", 28.6), item("~/Developer", 22.4), item("~/Downloads", 17.2), item("~/Movies", 9.6), item("~/Desktop", 4.3),
                               item("~/Pictures", 3.1), item("~/Library/Mail", 3.0), item("~/.Trash", 2.8)], smaller: 31, 6.4),
            group(.developer, [item("~/Library/Developer", 51.2), item("~/.rustup", 12.8), item("~/.cargo", 9.6), item("~/.ollama", 8.7), item("~/.npm", 8.2),
                               item("~/.cache", 6.1), item("~/.gradle", 5.1), item("~/.bun", 4.2)], smaller: 46, 15.7),
            group(.iCloudDrive, [item("iCloud Drive", 9.4, path: "~/Library/Mobile Documents/com~apple~CloudDocs")]),
            group(.otherUsers, [item("/Users/Shared", 2.4)]),
            group(.macOs, [item("System volume", 13.8, .volume), item("Preboot", 11.2, .volume), item("Recovery and other volumes", 1.8, .volume)]),
            group(.systemData, [item("~/Library/Application Support", 44.6), item("/private/var", 26.4), item("~/Library/Caches", 18.7), item("/Library", 14.9),
                                item("Swap (VM volume)", 6.1, .volume), item("com.apple.Photos", 5.4, .container, path: "~/Library/Containers/com.apple.Photos"),
                                item("/opt", 4.4), item("~/Library/Logs", 3.2),
                                item("com.apple.podcasts", 2.9, .container, path: "~/Library/Containers/com.apple.podcasts")], smaller: 212, 21.7),
        ]
        let used = bytes(467.0), measured = groups.reduce(UInt64(0)) { $0 + $1.bytes }
        precondition(measured + bytes(12.2) == used, "The groups add up to \(measured)")
        return FfiDiskBreakdown(containerBytes: 494_400_000_000, availableBytes: 494_400_000_000 - used, usedBytes: used, measuredBytes: measured,
                                notMeasuredBytes: used - measured, inexact: false, entriesWalked: 9_400_000, groups: groups,
                                refused: [FfiDiskRefusedPaths(refusal: .system, count: 258, paths: ["/.Spotlight-V100"])])
    }()

    /// 7 days ago, 1 day ago and now. The newest sizes are the report's own; the rows, what shrank and `Smaller changes` add up to the used space.
    static func history(to measuredAt: Date) -> DiskGrowthHistory {
        typealias Entry = DiskGrowthEntry
        func entry(_ index: Int, daysAgo: Double, usedGB: Double) -> Entry {
            func at(_ week: Double, _ day: Double, _ now: Double) -> Double { [week, day, now][index] }
            func place(_ name: String, _ gb: Double, _ kind: Entry.Place.Kind = .folder, path: String? = nil, inside: [(String, Double)] = []) -> Entry.Place {
                Entry.Place(name: name, path: kind == .volume ? nil : (path ?? name).replacingOccurrences(of: "~", with: NSHomeDirectory()), kind: kind,
                            bytes: bytes(gb), inside: inside.map { Entry.Folder(name: $0.0, bytes: bytes($0.1)) })
            }
            let build = at(12.9, 20.6, 24.7), simulators = at(12.0, 16.6, 18.2), project = at(5.2, 7.9, 8.8), browser = at(1.5, 2.5, 2.9)
            return Entry(at: measuredAt.addingTimeInterval(-daysAgo * 86_400), seconds: 60, withAccess: true, used: bytes(usedGB), notMeasured: bytes(12.2), places: [
                place("~/Library/Developer", build + simulators + 8.3, inside: [("Xcode", build), ("Xcode/DerivedData", build), ("CoreSimulator", simulators)]),
                place("~/.npm", at(3.3, 6.9, 8.2)), place("~/.ollama", at(4.0, 8.7, 8.7)), place("~/Downloads", at(12.9, 16.0, 17.2)),
                place("~/Developer", project + 13.6, inside: [("photo-app", project)]), place("Swap (VM volume)", at(3.1, 5.3, 6.1), .volume),
                place("~/Movies", at(7.0, 9.6, 9.6)), place("com.apple.Photos", at(3.0, 5.1, 5.4), .container, path: "~/Library/Containers/com.apple.Photos"),
                place("~/Library/Caches", browser + 15.8, inside: [("Google", browser), ("Google/Chrome", browser)]),
                place("com.apple.podcasts", at(2.0, 2.9, 2.9), .container, path: "~/Library/Containers/com.apple.podcasts"),
                place("System volume", at(13.0, 13.8, 13.8), .volume), place("~/.Trash", at(6.2, 4.9, 2.8)), place("~/Library/Logs", at(3.8, 3.2, 3.2)),
            ])
        }
        return DiskGrowthHistory([entry(0, daysAgo: 7, usedGB: 423.9), entry(1, daysAgo: 1, usedGB: 458.3), entry(2, daysAgo: 0, usedGB: 467.0)])
    }
}
#endif

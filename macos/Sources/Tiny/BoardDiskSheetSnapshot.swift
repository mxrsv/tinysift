#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The Startup disk sheet's scenes (spec 2026-12-13-widget-board, D31) over the `board` scene's board, on fixture readings; nothing is
/// measured. Each is a render, not the running app. `board-disk`: a measurement from 10 minutes ago without Full Disk Access, the
/// last day's change and the days to full, Smart Clean's found figure (the other scenes' 2-day-old one shows neither). `board-disk-never`: nothing measured yet, the intro and Measure Disk
/// over the live reading. `board-disk-group`: Developer's largest items, the crumb and Back. `board-disk-not-measured`: what the walk
/// could not read, its causes and Allow Full Disk Access. `board-disk-worst`: a 4,000 GB disk almost full with names that run past every
/// column, opened on Documents, a failed Measure Again's notice, at the window's minimum width. `board-disk-measuring`: the first
/// measurement walking the disk, its file count of the volume's over the white bar (D153). `board-disk-failed`: a first measurement that
/// could not finish, and why. `board-disk-held` (D152): Smart Clean's Clean runs, so Measure Again is off and the status line says why.
/// `board-disk-applications` (D300): Applications with the way to its tool, Cursor's row as under the pointer with `Uninstall…`.
/// `board-disk-macos`: macOS, which has none and says so.
/// `board-disk-system` (D293): System Data's items, each kind on its tile, an installed app's own icon and an app that is gone.
/// `board-disk-changed` (D332): What Changed over a week, both spans, a Review on what a tool cleans, and what shrank. `board-disk-changed-first`:
/// What Changed after the first measurement, with nothing to compare.
/// `board-disk-folder` (D102): tinysift-core opened at its folder level with its own summary, crumb and Sort.
extension Main {
    static let boardDiskScenes: Set<SnapshotScene> = [.boardDisk, .boardDiskNever, .boardDiskGroup, .boardDiskFolder, .boardDiskNotMeasured,
                                                      .boardDiskWorst, .boardDiskMeasuring, .boardDiskFailed, .boardDiskHeld,
                                                      .boardDiskAfterClean, .boardDiskSystem, .boardDiskApplications, .boardDiskMacOS,
                                                      .boardDiskChanged, .boardDiskChangedFirst]

    @MainActor static func renderBoardDisk(_ scene: SnapshotScene, to url: URL) async throws {
        let worst = scene == .boardDiskWorst
        let report: FfiDiskBreakdown? = switch scene {
        case .boardDiskNever, .boardDiskMeasuring, .boardDiskFailed: nil
        case .boardDiskWorst: DisplayDiskEngine.worst
        case .boardDiskSystem: DisplayDiskEngine.report(access: true)
        default: DisplayDiskEngine.report(access: false)
        }
        let folderPath = "\(DisplayStorageEngine.home)/Developer/tinysift-core"
        let level: BoardDiskSheet.Level = switch scene {
        case .boardDiskGroup: .group(.developer)
        case .boardDiskApplications: .group(.applications)
        case .boardDiskMacOS: .group(.macOs)
        case .boardDiskSystem: .group(.systemData)
        case .boardDiskFolder: .folder(folderPath)
        case .boardDiskNotMeasured: .notMeasured
        case .boardDiskWorst: .group(.documents)
        default: .disk
        }
        var folderInputs = BoardDiskSheet.Inputs.Folder()
        if scene == .boardDiskFolder {
            let folderReport = try await DisplayStorageEngine().storageScan(folderPath, token: CancellationToken(),
                                                                            progress: ProgressRelay { _ in })
            folderInputs = BoardDiskSheet.Inputs.Folder(phase: .loaded(report: folderReport, path: folderPath),
                                                        crumbs: [("tinysift-core", folderPath)],
                                                        scannedAt: BoardFixture.now.addingTimeInterval(-180), parentGroup: .developer)
        }
        let held = scene == .boardDiskHeld ? RunningScan.waitFor("Clean") : nil
        let board = scene == .boardDiskHeld ? BoardFixture.cleaning() : BoardFixture.busy()
        let found = board.clean.foundAmount
        var inputs = BoardDiskSheet.Inputs(
            diskName: worst ? "A Startup Disk Someone Named At Great Length For No Reason" : "Macintosh HD", report: report,
            measuredAt: report == nil ? nil : ([.boardDisk, .boardDiskChanged].contains(scene) ? BoardFixture.now.addingTimeInterval(-600) : BoardFixture.twoDaysAgo),
            measuring: scene == .boardDiskMeasuring,
            progress: scene == .boardDiskMeasuring
                ? FfiProgress(operation: "disk-breakdown", completed: 1_284_312, total: 9_500_000, message: "Library") : nil,
            failure: scene == .boardDiskFailed ? "The disk could not be read." : nil,
            capacity: BoardFixture.disk(freeGB: 69.5),
            record: BoardDiskFixture.record(freeGB: 69.5, usedInDayGB: 3.2), smartCleanFound: found, measureHeld: held,
            cleanedAt: scene == .boardDiskAfterClean ? BoardFixture.now.addingTimeInterval(-120) : nil, now: BoardFixture.now,
            folder: folderInputs, coloured: DiskGrowthSwitch.isOn)
        if DiskGrowthSwitch.isOn {
            inputs.history = [.boardDisk, .boardDiskChanged].contains(scene) ? BoardDiskFixture.history(to: inputs.measuredAt ?? BoardFixture.now)
                : DiskGrowthHistory()
        }
        if [.boardDiskChanged, .boardDiskChangedFirst].contains(scene) { inputs.list = .changed }
        if scene == .boardDiskApplications {
            // As many apps as the group holds: its six largest and the 84 smaller ones.
            let group = report?.groups.first { $0.group == .applications }
            let smaller = (0..<(group?.smallerCount ?? 0)).map { "/Applications/Smaller \($0).app" }
            inputs.installed = BoardDiskSheet.Installed(((group?.items.compactMap(\.path) ?? []) + smaller).map { path in
                FfiInstalledApp(appId: path, name: path, bundleId: nil, path: path, sizeBytes: 0, lastUsedDays: nil, blockedReason: nil)
            })
        }
        // Show Disk from the Result sheet (D155): the crumb goes back to it.
        let trail = scene == .boardDiskAfterClean ? [BoardCrumbStep(name: BoardResult.completeTitle, steps: 1)] : []
        // Finder stands for the one installed app: it is on every Mac a scene is drawn on.
        let apps = LookDiskApps { $0 == "ru.keepcoder.Telegram" ? "/System/Library/CoreServices/Finder.app" : nil }
        let sheet = scene == .boardDiskSystem ? BoardDiskSheet(inputs: inputs, level: level, apps: apps) : BoardDiskSheet(inputs: inputs, level: level)
        let listed = NavigationSections.listed
        let size = worst ? NSSize(width: WindowLayout.minimumWidth, height: BoardLayout.height(rows: 4))
            : NSSize(width: BoardLayout.defaultWindow(listed: listed).width,
                     // The items must scroll (scripts/table-scenes.txt). Nine 28 pt rows fit even the smallest window, so this one is shorter.
                     height: scene == .boardDiskGroup ? WindowLayout.minimumHeight * 0.8 : BoardLayout.defaultWindow(listed: listed).height)
        let notice = worst ? DiskBreakdownState.busyMessage : nil
        try await renderInTitledWindow(
            BoardView(content: board, openSearch: {})
                .overlay { BoardSheetFrame(close: {}) {
                    BoardDiskSheetView(sheet: sheet, trail: trail, measureHeld: held, notice: notice,
                                       pointed: scene == .boardDiskApplications ? "/Applications/Cursor.app" : nil)
                } }
                .ignoresSafeArea(.container, edges: .top).environment(\.colorScheme, .dark),
            size: size, to: url)
        print("Rendered \(scene.rawValue) on fixture readings to \(url.path)")
    }
}

enum BoardDiskFixture {
    /// Three measurements a day and a week apart, the newest one the fixture report's own used space: 18.6 GB more in the week.
    static func history(to measuredAt: Date) -> DiskGrowthHistory {
        typealias Entry = DiskGrowthEntry
        let gigabyte = 1_000_000_000.0
        func entry(daysAgo: Double, usedGB: Double, build: Double, packages: Double, downloads: Double, chrome: Double, macOS: Double, trash: Double) -> Entry {
            func place(_ name: String, _ gb: Double, _ kind: Entry.Place.Kind = .folder, inside: [(String, Double)] = []) -> Entry.Place {
                Entry.Place(name: name, path: kind == .volume ? nil : name.replacingOccurrences(of: "~", with: NSHomeDirectory()), kind: kind,
                            bytes: UInt64(gb * gigabyte), inside: inside.map { Entry.Folder(name: $0.0, bytes: UInt64($0.1 * gigabyte)) })
            }
            return Entry(at: measuredAt.addingTimeInterval(-daysAgo * 86_400), seconds: 60, withAccess: false, used: UInt64(usedGB * gigabyte),
                         notMeasured: UInt64(101 * gigabyte), places: [
                             place("~/Library/Developer", build + 6, inside: [("Xcode", build), ("Xcode/DerivedData", build)]),
                             place("~/.npm", packages), place("~/Downloads", downloads), place("~/Developer", 18.3 - daysAgo * 0.37, inside: [("tinysift", 18.3 - daysAgo * 0.37)]),
                             place("~/Library/Caches", chrome, inside: [("Example Browser", chrome)]), place("System volume", macOS, .volume), place("~/.Trash", trash)])
        }
        return DiskGrowthHistory([
            entry(daysAgo: 7, usedGB: 406.3, build: 15.4, packages: 2.7, downloads: 9.7, chrome: 2.5, macOS: 61.9, trash: 4.0),
            entry(daysAgo: 1, usedGB: 421.6, build: 22.9, packages: 5.6, downloads: 12.8, chrome: 4.1, macOS: 62.8, trash: 4.0),
            entry(daysAgo: 0, usedGB: 424.9, build: 24.6, packages: 6.1, downloads: 12.8, chrome: 4.2, macOS: 62.8, trash: 1.2),
        ])
    }

    /// Two samples a day apart: `usedInDayGB` more used since, so `Last 24 hours` and `Full in about N days` show.
    static func record(freeGB: Double, usedInDayGB: Double) -> DiskRecord {
        var record = DiskRecord()
        let total: UInt64 = 494_400_000_000
        record.append(DiskSample(at: BoardFixture.now.addingTimeInterval(-DiskRecord.changeWindow),
                                 free: UInt64((freeGB + usedInDayGB) * 1e9), total: total))
        record.append(DiskSample(at: BoardFixture.now, free: UInt64(freeGB * 1e9), total: total))
        return record
    }
}
#endif

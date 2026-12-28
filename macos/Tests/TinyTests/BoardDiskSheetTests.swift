import AppKit
import Foundation
import TinyEngine

/// The board's Startup disk sheet (spec 2026-12-13-widget-board, D31, AC11): opening it measures nothing; the summary takes every number
/// from one measurement; the groups come largest first with `Not measured` last; a level replaces the list in place; the last day's
/// change and the days to full come from the kept samples.
@MainActor enum BoardDiskSheetTests {
    static func run() async throws {
        try await openingTheSheetMeasuresNothing()
        try theTileAndTheChipOpenTheSheet()
        try theSummaryIsOneMeasurement()
        try beforeAMeasurementTheSheetIntroduces()
        try groupsComeLargestFirstWithTheGapLast()
        try aLevelReplacesTheList()
        try groupItemsSortAndFilter()
        try folderLevelWalksAndFilters()
        try itemsLeadWithWhatTheyAre()
        try theChangeAndTheDaysToFull()
        try measuringShowsTheWalkAndKeepsNoLevel()
        try measuringAgainKeepsTheMeasurement()
        try aMeasurementFromBeforeTheCleanSaysSo()
        try aGroupLeadsToItsTools()
        try anAppRowOffersItsUninstall()
        try await aToolOpensInPlaceAndBackReturns()
        print("PASS: 16 board disk sheet checks (opening measures nothing, the tile and chip open it, one measurement, the intro, groups by size with the gap last, levels in place, group sort and filter, folder level walk and actions, item tiles, the change and days to full, measuring, measuring again over the last one, a measurement from before the clean, a group's tools, an app row's uninstall, a tool in place with Back)")
    }

    private static let now = Date(timeIntervalSince1970: 1_797_000_000)
    private static let apps = LookDiskApps { _ in nil }

    private static func inputs(report: FfiDiskBreakdown? = DiskBreakdownTests.report(), capacity: FfiDiskCapacity? = nil,
                               record: DiskRecord = DiskRecord(), found: String? = nil) -> BoardDiskSheet.Inputs {
        BoardDiskSheet.Inputs(diskName: "Macintosh HD", report: report, measuredAt: report == nil ? nil : now.addingTimeInterval(-2 * 86_400),
                              capacity: capacity, record: record, smartCleanFound: found, now: now)
    }

    /// AC11: the tile's click opens the sheet over the board; nothing reaches the engine and the breakdown stays idle.
    private static func openingTheSheetMeasuresNothing() async throws {
        let engine = FakeDiskEngine()
        let suite = "tinysift-board-disk-\(UUID().uuidString)"
        let markers = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer {
            try? FileManager.default.removeItem(at: markers)
            UserDefaults.standard.removePersistentDomain(forName: suite)
        }
        let app = AppState(storageEngine: engine, markerDirectory: markers, cleanDefaults: UserDefaults(suiteName: suite)!)
        app.openDiskSheet()
        let sheet = BoardDiskSheet(inputs: app.boardDiskInputs(now: now), apps: apps)
        try check(app.boardSheet == .disk, "the sheet is open")
        try check(app.breakdown.phase == .idle && !app.breakdown.isMeasuring && app.breakdown.result == nil, "the breakdown stays idle")
        try check(sheet.measure == .measure && sheet.status == "Not measured yet", "the sheet offers Measure Disk: \(sheet.status)")
        await Task.yield()
        let calls = await engine.measured
        try check(calls == 0, "nothing reached the engine: \(calls)")
        app.screen = .cpu
        try check(app.boardSheet == nil, "leaving the board closes its sheet, so it never comes back alone")
    }

    /// D31: the Disk tile and the disk chip (`BoardView`'s `openChip`) both open the sheet, not the Storage page.
    private static func theTileAndTheChipOpenTheSheet() throws {
        let disk = BoardSystem(usage: nil, capacity: FfiDiskCapacity(name: "Macintosh HD", mountPoint: "/", totalBytes: 494_400_000_000,
                                                                     availableBytes: 69_500_000_000), sampling: false, awaitsDisk: false)
        try check(disk.disk.target == .diskSheet, "the Disk tile opens the sheet: \(String(describing: disk.disk.target))")
    }

    /// AGENTS.md: every number of the summary from one measurement. With a result, free and whole are the result's own, never the live
    /// reading beside its groups; the bar's parts add up to the disk.
    private static func theSummaryIsOneMeasurement() throws {
        let report = DiskBreakdownTests.report()
        let live = FfiDiskCapacity(name: "Macintosh HD", mountPoint: "/", totalBytes: 494_400_000_000, availableBytes: 12_000_000_000)
        let sheet = BoardDiskSheet(inputs: inputs(report: report, capacity: live, found: "39.92 GB"), apps: apps)
        try check(sheet.free == "\(BoardSystem.size(report.availableBytes)) free" && sheet.total == "of \(BoardSystem.size(report.containerBytes))",
                  "free and whole come from the measurement: \(sheet.free ?? "nil") \(sheet.total ?? "nil")")
        let sum = sheet.parts.reduce(UInt64(0)) { $0 + $1.bytes }
        try check(sum == report.containerBytes, "the bar adds up to the disk: \(sum) of \(report.containerBytes)")
        try check(sheet.parts.last?.fill == .free && sheet.parts.dropLast().last?.fill == .hatched, "Not measured hatched, then free")
        try check(sheet.status == "Measured 2 days ago" && sheet.measure == .again, "how old it is: \(sheet.status)")
        try check(sheet.smartClean == "Smart Clean found 39.92 GB", "Smart Clean's figure as its tile writes it")
        try check(BoardDiskSheet(inputs: inputs(found: nil), apps: apps).smartClean == nil, "no figure, no line")
    }

    /// A17, D31: never measured shows the intro and Measure Disk over the live reading; the bar is used and free.
    private static func beforeAMeasurementTheSheetIntroduces() throws {
        let live = FfiDiskCapacity(name: "Macintosh HD", mountPoint: "/", totalBytes: 494_400_000_000, availableBytes: 69_500_000_000)
        let sheet = BoardDiskSheet(inputs: inputs(report: nil, capacity: live), apps: apps)
        try check(sheet.body == .intro(title: BoardDiskSheet.introTitle, text: LookStorageIntro.text(diskName: "Macintosh HD")), "the intro")
        try check(sheet.free == "\(BoardSystem.size(69_500_000_000)) free" && sheet.total == "of \(BoardSystem.size(494_400_000_000))", "the live reading the tile shows")
        try check(sheet.parts.map(\.name) == ["Used", BoardDiskSheet.freeName], "used then free: \(sheet.parts.map(\.name))")
        let unread = BoardDiskSheet(inputs: inputs(report: nil, capacity: nil), apps: apps)
        try check(unread.free == nil && unread.parts.isEmpty, "no reading, no figure and no bar")
        var failed = inputs(report: nil)
        failed.failure = DiskBreakdownState.failurePrefix + "The disk could not be read."
        try check(BoardDiskSheet(inputs: failed, apps: apps).body == .failed("The disk could not be read."), "a failure says why, once")
    }

    /// D31, WF10: the groups by size, each in its shade by rank, `Not measured` last; each group opens its level.
    private static func groupsComeLargestFirstWithTheGapLast() throws {
        let sheet = BoardDiskSheet(inputs: inputs(), apps: apps)
        guard case .rows(let rows) = sheet.body else { throw CheckFailure(message: "rows expected") }
        let groups = rows.filter { if case .group = $0.opens { true } else { false } }
        let sizes = DiskBreakdownTests.report().groups.filter { $0.bytes > 0 }.sorted { $0.bytes > $1.bytes }.map { LookDiskGroups.name($0.group) }
        try check(groups.map(\.name) == sizes, "largest first: \(groups.map(\.name))")
        try check(groups.enumerated().allSatisfy { $1.fill == .shade($0) }, "each in its rank's shade")
        try check(rows.last?.name == BoardDiskSheet.notMeasured && rows.last?.opens == .notMeasured && rows.last?.quietSize == true
                  && rows.last?.fill == .hatched, "Not measured last, hatched, quiet")
        try check(rows.allSatisfy { $0.detail != nil }, "every row says what it holds")
        let whole = BoardDiskSheet(inputs: inputs(report: DiskBreakdownTests.report(privacy: false, notMeasuredGB: 0)), apps: apps)
        guard case .rows(let measured) = whole.body else { throw CheckFailure(message: "rows expected") }
        try check(!measured.contains { $0.name == BoardDiskSheet.notMeasured }, "a disk measured whole has no Not measured row")
        try check(sheet.crumbs.isEmpty, "the crumb hides at the disk's level")
    }

    /// D31, D102: a level replaces the list in place, with the crumb; folder items open their own folder level; `Not measured` names its
    /// causes and the one action.
    private static func aLevelReplacesTheList() throws {
        let developer = BoardDiskSheet(inputs: inputs(), level: .group(.developer), apps: apps)
        guard case .rows(let items) = developer.body else { throw CheckFailure(message: "rows expected") }
        try check(items.map(\.name) == ["~/.cargo", "~/Library/Developer"], "Developer's items, largest first: \(items.map(\.name))")
        try check(items.allSatisfy { $0.reveal != nil && $0.isFolder && $0.opens == $0.reveal.map(BoardDiskSheet.Level.folder) && $0.mayCut },
                  "folder items open their own level, reveal in Finder and may cut")
        try check(developer.offersSort, "group items offer Sort")
        try check(developer.crumbs.map(\.name) == ["Macintosh HD", "Developer"] && developer.crumbs.first?.level == .disk, "the crumb")
        let gap = BoardDiskSheet(inputs: inputs(), level: .notMeasured, apps: apps)
        guard case .rows(let causes) = gap.body else { throw CheckFailure(message: "rows expected") }
        try check(causes.map(\.name) == ["Closed by macOS privacy", "Other accounts", "Only macOS can read"], "the causes: \(causes.map(\.name))")
        try check(causes.first?.warning == true && gap.action == .grantAccess && gap.footnote == LookDiskGap.snapshotsLine,
                  "privacy is the warning and Allow Full Disk Access the action")
        var observed = inputs()
        observed.accessObserved = true
        try check(BoardDiskSheet(inputs: observed, level: .notMeasured, apps: apps).action == .measureAgain, "with access, Measure Again")
        let none = BoardDiskSheet(inputs: inputs(report: nil), level: .group(.developer), apps: apps)
        try check(none.level == .disk && none.crumbs.isEmpty, "no result, no level below the disk")
    }

    /// B5 (D31): a group's items sort Largest or Name while keeping `N smaller items` last, and Search Folders filters by name or path.
    private static func groupItemsSortAndFilter() throws {
        let report = FfiDiskBreakdown(
            containerBytes: 500_000_000_000, availableBytes: 200_000_000_000, usedBytes: 300_000_000_000,
            measuredBytes: 300_000_000_000, notMeasuredBytes: 0, inexact: false, entriesWalked: 1_000,
            groups: [FfiDiskGroupReport(group: .documents, bytes: 30_000_000_000, items: [
                FfiDiskItem(name: "Zebra", path: "/Users/alice/Zebra", bytes: 20_000_000_000, kind: .folder),
                FfiDiskItem(name: "Alpha.dmg", path: "/Users/alice/Alpha.dmg", bytes: 8_000_000_000, kind: .file),
            ], smallerCount: 12, smallerBytes: 2_000_000_000)],
            refused: []
        )
        var byName = inputs(report: report)
        byName.home = "/Users/alice"
        byName.sort = .name
        let sorted = BoardDiskSheet(inputs: byName, level: .group(.documents), apps: apps)
        guard case .rows(let rows) = sorted.body else { throw CheckFailure(message: "rows expected") }
        try check(rows.map(\.name) == ["Alpha.dmg", "Zebra", "12 smaller items"], "Name sort keeps smaller items last: \(rows.map(\.name))")
        try check(rows[0].opens == nil && !rows[0].isFolder && rows[0].folderActions == nil, "a file does not open a folder level")
        try check(rows[1].opens == .folder("/Users/alice/Zebra") && rows[1].isFolder && rows[1].folderActions?.canCleanInside == true,
                  "a folder opens a folder level and offers folder actions")

        byName.query = "alpha"
        let filtered = BoardDiskSheet(inputs: byName, level: .group(.documents), apps: apps)
        guard case .rows(let matched) = filtered.body else { throw CheckFailure(message: "matched rows expected") }
        try check(matched.map(\.name) == ["Alpha.dmg"], "filter matches case-insensitively and omits smaller items: \(matched.map(\.name))")

        byName.query = "missing"
        let none = BoardDiskSheet(inputs: byName, level: .group(.documents), apps: apps)
        try check(none.body == .noMatch("missing"), "unmatched query says noMatch: \(none.body)")
    }

    /// B3 (D102): the folder level shows its own single-measurement summary, grows the crumb, sorts and filters entries, respects
    /// folder-action eligibility, and works even before Measure Disk has run.
    private static func folderLevelWalksAndFilters() throws {
        let home = "/Users/alice"
        let rootPath = "\(home)/Projects"
        let report = FfiStorageReport(
            root: FfiSpaceNode(
                name: "Projects", path: rootPath, bytes: 18_000_000_000, allocatedBytes: 18_000_000_000, ageSeconds: 0,
                isDirectory: true, children: [
                    FfiSpaceNode(name: "zeta", path: "\(rootPath)/zeta", bytes: 10_000_000_000, allocatedBytes: 10_000_000_000,
                                 ageSeconds: 0, isDirectory: true, children: [], omittedCount: 0, omittedBytes: 0,
                                 unreadable: false, depthLimited: false),
                    FfiSpaceNode(name: "alpha.zip", path: "\(rootPath)/alpha.zip", bytes: 5_000_000_000, allocatedBytes: 5_000_000_000,
                                 ageSeconds: 0, isDirectory: false, children: [], omittedCount: 0, omittedBytes: 0,
                                 unreadable: false, depthLimited: false),
                    FfiSpaceNode(name: "Private", path: "\(rootPath)/Private", bytes: 0, allocatedBytes: 0,
                                 ageSeconds: 0, isDirectory: true, children: [], omittedCount: 0, omittedBytes: 0,
                                 unreadable: true, depthLimited: false),
                    FfiSpaceNode(name: "Tool.app", path: "\(rootPath)/Tool.app", bytes: 2_000_000_000, allocatedBytes: 2_000_000_000,
                                 ageSeconds: 0, isDirectory: true, children: [], omittedCount: 0, omittedBytes: 0,
                                 unreadable: false, depthLimited: false),
                ], omittedCount: 5, omittedBytes: 1_000_000_000, unreadable: true, depthLimited: false),
            filesScanned: 1_200, skippedPaths: ["\(rootPath)/Private"], skippedCount: 1, depthLimitedCount: 0,
            otherVolumeCount: 0, incomplete: true
        )
        var folderInputs = inputs(report: nil)
        folderInputs.home = home
        folderInputs.folder = BoardDiskSheet.Inputs.Folder(
            phase: .loaded(report: report, path: rootPath),
            crumbs: [("Projects", rootPath)],
            scannedAt: now.addingTimeInterval(-120),
            parentGroup: .developer
        )
        let sheet = BoardDiskSheet(inputs: folderInputs, level: .folder(rootPath), apps: apps, isPackage: { $0.hasSuffix(".app") })
        try check(sheet.level == .folder(rootPath) && !sheet.showsDiskSummary, "folder level stays open even with no disk report and hides disk summary")
        try check(sheet.folderSummary?.size == "at least \(BoardSystem.size(18_000_000_000))" && sheet.folderSummary?.label == "in Projects",
                  "folder summary uses only the folder's own measurement: \(String(describing: sheet.folderSummary))")
        try check(sheet.crumbs.map(\.name) == ["Macintosh HD", "Developer", "Projects"]
                  && sheet.crumbs.map(\.level) == [.disk, .group(.developer), .folder(rootPath)],
                  "crumb chains disk, parent group and folder: \(sheet.crumbs.map(\.name))")
        try check(sheet.measure == .scanAgain && sheet.footnote == BoardDiskSheet.incompleteFolderNote, "Scan Again and lower-bound note")
        guard case .rows(let rows) = sheet.body else { throw CheckFailure(message: "folder rows expected") }
        try check(rows.map(\.name) == ["zeta", "alpha.zip", "Tool.app", "Private", "5 smaller items"],
                  "largest first with omitted last: \(rows.map(\.name))")
        try check(rows[1].picture == .file("\(rootPath)/alpha.zip") && rows[0].picture == .mark(.folder) && rows[2].picture == .app("\(rootPath)/Tool.app"),
                  "a file leads with itself, a folder with its tile, an app with its icon (D321): \(rows.map(\.picture))")
        try check(rows[0].opens == .folder("\(rootPath)/zeta") && rows[0].folderActions?.canCleanInside == true
                  && rows[0].folderActions?.canFindLargeFiles == true, "project folder opens and allows both actions")
        try check(rows[2].folderActions?.canCleanInside == false && rows[2].folderActions?.canFindLargeFiles == true,
                  "app package disables Clean Inside and keeps Find Large Files Here")
        try check(rows[3].opens == nil && rows[3].warning && rows[3].size == "Could not be read"
                  && rows[3].folderActions?.canCleanInside == false && rows[3].folderActions?.canFindLargeFiles == false,
                  "opaque folder cannot open and disables both actions")

        folderInputs.folder.phase = .scanning(path: rootPath)
        folderInputs.folder.progress = FfiProgress(operation: "space-lens", completed: 4, total: 10, message: rootPath,
                                                   foundBytes: nil, category: nil, currentCategory: nil)
        let scanning = BoardDiskSheet(inputs: folderInputs, level: .folder(rootPath), apps: apps)
        try check(scanning.measure == .stop && scanning.folderSummary == nil, "scanning offers Stop and hides stale folder summary")
        try check(scanning.body == .measuring("Scanning Projects · 4 of 10 items", share: 0.4), "folder scan progress: \(scanning.body)")
    }

    /// D293: an item's tile says what it is, an installed app shows its own icon, and a missing app never looks like a tick box.
    private static func itemsLeadWithWhatTheyAre() throws {
        let home = "/Users/alice"
        func marks(_ items: [FfiDiskItem], apps: LookDiskApps) throws -> [BoardDiskSheet.Row] {
            let bytes = items.reduce(UInt64(0)) { $0 + $1.bytes }
            var read = inputs(report: FfiDiskBreakdown(
                containerBytes: 500_000_000_000, availableBytes: 200_000_000_000, usedBytes: 300_000_000_000, measuredBytes: 300_000_000_000,
                notMeasuredBytes: 0, inexact: false, entriesWalked: 1_000,
                groups: [FfiDiskGroupReport(group: .systemData, bytes: bytes, items: items, smallerCount: 0, smallerBytes: 0)], refused: []))
            read.home = home
            let sheet = BoardDiskSheet(inputs: read, level: .group(.systemData), apps: apps)
            guard case .rows(let rows) = sheet.body else { throw CheckFailure(message: "rows expected") }
            try check(sheet.leadsWithMarks, "a group's items lead with tiles")
            return rows
        }
        func item(_ name: String, _ path: String?, _ kind: FfiDiskItemKind) -> FfiDiskItem {
            FfiDiskItem(name: name, path: path, bytes: 1_000_000_000, kind: kind)
        }
        let places: [(FfiDiskItem, BoardDiskSheet.Mark)] = [
            (item("~/Library/Application Support", "\(home)/Library/Application Support", .folder), .appData),
            (item("~/Library/Caches", "\(home)/Library/Caches", .folder), .cache),
            (item("/private/var", "/private/var", .folder), .logs), (item("/private/tmp", "/private/tmp", .folder), .logs),
            (item("/Library", "/Library", .folder), .library),
            (item("/System", "/System/Volumes/Data/System", .folder), .system), (item("/opt", "/opt", .folder), .tools),
            (item("Swap (VM volume)", nil, .volume), .swap), (item("Preboot", nil, .volume), .volume),
            (item("Caches", "\(home)/Developer/app/Library/Caches", .folder), .folder),
        ]
        let rows = try marks(places.map(\.0), apps: apps)
        for (place, mark) in places {
            try check(rows.first { $0.name == place.name }?.picture == .mark(mark), "\(place.path ?? place.name) is \(mark)")
        }
        let containers = "\(home)/Library/Containers"
        let utm = item("com.utmapp.UTM", "\(containers)/com.utmapp.UTM", .container)
        let gone = try marks([utm, item("com.apple.mediaanalysisd", "\(containers)/com.apple.mediaanalysisd", .container)], apps: apps)
        let missing = gone.first { $0.name == "com.utmapp.UTM" }
        try check(missing?.picture == .mark(.missingApp) && missing?.detail?.hasPrefix("No matching app · ") == true,
                  "app data with no installed app says so: \(String(describing: missing?.detail))")
        let service = gone.first { $0.name == "com.apple.mediaanalysisd" }
        try check(service?.picture == .mark(.system) && service?.detail?.contains("No matching app") == false, "macOS's own service is not a missing app")
        let uuid = "1C989124-A596-4874-98AE-E96369D06A7B"
        let unclear = try marks([item("UBF8T346G9.Office", "\(home)/Library/Group Containers/UBF8T346G9.Office", .container),
                                 item(uuid, "\(containers)/\(uuid)", .container)], apps: apps)
        try check(unclear.count == 2 && unclear.allSatisfy { $0.picture == .mark(.missingApp) && $0.detail?.hasPrefix("No matching app · ") == true },
                  "a shared group and a UUID say no app matched: \(unclear.map(\.detail))")
        let installed = try marks([utm], apps: LookDiskApps { $0 == "com.utmapp.UTM" ? "/Applications/UTM.app" : nil })
        try check(installed.first?.picture == .app("/Applications/UTM.app"), "an installed app shows its own icon")
        try check(!BoardDiskSheet(inputs: inputs(), apps: apps).leadsWithMarks, "the disk's groups keep their swatches")
        // D321: a file is itself once its folder was read, or with Full Disk Access; else a tile, so no icon asks for a folder.
        var report = inputs(report: FfiDiskBreakdown(
            containerBytes: 500_000_000_000, availableBytes: 200_000_000_000, usedBytes: 300_000_000_000, measuredBytes: 300_000_000_000,
            notMeasuredBytes: 0, inexact: false, entriesWalked: 1_000,
            groups: [FfiDiskGroupReport(group: .documents, bytes: 1_000_000_000, items: [item("trip.mov", "\(home)/Movies/trip.mov", .file)],
                                        smallerCount: 0, smallerBytes: 0)], refused: []))
        for (access, picture) in [(false, BoardDiskSheet.Row.Picture.mark(.file)), (true, .file("\(home)/Movies/trip.mov"))] {
            report.accessObserved = access
            guard case .rows(let files) = BoardDiskSheet(inputs: report, level: .group(.documents), apps: apps).body else { throw CheckFailure(message: "rows expected") }
            try check(files.first?.picture == picture, "Full Disk Access \(access): \(String(describing: files.first?.picture))")
        }
        for mark in BoardDiskSheet.Mark.allCases {
            try check(NSImage(systemSymbolName: mark.symbol, accessibilityDescription: nil) != nil, "\(mark.symbol) exists on this macOS")
        }
    }

    /// DA3, OV5: the last day's change and the days to full come from the kept samples, a shorter record says its real span.
    private static func theChangeAndTheDaysToFull() throws {
        var record = DiskRecord()
        record.append(DiskSample(at: now.addingTimeInterval(-86_400), free: 72_700_000_000, total: 494_400_000_000))
        record.append(DiskSample(at: now, free: 69_500_000_000, total: 494_400_000_000))
        let old = BoardDiskSheet(inputs: inputs(record: record), apps: apps)
        try check(old.change == nil && old.fullIn == nil, "a measurement 2 days old is never set against today's pace")
        var fresh = inputs(record: record)
        fresh.measuredAt = now.addingTimeInterval(-600)
        try check(BoardDiskSheet(inputs: fresh, apps: apps).change != nil, "a fresh measurement keeps the change")
        try check(BoardDiskSheet(inputs: inputs(report: nil, record: record), apps: apps).fullIn != nil, "the live reading keeps both")
        var day = DiskRecord()
        day.append(DiskSample(at: now.addingTimeInterval(-86_400), free: 72_700_000_000, total: 494_400_000_000))
        day.append(DiskSample(at: now, free: 69_500_000_000, total: 494_400_000_000))
        try check(BoardDiskSheet.change(day) == "Last 24 hours: \(BoardSystem.size(3_200_000_000)) more used", "a day: \(BoardDiskSheet.change(day) ?? "nil")")
        try check(BoardDiskSheet.fullIn(day) == "Full in about 22 days", "days to full: \(BoardDiskSheet.fullIn(day) ?? "nil")")
        var short = DiskRecord()
        short.append(DiskSample(at: now.addingTimeInterval(-7 * 3_600), free: 60_000_000_000, total: 494_400_000_000))
        short.append(DiskSample(at: now, free: 61_100_000_000, total: 494_400_000_000))
        try check(BoardDiskSheet.change(short) == "Last 7 hours: \(BoardSystem.size(1_100_000_000)) freed" && BoardDiskSheet.fullIn(short) == nil,
                  "a shorter record keeps its span, freeing says no days to full: \(BoardDiskSheet.change(short) ?? "nil")")
        var hour = DiskRecord()
        hour.append(DiskSample(at: now.addingTimeInterval(-3_600), free: 61_100_000_000, total: 494_400_000_000))
        hour.append(DiskSample(at: now, free: 61_100_000_000, total: 494_400_000_000))
        try check(BoardDiskSheet.change(hour) == "Last hour: no change", "one hour reads in words: \(BoardDiskSheet.change(hour) ?? "nil")")
        try check(BoardDiskSheet.change(DiskRecord()) == nil, "no samples, no line")
    }

    /// D300: each group names the tools that clean what it holds, macOS says there is nothing to clean, the other groups and levels have no
    /// line.
    private static func aGroupLeadsToItsTools() throws {
        func line(_ level: BoardDiskSheet.Level) -> BoardDiskSheet.ToolLine? { BoardDiskSheet(inputs: inputs(), level: level, apps: apps).toolLine }
        try check(line(.group(.documents))?.tools == [.largeFiles, .duplicates, .projects], "Documents: \(String(describing: line(.group(.documents))))")
        try check(line(.group(.developer))?.tools == [.smartClean], "Developer leads to Smart Clean")
        try check(line(.group(.macOs)) == BoardDiskSheet.ToolLine(title: "macOS needs this space. There is nothing to clean here."), "macOS has no tool")
        for level: BoardDiskSheet.Level in [.disk, .notMeasured, .group(.iCloudDrive), .group(.otherUsers), .group(.systemData)] {
            try check(line(level) == nil, "no line at \(level)")
        }
        try check(line(.group(.applications)) == BoardDiskSheet.ToolLine(title: "Remove apps you don’t use", tools: [.applications]),
                  "no invented count before the names are in")
        var one = inputs()
        one.installed = BoardDiskSheet.Installed([app("/Applications/Cursor.app")])
        try check(BoardDiskSheet(inputs: one, level: .group(.applications), apps: apps).toolLine?.detail == "1 app on this Mac", "the count, once known")
    }

    private static func app(_ path: String, blocked: String? = nil) -> FfiInstalledApp {
        FfiInstalledApp(appId: path, name: path, bundleId: nil, path: path, sizeBytes: 0, lastUsedDays: nil, blockedReason: blocked)
    }

    /// D300: only an app bundle in Applications has `Uninstall…`; a listed app TinySift will not uninstall says why, one that is not listed
    /// has none.
    private static func anAppRowOffersItsUninstall() throws {
        let bundles = ["Cursor", "Safari", "Ghost"].enumerated().map { index, name in
            FfiDiskItem(name: name, path: "/Applications/\(name).app", bytes: UInt64(9 - index) * 1_000_000_000, kind: .app)
        }
        let folder = FfiDiskItem(name: "/Applications/Utilities", path: "/Applications/Utilities", bytes: 1_000_000_000, kind: .folder)
        let container = FfiDiskItem(name: "com.example.Cursor", path: "/Users/alice/Library/Containers/com.example.Cursor", bytes: 1_000_000_000,
                                    kind: .container)
        let report = FfiDiskBreakdown(
            containerBytes: 500_000_000_000, availableBytes: 200_000_000_000, usedBytes: 300_000_000_000,
            measuredBytes: 300_000_000_000, notMeasuredBytes: 0, inexact: false, entriesWalked: 1_000,
            groups: [FfiDiskGroupReport(group: .applications, bytes: 28_000_000_000, items: bundles + [folder], smallerCount: 3, smallerBytes: 1_000_000_000),
                     FfiDiskGroupReport(group: .systemData, bytes: 1_000_000_000, items: [container], smallerCount: 0, smallerBytes: 0)],
            refused: [])
        var read = inputs(report: report)
        func rows(_ group: FfiDiskGroup) throws -> [BoardDiskSheet.Row] {
            let resolves = LookDiskApps { _ in "/Applications/Cursor.app" }
            guard case .rows(let rows) = BoardDiskSheet(inputs: read, level: .group(group), apps: resolves).body else { throw CheckFailure(message: "rows expected") }
            return rows
        }
        let unread = try rows(.applications)
        try check(unread.map { $0.uninstall?.ask.name } == ["Cursor", "Safari", "Ghost", nil, nil],
                  "before the names are in, every bundle and no folder or smaller apps")
        let containers = try rows(.systemData)
        try check(containers.allSatisfy { $0.uninstall == nil }, "an app's container is not the app")
        read.installed = BoardDiskSheet.Installed([app("/Applications/Cursor.app"),
                                                   app("/Applications/Safari.app", blocked: "system app (com.apple.Safari) — refuse")])
        let listed = try rows(.applications)
        try check(listed[0].uninstall == BoardDiskSheet.Uninstall(ask: BoardUninstallAsk(path: "/Applications/Cursor.app", name: "Cursor"), held: nil),
                  "a listed app: \(String(describing: listed[0].uninstall))")
        read.measuring = true
        let kept = try rows(.applications)
        try check(kept.count == listed.count && kept.allSatisfy { $0.uninstall == nil }, "a list kept while the disk is measured again is only to look at (D291)")
        read.measuring = false
        try check(listed[1].uninstall?.held == "Part of macOS, can’t be removed.", "a system app says why")
        try check(listed[2].uninstall == nil, "an app the Applications sheet does not list")
    }

    /// D300, D154: a tool takes the disk sheet's place, which waits for Back; an uninstall ask goes when the Applications sheet does.
    private static func aToolOpensInPlaceAndBackReturns() async throws {
        let suite = "tinysift-board-disk-\(UUID().uuidString)"
        let markers = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer {
            try? FileManager.default.removeItem(at: markers)
            UserDefaults.standard.removePersistentDomain(forName: suite)
        }
        let engine = FakeUninstallEngine(marker: InFlightMarker(directory: markers))
        let state = AppState(storageEngine: FakeDiskEngine(), uninstallEngine: engine, markerDirectory: markers, cleanDefaults: UserDefaults(suiteName: suite)!)
        let kinds: [BoardDiskSheet.Tool: BoardSheet.Kind] = [.applications: .applications, .largeFiles: .largeFiles, .duplicates: .duplicates,
                                                             .projects: .projects, .smartClean: .review]
        for tool in BoardDiskSheet.Tool.allCases {
            state.openDiskSheet()
            state.boardAfterDisk = BoardAfterDisk(run: UUID(), sheet: .result)
            state.boardOpenTool(tool)
            try check(state.boardSheet?.kind == kinds[tool] && state.boardTrail == [.disk] && state.boardUninstallAsk == nil, "\(tool) in the disk sheet's place")
            try check(state.boardAfterDisk == nil, "a result that waited behind the disk sheet does not open later over something else")
            state.boardBack()
            try check(state.boardSheet == .disk && state.boardTrail.isEmpty, "Back from \(tool)")
        }
        let ask = BoardUninstallAsk(path: "/Applications/Cursor.app", name: "Cursor")
        state.boardUninstall(ask)
        try check(state.boardSheet == .applications && state.boardTrail == [.disk] && state.boardUninstallAsk == ask, "Uninstall… carries the app")
        state.boardBack()
        try check(state.boardUninstallAsk == nil, "Back before the names are in drops the ask")

        await state.uninstall.list()?.value
        guard let discord = state.uninstall.apps.first else { throw CheckFailure(message: "no app") }
        await state.uninstall.openReview(discord)?.value
        guard state.uninstall.requestMove() != nil, let id = state.uninstall.pendingConfirmation else { throw CheckFailure(message: "no confirmation") }
        await state.uninstall.finishConfirmation(true, previewId: id)?.value
        try check(state.uninstall.phase == .finished, "a fake run ended with no sheet to show it")
        state.openDiskSheet()
        state.boardUninstall(ask)
        try check(state.boardSheet == .applications && state.boardUninstallAsk == nil, "its result is shown first, so no ask is kept")
    }

    /// While measuring the walk's count shows, the button is Stop, and the sheet stays at the disk.
    private static func measuringShowsTheWalkAndKeepsNoLevel() throws {
        var measuring = inputs(report: nil)
        measuring.measuring = true
        measuring.progress = FfiProgress(operation: "disk", completed: 1_300_000, total: 9_500_000, message: "", foundBytes: nil, category: nil, currentCategory: nil)
        let sheet = BoardDiskSheet(inputs: measuring, level: .group(.developer), apps: apps)
        try check(sheet.measure == .stop && sheet.level == .disk, "Stop, at the disk")
        try check(sheet.status == "Not measured yet", "the count is not said twice: \(sheet.status)")
        try check(sheet.body == .measuring("Measuring · \(LookDiskRows.walked(measuring.progress!))", share: 1_300_000.0 / 9_500_000.0),
                  "the list waits for the walk, its words and the share walked (D153): \(sheet.body)")
        measuring.progress = FfiProgress(operation: "disk", completed: 1_284_551, total: nil, message: "", foundBytes: nil, category: nil,
                                         currentCategory: nil)
        let counting = BoardDiskSheet(inputs: measuring, apps: apps)
        try check(counting.body == .measuring("Measuring · \(LookDiskRows.walked(measuring.progress!))", share: nil),
                  "before the volume's count is known there is no share, so no bar: \(counting.body)")
    }

    /// D291: Measure Again keeps the last measurement on the sheet, dated, with the walk's line and bar over it.
    private static func measuringAgainKeepsTheMeasurement() throws {
        var again = inputs()
        let settled = BoardDiskSheet(inputs: again, level: .group(.developer), apps: apps)
        again.measuring = true
        again.progress = FfiProgress(operation: "disk", completed: 1_300_000, total: 9_500_000, message: "", foundBytes: nil, category: nil, currentCategory: nil)
        let sheet = BoardDiskSheet(inputs: again, level: .group(.developer), apps: apps)
        try check(sheet.level == .group(.developer) && sheet.free == settled.free && sheet.status == "Measured 2 days ago",
                  "the level, its rows, the figures and the age stay: \(sheet.status)")
        try check(sheet.measure == .stop && sheet.rescan == BoardRescan(words: "Measuring again · \(LookDiskRows.walked(again.progress!))", share: 1_300_000.0 / 9_500_000.0),
                  "Stop, and the walk over the list: \(String(describing: sheet.rescan))")
        guard case .rows(let before) = settled.body, case .rows(let during) = sheet.body else { throw CheckFailure(message: "both list rows") }
        try check(before.map(\.name) == during.map(\.name) && before.map(\.size) == during.map(\.size) && during.allSatisfy { $0.opens == nil },
                  "the same rows, but no folder opens while core measures")
        var first = inputs(report: nil)
        first.measuring = true
        try check(BoardDiskSheet(inputs: first, apps: apps).rescan == nil, "a first measurement has nothing to keep")
    }

    /// D159: opened after a clean whose report stands, the sheet measures nothing; a measurement from before that clean says so in place of
    /// its age, with Measure Again as its button. One taken after it, or no clean, keeps its age.
    private static func aMeasurementFromBeforeTheCleanSaysSo() throws {
        var before = inputs()
        before.cleanedAt = now.addingTimeInterval(-3_600)
        let sheet = BoardDiskSheet(inputs: before, apps: apps)
        try check(sheet.status == BoardDiskSheet.measuredBeforeClean && sheet.measure == .again,
                  "a measurement two days before the clean: \(sheet.status), \(sheet.measure)")
        var after = inputs()
        after.cleanedAt = now.addingTimeInterval(-3 * 86_400)
        try check(BoardDiskSheet(inputs: after, apps: apps).status == "Measured 2 days ago", "a measurement after the clean keeps its age")
        try check(BoardDiskSheet(inputs: inputs(), apps: apps).status == "Measured 2 days ago", "no clean: its age")
        before.measureHeld = "Wait for Large Files to finish."
        try check(BoardDiskSheet(inputs: before, apps: apps).status == "\(BoardDiskSheet.measuredBeforeClean) · Wait for Large Files to finish.",
                  "a held Measure's reason still follows (D152)")
    }
}

#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The widget board's scenes (spec 2026-12-13-widget-board, build steps 1 and 2), over fixture readings; nothing is sampled. Each is a
/// render, not the running app. `board`: the board at its default window size (D49) with the busy Mac of the other scenes (36% CPU on
/// 12 cores, 14.8 of 24 GB, 69.5 GB free of 494.4 GB) and a Smart Clean scan from 2 days ago. `board-first-scan`: never scanned, so
/// Smart Clean says Scan this Mac and the tools are doors (D32, D251). `board-scanning`: a rescan keeps the last
/// figures dimmed (D35), Smart Clean's caption names the place and the count over its white bar, and its arrow is Stop (D34).
/// `board-last-scan`: opened again two days later: every scan is from before this launch, so gray with its age (D353).
/// `board-cleaning`: Smart Clean's own Clean a quarter through, its processed figure in white over the bar (D78).
/// `board-running`: the Disk measuring, a Clean in Projects, a move in Large Files and an Undo in Duplicates, each on its tile (D290).
/// `board-worst`: CPU warming up, Memory unreadable, the disk nearly full with the chip (D45), failed and
/// missing tools (D36, D38), long names, a weekly limit with its weekday reset, the longest caption in a 24-hour locale (D136), a third limit running low, at the minimum width, where AGENTS wraps below SYSTEM (D42). `blocks-board-tiles`: `BoardTile` in
/// each width class and each state, in strips. `board-cpu` and `board-memory` (step 3, D27): the busy board with CPU's or Memory's popover
/// open under its tile, one row under the pointer with its Quit; drawn in place, since an in-process render draws no popover window.
/// `board-memory-worst`: Memory's popover on a Mac in critical pressure with swap in use, no split of the
/// used figure, and long app names. `board-scan-failed` (D150, D151, D153; render "TinySift — Board — Scan Failed"): Smart Clean's rescan
/// failed with its last figures dimmed and its reason open under it (Review Last Scan, Scan Again), Large Files scanning with its count
/// under its dimmed figure, Browsers failed with no earlier figure, Applications unavailable. `board-reason-worst`: the worst board with
/// Applications' reason open, a long message and Try Again, at the minimum width.
/// Each scene shows the tab its state is on (D310): `board-cpu`, `board-memory` and `board-monitor` Monitor, `board-reason-worst` and
/// `board-apps` Apps, the others Clean. `board-apps-worst` has no Homebrew and login items that could not be read; `board-monitor-worst` a
/// nearly empty battery, a hot Mac, unread CPU and Memory, three limits on two lines and the longest speeds; both dot the other tabs.
/// `board-whats-new`: the busy board after an update, its label beside the app's name (D369), wide enough for all its words;
/// `board-whats-new-panel`: the panel a click on it opens, one row under the pointer.
extension Main {
    static let boardScenes: Set<SnapshotScene> = Set<SnapshotScene>([.board, .boardFirstScan, .boardScanning, .boardCleaning, .boardLastScan, .boardRunning, .boardReady, .boardFreed, .boardTrashEmpty, .boardTrashAccess,
                                                  .boardFlight, .boardWorst, .boardTiles, .boardCPU, .boardMemory, .boardCPUMoment, .boardMemoryGrowth,
                                                  .boardMemoryWorst, .boardScanFailed, .boardReasonWorst, .boardEdit, .boardEditReset,
                                                  .boardApps, .boardAppsWorst, .boardMonitor, .boardMonitorWorst, .boardLarge, .boardMonitorLarge, .boardWhatsNew, .boardWhatsNewPanel])
    .union(monitorPopoverScenes)

    /// A Monitor tile's own popover (`BoardMonitorSnapshot.swift`).
    private static let monitorPopoverScenes: Set<SnapshotScene> = [.boardPorts, .boardPortsWorst, .boardBattery, .boardBatteryWaiting, .boardNetwork, .boardHeat,
                                                                   .boardClaudeWait, .boardBatteryUnplugged]

    /// The tab a scene's state is on.
    private static func boardPage(_ scene: SnapshotScene) -> BoardPage {
        switch scene {
        case .boardCPU, .boardMemory, .boardMemoryWorst, .boardMonitor, .boardMonitorWorst, .boardMonitorLarge, .boardPorts, .boardPortsWorst, .boardBattery, .boardBatteryWaiting,
             .boardNetwork, .boardHeat, .boardClaudeWait, .boardCPUMoment, .boardMemoryGrowth, .boardBatteryUnplugged: .monitor
        case .boardApps, .boardAppsWorst, .boardReasonWorst, .boardEditReset: .apps
        default: .clean
        }
    }

    @MainActor static func renderBoard(_ scene: SnapshotScene, to url: URL) async throws {
        switch scene {
        case .boardTiles:
            try await render(BoardTilesSpecimen().frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.Look.Board.window),
                             size: NSSize(width: 1200, height: 780), to: url)
        case .boardWhatsNewPanel:
            guard let release = WhatsNewRelease.latest else { throw CocoaError(.featureUnsupported) }
            try await render(WhatsNewPanelView(release: release, pointedRow: release.items.first?.id)
                                .frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.Look.Board.window),
                             size: NSSize(width: 440, height: 360), to: url)
        case .boardEdit, .boardEditReset:
            let suite = "tinysift-snapshot-\(scene.rawValue)-\(UUID().uuidString)"
            guard let defaults = UserDefaults(suiteName: suite) else { throw CocoaError(.fileWriteUnknown) }
            defer { defaults.removePersistentDomain(forName: suite) }
            let editor = BoardEditor(defaults: defaults)
            editor.begin()
            if scene == .boardEdit {
                editor.change { $0.hide(keys: [BoardArrangement.key(of: .docker), BoardArrangement.key(of: .browsers)]) }
            } else {
                // After a reset, with every tile of the tab hidden since: Undo Reset in the bar, the empty slot, and the tray.
                editor.change { $0.hide(keys: ["cpu"]) }
                editor.reset()
                editor.change { $0.hide(keys: ["applications", "updates", "login-items", "leftovers"]) }
            }
            let window = BoardLayout.defaultWindow
            // Room for the HIDDEN tray under the rows.
            let height = BoardLayout.Tabs.height(rows: BoardLayout.Tabs.rows + 1)
            try await renderInTitledWindow(BoardView(content: BoardFixture.busy(), editor: editor, openSearch: {}, shows: boardPage(scene))
                                                .ignoresSafeArea(.container, edges: .top).environment(\.colorScheme, .dark),
                                           size: NSSize(width: window.width, height: height), to: url)
        default:
            let worst = scene == .boardWorst || scene == .boardReasonWorst
            // The window leaves room under the strips for the popover macOS draws in its own window.
            let systemPopover = [.boardCPU, .boardMemory, .boardMemoryWorst, .boardCPUMoment, .boardMemoryGrowth].contains(scene)
            let content: BoardContent = switch scene {
            case .boardWorst: BoardFixture.worst()
            case .boardScanFailed: BoardFixture.scanFailed()
            case .boardReasonWorst: BoardFixture.reasonWorst()
            case .boardFirstScan: BoardFixture.firstScan()
            case .boardScanning: BoardFixture.scanning()
            case .boardCleaning: BoardFixture.cleaning()
            case .boardLastScan: BoardFixture.lastScanned()
            case .boardRunning: BoardFixture.running()
            case .boardReady: BoardFixture.ready()
            case .boardFreed: BoardFixture.freed()
            case .boardTrashEmpty: BoardFixture.trashShown(.holds(bytes: 0, items: 0, mark: .exact))
            case .boardTrashAccess: BoardFixture.trashShown(.needsAccess, moved: 2_300_000_000)
            case .boardFlight: BoardFixture.trashShown(.holds(bytes: 2_300_000_000, items: 6, mark: .exact), freed: 13_700_000_000, moved: 2_300_000_000)
            case .boardCPU: BoardFixture.cpuPopover()
            case .boardMemory: BoardFixture.memoryPopover()
            case .boardMemoryWorst: BoardFixture.memoryPopoverWorst()
            case .boardCPUMoment: BoardFixture.cpuMomentPopover()
            case .boardMemoryGrowth: BoardFixture.memoryGrowthPopover()
            case .boardBatteryUnplugged: BoardFixture.batteryUnpluggedPopover()
            case .boardAppsWorst: BoardFixture.appsWorst()
            case .boardMonitorWorst: BoardFixture.monitorWorst()
            case .boardPorts: BoardFixture.portsPopover()
            case .boardPortsWorst: BoardFixture.portsPopoverWorst()
            case .boardBattery: BoardFixture.batteryPopover()
            case .boardBatteryWaiting: BoardFixture.batteryPopoverWaiting()
            case .boardNetwork: BoardFixture.networkPopover()
            case .boardHeat: BoardFixture.heatPopover()
            case .boardClaudeWait: BoardFixture.claudeWaitPopover()
            case .boardWhatsNew: BoardFixture.updated()
            default: BoardFixture.busy()
            }
            // The tiles grown with the window (D378): as it first opens, and as wide as a screen.
            let grown: NSSize? = switch scene {
            case .boardLarge: NSSize(width: BoardGrowth.opening.width, height: BoardGrowth.opening.height)
            case .boardMonitorLarge: NSSize(width: 1512, height: 944)
            default: nil
            }
            let size = grown ?? (worst ? NSSize(width: WindowLayout.minimumWidth, height: BoardLayout.Tabs.height)
                : NSSize(width: scene == .boardWhatsNew ? BoardLayout.whatsNewTitleRoom : BoardLayout.defaultWindow.width,
                         height: BoardLayout.defaultWindow.height + (systemPopover ? BoardFixture.systemPopoverRoom : monitorPopoverScenes.contains(scene) ? BoardFixture.monitorPopoverRoom : 0)))
            let flight = scene == .boardFlight
                ? BoardFlight.make(BoardRemoval(tile: BoardClean.smartCleanID, freed: 13_700_000_000, moved: 2_300_000_000), at: BoardFixture.now) : nil
            try await renderInTitledWindow(BoardView(content: content, openSearch: {}, shows: boardPage(scene))
                                                .environment(\.boardFlight, flight).environment(\.boardFlightStill, 0.75)
                                                .ignoresSafeArea(.container, edges: .top).environment(\.colorScheme, .dark),
                                           size: size, to: url)
            if let flight, BoardFlightLayer.stillPaths != flight.streams.count {
                throw BoardFlightMissing(description: "\(scene.rawValue) drew \(BoardFlightLayer.stillPaths) of \(flight.streams.count) streams")
            }
        }
        print("Rendered \(scene.rawValue) on fixture readings to \(url.path)")
    }
}

/// A flight's scene whose dots had no tile to leave or reach.
private struct BoardFlightMissing: Error, CustomStringConvertible { let description: String }

/// The scenes' readings: plain values, as the sampler would hand them over.
enum BoardFixture {
    /// The busy board on the first launch after an update.
    static func updated() -> BoardContent {
        var content = busy()
        content.whatsNew = .latest
        return content
    }

    static let gibibyte = Double(1 << 30)

    /// `cpu` nil: the sampler is warming up. `memoryGiB` nil: memory could not be read.
    static func usage(cpu: Double?, memoryGiB: Double?, pressure: FfiMemoryPressure, swapGiB: Double) -> FfiSystemUsage {
        FfiSystemUsage(cpuPercent: cpu.map(Float.init), cpuWarmingUp: cpu == nil, memoryUsedBytes: memoryGiB.map { UInt64($0 * gibibyte) },
                       memoryTotalBytes: memoryGiB == nil ? nil : 24 << 30, memoryAppsBytes: nil, memoryWiredBytes: nil,
                       memoryCompressedBytes: nil, cpuCores: [], cpuBrand: "Apple M4 Pro", logicalCores: 12, loadAverage: nil,
                       swapUsedBytes: UInt64(swapGiB * gibibyte), swapTotalBytes: swapGiB > 0 ? UInt64(8 * gibibyte) : 0,
                       memoryPressure: pressure, network: nil, networkWarmingUp: true)
    }

    /// The busy Mac's startup disk: 494.4 GB, as Overview's and Storage's scenes draw it.
    static func disk(freeGB: Double) -> FfiDiskCapacity {
        FfiDiskCapacity(name: "Macintosh HD", mountPoint: "/", totalBytes: 494_384_795_648, availableBytes: UInt64(freeGB * 1_000_000_000))
    }

    /// The Disk tile's bar (D323): the sheet's own fixture measurement, or none yet, and 18.6 GB more used in a week.
    static func diskBar(freeGB: Double, measured: Bool = true, at measuredAt: Date = now.addingTimeInterval(-600)) -> BoardDiskBar {
        let capacity = disk(freeGB: freeGB)
        var record = DiskRecord()
        record.append(DiskSample(at: now.addingTimeInterval(-DiskRecord.retention + 60), free: capacity.availableBytes + 18_600_000_000,
                                 total: capacity.totalBytes))
        return BoardDiskBar(capacity: capacity, report: measured ? DisplayDiskEngine.report(access: true) : nil, measuredAt: measuredAt, record: record, now: now)
    }
}

extension BoardFixture {
    static let now = Date(timeIntervalSince1970: 1_797_000_000)
    static let twoDaysAgo = now.addingTimeInterval(-2 * 24 * 3600)

    /// The busy Mac's Smart Clean result: Xcode, AI models, App caches and Homebrew lead; the other groups fill More.
    static let cleanBytes: [(String, UInt64)] = [
        ("xc", 12_100_000_000), ("models", 8_700_000_000), ("user-caches", 5_300_000_000), ("homebrew", 4_400_000_000),
        ("browser-caches", 2_900_000_000), ("pkg", 2_100_000_000), ("logs", 1_400_000_000), ("downloads-old", 1_100_000_000),
        ("trash", 900_000_000), ("installers", 600_000_000), ("chat", 420_000_000),
    ]

    static var pills: [String: String] {
        Dictionary(CleanCatalog.smartCards.map { ($0.card.id, $0.card.pill) }, uniquingKeysWith: { first, _ in first })
    }

    /// Tool-run groups whose figure is a ceiling, as Homebrew's and the package managers' own estimates are (D55, D250).
    static let ceilings: Set<String> = ["homebrew", "pkg"]

    static func cards(_ list: [(String, UInt64)], ceilings: Set<String> = [], ticked: Set<String> = []) -> [SmartCleanCard] {
        let families = Dictionary(CleanCatalog.smartCards.map { ($0.card.id, $0.family) }, uniquingKeysWith: { first, _ in first })
        return list.compactMap { id, bytes in
            families[id].map { family -> SmartCleanCard in
                let selected = ticked.contains(id) ? bytes : 0
                return SmartCleanCard(id: id, name: CleanCatalog.cardNames[id] ?? id, family: family, categoryIDs: [],
                               available: CleanFigure(bytes: bytes, mark: ceilings.contains(id) ? .upTo : .exact),
                               availableBytes: bytes, selected: CleanFigure(bytes: selected), selectedBytes: selected, mark: selected > 0 ? .on : .off)
            }
        }
    }

    static func lastScan(_ list: [(String, UInt64)], at date: Date, ceilings: Set<String> = []) -> CleanLastScan {
        CleanLastScan(bytes: list.reduce(0) { $0 + $1.1 }, isLowerBound: false, finishedAt: date,
                      cards: list.map { CleanLastScan.Card(id: $0.0, found: $0.1, ticked: 0, foundMark: ceilings.contains($0.0) ? .upTo : nil) })
    }

    static func kept(_ bytes: UInt64, at date: Date = twoDaysAgo) -> CleanLastScan {
        CleanLastScan(bytes: bytes, isLowerBound: false, finishedAt: date)
    }

    static func found(_ bytes: UInt64) -> BoardTools.Found {
        BoardTools.Found(page: .found(FoundTotal(bytes: bytes, mark: .exact)), kept: kept(bytes))
    }

    /// The height the CPU and Memory popover scenes add under the last row.
    static let systemPopoverRoom: CGFloat = 300
    /// The same for the Monitor tiles' own: they hang from the lower rows, and Battery's is the tallest.
    static let monitorPopoverRoom: CGFloat = 480

    /// Battery and Heat, as the busy Mac has them (D312).
    static func monitorTiles(percent: Int = 78, state: BatteryPowerState = .onBattery, minutes: Int = 192, heat: ThermalLevel = .nominal) -> [BoardTileContent] {
        let reading = BatteryReading(percent: percent, state: state, minutes: minutes)
        return [BoardMonitor.battery(.reading(reading)), BoardMonitor.heat(heat)].compactMap { $0 }
    }

    /// ACTIVITY's tiles: the sessions, a download with its last hour, and the open ports.
    static func activity(down: UInt64 = 2_400_000, up: UInt64 = 120_000, ports: Int = 6, unit: NetworkSpeedUnit = .bytes) -> [BoardTileContent] {
        var usage = usage(cpu: 36, memoryGiB: 14.8, pressure: .normal, swapGiB: 0)
        usage.network = FfiNetworkThroughput(receivedBytesPerSecond: down, sentBytesPerSecond: up)
        usage.networkWarmingUp = false
        var open = BoardMonitor.ports(.empty(caveat: ""))
        open.state = .value("\(ports) \(BoardFigure.open)")
        return [BoardMonitor.sessions(sessions), BoardMonitor.network(usage, unit: unit, line: hour, sampling: false), open]
    }

    static let sessions = [
        BoardAgents.Session(id: "a", tool: .claudeCode, label: "tinysift", cpu: 130, working: true),
        BoardAgents.Session(id: "b", tool: .codex, label: "kyant.dev", cpu: 40, working: true),
        BoardAgents.Session(id: "c", tool: .claudeCode, label: "strategy", cpu: 12),
        BoardAgents.Session(id: "d", tool: .openCode, label: "scratch", cpu: 3),
        BoardAgents.Session(id: "e", tool: .codex, label: "tiny-cli", cpu: nil),
    ]

    static func system(free: Double = 69.5, trash: TrashTileState.Phase = .holds(bytes: 2_300_000_000, items: 6, mark: .exact),
                       measured: Date = now.addingTimeInterval(-600)) -> BoardSystem {
        BoardSystem(usage: usage(cpu: 36, memoryGiB: 14.8, pressure: .normal, swapGiB: 0), capacity: disk(freeGB: free), sampling: false,
                    awaitsDisk: false, trash: trashTile(trash), extras: monitorTiles(), diskBar: diskBar(freeGB: free, at: measured))
    }

    static var listed: [AppState.Screen] { NavigationSections.listed }

    /// The board's two limits (D136): Claude's resetting, Codex's projected to run out before its reset.
    static let limits = [BoardAgents.Limit(tool: .claudeCode, window: "5-hour", percentLeft: 50, share: 0.5, resets: "15:30"),
                         BoardAgents.Limit(tool: .codex, window: "5-hour", percentLeft: 28, share: 0.28, resets: "16:10", runsOut: "13:50")]

    /// `board`: a scan from 2 days ago, every tool scanned, Claude's and Codex's limits and five sessions.
    static func busy() -> BoardContent {
        BoardContent(
            system: system(),
            // This session's results: Smart Clean's caption says `Review and clean` (B13, D260).
            clean: BoardClean(phase: .results, cards: cards(cleanBytes, ceilings: ceilings), lastScan: lastScan(cleanBytes, at: twoDaysAgo, ceilings: ceilings),
                              pills: pills, cleanable: true, now: now),
            tools: BoardTools(listed: listed, found: [.largeFiles: found(48_300_000_000), .duplicates: found(3_400_000_000),
                                                     .projects: found(8_400_000_000), .browsers: found(2_600_000_000)],
                              docker: .found(11_200_000_000, runtime: "Docker Desktop"), largeFilesFloor: "100 MB", marks: marks, now: now),
            apps: BoardApps(installed: .count(142), updates: 18, loginItemsOn: .count(9), outdated: .count(18),
                            updateMarks: BoardTileMarks(marks: apps.prefix(BoardTileMarks.shown).map { .app($0) }, total: 18),
                            leftovers: BoardApps.Leftovers(kept: kept(1_210_000_000), listed: .apps, now: now)),
            agents: BoardAgents(limits: limits),
            activity: activity(), cpuLine: hour, windows: limits + [BoardAgents.Limit(tool: .claudeCode, window: "Weekly", percentLeft: 81, share: 0.81, resets: "Mon 09:00")],
            monitor: monitorFacts, appIcons: apps, chip: nil)
    }

    /// What Large Files' last scan found, as the icons beside its figure (D366).
    static let marks: [AppState.Screen: BoardTileMarks] = [.largeFiles: BoardTileMarks(marks: [.file("dmg"), .file("zip"), .file("mov")])]

    /// macOS's own apps, on every Mac that renders the scenes.
    static let apps = ["Books", "Music", "Maps", "Photos", "Mail", "Notes", "Calendar", "Podcasts"].map { "/System/Applications/\($0).app" }

    /// `board-apps-worst`: no Homebrew, a list that could not be read, and a tab that needs a look on each side.
    static func appsWorst() -> BoardContent {
        var content = busy()
        content.apps = BoardApps(installed: .count(1_234), updates: nil, loginItemsOn: .failed, outdated: .unchecked)
        content.attention = [.clean, .monitor]
        return content
    }

    /// `board-monitor-worst`: every Monitor reading at its worst or longest.
    static func monitorWorst() -> BoardContent {
        var content = worst()
        content.system = BoardSystem(usage: usage(cpu: nil, memoryGiB: nil, pressure: .critical, swapGiB: 6.4), capacity: disk(freeGB: 3.2),
                                     sampling: false, awaitsDisk: false, extras: monitorTiles(percent: 4, state: .low, minutes: 1_439, heat: .critical),
                                     diskBar: diskBar(freeGB: 3.2))
        content.monitor = monitorFacts
        content.monitor.thermal = .critical
        content.monitor.ports = manyPorts(128)
        content.activity = activity(down: 1_284_600_000, up: 987_600_000, ports: 128, unit: .bits)
        content.attention = [.clean]
        return content
    }

    /// `board-first-scan`: nothing scanned yet; the lists that load on their own are still reading.
    static func firstScan() -> BoardContent {
        BoardContent(
            system: system(),
            clean: BoardClean(phase: .never, cards: [], lastScan: nil, pills: pills, now: now),
            tools: BoardTools(listed: listed, found: [:], docker: .idle, largeFilesFloor: "100 MB", now: now),
            apps: BoardApps(installed: .reading, updates: nil, loginItemsOn: .reading),
            agents: BoardAgents(limits: []),
            chip: nil)
    }

    /// Smart Clean's scan 21 places in, checking Xcode's (the scanning draft), of the places the never-scanned tile names.
    static let scanLine = SmartCleanScanLine(screen: nil, place: "Xcode", completed: 21, total: SmartCleanPlaces.placeCount)

    /// `board-scanning`: Smart Clean and Large Files rescan over their last figures; Duplicates scans for the first time.
    static func scanning() -> BoardContent {
        BoardContent(
            system: system(),
            clean: BoardClean(phase: .scanning, cards: [], lastScan: lastScan(cleanBytes, at: twoDaysAgo, ceilings: ceilings), pills: pills, scan: scanLine,
                              now: now),
            tools: BoardTools(listed: listed, found: [.largeFiles: BoardTools.Found(page: .scanning, kept: kept(48_300_000_000)),
                                                     .duplicates: BoardTools.Found(page: .scanning, kept: nil),
                                                     .projects: found(8_400_000_000), .browsers: found(2_600_000_000)],
                              docker: .scanning, largeFilesFloor: "100 MB", marks: marks, now: now),
            apps: BoardApps(installed: .count(142), updates: 0, loginItemsOn: .count(9), outdated: .count(0)),
            agents: BoardAgents(limits: [BoardAgents.Limit(tool: .codex, window: "5-hour", percentLeft: 72, share: 0.72)]),
            chip: nil)
    }

    /// `board-last-scan`: nothing scanned since the app opened, the last scans two days old (D353); one of them found nothing.
    static func lastScanned() -> BoardContent {
        var content = busy()
        content.system = system(measured: twoDaysAgo)
        content.clean = BoardClean(phase: .results, cards: cards(cleanBytes, ceilings: ceilings), lastScan: lastScan(cleanBytes, at: twoDaysAgo, ceilings: ceilings),
                                   pills: pills, now: now)
        content.tools = BoardTools(listed: listed, found: [.largeFiles: BoardTools.Found(page: .notScanned, kept: kept(48_300_000_000)),
                                                           .duplicates: BoardTools.Found(page: .notScanned, kept: kept(0)),
                                                           .projects: BoardTools.Found(page: .notScanned, kept: kept(8_400_000_000)),
                                                           .browsers: BoardTools.Found(page: .notScanned, kept: kept(2_600_000_000))],
                                   docker: .idle, largeFilesFloor: "100 MB", marks: marks, now: now)
        return content
    }

    /// `board-cleaning`: a Clean of 3 of 12 items a quarter through, (D78).
    static func cleaning() -> BoardContent {
        var content = busy()
        content.clean = BoardClean(phase: .results, cards: cards(cleanBytes, ceilings: ceilings), lastScan: lastScan(cleanBytes, at: twoDaysAgo, ceilings: ceilings),
                                   pills: pills, cleaning: BoardClean.Cleaning(processed: CleanFigure.amount(4_210_000_000, mark: .exact), caption: "Cleaning… 3 of 12 · 25%", level: 0.25,
                                                                 stopHeld: false),
                                   now: now)
        return content
    }

    /// `board-review-cleaning`: a Clean 32 items in: two groups done, one at work, one part done, two waiting.
    static var runList: SmartCleanRunList? {
        let groups: [(id: String, name: String, bytes: UInt64, items: Int, done: Int)] = [
            ("pkg", "Package Caches", 1_600_000_000, 12, 5), ("xc", "Xcode & Simulators", 900_000_000, 24, 2), ("user-caches", "App Caches", 560_000_000, 16, 16),
            ("models", "AI Models", 320_000_000, 4, 0), ("logs", "Logs & Crash Reports", 210_000_000, 9, 9), ("homebrew", "Homebrew", 160_000_000, 33, 0),
        ]
        func path(_ group: String, _ item: Int) -> String { "/\(group)/\(item)" }
        // A group's done items come first in core's order, the one at work last.
        let order = groups.flatMap { group in (0..<group.done).map { path(group.id, $0) } } + [path("pkg", 5)]
        let items = groups.flatMap { group in
            (0..<group.items).map {
                FfiPreviewItem(candidateId: path(group.id, $0), categoryId: group.id, path: path(group.id, $0), sizeBytes: group.bytes / UInt64(group.items),
                               risk: .safe, covers: [], permanent: true, needsAdmin: false)
            }
        }
        let total = groups.reduce(UInt64(0)) { $0 + $1.bytes }
        let preview = FfiPreview(previewId: "scene", items: items, excluded: [], bytesSelected: total, expiresInSeconds: 900, bytesToFree: total,
                                 bytesToFreeIsUpperBound: false, bytesToTrash: 0, bytesRequested: 0, bytesNeedingAdmin: 0)
        let meter = order.enumerated().reduce(CleanRunMeter(preview: preview, startedAt: now.addingTimeInterval(-60))) { meter, step in
            meter.folding(FfiProgress(operation: "trash", completed: UInt64(step.offset), total: UInt64(items.count), message: step.element))
        }
        let cards = groups.flatMap { group in (0..<group.items).map { (path(group.id, $0), group.id) } }
        let plan = SmartCleanRefreshRunPlan(cardOf: Dictionary(uniqueKeysWithValues: cards), totalBytes: total, totalMark: .exact,
                                            groups: groups.map { .init(id: $0.id, name: $0.name, figure: CleanFigure.amount($0.bytes, mark: .exact)) })
        return SmartCleanRunList(run: SmartCleanRefreshRun(meter: meter, plan: plan, at: now), plan: plan, waitingForAuthentication: false, stopping: false)
    }

    /// `board-running`: tools at work, with a bar where the total is known (D290).
    static func running() -> BoardContent {
        var content = busy()
        let walk = FfiProgress(operation: "disk", completed: 1_300_000, total: 9_500_000, message: "", foundBytes: nil, category: nil, currentCategory: nil)
        content.system = BoardSystem(usage: usage(cpu: 36, memoryGiB: 14.8, pressure: .normal, swapGiB: 0), capacity: disk(freeGB: 69.5), sampling: false,
                                     awaitsDisk: false, trash: trashTile(),
                                     extras: monitorTiles(), measuring: .measuring(walk, share: 0.14), diskBar: diskBar(freeGB: 69.5))
        content.tools = BoardTools(listed: listed, found: [.largeFiles: found(48_300_000_000), .duplicates: found(3_400_000_000),
                                                          .projects: found(8_400_000_000), .browsers: found(2_600_000_000)],
                                   docker: .found(11_200_000_000, runtime: "Docker Desktop"), largeFilesFloor: "100 MB",
                                   runs: [.projects: .counted(BoardRun.cleaning, done: 3, of: 12), .duplicates: .puttingBack,
                                          .largeFiles: .counted(BoardRun.moving, separator: " ", done: 2, of: 3)], marks: marks, now: now)
        return content
    }

    /// `board-ready`: this session's scan ticked something, so Smart Clean's tile is blue (D271).
    static func ready() -> BoardContent {
        var content = busy()
        content.clean = BoardClean(phase: .results, cards: cards(cleanBytes, ceilings: ceilings, ticked: ["user-caches", "logs", "homebrew"]),
                                   lastScan: lastScan(cleanBytes, at: twoDaysAgo, ceilings: ceilings), pills: pills, cleanable: true, now: now)
        return content
    }

    /// `board-freed`: a Clean just ended; what it freed leads and what it left stands under it (D272).
    static func freed() -> BoardContent {
        let left: [(String, UInt64)] = [("downloads-old", 420_000_000), ("chat", 167_000_000)]
        var content = busy()
        content.clean = BoardClean(phase: .results, cards: cards(left), lastScan: lastScan(left, at: now), pills: pills, cleanable: true,
                                   freed: BoardFreed(bytes: 13_700_000_000, mark: .exact), now: now)
        return content
    }

    /// The Trash beside the Disk, where the board has it (D273).
    static func trashTile(_ phase: TrashTileState.Phase = .holds(bytes: 2_300_000_000, items: 6, mark: .exact)) -> BoardTileContent? {
        BoardTrash.tile(phase)
    }

    /// `board-trash-empty`, `board-trash-access`, and `board-flight` a moment into the dots of a Clean that just ended (D274, D276, D277).
    static func trashShown(_ phase: TrashTileState.Phase, freed: UInt64 = 0, moved: UInt64 = 0) -> BoardContent {
        let left: [(String, UInt64)] = [("downloads-old", 420_000_000), ("chat", 167_000_000)]
        var content = busy()
        content.system = BoardSystem(usage: usage(cpu: 36, memoryGiB: 14.8, pressure: .normal, swapGiB: 0), capacity: disk(freeGB: 69.5),
                                     sampling: false, awaitsDisk: false, trash: trashTile(phase), extras: monitorTiles(),
                                     diskBar: diskBar(freeGB: 69.5))
        if freed > 0 || moved > 0 {
            content.clean = BoardClean(phase: .results, cards: cards(left), lastScan: lastScan(left, at: now), pills: pills, cleanable: true,
                                       freed: BoardFreed(bytes: freed, mark: .exact, moved: moved), now: now)
        }
        return content
    }

    /// `board-worst`'s ceilings: Smart Clean's total is a ceiling too, its longest figure (`up to`, D250).
    static let worstCeilings: Set<String> = ["font-quicklook-caches", "chat"]

    /// `board-worst`: every reading and list at its worst; the disk is 99% full, and three limits wrap AGENTS below SYSTEM (D42).
    static func worst() -> BoardContent {
        let long: [(String, UInt64)] = [("logs", 1_234_500_000_000), ("font-quicklook-caches", 987_600_000_000), ("browser-offline-data", 45_600_000_000),
                                         ("installers", 12_300_000_000), ("chat", 1_000_000), ("trash", 1_000_000)]
        let worstDisk = disk(freeGB: 3.2)
        return BoardContent(
            system: BoardSystem(usage: usage(cpu: nil, memoryGiB: nil, pressure: .critical, swapGiB: 6.4), capacity: worstDisk, sampling: false,
                                awaitsDisk: false, trash: trashTile(.holds(bytes: 987_600_000_000, items: 1_234, mark: .atLeast)), extras: monitorTiles(),
                                diskBar: diskBar(freeGB: 3.2, measured: false)),
            clean: BoardClean(phase: .results, cards: cards(long, ceilings: worstCeilings),
                              lastScan: lastScan(long, at: now.addingTimeInterval(-6 * 24 * 3600), ceilings: worstCeilings), pills: pills,
                              cleanable: true, now: now),
            tools: BoardTools(listed: listed, found: [.largeFiles: BoardTools.Found(page: .lost, kept: nil), .duplicates: found(1_234_567_890_123),
                                                     .projects: BoardTools.Found(page: .found(nil), kept: nil), .browsers: BoardTools.Found(page: .lost, kept: nil)],
                              docker: .unavailable("Docker isn’t on this Mac"), largeFilesFloor: "100 MB", now: now),
            apps: BoardApps(installed: .failed, updates: nil, loginItemsOn: .failed, outdated: .unchecked),
            agents: BoardAgents(limits: [BoardAgents.Limit(tool: .claudeCode, window: "Weekly", percentLeft: 100, share: 1, resets: "Wed 23:45"),
                                         BoardAgents.Limit(tool: .codex, account: "work", window: "30-day", percentLeft: 6, share: 0.06, resets: "Wed 23:45"),
                                         BoardAgents.Limit(tool: .codex, account: "a-long-account-name", window: nil, percentLeft: 0, share: 0)]),
            attention: [.monitor],
            chip: BoardChip.diskFull(used: StorageState.usedBytes(worstDisk), total: worstDisk.totalBytes, alertOn: true, level: nil))
    }
}

/// The polish round's error scenes (D150, D151, D153), on the code's own failure messages.
extension BoardFixture {
    /// Large Files 12.1 GB found yesterday, rescanning 41,203 entries in (render "TinySift — Board — Scan Failed").
    static let largeFilesScanning = BoardTools.Found(page: .scanning, kept: kept(12_100_000_000, at: now.addingTimeInterval(-86_400)),
                                                     checked: 41_203)

    /// `board-scan-failed`: Smart Clean's rescan failed and its reason is open under its tile.
    static func scanFailed() -> BoardContent {
        var content = busy()
        content.clean = BoardClean(phase: .results, cards: cards(cleanBytes, ceilings: ceilings), lastScan: lastScan(cleanBytes, at: twoDaysAgo, ceilings: ceilings),
                                   pills: pills, failed: true, now: now)
        content.tools = BoardTools(listed: listed, found: [.largeFiles: largeFilesScanning, .duplicates: found(3_400_000_000),
                                                          .projects: found(8_400_000_000), .browsers: BoardTools.Found(page: .lost, kept: nil)],
                                   docker: .found(11_200_000_000, runtime: "Docker Desktop"), largeFilesFloor: "100 MB", now: now)
        content.apps = BoardApps(installed: .failed, updates: nil, loginItemsOn: .count(9))
        let smart = content.clean.smart
        let failure = CleanCopy.error(FfiError.Io(detail: "Could not read ~/Library/Group Containers: Operation not permitted"),
                                      during: .scan).message
        content.shown = BoardShownPopover(tile: smart.id, content: .reason(BoardReason(tile: smart.id, glyph: smart.glyph, title: smart.label,
                                                                                      sentence: failure, retry: .smartClean,
                                                                                      reviewsLastScan: true)))
        return content
    }

    /// `board-reason-worst`: the worst board with Applications' reason open, its longest message, and Try Again.
    static func reasonWorst() -> BoardContent {
        var content = worst()
        let applications = content.apps.tiles[0]
        let failure = UninstallCopy.listError(FfiError.Io(
            detail: "The folder /Applications/Utilities/Some Vendor's Very Long Helper Folder Name could not be read because it changed during the read"))
        content.shown = BoardShownPopover(tile: applications.id, content: .reason(BoardReason(tile: applications.id, glyph: applications.glyph,
                                                                                             title: applications.label, sentence: failure,
                                                                                             retry: .applications)))
        return content
    }
}

/// Every width class and every state of `BoardTile`, in strips, with the ring glyph at three levels.
private struct BoardTilesSpecimen: View {
    var body: some View {
        VStack(alignment: .leading, spacing: BoardLayout.stripGap) {
            BoardStrip(label: "Width classes") {
                ForEach([("1x", .one), ("2x", .two), ("3x", .three), ("4x", .four)] as [(String, BoardLayout.Width)], id: \.0) { name, width in
                    BoardTile(content: tile("w\(name)", "\(name) tile", width: width, .value("\(Int(width.points)) pt"), caption: "100 pt tall"))
                }
            }
            BoardStrip(label: "Live readings") {
                BoardTile(content: tile("cpu", "CPU", glyph: .ring(.cpu, level: 0.36), .value("36%"), caption: "4.3 of 12 cores"))
                BoardTile(content: tile("mem", "Memory", glyph: .ring(.memory, level: 0.62), .value("62%"), caption: "14.8 of 24 GB"))
                BoardTile(content: tile("full", "CPU", glyph: .ring(.cpu, level: 1), .value("100%"), caption: "12.0 of 12 cores"))
                BoardTile(content: tile("warm", "CPU", glyph: .ring(.cpu, level: nil), .warming))
                BoardTile(content: tile("off", "Memory", glyph: .ring(.memory, level: nil), .unavailable))
            }
            BoardStrip(label: "Scan states") {
                // Doors (D251): never scanned, a scan kept past 7 days, a scan the person stopped.
                BoardTile(content: BoardTools(listed: [.duplicates], found: [:], docker: nil, largeFilesFloor: "100 MB", now: BoardFixture.now).tiles[0])
                BoardTile(content: BoardTools(listed: [.largeFiles],
                                              found: [.largeFiles: BoardTools.Found(page: .notScanned,
                                                                                    kept: BoardFixture.kept(48_300_000_000, at: BoardFixture.now.addingTimeInterval(-9 * 86_400)))],
                                              docker: nil, largeFilesFloor: "100 MB", now: BoardFixture.now).tiles[0])
                BoardTile(content: BoardTools(listed: [.browsers], found: [.browsers: BoardTools.Found(page: .stopped, kept: nil)], docker: nil,
                                              largeFilesFloor: "100 MB", now: BoardFixture.now).tiles[0])
                BoardTile(content: tile("scan", "Large files", glyph: .symbol("doc"), .scanning))
                BoardTile(content: tile("again", "Large files", glyph: .symbol("doc"), .rescanning("23"), caption: "over 100 MB"))
                BoardTile(content: tile("fail", "Browsers", glyph: .symbol("globe"), .failed("4")))
                BoardTile(content: tile("none", "Docker", glyph: .symbol("shippingbox"), .notInstalled("Docker isn’t on this Mac")))
                // A finished scan that found nothing: Smart Clean's words on the caption's line, never `0 KB`.
                BoardTile(content: BoardTools(listed: [.duplicates], found: [.duplicates: BoardTools.Found(page: .found(nil), kept: nil)], docker: nil,
                                              largeFilesFloor: "100 MB", now: BoardFixture.now).tiles[0])
                BoardTile(content: tile("long", "Application Support caches of every app", glyph: .symbol("folder"), width: .two,
                                        .value("1,234.5 GB"), caption: "of 2,000.4 GB", labelMayCut: true))
            }
            // The 2 pt ring: a tile whose popover or sheet is open.
            BoardStrip(label: "Open") {
                BoardTile(content: tile("closed", "Large files", glyph: .symbol("doc"), .value("48.3 GB"), caption: "2 days ago"))
                BoardTile(content: tile("open", "Large files", glyph: .symbol("doc"), .value("48.3 GB"), caption: "2 days ago"), selected: true)
            }
            // Smart Clean's first scan before core's first count, partway with its place, and a place too long for the caption.
            BoardStrip(label: "Smart Clean scanning") {
                BoardTile(content: smartClean(nil))
                BoardTile(content: smartClean(BoardFixture.scanLine))
                BoardTile(content: smartClean(SmartCleanScanLine(screen: nil, place: "Application Support caches of every app",
                                                                 completed: 53, total: SmartCleanPlaces.placeCount)))
            }
        }
        .padding(BoardLayout.stripGap)
    }

    private func smartClean(_ scan: SmartCleanScanLine?) -> BoardTileContent {
        BoardClean(phase: .scanning, cards: [], lastScan: nil, pills: [:], scan: scan, now: BoardFixture.now).smart
    }

    private func tile(_ id: String, _ label: String, glyph: BoardTileContent.Glyph = .symbol("square.grid.2x2"), width: BoardLayout.Width = .one,
                      _ state: BoardTileContent.State, caption: String? = nil, labelMayCut: Bool = false) -> BoardTileContent {
        BoardTileContent(id: id, label: label, glyph: glyph, width: width, state: state, caption: caption, labelMayCut: labelMayCut)
    }
}

/// The popovers' readings (step 3): the busy Mac's last hour, its load and its memory split, and the apps using the most.
extension BoardFixture {
    /// A row's figure as the pages write it, in this Mac's locale.
    static func percent(_ value: Double) -> String { ResourceFormat.percent(value, digits: 1) }
    static func bytes(_ value: Double) -> String { ResourceFormat.bytes(value) }

    static func app(_ id: String, _ name: String, _ path: String, _ figure: String) -> BoardPopoverRow {
        BoardPopoverRow(id: id, name: name, icon: .item(.app(bundlePath: path)), figure: figure, quits: true)
    }

    /// The busy Mac with load averages and its used memory split as core splits it: apps 10.3, compressed 1.9, wired 2.6 GiB.
    static func popoverUsage(pressure: FfiMemoryPressure = .normal, swapGiB: Double = 0, split: Bool = true) -> FfiSystemUsage {
        var usage = usage(cpu: 36, memoryGiB: 14.8, pressure: pressure, swapGiB: swapGiB)
        if split {
            usage.memoryAppsBytes = UInt64(10.3 * gibibyte)
            usage.memoryCompressedBytes = UInt64(1.9 * gibibyte)
            usage.memoryWiredBytes = usage.memoryUsedBytes.map { $0 - UInt64(10.3 * gibibyte) - UInt64(1.9 * gibibyte) }
        }
        usage.loadAverage = FfiLoadAverage(one: 3.2, five: 2.8, fifteen: 2.5)
        return usage
    }

    /// An hour of 10 s samples: a quiet Mac with a build that peaks at about 75% twenty minutes ago.
    static var hour: LookLine {
        let samples = (0...360).map { step -> (at: Date, value: Double) in
            let minutes = Double(step) / 6
            let build = 52 * exp(-pow((minutes - 40) / 3.5, 2))
            let wave = 6 * sin(minutes / 2.3) + 3 * sin(minutes * 1.7)
            return (now.addingTimeInterval(Double(step - 360) * 10), min(max(24 + wave + build + (step % 7 == 0 ? 6 : 0), 0), 100))
        }
        return LookLine(runs: [samples], span: 3600, newest: now, ceiling: 100)
    }

    static func cpuPopover() -> BoardContent {
        var content = busy()
        content.system = BoardSystem(usage: popoverUsage(), capacity: disk(freeGB: 69.5), sampling: false, awaitsDisk: false, trash: trashTile(),
                                     extras: monitorTiles(), diskBar: diskBar(freeGB: 69.5))
        let rows = [app("xcode", "Xcode", "/Applications/Xcode.app", percent(12.4)), app("safari", "Safari", "/Applications/Safari.app", percent(8.1)),
                    BoardPopoverRow(id: "s1", name: "Claude Code · tinysift", icon: .tool(.claudeCode), figure: percent(5.2), quits: false),
                    app("music", "Music", "/System/Applications/Music.app", percent(2.6)), app("mail", "Mail", "/System/Applications/Mail.app", percent(1.9))]
        content.shown = BoardShownPopover(tile: "cpu", content: .cpu(BoardCPUPopover(usage: popoverUsage(), sampling: false, line: hour, span: 3600,
                                                                                      rows: rows, waiting: nil)),
                                          pointedRow: "safari")
        return content
    }

    static func memoryPopover() -> BoardContent {
        var content = busy()
        content.system = BoardSystem(usage: popoverUsage(), capacity: disk(freeGB: 69.5), sampling: false, awaitsDisk: false, trash: trashTile(),
                                     extras: monitorTiles(), diskBar: diskBar(freeGB: 69.5))
        let rows = [app("safari", "Safari", "/Applications/Safari.app", bytes(3.1e9)), app("xcode", "Xcode", "/Applications/Xcode.app", bytes(2.4e9)),
                    app("mail", "Mail", "/System/Applications/Mail.app", bytes(1.2e9)),
                    BoardPopoverRow(id: "s1", name: "Claude Code · tinysift", icon: .tool(.claudeCode), figure: bytes(942e6), quits: false),
                    app("music", "Music", "/System/Applications/Music.app", bytes(512e6))]
        content.shown = BoardShownPopover(tile: "memory", content: .memory(BoardMemoryPopover(usage: popoverUsage(), sampling: false, rows: rows,
                                                                                              waiting: nil)),
                                          pointedRow: "xcode")
        return content
    }

    /// Critical pressure, 6.4 GB of swap, no split, names longer than a row.
    static func memoryPopoverWorst() -> BoardContent {
        var content = busy()
        let usage = popoverUsage(pressure: .critical, swapGiB: 6.4, split: false)
        content.system = BoardSystem(usage: usage, capacity: disk(freeGB: 69.5), sampling: false, awaitsDisk: false, trash: trashTile(),
                                     extras: monitorTiles(), diskBar: diskBar(freeGB: 69.5))
        let rows = [app("safari", "Safari Technology Preview with a very long window title", "/Applications/Safari.app", bytes(12.8e9) + "+"),
                    BoardPopoverRow(id: "s1", name: "Claude Code · an-agent-session-folder-with-a-long-name", icon: .tool(.claudeCode),
                                    figure: bytes(4.1e9), quits: false),
                    app("xcode", "Xcode", "/Applications/Xcode.app", BoardPopoverRow.unread)]
        content.shown = BoardShownPopover(tile: "memory", content: .memory(BoardMemoryPopover(usage: usage, sampling: false, rows: rows,
                                                                                              waiting: nil)),
                                          pointedRow: "safari")
        return content
    }
}
#endif

#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The widget board's scenes (spec 2026-12-13-widget-board, build steps 1 and 2), over fixture readings; nothing is sampled. Each is a
/// render, not the running app. `board`: the board at its default window size (D49) with the busy Mac of the other scenes (36% CPU on
/// 12 cores, 14.8 of 24 GB, 69.5 GB free of 494.4 GB) and a Smart Clean scan from 2 days ago. `board-first-scan`: never scanned, so
/// CLEAN is Smart Clean alone and TOOLS shows Scan pills (D32). `board-scanning`: a rescan keeps the last figures dimmed (D35).
/// `board-worst`: CPU warming up, Memory unreadable, critical pressure with swap, the disk nearly full with the chip (D45), failed and
/// missing tools (D36, D38), long names, at the minimum width, where APPS wraps below TOOLS (D42). `blocks-board-tiles`: `BoardTile` in
/// each width class and each state, in strips.
extension Main {
    static let boardScenes: Set<SnapshotScene> = [.board, .boardFirstScan, .boardScanning, .boardWorst, .boardTiles]

    @MainActor static func renderBoard(_ scene: SnapshotScene, to url: URL) async throws {
        switch scene {
        case .boardTiles:
            try await render(BoardTilesSpecimen().frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.Look.Board.window),
                             size: NSSize(width: 1200, height: 620), to: url)
        default:
            let worst = scene == .boardWorst
            let content: BoardContent = switch scene {
            case .boardWorst: BoardFixture.worst()
            case .boardFirstScan: BoardFixture.firstScan()
            case .boardScanning: BoardFixture.scanning()
            default: BoardFixture.busy()
            }
            let listed = NavigationSections.listed
            let size = worst ? NSSize(width: WindowLayout.minimumWidth, height: BoardLayout.height(rows: 5))
                : NSSize(width: BoardLayout.defaultWindow(listed: listed).width, height: BoardLayout.defaultWindow(listed: listed).height)
            try await renderInTitledWindow(BoardView(content: content, openSearch: {}, openSettings: {})
                                                .ignoresSafeArea(.container, edges: .top).environment(\.colorScheme, .dark),
                                           size: size, to: url)
        }
        print("Rendered \(scene.rawValue) on fixture readings to \(url.path)")
    }
}

/// The scenes' readings: plain values, as the sampler would hand them over.
enum BoardFixture {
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

    static func cards(_ list: [(String, UInt64)]) -> [SmartCleanCard] {
        let families = Dictionary(CleanCatalog.smartCards.map { ($0.card.id, $0.family) }, uniquingKeysWith: { first, _ in first })
        return list.compactMap { id, bytes in
            families[id].map { family in
                SmartCleanCard(id: id, name: CleanCatalog.cardNames[id] ?? id, family: family, categoryIDs: [], available: CleanFigure(bytes: bytes),
                               availableBytes: bytes, selected: CleanFigure(bytes: 0), selectedBytes: 0, mark: .off)
            }
        }
    }

    static func lastScan(_ list: [(String, UInt64)], at date: Date) -> CleanLastScan {
        CleanLastScan(bytes: list.reduce(0) { $0 + $1.1 }, isLowerBound: false, finishedAt: date,
                      cards: list.map { CleanLastScan.Card(id: $0.0, found: $0.1, ticked: 0) })
    }

    static func kept(_ bytes: UInt64, at date: Date = twoDaysAgo) -> CleanLastScan {
        CleanLastScan(bytes: bytes, isLowerBound: false, finishedAt: date)
    }

    static func found(_ bytes: UInt64) -> BoardTools.Found {
        BoardTools.Found(page: .found(FoundTotal(bytes: bytes, mark: .exact)), kept: kept(bytes))
    }

    static let sessions = [
        BoardAgents.Session(id: "a", tool: .claudeCode, label: "tinysift", cpu: 130),
        BoardAgents.Session(id: "b", tool: .codex, label: "kyant.dev", cpu: 40),
        BoardAgents.Session(id: "c", tool: .claudeCode, label: "strategy", cpu: 12),
        BoardAgents.Session(id: "d", tool: .openCode, label: "scratch", cpu: 3),
        BoardAgents.Session(id: "e", tool: .codex, label: "tiny-cli", cpu: nil),
    ]

    static func system(free: Double = 69.5) -> BoardSystem {
        BoardSystem(usage: usage(cpu: 36, memoryGiB: 14.8, pressure: .normal, swapGiB: 0), capacity: disk(freeGB: free), sampling: false, awaitsDisk: false)
    }

    static var listed: [AppState.Screen] { NavigationSections.listed }

    /// `board`: a scan from 2 days ago, every tool scanned, a Codex limit and five sessions.
    static func busy() -> BoardContent {
        BoardContent(
            system: system(),
            clean: BoardClean(phase: .results, cards: cards(cleanBytes), lastScan: lastScan(cleanBytes, at: twoDaysAgo), pills: pills, now: now),
            tools: BoardTools(listed: listed, found: [.largeFiles: found(48_300_000_000), .duplicates: found(3_400_000_000),
                                                     .projects: found(8_400_000_000), .browsers: found(2_600_000_000)],
                              docker: .found(11_200_000_000, runtime: "Docker Desktop"), largeFilesFloor: "100 MB", now: now),
            apps: BoardApps(installed: .count(142), updates: 3, loginItemsOn: .count(9)),
            agents: BoardAgents(limits: [BoardAgents.Limit(tool: .codex, window: "5-hour", percentLeft: 72, share: 0.72)], sessions: sessions),
            chip: nil)
    }

    /// `board-first-scan`: nothing scanned yet; the lists that load on their own are still reading.
    static func firstScan() -> BoardContent {
        BoardContent(
            system: system(),
            clean: BoardClean(phase: .never, cards: [], lastScan: nil, pills: pills, now: now),
            tools: BoardTools(listed: listed, found: [:], docker: .idle, largeFilesFloor: "100 MB", now: now),
            apps: BoardApps(installed: .reading, updates: nil, loginItemsOn: .reading),
            agents: BoardAgents(limits: [], sessions: []),
            chip: nil)
    }

    /// `board-scanning`: Smart Clean and Large Files rescan over their last figures; Duplicates scans for the first time.
    static func scanning() -> BoardContent {
        BoardContent(
            system: system(),
            clean: BoardClean(phase: .scanning, cards: [], lastScan: lastScan(cleanBytes, at: twoDaysAgo), pills: pills, now: now),
            tools: BoardTools(listed: listed, found: [.largeFiles: BoardTools.Found(page: .scanning, kept: kept(48_300_000_000)),
                                                     .duplicates: BoardTools.Found(page: .scanning, kept: nil),
                                                     .projects: found(8_400_000_000), .browsers: found(2_600_000_000)],
                              docker: .scanning, largeFilesFloor: "100 MB", now: now),
            apps: BoardApps(installed: .count(142), updates: 0, loginItemsOn: .count(9)),
            agents: BoardAgents(limits: [BoardAgents.Limit(tool: .codex, window: "5-hour", percentLeft: 72, share: 0.72)], sessions: Array(sessions.prefix(2))),
            chip: nil)
    }

    /// `board-worst`: every reading and list at its worst; the longest group names lead CLEAN; the disk is 99% full.
    static func worst() -> BoardContent {
        let long: [(String, UInt64)] = [("logs", 1_234_500_000_000), ("font-quicklook-caches", 987_600_000_000), ("browser-offline-data", 45_600_000_000),
                                         ("installers", 12_300_000_000), ("chat", 1_000_000), ("trash", 1_000_000)]
        let worstDisk = disk(freeGB: 3.2)
        return BoardContent(
            system: BoardSystem(usage: usage(cpu: nil, memoryGiB: nil, pressure: .critical, swapGiB: 6.4), capacity: worstDisk, sampling: false,
                                awaitsDisk: false),
            clean: BoardClean(phase: .results, cards: cards(long), lastScan: lastScan(long, at: now.addingTimeInterval(-6 * 24 * 3600)), pills: pills,
                              now: now),
            tools: BoardTools(listed: listed, found: [.largeFiles: BoardTools.Found(page: .lost, kept: nil), .duplicates: found(1_234_567_890_123),
                                                     .projects: BoardTools.Found(page: .found(nil), kept: nil), .browsers: BoardTools.Found(page: .lost, kept: nil)],
                              docker: .unavailable("Docker isn't on this Mac"), largeFilesFloor: "100 MB", now: now),
            apps: BoardApps(installed: .failed, updates: nil, loginItemsOn: .failed),
            agents: BoardAgents(limits: [BoardAgents.Limit(tool: .codex, window: nil, percentLeft: 0, share: 0)],
                                sessions: [BoardAgents.Session(id: "long", tool: .claudeCode, label: "an-agent-project-with-a-very-long-folder-name", cpu: 1234)]),
            chip: BoardChip.diskFull(used: StorageState.usedBytes(worstDisk), total: worstDisk.totalBytes, alertOn: true, level: nil))
    }
}

/// Every width class and every state of `BoardTile`, in strips, with the ring glyph at three levels.
private struct BoardTilesSpecimen: View {
    var body: some View {
        VStack(alignment: .leading, spacing: BoardLayout.stripGap) {
            BoardStrip(label: "Width classes") {
                ForEach(BoardLayout.Width.allCases, id: \.self) { width in
                    BoardTile(content: tile("w\(width.rawValue)", "\(width.rawValue)x tile", width: width, .value("\(Int(width.points)) pt"), caption: "100 pt tall"))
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
                BoardTile(content: tile("never", "Duplicates", glyph: .symbol("doc.on.doc"), .neverScanned))
                BoardTile(content: tile("scan", "Large files", glyph: .symbol("doc"), .scanning))
                BoardTile(content: tile("again", "Large files", glyph: .symbol("doc"), .rescanning("23"), caption: "over 100 MB"))
                BoardTile(content: tile("fail", "Browsers", glyph: .symbol("globe"), .failed("4")))
                BoardTile(content: tile("none", "Docker", glyph: .symbol("shippingbox"), .notInstalled("Docker isn't on this Mac")))
                BoardTile(content: tile("long", "Application Support caches of every app", glyph: .symbol("folder"), width: .two,
                                        .value("1,234.5 GB"), caption: "of 2,000.4 GB", labelMayCut: true))
            }
        }
        .padding(BoardLayout.stripGap)
    }

    private func tile(_ id: String, _ label: String, glyph: BoardTileContent.Glyph = .symbol("square.grid.2x2"), width: BoardLayout.Width = .one,
                      _ state: BoardTileContent.State, caption: String? = nil, labelMayCut: Bool = false) -> BoardTileContent {
        BoardTileContent(id: id, label: label, glyph: glyph, width: width, state: state, caption: caption, labelMayCut: labelMayCut)
    }
}
#endif

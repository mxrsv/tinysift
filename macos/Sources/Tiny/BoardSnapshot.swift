#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The widget board's scenes (spec 2026-12-13-widget-board, build steps 1 and 2), over fixture readings fed through the window's own
/// derivations (`BoardClean.make`, `BoardContent.make`, `BoardChip.words`); nothing is sampled or scanned. Each is a render, not the
/// running app.
/// `board`: the reference board at its default window size (D49): Smart Clean found 39.9 GB two days ago (Xcode 12.1, AI Models 8.7, App
/// Caches 5.3, Homebrew 4.4, 18 more 9.4), Large files 23, Duplicates never scanned, Projects 8.4 GB, Docker 11.2 GB, Browsers 3,
/// Applications 142 with 3 updates, Login Items 9, Codex 72% and two sessions; the disk 87.9% used with the `diskFull` alert at 86%, so the
/// chip shows. `board-first-scan`: never scanned, no session. `board-scanning`: a rescan, CLEAN's groups dimmed at their last figures.
/// `board-narrow`: the reference board at the window's minimum size, wrapped (D42). `board-worst`: long names, a failed scan, a tool
/// not on this Mac, unreadable readings, a full row of sessions with More. `blocks-board-tiles`: `BoardTile` in each width class and
/// state, in strips.
extension Main {
    static let boardScenes: Set<SnapshotScene> = [.board, .boardFirstScan, .boardScanning, .boardNarrow, .boardWorst, .boardTiles]

    @MainActor static func renderBoard(_ scene: SnapshotScene, to url: URL) async throws {
        if scene == .boardTiles {
            try await render(BoardTilesSpecimen().frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.Look.Board.window),
                             size: NSSize(width: 1200, height: 740), to: url)
            print("Rendered \(scene.rawValue) on fixture readings to \(url.path)")
            return
        }
        let board = BoardFixture.content(scene)
        let size = scene == .boardNarrow
            ? NSSize(width: WindowLayout.minimumWidth, height: WindowLayout.minimumHeight)
            : NSSize(width: BoardLayout.defaultWindowSize().width, height: BoardLayout.defaultWindowSize().height)
        // Under the titlebar, as `ProcessesView` draws it: the top bar shares its band with the window's buttons.
        try await renderInTitledWindow(BoardView(content: board, openSearch: {}, openSettings: {}, open: { _ in })
            .ignoresSafeArea(.container, edges: .top).environment(\.colorScheme, .dark), size: size, to: url)
        print("Rendered \(scene.rawValue) on fixture readings to \(url.path)")
    }
}

/// The scenes' readings: plain values, as the app's states would hand them over.
enum BoardFixture {
    static let gibibyte = Double(1 << 30)
    static let gigabyte = 1_000_000_000.0
    static let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
    static let twoDaysAgo = now.addingTimeInterval(-2 * 24 * 3600)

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
        FfiDiskCapacity(name: "Macintosh HD", mountPoint: "/", totalBytes: 494_384_795_648, availableBytes: UInt64(freeGB * gigabyte))
    }

    /// The reference board's Smart Clean groups, largest first: four on the board, then 18 that add up to 9.42 GB under More.
    static let groups: [(String, Double)] = [
        ("xc", 12.1), ("models", 8.7), ("user-caches", 5.3), ("homebrew", 4.4),
        ("pkg", 1.9), ("ed", 1.4), ("xcode-previews", 1.1), ("ai", 0.9), ("tools", 0.8), ("android-sdk", 0.7), ("browser-caches", 0.6),
        ("chat", 0.5), ("logs", 0.4), ("font-quicklook-caches", 0.3), ("adv", 0.25), ("downloads-old", 0.2), ("screenshots-old", 0.15),
        ("mail-attachments", 0.1), ("browser-offline-data", 0.08), ("agent-transcripts", 0.02), ("installers", 0.01), ("trash", 0.01),
    ]

    static func cleanGroups(_ list: [(String, Double)] = groups) -> [BoardClean.Group] {
        list.map { BoardClean.Group(id: $0.0, bytes: UInt64($0.1 * gigabyte)) }
    }

    /// The kept result of two days ago with these groups, as `CleanLastScan` keeps it.
    static func lastScan(_ groups: [BoardClean.Group], at date: Date = twoDaysAgo) -> CleanLastScan {
        CleanLastScan(bytes: groups.reduce(0) { $0 + $1.bytes }, isLowerBound: false, finishedAt: date,
                      cards: groups.map { CleanLastScan.Card(id: $0.id, found: $0.bytes, ticked: $0.bytes) })
    }

    static func session(_ id: String, _ tool: AgentTool, _ label: String, _ cores: Double?) -> BoardAgents.Session {
        BoardAgents.Session(id: id, tool: tool, label: label, cores: cores)
    }

    static let codex = AgentLimitWindow(label: AgentLimitWindow.label(minutes: 300), percentLeft: 72, resetsIn: "2h 10m")

    /// The reference tools: Large files 23, Duplicates never scanned, Projects 8.4 GB, Docker 11.2 GB, Browsers 3.
    static var referenceTools: BoardTools.Input {
        BoardTools.Input(largeFiles: .result(figure: "23", caption: "over 100\u{00A0}MB", age: "2 days ago"), duplicates: .never,
                         projects: .result(figure: BoardSystem.size(8_400_000_000), caption: BoardTools.sleeping(6), age: "2 days ago"),
                         docker: DockerPageSwitch.isOn ? .result(figure: BoardSystem.size(11_200_000_000), caption: "Docker Desktop", age: nil) : nil,
                         browsers: .result(figure: "3", caption: BoardTools.browsers(3), age: "just now"))
    }

    static func chip(_ capacity: FfiDiskCapacity, level: Int) -> String? {
        BoardChip.words(used: capacity.totalBytes - capacity.availableBytes, total: capacity.totalBytes, on: [.diskFull], levels: [.diskFull: level])
    }

    @MainActor static func content(_ scene: Main.SnapshotScene) -> BoardContent {
        let busy = usage(cpu: 36, memoryGiB: 14.8, pressure: .normal, swapGiB: 0)
        switch scene {
        case .boardFirstScan:
            let capacity = disk(freeGB: 69.5)
            return BoardContent.make(
                system: BoardSystem(usage: busy, capacity: capacity, sampling: false, awaitsDisk: false),
                clean: BoardClean.make(BoardClean.Input(phase: .idle, now: now)),
                tools: BoardTools.Input(docker: DockerPageSwitch.isOn ? .never : nil),
                applications: BoardApps.applications(.read(142), updates: nil), loginItems: BoardApps.loginItems(.read(9)),
                codex: nil, sessions: [], chip: chip(capacity, level: 95))
        case .boardScanning:
            let capacity = disk(freeGB: 69.5)
            var tools = referenceTools
            tools.largeFiles = .scanning(last: nil)
            tools.projects = .scanning(last: BoardSystem.size(8_400_000_000))
            return BoardContent.make(
                system: BoardSystem(usage: busy, capacity: capacity, sampling: false, awaitsDisk: false),
                clean: BoardClean.make(BoardClean.Input(phase: .scanning(fraction: 0.55), lastScan: lastScan(cleanGroups()), now: now)),
                tools: tools, applications: BoardApps.applications(.read(142), updates: 3), loginItems: BoardApps.loginItems(.read(9)),
                codex: codex, sessions: [session("a", .claudeCode, "tinysift-core", 1.3), session("b", .codex, "kyant.dev", 0.4)],
                chip: chip(capacity, level: 95))
        case .boardWorst:
            let capacity = disk(freeGB: 3.2)
            let long: [(String, Double)] = [("font-quicklook-caches", 456.7), ("logs", 210.4), ("installers", 98.6), ("chat", 0.6), ("trash", 0.05)]
            var tools = BoardTools.Input()
            tools.largeFiles = .failed(last: nil)
            tools.duplicates = .scanning(last: BoardSystem.size(1_234_000_000))
            tools.projects = .failed(last: BoardSystem.size(18_400_000_000))
            tools.docker = DockerPageSwitch.isOn ? .absent(DockerModel.unavailableTitle(.notInstalled(diskBytes: nil))) : nil
            tools.browsers = .result(figure: BoardSystem.size(999_400_000_000), caption: BoardTools.found, age: "6 days ago")
            let names = ["a-very-long-project-folder-name-for-agents", AgentSessions.unknownFolder]
            let sessions: [BoardAgents.Session] = (1...12).map { (index: Int) -> BoardAgents.Session in
                let tool: AgentTool = index % 2 == 0 ? .codex : .claudeCode
                let label = index <= names.count ? names[index - 1] : "service-\(index)"
                let cores: Double? = index == 3 ? nil : Double(index) / 3
                return session("s\(index)", tool, label, cores)
            }
            return BoardContent.make(
                system: BoardSystem(usage: usage(cpu: nil, memoryGiB: nil, pressure: .critical, swapGiB: 6.4), capacity: capacity,
                                    sampling: false, awaitsDisk: false),
                clean: BoardClean.make(BoardClean.Input(phase: .idle, lastScan: lastScan(cleanGroups(long), at: now.addingTimeInterval(-6 * 24 * 3600)),
                                                        failed: true, now: now)),
                tools: tools, applications: BoardApps.applications(.failed, updates: nil), loginItems: BoardApps.loginItems(.reading),
                codex: nil, sessions: sessions, chip: chip(capacity, level: 95))
        default:
            // `board` and `board-narrow`: the reference board.
            let capacity = disk(freeGB: 60)
            return BoardContent.make(
                system: BoardSystem(usage: busy, capacity: capacity, sampling: false, awaitsDisk: false),
                clean: BoardClean.make(BoardClean.Input(phase: .results, groups: cleanGroups(), lastScan: lastScan(cleanGroups()), now: now)),
                tools: referenceTools, applications: BoardApps.applications(.read(142), updates: 3), loginItems: BoardApps.loginItems(.read(9)),
                codex: codex, sessions: [session("a", .claudeCode, "tinysift-core", 1.3), session("b", .codex, "kyant.dev", 0.4)],
                chip: chip(capacity, level: 86))
        }
    }
}

/// Every width class and every state of `BoardTile`, in strips, with the ring glyph at three levels and step 2's graphics.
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
                BoardTile(content: tile("never", "Duplicates", glyph: .symbol("doc.on.doc"), .neverScanned, caption: BoardTools.notScanned))
                BoardTile(content: tile("scan", "Large files", glyph: .symbol("doc"), .scanning))
                BoardTile(content: tile("again", "Large files", glyph: .symbol("doc"), .rescanning("23"), caption: "over 100 MB"))
                BoardTile(content: tile("fail", "Browsers", glyph: .symbol("globe"), .failed("4")))
                BoardTile(content: tile("none", "Docker", glyph: .symbol("shippingbox"), .notInstalled("Docker isn't on this Mac")))
                BoardTile(content: tile("long", "Application Support caches of every app", glyph: .symbol("folder"), width: .two,
                                        .value("1,234.5 GB"), caption: "of 2,000.4 GB"))
            }
            BoardStrip(label: "Step 2") {
                BoardTile(content: BoardClean.make(BoardClean.Input(phase: .results, groups: BoardFixture.cleanGroups(), now: BoardFixture.now)).smartClean,
                          open: { _ in })
                BoardTile(content: tile("child", "Xcode & Simulators", glyph: BoardClean.glyph(of: "xc"),
                                        .value(BoardClean.figure(12_100_000_000, mark: .exact)), caption: "Review first", dot: true))
                BoardTile(content: tile("limit", "Codex", glyph: .tool(.codex), width: .two, .value("72%"), caption: "of 5-hour limit left",
                                        graphic: .bar(share: 0.72)))
                BoardTile(content: tile("message", "Sessions", glyph: .symbol(StatsPagesSwitch.agentsSymbol), width: .two,
                                        .message(OverviewAgentCard.emptyLine)))
            }
        }
        .padding(BoardLayout.stripGap)
    }

    private func tile(_ id: String, _ label: String, glyph: BoardTileContent.Glyph = .symbol("square.grid.2x2"), width: BoardLayout.Width = .one,
                      _ state: BoardTileContent.State, caption: String? = nil, graphic: BoardTileContent.Graphic? = nil, dot: Bool = false) -> BoardTileContent {
        BoardTileContent(id: id, label: label, glyph: glyph, width: width, state: state, caption: caption, graphic: graphic, dot: dot)
    }
}
#endif

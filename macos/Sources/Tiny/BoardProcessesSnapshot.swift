#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The board's Processes sheet scenes (spec 2026-12-13-widget-board, track B, D99 to D101, D218 to D227; renders "TinySift — Processes
/// Sheet", "— Memory" and "— Detail") over the `board` scene's board. The table scenes draw the live host on the fixture Mac
/// (`NewLookPageFixture`); the level scenes draw `BoardProcessesLevelView` on invented processes, so nothing reads this Mac and nothing is
/// quit. Each is a render, not the running app.
/// `board-processes`: CPU, the table sorted by CPU, its lane, breakdown and filter. `board-processes-memory`: Memory's, its parts and free.
/// `board-processes-detail`: Chrome's level from CPU, its Renderer group open. `board-processes-detail-memory`: the same level from Memory.
/// `board-processes-session`: an agent session's level (D220). `board-processes-fold`: a `×12` fold, `Quit all 12`.
/// `board-processes-refused`: a protected process, why and no Quit. `board-processes-ended`: a process that ended, `This process has ended.`
/// `board-processes-first`: before the first sample, `Collecting…`. `board-processes-unavailable`: the list could not be read.
/// `board-processes-nomatch`: a filter that holds no row. `board-processes-worst`: the minimum window, long names and big figures.
extension Main {
    static let boardProcessesScenes: Set<SnapshotScene> = [
        .boardProcesses, .boardProcessesMemory, .boardProcessesDetail, .boardProcessesDetailMemory, .boardProcessesSession, .boardProcessesFold,
        .boardProcessesRefused, .boardProcessesEnded, .boardProcessesFirst, .boardProcessesUnavailable, .boardProcessesNoMatch, .boardProcessesWorst,
    ]

    @MainActor static func renderBoardProcesses(_ scene: SnapshotScene, markers: URL, to url: URL) async throws {
        let listed = NavigationSections.listed
        let size = scene == .boardProcessesWorst ? NSSize(width: WindowLayout.minimumWidth, height: BoardLayout.height(rows: 4))
            : NSSize(width: BoardLayout.defaultWindow(listed: listed).width, height: BoardLayout.defaultWindow(listed: listed).height)
        let board = BoardView(content: BoardFixture.busy(), openSearch: {}, openSettings: {})
        switch scene {
        case .boardProcessesDetail, .boardProcessesDetailMemory, .boardProcessesSession, .boardProcessesFold, .boardProcessesRefused,
             .boardProcessesEnded:
            try await renderInTitledWindow(
                board.overlay { BoardSheetFrame(close: {}) { BoardProcessesFixture.level(scene) } }
                    .ignoresSafeArea(.container, edges: .top).environment(\.colorScheme, .dark),
                size: size, to: url, pageScrolls: true)
        default:
            let state = try await tableState(scene, markers: markers)
            var initial = BoardProcessesInitial()
            if scene == .boardProcessesNoMatch { initial.query = "zzzz" }
            try await renderInTitledWindow(
                board.overlay { BoardProcessesSheetHost(state: state, measure: scene == .boardProcessesMemory ? .memory : .cpu, initial: initial) }
                    .ignoresSafeArea(.container, edges: .top).environment(\.colorScheme, .dark),
                size: size, to: url, pageScrolls: true)
        }
        print("Rendered \(scene.rawValue) to \(url.path)")
    }

    @MainActor private static func tableState(_ scene: SnapshotScene, markers: URL) async throws -> AppState {
        switch scene {
        case .boardProcessesFirst, .boardProcessesUnavailable:
            // Nothing read yet: the first sample is on its way (`Collecting…`); once a read failed, the list cannot be read (`Unavailable`).
            let state = AppState(processEngine: BoardProcessesFailingEngine(), markerDirectory: markers, cleanDefaults: cleanDefaults)
            if scene == .boardProcessesUnavailable {
                state.requestRefresh()
                try await Task.sleep(for: .milliseconds(600))
            }
            return state
        case .boardProcessesWorst: return try await NewLookPageFixture.state(hot: true, worst: true)
        default: return try await NewLookPageFixture.state(hot: false)
        }
    }
}

/// A process engine that reads nothing: no list, no usage and no sample, as before the first read.
private struct BoardProcessesFailingEngine: ProcessEngine {
    func list() async throws -> FfiProcessSnapshot { throw FfiError.Io(detail: "Nothing has been read yet.") }
    func detail(_ identity: ProcessIdentity) async throws -> FfiProcessDetail { throw FfiError.Io(detail: "Nothing has been read yet.") }
    func listeners() async throws -> FfiListeners { throw FfiError.Io(detail: "Nothing has been read yet.") }
}

/// Invented processes for the level scenes, in the shape of the render's: Chrome's renderers, GPU and extensions, a protected
/// WindowServer, a fold of one helper and an agent session's tree.
enum BoardProcessesFixture {
    static let mebibyte: Double = 1_048_576
    static let totalMemory: UInt64 = 16 << 30
    static let cores = 12

    @MainActor static func level(_ scene: Main.SnapshotScene) -> some View {
        switch scene {
        case .boardProcessesSession: return sessionLevel()
        case .boardProcessesFold: return app(fold, measure: .memory)
        case .boardProcessesRefused: return app(windowServer, measure: .memory)
        case .boardProcessesEnded: return app(chrome, measure: .memory, live: [])
        case .boardProcessesDetailMemory: return app(chrome, measure: .memory, open: [.kind(.tabs)])
        default: return app(chrome, measure: .cpu, open: [.kind(.tabs)], ports: [9222])
        }
    }

    @MainActor private static func app(_ group: AppGroup, measure: BoardPopoverKind, live: [FfiProcessInfo]? = nil,
                                       open: Set<ProcessKindGroup.Key> = [], ports: [UInt16] = []) -> AnyView {
        let page: PopoverLead = measure == .cpu ? .cpu : .memory
        let live = live ?? group.members
        let cpu = series(now: group.cpuPercent ?? 0, peak: (group.cpuPercent ?? 0) * 2.4)
        let memory = growth(to: Double(group.memoryBytes ?? 0), by: 8 * mebibyte)
        let panel = StatsDetailPanelModel.make(opened: group, current: group, page: page, cpu: cpu, memory: memory, totalMemory: totalMemory,
                                               ports: ports, live: live)
        let roles = Dictionary(group.members.map { ($0.identity, $0.role) }, uniquingKeysWith: { first, _ in first })
        let model = ProcessDetailClustersModel.app(panel, group: group, roles: roles, cpu: cpu, memory: memory, totalMemory: totalMemory,
                                                   browser: group.id == chrome.id, cores: cores)
        let readings = Dictionary(group.members.map { ($0.identity, $0) }, uniquingKeysWith: { first, _ in first })
        let level = BoardProcessesLevel(model: model, readings: readings, measure: measure, crumb: group.name)
        return AnyView(BoardProcessesLevelView(level: level, trail: [], ports: model.ports, cpuSeries: cpu, initiallyOpen: open))
    }

    @MainActor private static func sessionLevel() -> AnyView {
        let session = Self.session
        let now = Date(timeIntervalSince1970: TimeInterval(session.root.startTime) + 72 * 60)
        let panel = AgentsDetailPanelModel.session(session, ports: [3000], ended: false, branch: "fix/detail-panel", now: now,
                                                   limit: PopoverLimit(name: "Claude 5-hour", percentLeft: 62), parent: nil, live: session.members)
        let model = ProcessDetailClustersModel.session(panel, session: session, live: session.members, totalMemory: totalMemory)
        let readings = Dictionary(session.members.map { ($0.identity, $0) }, uniquingKeysWith: { first, _ in first })
        let level = BoardProcessesLevel(model: model, readings: readings, measure: .cpu, crumb: "\(session.tool.displayName) · \(session.label)")
        return AnyView(BoardProcessesLevelView(level: level, trail: [], ports: model.ports, cpuSeries: series(now: 38, peak: 96)))
    }

    private static func process(_ pid: UInt32, _ name: String, megabytes: Double, cpu: Float, role: FfiProcessRole? = nil, parent: UInt32 = 1,
                                path: String? = nil, responsible: UInt32? = nil, refusal: FfiRefusal? = nil) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name, user: "me", isCurrentUser: true, parentPid: parent, startTime: 1_800_000_000 + UInt64(pid),
                       cpuPercent: cpu, cpuMeasured: true, memoryBytes: UInt64(megabytes * mebibyte), executablePath: path,
                       cpuTimeNs: UInt64(cpu * 72) * 1_000_000_000, responsiblePid: responsible,
                       responsibleStartTime: responsible.map { 1_800_000_000 + UInt64($0) }, role: role, refusal: refusal)
    }

    private static let chromeBundle = "/Applications/Google Chrome.app"
    private static let chromeRows: [FfiProcessInfo] = {
        let helper = "\(chromeBundle)/Contents/Frameworks/Google Chrome Framework.framework/Helpers/Google Chrome Helper (Renderer).app"
        let renderer = "Google Chrome Helper (Renderer)", plain = "Google Chrome Helper"
        var rows = [process(812, "Google Chrome", megabytes: 420, cpu: 3.1, path: "\(chromeBundle)/Contents/MacOS/Google Chrome")]
        let tabs: [(Double, Float, UInt32)] = [(610, 2.4, 1290), (390, 1.2, 1402), (140, 0.2, 1517), (210, 0.9, 1530), (96, 0.1, 1544), (180, 0.6, 1551)]
        rows += tabs.map { process($0.2, renderer, megabytes: $0.0, cpu: $0.1, role: .renderer, parent: 812, path: helper) }
        rows += [process(845, "Google Chrome Helper (GPU)", megabytes: 280, cpu: 1.9, role: .gpu, parent: 812, path: helper),
                 process(851, plain, megabytes: 96, cpu: 0.4, role: .network, parent: 812, path: helper),
                 process(852, plain, megabytes: 60, cpu: 0.1, role: .storage, parent: 812, path: helper),
                 process(860, renderer, megabytes: 180, cpu: 0.4, role: .extensionRenderer, parent: 812, path: helper),
                 process(861, renderer, megabytes: 110, cpu: 0.2, role: .extensionRenderer, parent: 812, path: helper)]
        return rows
    }()
    static let chrome = AppGroup(id: "app:\(chromeBundle)", name: "Google Chrome", bundlePath: chromeBundle, members: chromeRows)

    static let windowServer = AppGroup(
        id: "process:WindowServer", name: "WindowServer", bundlePath: nil,
        members: [process(148, "WindowServer", megabytes: 410, cpu: 9,
                          path: "/System/Library/PrivateFrameworks/SkyLight.framework/Resources/WindowServer", refusal: .systemProcess)])

    static let fold: AppGroup = {
        let rows = (0..<12).map { index in
            process(41_200 + UInt32(index) * 37, "mdworker_shared", megabytes: 30 - Double(index) * 2, cpu: max(0, 2.2 - Float(index) * 0.3),
                    path: "/System/Library/Frameworks/CoreServices.framework/Frameworks/Metadata.framework/Versions/A/Support/mdworker_shared")
        }
        return AppGroup(id: "folded:mdworker_shared", name: "mdworker_shared", bundlePath: nil, members: rows, folded: rows.count)
    }()

    static let session: AgentSession = {
        let tree: [(String, Double, Float, UInt32)] = [("claude", 420, 4, 1), ("node", 210, 2, 52_010), ("zsh", 4, 0, 52_010),
                                                       ("swift-build", 380, 22, 52_024), ("swift-frontend", 520, 9, 52_031),
                                                       ("swift-frontend", 400, 1, 52_031), ("next-server", 300, 0.2, 52_010)]
        let rows = tree.enumerated().map { index, item in
            process(52_010 + UInt32(index) * 7, item.0, megabytes: item.1, cpu: item.2, parent: item.3, path: "/usr/local/bin/\(item.0)")
        }
        return AgentSession(id: "claude:52010", tool: .claudeCode, root: rows[0].identity, folder: "tinysift", directory: "/Users/me/Projects/tinysift",
                            label: "tinysift", usage: AppGroup(id: "session:claude:52010", name: "tinysift", bundlePath: nil, members: rows))
    }()

    private static let samples = 60
    private static let step: TimeInterval = 5

    static func growth(to end: Double, by change: Double) -> ResourceSeries {
        series { index in end - change + change * Double(index) / Double(samples - 1) }
    }

    static func series(now: Double, peak: Double) -> ResourceSeries {
        series { index in index == samples - 1 ? now : index == 22 ? peak : now * (0.6 + 0.8 * abs(sin(Double(index) * 0.9))) }
    }

    private static func series(_ value: (Int) -> Double) -> ResourceSeries {
        var series = ResourceSeries()
        let last = Date()
        for index in 0..<samples { series.append(value(index), at: last.addingTimeInterval(-Double(samples - 1 - index) * step)) }
        return series
    }
}
#endif

#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// Scenes for the detail panel in four clusters (A1, A7), on sample data in the shape
/// of the mock's presets (`mock/index.html`): Chrome on Memory, its tabs group open, VS Code on CPU, Safari, Chrome ended, a protected
/// process, a `×12` fold, an agent session and a line mid-drag. Nothing reads the Mac.
extension Main {
    static let processDetailClustersScenes: Set<SnapshotScene> = [
        .processDetailChrome, .processDetailChromeOpen, .processDetailCodeCPU, .processDetailSafari, .processDetailEnded,
        .processDetailProtected, .processDetailFold, .processDetailSession, .processDetailDrag, .processDetailDragRefused,
        .processDetailCPUWorst,
    ]

    @MainActor static func renderProcessDetailClusters(_ scene: SnapshotScene, to url: URL) async throws {
        try await render(ProcessDetailClustersScene(scene: scene),
                         size: NSSize(width: StatsDetailPanelLayout.width + Theme.Space.s6 * 2, height: ProcessDetailClustersFixture.height + Theme.Space.s6 * 2),
                         to: url)
    }
}

private struct ProcessDetailClustersScene: View {
    let scene: Main.SnapshotScene

    var body: some View {
        Group {
            switch scene {
            case .processDetailSession: session
            case .processDetailCodeCPU:
                app(ProcessDetailClustersFixture.code, page: .cpu, browser: false, ports: [5173, 9229, 24678], change: -120)
            case .processDetailCPUWorst:
                // UR-C5 worst case: a very long name and a figure of four digits, whose share of the Mac is the 100% ceiling.
                app(ProcessDetailClustersFixture.worstCPU, page: .cpu, browser: false, ports: [5173], change: -120)
            case .processDetailSafari: app(ProcessDetailClustersFixture.safari, page: .memory, browser: true, change: 4)
            case .processDetailProtected: app(ProcessDetailClustersFixture.windowServer, page: .memory, browser: false, change: 0)
            case .processDetailFold: app(ProcessDetailClustersFixture.fold, page: .memory, browser: false, change: 1)
            case .processDetailEnded: app(ProcessDetailClustersFixture.chrome, page: .memory, browser: true, change: 36, live: [])
            case .processDetailChromeOpen:
                app(ProcessDetailClustersFixture.chrome, page: .memory, browser: true, change: 36, open: [.kind(.tabs)])
            case .processDetailDrag:
                app(ProcessDetailClustersFixture.chrome, page: .memory, browser: true, change: 36)
                    .environment(\.quitDrop, ProcessDetailClustersFixture.dragContext)
            case .processDetailDragRefused:
                app(ProcessDetailClustersFixture.windowServer, page: .memory, browser: false, change: 0)
                    .environment(\.quitDrop, ProcessDetailClustersFixture.refusedDragContext)
            default: app(ProcessDetailClustersFixture.chrome, page: .memory, browser: true, change: 36)
            }
        }
        .frame(height: ProcessDetailClustersFixture.height)
        .padding(Theme.Space.s6).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading).background(Theme.Look.page)
    }

    private func app(_ group: AppGroup, page: PopoverLead, browser: Bool, ports: [UInt16] = [], change: Double,
                     live: [FfiProcessInfo]? = nil, open: Set<ProcessKindGroup.Key> = []) -> some View {
        let live = live ?? group.members
        let cpu = ProcessDetailClustersFixture.series(now: group.cpuPercent ?? 0, peak: ProcessDetailClustersFixture.peak(group))
        let memory = ProcessDetailClustersFixture.growth(to: Double(group.memoryBytes ?? 0), by: change * ProcessDetailClustersFixture.mebibyte)
        let panel = StatsDetailPanelModel.make(opened: group, current: group, page: page, cpu: cpu, memory: memory,
                                               totalMemory: ProcessDetailClustersFixture.totalMemory, ports: ports, live: live)
        let roles = Dictionary(group.members.map { ($0.identity, $0.role) }, uniquingKeysWith: { first, _ in first })
        let model = ProcessDetailClustersModel.app(panel, group: group, roles: roles, cpu: cpu, memory: memory,
                                                   totalMemory: ProcessDetailClustersFixture.totalMemory, browser: browser,
                                                   cores: ProcessDetailClustersFixture.cores)
        return ProcessDetailClustersView(model: model, cpuSeries: cpu, initiallyOpen: open, perform: { _ in }, performLine: { _, _ in },
                                         onClose: {})
    }

    private var session: some View {
        let session = ProcessDetailClustersFixture.session
        let now = Date(timeIntervalSince1970: TimeInterval(session.root.startTime) + 72 * 60)
        let panel = AgentsDetailPanelModel.session(session, ports: [3000], ended: false, branch: "fix/detail-panel", now: now,
                                                   limit: PopoverLimit(name: "Claude 5-hour", percentLeft: 62), parent: nil, live: session.members)
        let model = ProcessDetailClustersModel.session(panel, session: session, live: session.members,
                                                       totalMemory: ProcessDetailClustersFixture.totalMemory)
        return ProcessDetailClustersView(model: model, cpuSeries: ProcessDetailClustersFixture.series(now: 38, peak: 96), perform: { _ in },
                                         performLine: { _, _ in }, onClose: {})
    }
}

private enum ProcessDetailClustersFixture {
    static let mebibyte: Double = 1_048_576
    static let totalMemory: UInt64 = 24 << 30
    /// The mock's Mac: 12 cores, so 150 % of one core reads `12,5% of this Mac`.
    static let cores = 12
    /// The mock's panel height.
    static let height: CGFloat = 713

    private static func process(_ pid: UInt32, _ name: String, gigabytes: Double, cpu: Float, role: FfiProcessRole? = nil, parent: UInt32 = 1,
                                path: String? = nil, responsible: UInt32? = nil, refusal: FfiRefusal? = nil) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name, user: "me", isCurrentUser: true, parentPid: parent, startTime: 1_800_000_000 + UInt64(pid),
                       cpuPercent: cpu, cpuMeasured: true, memoryBytes: UInt64(gigabytes * 1_024 * mebibyte), executablePath: path,
                       cpuTimeNs: UInt64(cpu * 72) * 1_000_000_000, responsiblePid: responsible,
                       responsibleStartTime: responsible.map { 1_800_000_000 + UInt64($0) }, role: role, refusal: refusal)
    }

    // MARK: Chrome · 47 processes (the mock's `chrome()`)

    private static let chromeBundle = "/Applications/Google Chrome.app"
    private static let chromeRows: [FfiProcessInfo] = {
        let helper = "\(chromeBundle)/Contents/Frameworks/Google Chrome Framework.framework/Helpers/Google Chrome Helper (Renderer).app"
        let renderer = "Google Chrome Helper (Renderer)", aperitif = "Google Chrome Helper"
        var rows = [process(647, "Google Chrome", gigabytes: 0.41, cpu: 3.1, path: "\(chromeBundle)/Contents/MacOS/Google Chrome")]
        let tabs: [(Double, Float, UInt32)] = [(0.8, 4.1, 16_387), (0.7, 3.2, 21_076), (0.4, 1.4, 22_310), (0.4, 0.9, 22_480), (0.3, 0.6, 23_002),
                                               (0.3, 0.4, 23_118), (0.2, 0.2, 23_540)]
        rows += tabs.map { process($0.2, renderer, gigabytes: $0.0, cpu: $0.1, role: .renderer, parent: 647, path: helper) }
        rows += (0..<26).map { index in
            process(30_000 + UInt32(index) * 13, renderer, gigabytes: 0.015 + Double(index % 7) * 0.008, cpu: Float(index % 4) * 0.07,
                    role: .renderer, parent: 647, path: helper)
        }
        rows += [(0.18, 0.4), (0.11, 0.2), (0.06, 0.1)].enumerated().map { index, figures in
            process(31_000 + UInt32(index), renderer, gigabytes: figures.0, cpu: Float(figures.1), role: .extensionRenderer, parent: 647, path: helper)
        }
        let services: [(UInt32, Double, Float, FfiProcessRole)] = [(700, 0.36, 7.6, .gpu), (701, 0.08, 0.6, .network), (702, 0.05, 0.1, .storage),
                                                                   (703, 0.02, 0.3, .audioVideo), (704, 0.03, 0.2, .audioVideo)]
        rows += services.map { process($0.0, aperitif, gigabytes: $0.1, cpu: $0.2, role: $0.3, parent: 647, path: helper) }
        rows.append(process(900, "VTDecoderXPCService", gigabytes: 0.2, cpu: 2.4, role: .videoDecoder,
                            path: "/System/Library/Frameworks/VideoToolbox.framework/XPC/VTDecoderXPCService", responsible: 647))
        rows += (0..<4).map { process(710 + UInt32($0), "chrome_crashpad_handler", gigabytes: 0.003, cpu: 0, parent: 647, path: helper) }
        return rows
    }()
    static let chrome = AppGroup(id: "app:\(chromeBundle)", name: "Google Chrome", bundlePath: chromeBundle, members: chromeRows)

    // MARK: Safari (the mock's `safari()`)

    private static let safariBundle = "/Applications/Safari.app"
    static let safari: AppGroup = {
        let webKit = "/System/Library/Frameworks/WebKit.framework/Versions/A/XPCServices"
        var rows = [process(901, "Safari", gigabytes: 0.3, cpu: 1.8, path: "\(safariBundle)/Contents/MacOS/Safari")]
        rows += [0.6, 0.5, 0.34, 0.3, 0.22, 0.18, 0.12, 0.1, 0.08, 0.06, 0.05, 0.03, 0.02, 0.02].enumerated().map { index, gigabytes in
            process(4_100 + UInt32(index) * 7, "com.apple.WebKit.WebContent", gigabytes: gigabytes, cpu: Float(gigabytes * 4), role: .webContent,
                    path: "\(webKit)/com.apple.WebKit.WebContent.xpc", responsible: 901)
        }
        rows += [process(4_300, "com.apple.WebKit.GPU", gigabytes: 0.25, cpu: 4.2, role: .webGpu, path: "\(webKit)/com.apple.WebKit.GPU.xpc", responsible: 901),
                 process(4_301, "com.apple.WebKit.Networking", gigabytes: 0.09, cpu: 0.4, role: .webNetworking,
                         path: "\(webKit)/com.apple.WebKit.Networking.xpc", responsible: 901),
                 process(4_302, "com.apple.Safari.SafeBrowsing.Service", gigabytes: 0.02, cpu: 0, responsible: 901)]
        return AppGroup(id: "app:\(safariBundle)", name: "Safari", bundlePath: safariBundle, members: rows)
    }()

    // MARK: VS Code · long name, ports (the mock's `vscode()`)

    private static let codeBundle = "/Applications/Visual Studio Code - Insiders.app"
    static let code: AppGroup = {
        let helper = "\(codeBundle)/Contents/Frameworks/Code - Insiders Helper.app/Contents/MacOS/Code - Insiders Helper"
        let rows = [
            process(30_390, "Code - Insiders", gigabytes: 0.07, cpu: 1.2, path: "\(codeBundle)/Contents/MacOS/Electron"),
            process(30_401, "Code - Insiders Helper (Renderer)", gigabytes: 0.6, cpu: 8, role: .renderer, parent: 30_390, path: helper),
            process(30_412, "Code - Insiders Helper", gigabytes: 0.9, cpu: 24, role: .utility, parent: 30_390, path: helper),
            process(30_418, "Code - Insiders Helper", gigabytes: 0.3, cpu: 6, role: .utility, parent: 30_390, path: helper),
            process(30_419, "Code - Insiders Helper", gigabytes: 0.05, cpu: 0.2, role: .utility, parent: 30_390, path: helper),
            process(30_399, "Code - Insiders Helper", gigabytes: 0.1, cpu: 0.4, role: .gpu, parent: 30_390, path: helper),
            process(30_400, "Code - Insiders Helper", gigabytes: 0.03, cpu: 0.1, role: .network, parent: 30_390, path: helper),
            process(30_455, "typescript-language-server-with-a-very-long-name", gigabytes: 0.2, cpu: 1.4, parent: 30_412,
                    path: "/usr/local/bin/typescript-language-server", responsible: 30_390),
            process(30_460, "copilot-runtime", gigabytes: 0.01, cpu: 0.1, parent: 30_412, path: "/usr/local/bin/copilot-runtime", responsible: 30_390),
        ]
        return AppGroup(id: "app:\(codeBundle)", name: "Visual Studio Code — Insiders", bundlePath: codeBundle, members: rows)
    }()

    /// The worst case of the CPU scale (UR-C5): a name that cannot fit the header and 1,780 % of one core (past 100 % of the Mac).
    static let worstCPU: AppGroup = {
        let bundle = "/Applications/Visual Studio Code - Insiders.app"
        let rows = [
            process(31_000, "Code - Insiders", gigabytes: 0.4, cpu: 880, path: "\(bundle)/Contents/MacOS/Electron"),
            process(31_010, "Code - Insiders Helper", gigabytes: 0.9, cpu: 900, role: .utility, parent: 31_000, path: "\(bundle)/Helper"),
        ]
        return AppGroup(id: "app:\(bundle)-worst", name: "Visual Studio Code — Insiders, Extension Development Host for the Marketing Site Redesign",
                        bundlePath: bundle, members: rows)
    }()

    // MARK: A protected process, a fold, a session

    static let windowServer = AppGroup(
        id: "process:WindowServer", name: "WindowServer", bundlePath: nil,
        members: [process(148, "WindowServer", gigabytes: 0.62, cpu: 9,
                          path: "/System/Library/PrivateFrameworks/SkyLight.framework/Resources/WindowServer", refusal: .systemProcess)])

    static let fold: AppGroup = {
        let rows = (0..<12).map { index in
            process(41_200 + UInt32(index) * 37, "mdworker_shared", gigabytes: 0.03 - Double(index) * 0.002, cpu: max(0, 2.2 - Float(index) * 0.3),
                    path: "/System/Library/Frameworks/CoreServices.framework/Frameworks/Metadata.framework/Versions/A/Support/mdworker_shared")
        }
        return AppGroup(id: "folded:mdworker_shared", name: "mdworker_shared", bundlePath: nil, members: rows, folded: rows.count)
    }()

    static let session: AgentSession = {
        let tree: [(String, Double, Float, UInt32)] = [("claude", 0.42, 4, 1), ("node", 0.21, 2, 52_010), ("zsh", 0.004, 0, 52_010),
                                                       ("swift-build", 0.38, 22, 52_024), ("swift-frontend", 0.52, 9, 52_031),
                                                       ("swift-frontend", 0.4, 1, 52_031), ("next-server", 0.3, 0.2, 52_010)]
        let rows = tree.enumerated().map { index, item in
            process(52_010 + UInt32(index) * 7, item.0, gigabytes: item.1, cpu: item.2, parent: item.3, path: "/usr/local/bin/\(item.0)")
        }
        return AgentSession(id: "claude:52010", tool: .claudeCode, root: rows[0].identity, folder: "tinysift", directory: "/Users/me/Projects/tinysift",
                            label: "tinysift", usage: AppGroup(id: "session:claude:52010", name: "tinysift", bundlePath: nil, members: rows))
    }()

    /// A renderer of Chrome mid-drag, so the zone shows above the action bar (SP89, A7).
    @MainActor static var dragContext: QuitDropContext? {
        guard let line = chromeRows.first(where: { $0.pid == 16_387 }) else { return nil }
        return QuitDropContext(drag: QuitDragState(active: .line(line.identity)),
                               zone: { DropToQuit.zone(for: $0, groups: [chrome], live: chromeRows) }, ask: { _ in })
    }

    /// WindowServer's tile mid-drag: core refuses it, so the zone says so without the red.
    @MainActor static var refusedDragContext: QuitDropContext {
        QuitDropContext(drag: QuitDragState(active: .tile(windowServer.id)),
                        zone: { DropToQuit.zone(for: $0, groups: [windowServer], live: windowServer.members) }, ask: { _ in })
    }

    // MARK: Series

    /// The mock's `peak`: the five-minute peak of the group's CPU.
    static func peak(_ group: AppGroup) -> Double {
        switch group.id {
        case chrome.id: 87
        case code.id: 118
        case worstCPU.id: 2_100
        case safari.id: 34
        case windowServer.id: 22
        default: 31
        }
    }

    /// The samples a scene's series holds: five minutes at `step`, within `ResourceSeries.capacity`.
    private static let samples = 60
    private static let step: TimeInterval = 5

    /// Five minutes ending at `end` bytes, `by` bytes up (or down) over the whole stretch.
    static func growth(to end: Double, by change: Double) -> ResourceSeries {
        series { index in end - change + change * Double(index) / Double(samples - 1) }
    }

    /// Five minutes around `now`, one spike to `peak` a third of the way in (the mock's `strip`).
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

import Foundation
import TinyEngine

/// The detail panel's rules (PO1, PO2, PO5, SP87-SP91, AC-S23): a line's action reaches that
/// PID only, a fold's Quit all covers exactly its members as they stood, a process core refuses offers no quit, and the panel stays
/// bound to the PID plus start time it opened on.
@MainActor enum StatsDetailPanelTests {
    static func run() async throws {
        try aLineActionTargetsItsPIDOnly()
        try await aFoldsQuitAllCoversExactlyItsMembers()
        try aRefusedProcessOffersNoQuit()
        try thePanelStaysBoundToItsProcessAndSaysEnded()
        try theBarAndLinesFollowTheSpec()
        print("PASS: 5 detail panel checks (line action reaches its PID only, Quit all covers the fold, refused offers Copy PID, bound and ended, bar and lines)")
    }

    // MARK: Fixtures

    private static let mebibyte: UInt64 = 1 << 20
    private static let chromePath = "/Applications/Google Chrome.app"

    private static func process(_ pid: UInt32, _ name: String, parent: UInt32 = 1, cpu: Float? = 1, memory: UInt64 = 100 * mebibyte,
                                path: String? = nil, refusal: FfiRefusal? = nil, responsible: UInt32? = nil) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name, user: "me", isCurrentUser: true, parentPid: parent, startTime: 1_000 + UInt64(pid), cpuPercent: cpu,
                       cpuMeasured: cpu != nil, memoryBytes: memory, executablePath: path,
                       responsiblePid: responsible, responsibleStartTime: responsible.map { 1_000 + UInt64($0) }, refusal: refusal)
    }

    /// Chrome: the app's process, a GPU and a renderer helper inside its bundle, and a video decoder macOS runs for it.
    private static var chromeRows: [FfiProcessInfo] {
        let inside = "\(chromePath)/Contents/MacOS/Google Chrome"
        return [process(812, "Google Chrome", cpu: 5, path: inside),
                process(820, "Google Chrome Helper (GPU)", parent: 812, cpu: 14, path: "\(chromePath)/Contents/Frameworks/Helper.app/Contents/MacOS/Helper"),
                process(830, "Google Chrome Helper (Renderer)", parent: 812, cpu: 9, path: "\(chromePath)/Contents/Frameworks/Helper.app/Contents/MacOS/Helper"),
                process(900, "VTDecoderXPCService", parent: 1, cpu: 3, path: "/System/Library/Frameworks/VideoToolbox.framework/XPC/VTDecoderXPCService",
                        responsible: 812)]
    }

    private static func chrome(_ rows: [FfiProcessInfo]) -> AppGroup {
        AppGroup(id: "app:\(chromePath)", name: "Google Chrome", bundlePath: chromePath, members: rows)
    }

    /// Three same-name workers folded into one tile (`×3`), none with a bundle.
    private static func workerRows() -> [FfiProcessInfo] {
        [process(300, "mdworker_shared", cpu: 2), process(301, "mdworker_shared", cpu: 1), process(302, "mdworker_shared", cpu: 0.5)]
    }

    private static func fold(_ rows: [FfiProcessInfo]) -> AppGroup {
        AppGroup(id: "folded:mdworker_shared", name: "mdworker_shared", bundlePath: nil, members: rows, folded: rows.count)
    }

    private static func make(_ group: AppGroup, live: [FfiProcessInfo], page: PopoverLead = .cpu, current: AppGroup? = nil) -> StatsDetailPanelModel {
        StatsDetailPanelModel.make(opened: group, current: current ?? group, page: page, cpu: nil, memory: nil, totalMemory: 64 << 30, ports: [], live: live)
    }

    private static func state(_ rows: [FfiProcessInfo]) -> AppState {
        let state = AppState(markerDirectory: FileManager.default.temporaryDirectory.appendingPathComponent("tiny-checks-\(UUID().uuidString)"))
        state.apply(FfiProcessSnapshot(processes: rows, sampledAt: 100, cpuMeasured: true, systemUsage: FfiSystemUsage(
            cpuPercent: 38, cpuWarmingUp: false, memoryUsedBytes: 1, memoryTotalBytes: 2, memoryAppsBytes: nil, memoryWiredBytes: nil,
            memoryCompressedBytes: nil, cpuCores: [10, 20], cpuBrand: nil, logicalCores: 12,
            loadAverage: FfiLoadAverage(one: 6, five: 5, fifteen: 4), swapUsedBytes: nil, swapTotalBytes: nil, memoryPressure: .normal,
            network: nil, networkWarmingUp: false)))
        return state
    }

    private static func require<T>(_ value: T?, _ message: String) throws -> T {
        guard let value else { throw CheckFailure(message: message) }
        return value
    }

    // MARK: Checks

    private static func aLineActionTargetsItsPIDOnly() throws {
        let rows = chromeRows
        let probe = state(rows)
        let model = make(chrome(rows), live: rows)
        let gpu = try require(model.lines.first { $0.pid == 820 }, "the GPU helper has a line")
        try check(gpu.actions == [.quit, .forceQuit, .copyPID], "a helper's line offers Quit, Force Quit and Copy PID")
        let target = try require(rows.first { $0.pid == 820 }, "the GPU helper is a process")
        StatsDetailActions.perform(.quit, line: gpu, state: probe)
        try check(probe.actions.pending?.target == .process(target, .graceful) && probe.actions.running == nil && probe.actions.notice == nil,
                  "Quit on a line asks about that PID only, and sends nothing")
        probe.actions.cancel()
        StatsDetailActions.perform(.forceQuit, line: gpu, state: probe)
        try check(probe.actions.pending?.target == .process(target, .force), "Force Quit on a line asks about that PID only")
        probe.actions.cancel()
        // A line whose PID was renumbered (same PID, other start time) is not the process it named: nothing is asked.
        let renumbered = StatsDetailLine(identity: ProcessIdentity(pid: 820, startTime: gpu.identity.startTime + 1), name: gpu.name, pid: 820,
                                         figure: gpu.figure, isHelper: false, isApp: false, refusal: nil, isLive: true, actions: gpu.actions)
        StatsDetailActions.perform(.quit, line: renumbered, state: probe)
        try check(probe.actions.pending == nil && probe.actions.notice == nil, "a renumbered line receives no action")
    }

    private static func aFoldsQuitAllCoversExactlyItsMembers() async throws {
        let rows = workerRows()
        let group = fold(rows)
        let model = make(group, live: rows)
        try check(model.foldCount == 3 && model.title == "mdworker_shared" && model.kind == "Background · 3 processes", "a fold names its count")
        try check(model.strong == [.forceQuitAll(3), .quitAll(3)] && model.strong.map(\.title) == ["Force Quit all 3", "Quit all 3"],
                  "a fold has Quit all N and Force Quit all N")
        try check(model.lines.count == 3, "each process of a fold also has its own line")
        let request = try require(StatsDetailActions.foldRequest(group, kind: .graceful, live: rows), "a fold asks once")
        guard case .group(let asked, .graceful) = request.target else { throw CheckFailure(message: "Quit all carries the fold's members") }
        try check(asked.map(\.pid) == [300, 301, 302] && request.title == "Quit all 3 “mdworker_shared”?" && request.message.contains("300, 301, 302"),
                  "the confirmation names the fold, the count and exactly its members")
        let force = try require(StatsDetailActions.foldRequest(group, kind: .force, live: rows), "Force Quit all asks")
        try check(force.isDestructive && !request.isDestructive && force.title == "Force Quit all 3 “mdworker_shared”?", "Force Quit all is its own destructive ask")
        // A member that ended is not asked; one that joined after the ask is not either, because the list was copied when asked.
        let later = rows.dropLast() + [process(303, "mdworker_shared")]
        guard case .group(let fewer, _)? = StatsDetailActions.foldRequest(group, kind: .graceful, live: Array(later))?.target else {
            throw CheckFailure(message: "the fold still asks")
        }
        try check(fewer.map(\.pid) == [300, 301], "a member that ended is left out, one that joined is not added")
        // Confirmed once, every copied member is signalled once, gracefully, and nothing else.
        let recorder = Recorder(result: .exited)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-checks-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let actions = ActionState(terminate: recorder.terminate, quitApp: { _ in .exited }, marker: InFlightMarker(directory: directory))
        actions.request(request)
        try check(actions.pending?.id == request.id && recorder.calls.isEmpty, "Quit all asks once and sends nothing before the answer")
        await actions.confirm(request)?.value
        try check(recorder.calls.map(\.0.pid) == [300, 301, 302] && recorder.calls.allSatisfy { $0.1 == .graceful },
                  "confirming Quit all signals each member once, gracefully")
        try check(actions.notice?.tone == .success, "all of them exiting reads as success")
    }

    private static func aRefusedProcessOffersNoQuit() throws {
        var rows = chromeRows
        rows[1] = process(820, "Google Chrome Helper (GPU)", parent: 812, cpu: 14, refusal: .otherUser)
        let probe = state(rows)
        let model = make(chrome(rows), live: rows)
        let refused = try require(model.lines.first { $0.pid == 820 }, "the refused process has a line")
        try check(refused.actions == [.copyPID] && refused.refusal == ActionCopy.refusal(.otherUser), "a refused line offers Copy PID only, and says why")
        StatsDetailActions.perform(.quit, line: refused, state: probe)
        try check(probe.actions.pending == nil, "a Quit that reaches a refused line asks nothing")
        try check(probe.actions.notice?.text == ActionCopy.refusal(.otherUser), "it says why instead")
        let system = [process(1, "launchd", refusal: .systemProcess)]
        let alone = make(AppGroup(id: "process:1:1001", name: "launchd", bundlePath: nil, members: system), live: system)
        try check(alone.strong.isEmpty && alone.lines.first?.actions == [.copyPID], "a refused tile has no Quit or Force Quit")
        // A fold reaches only the members core allows.
        let mixed = workerRows() + [process(303, "mdworker_shared", refusal: .systemProcess)]
        guard case .group(let allowed, _)? = StatsDetailActions.foldRequest(fold(mixed), kind: .graceful, live: mixed)?.target else {
            throw CheckFailure(message: "a fold with one refused member still asks about the others")
        }
        try check(allowed.map(\.pid) == [300, 301, 302], "Quit all leaves a refused member out")
        try check(make(fold(mixed), live: mixed).strong == [.forceQuitAll(3), .quitAll(3)], "and its label counts only those it reaches")
    }

    private static func thePanelStaysBoundToItsProcessAndSaysEnded() throws {
        let rows = chromeRows
        let group = chrome(rows)
        let live = make(group, live: rows)
        try check(live.bound == ProcessIdentity(pid: 812, startTime: 1_812) && !live.ended && !live.strong.isEmpty, "bound to its oldest process, offering actions")
        // The process ended: the same PID with another start time is not it.
        let reused = rows.map { $0.pid == 812 ? $0.with(startTime: $0.startTime + 5) : $0 }
        let reusedModel = make(group, live: reused)
        try check(reusedModel.ended && reusedModel.strong.isEmpty && reusedModel.quiet.isEmpty, "a renumbered PID is an ended panel with no action")
        try check(reusedModel.lines.allSatisfy { $0.actions.isEmpty }, "its lines offer no action either")
        try check(StatsDetailPanelModel.endedNote == "This process has ended.", "the panel says so")
        let gone = make(group, live: [])
        try check(gone.ended && gone.content.actions == .none, "no process at all is ended too")
        let probe = state(reused)
        StatsDetailActions.perform(.quit, opened: group, current: nil, state: probe)
        StatsDetailActions.perform(.forceQuit, opened: group, current: nil, state: probe)
        try check(probe.actions.pending == nil, "Quit and Force Quit for an ended panel ask nothing")
    }

    private static func theBarAndLinesFollowTheSpec() throws {
        let rows = chromeRows
        let group = chrome(rows)
        let cpu = make(group, live: rows)
        try check(cpu.strong == [.forceQuit, .quit] && cpu.quiet == [.revealInFinder], "Reveal in Finder, then Force Quit and Quit: Copy PID lives in a line's ⋯")
        try check(([.revealInFinder, .quit, .forceQuit] as [StatsDetailAction]).allSatisfy { !$0.title.contains("…") }, "no label ends in an ellipsis")
        try check(cpu.lines.map(\.pid) == [820, 830, 812, 900], "CPU lists the busiest process first")
        try check(cpu.lines.first { $0.pid == 812 }?.isApp == true && cpu.lines.first { $0.pid == 812 }?.note == "the app"
                  && cpu.lines.first { $0.pid == 812 }?.actions.isEmpty == true, "the app's own process reads `the app` and has no ⋯")
        try check(cpu.lines.filter(\.isHelper).map(\.pid) == [900], "only a process joined by its responsible process is a helper")
        try check(cpu.content.facts.map(\.label) == ["Path"], "Path only: the process lines show the PID, and there is no Parent")
        try check(cpu.measureHeader == "CPU" && cpu.content.figure == "31" && cpu.content.stats.map(\.label) == ["5-min peak"],
                  "on CPU, CPU leads")
        let ram = make(group, live: rows, page: .memory)
        try check(ram.measureHeader == "Memory" && ["MB", "GB"].contains(ram.content.unit), "on RAM, memory leads")
        try check(ram.content.stats.map(\.label) == ["5 min", "Of RAM"] && ram.content.stats.first?.value == "—", "RAM's change is not invented")
        try check(ram.lines.first?.figure.hasSuffix("MB") == true, "a line's figure is the page's measure")
    }
}

extension FfiProcessInfo {
    fileprivate func with(startTime: UInt64) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name, user: user, isCurrentUser: isCurrentUser, parentPid: parentPid, startTime: startTime,
                       cpuPercent: cpuPercent, cpuMeasured: cpuMeasured, memoryBytes: memoryBytes, executablePath: executablePath, refusal: refusal)
    }
}

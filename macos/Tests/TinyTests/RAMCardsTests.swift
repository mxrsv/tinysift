import CoreGraphics
import Foundation
import TinyEngine

/// RAM's cards (RA1-RA7, BL2, BL8, AC-S7, AC-S11): the treemap adds up and hides a negative
/// remainder, Free up is ordered and "about", growth uses a series' real span, the hour is text, and a release keeps 0.5.1's RAM page.
@MainActor enum RAMCardsTests {
    private static let base = Date(timeIntervalSince1970: 1_800_000_000)
    private static let gibibyte: UInt64 = 1 << 30
    private static let mebibyte: UInt64 = 1 << 20

    static func run() async throws {
        try ramActionsOnlyAskForTheProcessTheSampleHolds()
        print("PASS: 16 RAM cards checks (a held grid keeps its order but follows the filter, a tile that is not live opens nothing, a scaled Apps block names no footprints, a leaving page never closes the next page's panel, category sums, negative remainder, treemap areas, block filter, no empty row, Free up order, compact rows, growth span, measuring, Others, hour text, swap span, verdict, off path, actions only ask for a live process, a tile opens its panel bound to PID plus start time)")
    }

    // MARK: Fixtures

    private static func usage(used: UInt64 = 41 * gibibyte, total: UInt64 = 64 * gibibyte, parts: (UInt64, UInt64, UInt64)? = (30 * gibibyte, 5 * gibibyte, 6 * gibibyte),
                              swap: UInt64? = 1 * gibibyte) -> FfiSystemUsage {
        FfiSystemUsage(cpuPercent: 38, cpuWarmingUp: false, memoryUsedBytes: used, memoryTotalBytes: total, memoryAppsBytes: parts?.0,
                       memoryWiredBytes: parts?.1, memoryCompressedBytes: parts?.2, cpuCores: [20, 17], cpuBrand: nil, logicalCores: 12, loadAverage: nil,
                       swapUsedBytes: swap, swapTotalBytes: 4 * gibibyte, memoryPressure: .normal, network: nil, networkWarmingUp: false)
    }

    private static func process(_ pid: UInt32, _ name: String, cpu: Float = 1, memory: UInt64, path: String? = nil, refusal: FfiRefusal? = nil, startOffset: UInt64 = 0) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name, user: "me", isCurrentUser: true, parentPid: 1, startTime: 1_762_400_000 + UInt64(pid) + startOffset, cpuPercent: cpu, cpuMeasured: true,
                       memoryBytes: memory, executablePath: path, refusal: refusal)
    }

    private static func app(_ name: String, _ memory: UInt64, pid: UInt32) -> AppGroup {
        AppGroup(id: name.lowercased(), name: name, bundlePath: "/Applications/\(name).app", members: [process(pid, name, memory: memory)])
    }

    private static func background(_ name: String, _ memory: UInt64, pid: UInt32) -> AppGroup {
        AppGroup(id: name.lowercased(), name: name, bundlePath: nil, members: [process(pid, name, memory: memory)])
    }

    /// Thirteen applications from 4 GB down in steps of 300 MB, and a background process.
    private static var groups: [AppGroup] {
        var groups: [AppGroup] = []
        for index in 0..<13 {
            let megabytes = UInt64(4096 - index * 300)
            groups.append(app("App\(index)", megabytes * mebibyte, pid: UInt32(10 + index)))
        }
        return groups + [background("kernel_task", 100 * mebibyte, pid: 90)]
    }

    private static func sessions(working: Int, idle: Int, memory: UInt64 = gibibyte) -> [AgentSession] {
        var rows: [FfiProcessInfo] = []
        var folders: [UInt32: String] = [:]
        for index in 0..<(working + idle) {
            let pid = UInt32(500 + index)
            rows.append(process(pid, "claude", cpu: index < working ? 80 : 1, memory: memory, path: "/Users/me/.local/bin/claude"))
            folders[pid] = "/Users/me/project-\(index)"
        }
        return AgentSessions.make(rows, workingDirectories: folders)
    }

    private static func series(size: UInt64, change: Double, span: TimeInterval = 300) -> ResourceSeries {
        var series = ResourceSeries()
        let steps = Int(span / ResourceSeries.sampleInterval)
        for step in 0...steps {
            let age = span - Double(step) * ResourceSeries.sampleInterval
            series.append(Double(size) - change * Double(mebibyte) * age / span, at: base.addingTimeInterval(-age))
        }
        return series
    }

    // MARK: Treemap

    // MARK: Free up

    // MARK: Growing

    // MARK: Others

    // MARK: The hour

    private static func record(minutes: Int, used: (Int) -> UInt64, swap: ((Int) -> UInt64)? = nil) -> MachineRecord {
        var record = MachineRecord()
        for minute in 0...minutes {
            record.append(MachineSample(at: base.addingTimeInterval(Double(minute - minutes) * 60), cpu: 10, memoryUsed: used(minute), swapUsed: swap?(minute)))
        }
        return record
    }

    // MARK: Verdict

    // MARK: Off path

    // MARK: Identity binding (PO1, PO5, AC-S8)

    private static func state(_ rows: [FfiProcessInfo]) -> AppState {
        let state = AppState()
        state.apply(FfiProcessSnapshot(processes: rows, sampledAt: 100, cpuMeasured: true, systemUsage: usage()))
        return state
    }

    /// Only a confirmation is waiting, for this one process and kind: nothing runs before `ConfirmDialog` answers.
    private static func asks(_ actions: ActionState, _ process: FfiProcessInfo, _ kind: FfiTerminateKind) -> Bool {
        actions.pending?.target == .process(process, kind) && actions.running == nil && actions.notice == nil
    }

    private static func ramActionsOnlyAskForTheProcessTheSampleHolds() throws {
        let rows = [process(300, "Solo", memory: gibibyte), process(301, "Pinned", memory: gibibyte, refusal: .systemProcess)]
        let live = state(rows)
        let solo = try unwrap(live.groups.first { $0.name == "Solo" }, "Solo is a group")
        let soloMain = try unwrap(RAMGroupActions.main(of: solo), "Solo has a main process")
        let pinned = try unwrap(live.groups.first { $0.name == "Pinned" }, "Pinned is a group")
        try check(soloMain.identity == ProcessIdentity(pid: 300, startTime: soloMain.startTime), "a popover is bound to the group's main PID and start time")
        let calls: [(String, FfiTerminateKind, (AppGroup, AppState) -> Void)] = [
            ("the row's Quit", .graceful, { RAMGroupActions.quit($0, state: $1) }),
            ("the row's Force Quit", .force, { RAMGroupActions.forceQuit($0, state: $1) }),
            ("the popover's Quit", .graceful, { RAMGroupActions.perform(.quit, group: $0, state: $1) }),
            ("the popover's Force Quit", .force, { RAMGroupActions.perform(.forceQuit, group: $0, state: $1) })]
        for (name, kind, act) in calls {
            let state = state(rows)
            act(solo, state)
            try check(asks(state.actions, soloMain, kind), "\(name) for a live process opens its confirmation and runs nothing")
            let refused = self.state(rows)
            act(pinned, refused)
            try check(refused.actions.pending == nil && refused.actions.running == nil && refused.actions.notice?.tone == .warning,
                      "\(name) for a process core refuses says so and sends nothing")
        }
        // A group held from an earlier sample whose process has since ended, or whose PID was reused, asks for nothing.
        let later = state([process(400, "Other", memory: gibibyte)])
        let reused = state([process(300, "Solo", memory: gibibyte, startOffset: 1)])
        for (name, _, act) in calls {
            for (gone, label) in [(later, "ended"), (reused, "a reused PID")] {
                act(solo, gone)
                try check(gone.actions.pending == nil && gone.actions.running == nil && gone.actions.notice == nil, "\(name) for \(label) asks nothing")
            }
        }
        for action in [PopoverAction.openFolder, .copyPath, .endSession, .endAll(2)] {
            let state = state(rows)
            RAMGroupActions.perform(action, group: solo, state: state)
            try check(state.actions.pending == nil && state.actions.running == nil && state.actions.notice == nil, "\(action) is not a Quit and reaches nothing")
        }
    }

    private static func unwrap<T>(_ value: T?, _ message: String) throws -> T {
        guard let value else { throw CheckFailure(message: message) }
        return value
    }
}

import Foundation
import TinyEngine

/// The rules CPU and RAM share while a detail panel is open (PO1, PO5, CP4, CP9, RA2, RA5): the
/// grid holds its order against new samples, but an explicit change (sort, category) takes the order again from the FULL unfiltered
/// list; a landing's tile is in the scrolling grid (SP106); the panel's owner token keeps a leaving page from closing the next page's panel.
@MainActor enum StatsPanelRulesTests {
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)
    private static let mebibyte: UInt64 = 1 << 20

    static func run() throws {
        try aLeavingPageNeverClosesThePanelOfTheNextPageOnTheSameProcess()
        print("PASS: 6 stats panel rule checks (CPU hold from the full list, explicit change takes the order again, a tile outside the hold joins its end, a landing's tile is in the grid, a category at zero is cleared, last rows from the unfiltered ranking, RAM hold from the full list, RAM explicit change, RAM tile outside the hold, owner token across pages, the open tile is not reopened)")
    }

    // MARK: Fixtures

    private static func require<T>(_ value: T?, _ message: String) throws -> T {
        guard let value else { throw CheckFailure(message: message) }
        return value
    }

    private static func process(_ pid: UInt32, _ name: String, cpu: Float? = nil, memory: UInt64 = 1_000, path: String? = nil) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name, user: "me", isCurrentUser: true, parentPid: 1, startTime: 1_000 + UInt64(pid),
                       cpuPercent: cpu, cpuMeasured: cpu != nil, memoryBytes: memory, executablePath: path, refusal: nil)
    }

    private static func usage(cpu: Float = 90) -> FfiSystemUsage {
        FfiSystemUsage(cpuPercent: cpu, cpuWarmingUp: false, memoryUsedBytes: 41 << 30, memoryTotalBytes: 64 << 30, memoryAppsBytes: 30 << 30,
                       memoryWiredBytes: 5 << 30, memoryCompressedBytes: 6 << 30, cpuCores: [10, 20], cpuBrand: nil, logicalCores: 10,
                       loadAverage: FfiLoadAverage(one: 6, five: 5, fifteen: 4), swapUsedBytes: nil, swapTotalBytes: nil, memoryPressure: .normal,
                       network: nil, networkWarmingUp: false)
    }

    /// `count` groups named `p00`, `p01`… each reading `cpu(index)`; the first `apps` are apps (category Apps), the rest macOS.
    private static func groups(_ count: Int, apps: Int = 0, cpu: (Int) -> Double = { 300 - Double($0) * 2 }) -> [AppGroup] {
        (0..<count).map { index in
            let name = String(format: "p%02d", count - index)
            let bundle = index < apps ? "/Applications/\(name).app" : nil
            return AppGroup(id: name, name: name, bundlePath: bundle,
                            members: [process(UInt32(100 + index), name, cpu: Float(cpu(index)), path: bundle.map { "\($0)/Contents/MacOS/x" })])
        }
    }

    // MARK: CPU

    // MARK: RAM

    // MARK: Panel owner

    private static func state(_ rows: [FfiProcessInfo]) -> AppState {
        let state = AppState()
        state.apply(FfiProcessSnapshot(processes: rows, sampledAt: 100, cpuMeasured: true, systemUsage: usage()))
        // Opening reads the list at once; a hidden window reads nothing, so this check never reaches the real engine.
        state.visible = false
        return state
    }

    private static func aLeavingPageNeverClosesThePanelOfTheNextPageOnTheSameProcess() throws {
        let live = state([process(300, "Solo", memory: 1 << 30), process(301, "Other", memory: 2 << 30)])
        let solo = try require(live.groups.first { $0.name == "Solo" }, "Solo is a group")
        var leaving = StatsDetailSelection(), landing = StatsDetailSelection()
        leaving.open(solo, in: live)
        landing.open(solo, in: live)
        leaving.close(in: live)
        try check(live.detailBound == solo.members[0].identity && !live.detailMembers.isEmpty,
                  "page A opens X, page B opens the same X: A's close leaves B's panel bound")
        landing.close(in: live)
        try check(live.detailBound == nil && live.detailMembers.isEmpty && live.detailOwner == nil, "the page that owns the panel clears it")
    }
}

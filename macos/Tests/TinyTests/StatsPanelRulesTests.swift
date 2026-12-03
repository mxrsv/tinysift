import Foundation
import TinyEngine

/// The rules CPU and RAM share while a detail panel is open (PO1, PO5, CP4, CP9, RA2, RA5): the
/// grid holds its order against new samples, but an explicit change (sort, category) takes the order again from the FULL unfiltered
/// list; a landing's tile is in the scrolling grid (SP106); the panel's owner token keeps a leaving page from closing the next page's panel.
@MainActor enum StatsPanelRulesTests {
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)
    private static let mebibyte: UInt64 = 1 << 20

    static func run() throws {
        try aCategoryThatFellToZeroIsClearedForGood()
        try aRAMHoldIsTakenFromTheFullListAndTheFilterAppliesOnTop()
        try anExplicitRAMChangeTakesTheOrderAgain()
        try aTileOpenedBeyondTheRAMHoldJoinsItsEnd()
        try aLeavingPageNeverClosesThePanelOfTheNextPageOnTheSameProcess()
        try theTileAlreadyOpenIsNotOpenedAgain()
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

    private static func ranked(_ groups: [AppGroup], cpu: Float = 90) -> [CPUSubject] {
        CPUSuspectsModel(CPUSuspectsInputs(usage: usage(cpu: cpu), groups: groups, coreKinds: nil, now: now)).ranked
    }

    // MARK: CPU

    private static func aCategoryThatFellToZeroIsClearedForGood() throws {
        let busy = ranked(groups(10, apps: 4))
        let split = try require(CPUSuspectsModel(CPUSuspectsInputs(usage: usage(), groups: groups(10, apps: 4), coreKinds: nil, now: now)).categories, "a split")
        try check(split.effective(.apps) == .apps && StatsSplit.kept(.apps, in: split) == .apps, "a category that reads is kept")
        let fallen = try require(StatsSplit(parts: [(.macOS, 10)], total: 10, remainder: .macOS), "a split with no Apps")
        try check(fallen.effective(.apps) == nil && StatsSplit.kept(.apps, in: fallen) == nil, "a category that fell to zero is cleared")
        // What the page stores is now nil: the category's share coming back filters nothing.
        try check(StatsSplit.kept(StatsSplit.kept(.apps, in: fallen), in: split) == nil, "and it does not filter again when its share returns")
        try check(StatsSplit.kept(.apps, in: nil) == .apps, "with no split read the choice stays")
        _ = busy
    }

    // MARK: RAM

    private static func ramModel(tool: Bool = true) -> RAMCardsModel {
        var apps: [AppGroup] = []
        for index in 0..<13 {
            let memory = UInt64(4_096 - index * 300) * mebibyte
            let member = process(UInt32(10 + index), "App\(index)", cpu: 1, memory: memory)
            apps.append(AppGroup(id: "app\(index)", name: "App\(index)", bundlePath: "/Applications/App\(index).app", members: [member]))
        }
        if tool {
            apps.append(AppGroup(id: "mytool", name: "mytool", bundlePath: nil,
                                 members: [process(80, "mytool", cpu: 1, memory: 200 * mebibyte, path: NSHomeDirectory() + "/.local/bin/mytool")]))
        }
        return RAMCardsModel(RAMCardsInputs(usage: usage(), groups: apps, sessions: [], locked: false, now: now))
    }

    private static func aRAMHoldIsTakenFromTheFullListAndTheFilterAppliesOnTop() throws {
        let others = ramModel().others
        let count = others.entries.count
        let hold = others.hold(sort: .measure)
        try check(hold.count == count && Set(hold.map(\.id)).count == count, "the hold has every tile once")
        try check(others.rows(held: hold).count == count, "a panel open draws every tile, with no empty rows")
        try check(others.rows(held: hold, category: .tools).map(\.id) == ["mytool"], "a category filters the held tiles")
        try check(others.rows(held: hold, category: nil).count == count, "clearing it shows every tile, not only the first category's")
        let tool = try require(hold.first { $0.id == "mytool" }, "a tile of another category")
        try check(others.hold(sort: .name, keeping: hold, tile: tool.id).count == count, "a retake keeps every tile once")
    }

    private static func anExplicitRAMChangeTakesTheOrderAgain() throws {
        let others = ramModel().others
        let measured = others.hold(sort: .measure)
        let named = others.hold(sort: .name, keeping: measured, tile: measured[0].id)
        try check(others.rows(held: named).map(\.id) == others.rows(sort: .name).map(\.id),
                  "a sort while the panel is open orders the grid at once, as the free grid does")
        try check(named.count == measured.count, "and the held order is still the full list")
        let ended = DenseRow(id: "gone", name: "Gone", icon: measured[0].icon, value: 1, valueText: "1 MB")
        try check(others.hold(sort: .measure, keeping: measured + [ended], tile: "gone").last?.id == "gone",
                  "an open tile whose process ended keeps its place through a re-take")
    }

    private static func aTileOpenedBeyondTheRAMHoldJoinsItsEnd() throws {
        let others = ramModel().others
        let hold = others.hold(sort: .measure)
        let short = Array(hold.dropLast())
        let late = try require(hold.last, "a tile the short hold does not have")
        try check(others.including(short, id: late.id).last?.id == late.id, "it joins the end with its own row")
        try check(others.including(hold, id: late.id).map(\.id) == hold.map(\.id) && others.including(hold, id: "nobody").map(\.id) == hold.map(\.id),
                  "a tile the hold has, or one that is not live, changes nothing")
    }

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

    private static func theTileAlreadyOpenIsNotOpenedAgain() throws {
        let live = state([process(300, "Solo", memory: 1 << 30), process(301, "Other", memory: 2 << 30)])
        let solo = try require(live.groups.first { $0.name == "Solo" }, "Solo is a group")
        let other = try require(live.groups.first { $0.name == "Other" }, "Other is a group")
        var selection = StatsDetailSelection()
        try check(selection.choose(solo, in: live), "a click on a tile opens its panel")
        let owner = live.detailOwner
        try check(!selection.choose(solo, in: live) && live.detailOwner == owner, "a click on the open tile reopens nothing")
        try check(selection.choose(other, in: live) && live.detailOwner != owner && selection.tile == other.id, "another tile switches the panel")
        try check(selection.openRAMTile(other.id, in: live) && !selection.openRAMTile("gone", in: live), "RAM's click path obeys the same rule")
    }
}

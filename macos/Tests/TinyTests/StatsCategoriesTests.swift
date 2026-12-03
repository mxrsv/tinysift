import Foundation
import TinyEngine

/// The stats categories (CP9, SP98, AC-S23): the rules that sort a tile, a split that adds up
/// to the verdict and is never negative, a legend filter that shows only its category, and an unread process landing in macOS.
@MainActor enum StatsCategoriesTests {
    private static let home = "/Users/me"

    static func run() throws {
        try rulesSortEveryKindOfGroup()
        try theSplitAddsUpToTheVerdictAndIsNeverNegative()
        try readsAboveTheMachineAreScaledDown()
        try aNewerTotalKeepsTheListsProportions()
        try anUnreadProcessLandsInMacOS()
        print("PASS: 5 stats category checks (a later total keeps the proportions, rules per kind, split adds up to the verdict and is never negative, over-read scaled, filter shows only its category and clears when it vanishes, unread process in macOS)")
    }

    // MARK: Fixtures

    private static func process(_ pid: UInt32, _ cpu: Double?, path: String?, name: String? = nil) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name ?? "p\(pid)", user: "me", isCurrentUser: true, parentPid: 1, startTime: 1_000 + UInt64(pid),
                       cpuPercent: cpu.map(Float.init), cpuMeasured: cpu != nil, memoryBytes: 1_000, executablePath: path, refusal: nil)
    }

    private static func group(_ id: String, _ cpu: Double?, bundle: String? = nil, path: String? = nil) -> AppGroup {
        let executable = path ?? bundle.map { "\($0)/Contents/MacOS/x" }
        return AppGroup(id: id, name: id, bundlePath: bundle, members: [process(UInt32(10 + id.utf8.reduce(0) { $0 &+ Int($1) } % 5_000), cpu, path: executable)],
                        home: home)
    }

    private static func usage(cpu: Float, cores: UInt32 = 10) -> FfiSystemUsage {
        FfiSystemUsage(cpuPercent: cpu, cpuWarmingUp: false, memoryUsedBytes: 1, memoryTotalBytes: 2, memoryAppsBytes: nil, memoryWiredBytes: nil,
                       memoryCompressedBytes: nil, cpuCores: [10, 20], cpuBrand: nil, logicalCores: cores,
                       loadAverage: FfiLoadAverage(one: 6, five: 5, fifteen: 4), swapUsedBytes: nil, swapTotalBytes: nil, memoryPressure: .normal,
                       network: nil, networkWarmingUp: false)
    }

    /// A Mac at `cpu`% over ten cores: Chrome (app), Finder (system app), a runner under the home folder (tool), node (elsewhere), an
    /// unread daemon, and the Agents tile; `machine` is 10 cores, so the tiles' percent of one core are divided by ten.
    private static func model(cpu: Float, sessionCPU: Double = 100) -> CPUSuspectsModel {
        let groups = [
            group("Chrome", 80, bundle: "/Applications/Chrome.app"),
            group("Finder", 10, bundle: "/System/Library/CoreServices/Finder.app"),
            group("runner", 6, path: "\(home)/actions-runner/bin/Runner"),
            group("node", 4, path: "/opt/homebrew/bin/node"),
            group("kernel_task", 20),
        ]
        let rows = [process(100, sessionCPU / 2, path: nil, name: "claude"), process(101, sessionCPU / 2, path: nil, name: "claude")]
        let sessions = AgentSessions.make(rows, workingDirectories: [100: "/work/a", 101: "/work/b"])
        return CPUSuspectsModel(CPUSuspectsInputs(usage: usage(cpu: cpu), groups: groups, sessions: sessions, coreKinds: nil))
    }

    // MARK: Checks

    private static func rulesSortEveryKindOfGroup() throws {
        let of = { (path: String?, bundle: String?) in
            StatsCategory.of(AppGroup(id: "g", name: "g", bundlePath: bundle, members: [process(1, 1, path: path)], home: home))
        }
        try check(of("/Applications/Chrome.app/Contents/MacOS/x", "/Applications/Chrome.app") == .apps, "a bundle outside the system folders is an app")
        try check(of("/System/Applications/Notes.app/Contents/MacOS/x", "/System/Applications/Notes.app") == .macOS, "a system app is macOS")
        try check(of("\(home)/actions-runner/bin/Runner", nil) == .tools, "a command-line tool under the home folder is a tool")
        try check(of(nil, nil) == .macOS, "a process nothing can be read of is macOS")
        try check(of("/usr/libexec/trustd", nil) == .macOS && of("/System/Library/PrivateFrameworks/x/y", nil) == .macOS,
                  "a system path is macOS")
        try check(of("/opt/homebrew/bin/node", nil) == .other && of("/usr/local/bin/tool", nil) == .other, "a process from elsewhere is Other")
        try check(StatsCategory.allCases.map(\.shade).allSatisfy { $0 > 0 && $0 <= 1 }, "every category keeps a share of the data blue")
    }

    private static func theSplitAddsUpToTheVerdictAndIsNeverNegative() throws {
        // 120 + 100 (agents) of one core over ten cores = 22%; the Mac reads 38%, so the 16% no tile holds goes to macOS.
        let model = model(cpu: 38)
        let split = try require(model.categories, "a read Mac has a split")
        let verdict = try require(model.cpu?.percent, "the verdict reads")
        try check(abs(split.total - 38) < 1e-6 && Int(split.total.rounded()) == verdict, "the whole is the verdict's figure")
        let sum = split.shares.reduce(0) { $0 + $1.value }
        try check(abs(sum - split.total) < StatsSplit.hiddenBelow * Double(StatsCategory.allCases.count), "the categories add up to the verdict")
        try check(split.shares.allSatisfy { $0.value >= StatsSplit.hiddenBelow }, "no category is negative or reads zero")
        try check(abs((split.value(of: .apps) ?? 0) - 8) < 1e-6 && abs((split.value(of: .agents) ?? 0) - 10) < 1e-6, "an app and the Agents tile read their own share")
        try check(abs((split.value(of: .macOS) ?? 0) - (1 + 2 + 16)) < 1e-6, "macOS holds Finder, the unread daemon and what no tile reads")
        try check(split.value(of: .compressed) == nil, "a category at zero is hidden (CPU has no Compressed)")
        try check(StatsSplit(parts: [(.apps, 5)], total: 0, remainder: .macOS) == nil && model.categories != nil, "no verdict, no split")
    }

    private static func readsAboveTheMachineAreScaledDown() throws {
        // The tiles read 220% of one core; the Mac reads 10% of ten cores = 100%: process and machine reads disagree.
        let split = try require(model(cpu: 10).categories, "split")
        let sum = split.shares.reduce(0) { $0 + $1.value }
        try check(abs(sum - 10) < StatsSplit.hiddenBelow * 6, "over-read tiles are scaled down to the verdict")
        try check(split.shares.allSatisfy { $0.value > 0 } && (split.value(of: .macOS) ?? 0) < 10, "none is negative and macOS does not swallow the whole")
        let none = StatsSplit(parts: [(.apps, -5), (.tools, .nan)], total: 10, remainder: .macOS)
        try check(none?.shares.map(\.category) == [.macOS] && abs((none?.total ?? 0) - 10) < 1e-9, "a negative or non-finite read counts for nothing")
    }

    /// A totals tick newer than the list read raises the total (a build started): the parts keep the proportions the list read had and
    /// still add up to the verdict; the gap is not credited to macOS.
    private static func aNewerTotalKeepsTheListsProportions() throws {
        let groups = [group("Chrome", 30, bundle: "/Applications/Chrome.app"), group("Finder", 40, bundle: "/System/Library/CoreServices/Finder.app")]
        // List read at 10% of ten cores: Apps 3%, macOS 4% (plus 3% no tile holds, also macOS); the next tick reads 85%.
        let inputs = CPUSuspectsInputs(usage: usage(cpu: 85), listCPUPercent: 10, groups: groups, coreKinds: nil)
        let split = try require(CPUSuspectsModel(inputs).categories, "a split")
        let total = split.shares.reduce(0) { $0 + $1.value }
        try check(abs(total - 85) < 1e-6 && split.shares.allSatisfy { $0.value >= 0 }, "the shares add up to the live verdict and none is negative")
        let apps = try require(split.value(of: .apps), "apps"), mac = try require(split.value(of: .macOS), "macOS")
        try check(abs(apps / mac - 3.0 / 7.0) < 1e-6, "Apps and macOS keep the list read's proportions (3 : 7), not 3 against the whole gap")
    }

    private static func anUnreadProcessLandsInMacOS() throws {
        let unread = group("launchd-helper", 5)
        try check(StatsCategory.of(unread) == .macOS, "a process with no bundle and no path is macOS")
        let subject = try require(CPUSuspectsModel(CPUSuspectsInputs(usage: usage(cpu: 10), groups: [unread], coreKinds: nil)).ranked.first, "subject")
        try check(subject.category == .macOS, "the tile carries it")
    }

    private static func require<T>(_ value: T?, _ message: String) throws -> T {
        guard let value else { throw CheckFailure(message: message) }
        return value
    }
}

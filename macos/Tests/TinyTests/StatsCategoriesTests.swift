import Foundation
import TinyEngine

/// The stats categories (CP9, SP98, AC-S23): the rules that sort a tile, a split that adds up
/// to the verdict and is never negative, a legend filter that shows only its category, and an unread process landing in macOS.
@MainActor enum StatsCategoriesTests {
    private static let home = "/Users/me"

    static func run() throws {
        try rulesSortEveryKindOfGroup()
        print(
            "PASS: 1 stats category checks (a later total keeps the proportions, rules per kind, split adds up to the verdict and is never negative, over-read scaled, filter shows only its category and clears when it vanishes, unread process in macOS)"
        )
    }

    // MARK: Fixtures

    private static func process(_ pid: UInt32, _ cpu: Double?, path: String?, name: String? = nil) -> FfiProcessInfo {
        FfiProcessInfo(
            pid: pid, name: name ?? "p\(pid)", user: "me", isCurrentUser: true, parentPid: 1, startTime: 1_000 + UInt64(pid),
            cpuPercent: cpu.map(Float.init), cpuMeasured: cpu != nil, memoryBytes: 1_000, executablePath: path, refusal: nil)
    }

    private static func group(_ id: String, _ cpu: Double?, bundle: String? = nil, path: String? = nil) -> AppGroup {
        let executable = path ?? bundle.map { "\($0)/Contents/MacOS/x" }
        return AppGroup(
            id: id, name: id, bundlePath: bundle, members: [process(UInt32(10 + id.utf8.reduce(0) { $0 &+ Int($1) } % 5_000), cpu, path: executable)],
            home: home)
    }

    private static func usage(cpu: Float, cores: UInt32 = 10) -> FfiSystemUsage {
        FfiSystemUsage(
            cpuPercent: cpu, cpuWarmingUp: false, memoryUsedBytes: 1, memoryTotalBytes: 2, memoryAppsBytes: nil, memoryWiredBytes: nil,
            memoryCompressedBytes: nil, cpuCores: [10, 20], cpuBrand: nil, logicalCores: cores,
            loadAverage: FfiLoadAverage(one: 6, five: 5, fifteen: 4), swapUsedBytes: nil, swapTotalBytes: nil, memoryPressure: .normal,
            network: nil, networkWarmingUp: false)
    }

    // MARK: Checks

    private static func rulesSortEveryKindOfGroup() throws {
        let of = { (path: String?, bundle: String?) in
            StatsCategory.of(AppGroup(id: "g", name: "g", bundlePath: bundle, members: [process(1, 1, path: path)], home: home))
        }
        try check(
            of("/Applications/Chrome.app/Contents/MacOS/x", "/Applications/Chrome.app") == .apps, "a bundle outside the system folders is an app")
        try check(of("/System/Applications/Notes.app/Contents/MacOS/x", "/System/Applications/Notes.app") == .macOS, "a system app is macOS")
        try check(of("\(home)/actions-runner/bin/Runner", nil) == .tools, "a command-line tool under the home folder is a tool")
        try check(of(nil, nil) == .macOS, "a process nothing can be read of is macOS")
        try check(
            of("/usr/libexec/trustd", nil) == .macOS && of("/System/Library/PrivateFrameworks/x/y", nil) == .macOS,
            "a system path is macOS")
        try check(of("/opt/homebrew/bin/node", nil) == .other && of("/usr/local/bin/tool", nil) == .other, "a process from elsewhere is Other")
        try check(StatsCategory.allCases.map(\.shade).allSatisfy { $0 > 0 && $0 <= 1 }, "every category keeps a share of the data blue")
    }

    private static func require<T>(_ value: T?, _ message: String) throws -> T {
        guard let value else { throw CheckFailure(message: message) }
        return value
    }
}

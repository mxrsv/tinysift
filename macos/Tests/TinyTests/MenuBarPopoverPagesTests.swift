import Foundation
import TinyEngine

/// The redrawn popover pages' data (§3.5, plan task 08): every row of a list, held in its
/// first order while the popover is open (AC-PO4); limit rows that name the reset only while the window keeps `Out ~` (AC-PO8); RAM's
/// parts by the window's names (FU60); the worktrees line on the rail's figures (FU66); CPU's cores line.
@MainActor enum MenuBarPopoverPagesTests {
    static func run() throws {
        try aListKeepsEveryRowAndItsBars()
        try aNewSampleDoesNotReorderAnOpenList()
        try limitRowsNameTheResetOnly()
        try ramPartsAreTheWindowsNames()
        try theWorktreesLineReadsTheLastListing()
        try cpuSaysItsBusyCores()
        print("PASS: 6 popover page checks (every row with bars, held order while open, reset only, RAM parts, worktrees line, cores line)")
    }

    private static let gibibyte: UInt64 = 1_073_741_824

    private static func app(_ name: String, cpu: Float?, memory: UInt64?, pid: UInt32 = 100) -> AppGroup {
        AppGroup(id: name, name: name, bundlePath: "/Applications/\(name).app", members: [
            FfiProcessInfo(pid: pid, name: name, user: "me", isCurrentUser: true, parentPid: nil, startTime: 1,
                           cpuPercent: cpu, cpuMeasured: cpu != nil, memoryBytes: memory, executablePath: nil, refusal: nil)
        ])
    }

    private static func usage(logical: UInt32? = 12, used: UInt64? = nil, total: UInt64? = nil) -> FfiSystemUsage {
        FfiSystemUsage(cpuPercent: 34, cpuWarmingUp: false, memoryUsedBytes: used, memoryTotalBytes: total, memoryAppsBytes: used.map { $0 / 2 },
                       memoryWiredBytes: used.map { $0 / 4 }, memoryCompressedBytes: used.map { $0 / 8 }, cpuCores: [], cpuBrand: nil, logicalCores: logical, loadAverage: nil,
                       swapUsedBytes: nil, swapTotalBytes: nil, memoryPressure: .normal, network: nil)
    }

    private static func readings(_ groups: [AppGroup]?, usage: FfiSystemUsage? = nil) -> PopoverReadings {
        PopoverReadings(usage: usage, groups: groups, sessions: [], disk: nil, diskAlmostFull: false, lastScan: nil, redrawn: true)
    }

    /// UG-PO6, AC-PO4: a list longer than the card holds every row (it scrolls inside the card); today's seven stay as they were.
    private static func aListKeepsEveryRowAndItsBars() throws {
        var groups: [AppGroup] = []
        for index in 1...12 {
            let cpu = Float(13 - index) * 10
            groups.append(app("App\(index)", cpu: cpu, memory: UInt64(index) * gibibyte, pid: UInt32(100 + index)))
        }
        groups.append(app("Busy", cpu: 250, memory: 1, pid: 200))
        let shown = readings(groups)
        let all: [String] = shown.cpuList?.map { $0.id } ?? []
        let seven: [String] = shown.topCPU?.map { $0.id } ?? []
        try check(all.count == 13 && shown.memoryList?.count == 13, "every app is listed, more than the card shows at once")
        try check(seven == Array(all.prefix(PopoverReadings.appRows)), "today's popover keeps its first seven")
        try check(shown.cpuList?.first?.name == "Busy" && shown.cpuList?.first?.share == 1, "the busiest row's bar is full")
        try check(shown.cpuList?.first(where: { $0.name == "App1" })?.share == 120.0 / 250, "the others run on the busiest row")
        let calm = readings([app("Calm", cpu: 40, memory: 1)])
        try check(calm.cpuList?.first?.share == 0.4, "below one core, a bar runs on one full core")
        try check(shown.memoryList?.first?.name == "App12" && shown.memoryList?.first?.share == 1, "memory bars run on the largest row")
        try check(readings(nil).cpuList == nil && readings(nil).memoryList == nil, "no sample of the popover's own, no list")
    }

    /// UG-PO6, AC-PO4: while the popover is open a new sample does not reorder the rows; a new app joins at the end; the next open
    /// lets the order go.
    private static func aNewSampleDoesNotReorderAnOpenList() throws {
        let first = readings([app("Xcode", cpu: 180, memory: 1), app("Docker", cpu: 90, memory: 1), app("Safari", cpu: 40, memory: 1)])
        var hold = PopoverListHold().holding(first.cpuList?.map(\.id) ?? [], kind: .cpu, visit: 1)
        try check(hold.shown(first.cpuList ?? [], kind: .cpu).map(\.name) == ["Xcode", "Docker", "Safari"], "the first sample sets the order")

        let next = readings([app("Xcode", cpu: 5, memory: 1), app("Docker", cpu: 90, memory: 1), app("Safari", cpu: 300, memory: 1),
                             app("Slack", cpu: 400, memory: 1)])
        try check(next.cpuList?.map(\.name) == ["Slack", "Safari", "Docker", "Xcode"], "the fake sampler's next sample ranks them otherwise")
        hold = hold.holding(next.cpuList?.map(\.id) ?? [], kind: .cpu, visit: 1)
        let held = hold.shown(next.cpuList ?? [], kind: .cpu)
        try check(held.map(\.name) == ["Xcode", "Docker", "Safari", "Slack"], "while open, the rows keep their places and a new app joins at the end")
        try check(held.first?.figure == ResourceFormat.percent(5), "a held row still shows its new figure")
        try check(hold.shown(next.memoryList ?? [], kind: .memory).map(\.name) == next.memoryList?.map(\.name), "each list holds its own order")

        let reopened = hold.holding(next.cpuList?.map(\.id) ?? [], kind: .cpu, visit: 2)
        try check(reopened.shown(next.cpuList ?? [], kind: .cpu).map(\.name) == ["Slack", "Safari", "Docker", "Xcode"],
                  "the next open starts from the sample's own order")
    }

    /// FU62, AC-PO8: the popover's limit row names its reset only; the window's limit card keeps `Out ~… · resets …` (FU74).
    private static func limitRowsNameTheResetOnly() throws {
        let now = Date(timeIntervalSinceReferenceDate: 800_000_000)
        var window = AgentLimitWindow(label: "5-hour", percentLeft: 8, resetsIn: "2 h")
        window.resetsAt = now.addingTimeInterval(2 * 3600)
        let row = OverviewLimit(tool: .claudeCode, window: window, now: now, locale: Locale(identifier: "en_GB"))
        try check(row.popoverReset.hasPrefix("Resets ") && !row.popoverReset.contains("Out"), "the popover's row says Resets and nothing of running out")
        try check(row.popoverSeverity == .warning, "8% left is a warning")
        let spent = OverviewLimit(tool: .codex, window: AgentLimitWindow(label: "Weekly", percentLeft: 0, resetsIn: "3 d"), now: now)
        try check(spent.popoverSeverity == .critical && spent.popoverReset == "Resets in 3 d", "a spent window is critical; without a time, in how long")
        let runOut = LimitRunOut(runsOutAt: now.addingTimeInterval(3600), resetsAt: now.addingTimeInterval(2 * 3600))
        let card = AgentsLimitCardModel(tool: .claudeCode, window: window, runOut: runOut, removable: false, now: now, locale: Locale(identifier: "en_GB"))
        try check(card.say.hasPrefix("Out ~"), "the window's Agents page keeps the run-out time")
    }

    /// FU60, `[I 6]`: RAM's parts are the window's Breakdown names, adding up to the Mac's memory.
    private static func ramPartsAreTheWindowsNames() throws {
        let shown = readings([app("Xcode", cpu: 1, memory: 4 * gibibyte)], usage: usage(used: 10 * gibibyte, total: 16 * gibibyte))
        try check(shown.memoryBreakdown?.parts.map(\.name) == ["Apps", "Agents", "macOS", "Free"], "Apps, Agents, macOS and Free")
        try check(shown.memoryBreakdown?.parts.map(\.percent).reduce(0, +) == 100, "the shares add up to the whole")
        try check(readings(nil, usage: usage(used: 10 * gibibyte, total: 16 * gibibyte)).memoryBreakdown == nil, "no list read, no parts")
        try check(shown.memoryFigure == "\(LookOverviewModel.gigabytes(Double(10 * gibibyte))) GB" && shown.memoryLine == "of 16 GB",
                  "used GB, then of the total; no swap, no swap words")
    }

    /// FU66: the line reads the figures the rail's Worktrees item reads (`worktreesToGo`, from the Agents page's last listing), so the two
    /// agree; nothing that can go hides it.
    private static func theWorktreesLineReadsTheLastListing() throws {
        var shown = readings(nil)
        try check(shown.worktreesLine == nil, "never listed, or nothing that can go: no line")
        shown.worktreesToGo = 2
        shown.worktreesToGoBytes = 3_000_000_000
        try check(shown.worktreesLine == PopoverWorktreesLine(count: 2, bytes: 3_000_000_000), "the rail's count and size")
        try check(shown.worktreesLine?.lead == "2 worktrees" && shown.worktreesLine?.rest == CleanCopy.bytes(3_000_000_000) + " can go to the Trash",
                  "`2 worktrees · 3 GB can go to the Trash`")
        shown.worktreesToGoBytes = nil
        try check(shown.worktreesLine?.rest == "can go to the Trash", "while sizes are measured, no size")
        shown.worktreesToGo = 1
        try check(shown.worktreesLine?.lead == "1 worktree", "one worktree")
    }

    /// UG-PO5: `4.1 of 12 cores`, the window's line.
    private static func cpuSaysItsBusyCores() throws {
        let shown = readings(nil, usage: usage())
        try check(shown.coresLine == LookOverviewModel.coresLine(percent: 34, cores: 12) && shown.coresLine?.hasSuffix(" of 12 cores") == true,
                  "the busy cores, as the window writes them")
        try check(readings(nil, usage: usage(logical: nil)).coresLine == nil, "no core count, no line")
    }
}

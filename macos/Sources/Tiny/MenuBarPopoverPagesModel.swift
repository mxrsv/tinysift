import Foundation
import TinyEngine

/// What the redrawn popover pages read beyond today's figures (§3.5, UG-PO5 to UG-PO12).
/// Logic types only: the page views draw them, and the checks feed them without a view.

/// A list held in its first order while the popover is open (UG-PO6, `[I 7]`), as the Agents repos are (`AgentsHeldOrder`): set by
/// the first list after an open, a row that appears meanwhile joins at the end, and a new sample never moves a row. A new open
/// (`visit`) lets the order go.
struct PopoverListHold: Equatable, Sendable {
    private(set) var visit = 0
    private(set) var orders: [PopoverListKind: AgentsHeldOrder] = [:]

    /// `apps` in the held order of `kind`; the sample's own order before anything is held.
    func shown(_ apps: [PopoverApp], kind: PopoverListKind) -> [PopoverApp] {
        AgentsHeldOrder.apply(apps, order: orders[kind]?.repos, id: \.id)
    }

    /// The hold after a list of `kind` arrived during `visit`: a new visit starts a new order; the same visit only adds the rows it
    /// did not know.
    func holding(_ ids: [String], kind: PopoverListKind, visit: Int) -> PopoverListHold {
        var next = visit == self.visit ? self : PopoverListHold(visit: visit)
        next.orders[kind] = next.orders[kind].map { $0.extended(with: ids) } ?? AgentsHeldOrder(repos: ids)
        return next
    }

    init(visit: Int = 0) { self.visit = visit }
}

/// The page lists a hold keeps apart.
enum PopoverListKind: Hashable, Sendable {
    case cpu, memory, largest
}

/// The Agents page's worktrees line (FU66): the worktrees the Agents page's last listing offers for the Trash, and their size once
/// measured. It reads the rail's own figures (`worktreesToGo`, `worktreesToGoBytes`), so the line and the rail's Worktrees item agree.
struct PopoverWorktreesLine: Equatable, Sendable {
    let count: Int
    let bytes: UInt64?

    /// `9 worktrees`
    var lead: String { "\(count) \(count == 1 ? "worktree" : "worktrees")" }
    /// `22.1 GB can go to the Trash`, or the sentence alone while sizes are measured.
    var rest: String { (bytes.map { CleanCopy.bytes($0) + " " } ?? "") + "can go to the Trash" }
}

extension OverviewLimit {
    /// The popover's right column (FU62, AC-PO8): the reset only, `Resets 17:00`; never the run-out time.
    var popoverReset: String { resets.prefix(1).uppercased() + resets.dropFirst() }

    /// A window that has run out reads critical; at or under 10% left, warning (UG-PO3, `[I 5]`).
    var popoverSeverity: Severity { percentLeft <= 0 ? .critical : isLow ? .warning : .normal }
}

extension PopoverApp {
    /// Each app's bar against the list's longest (DESIGN.md: CPU on 100% or the busiest row, memory and size on the largest row).
    static func shared(_ apps: [(app: PopoverApp, value: Double)], floor: Double = 0) -> [PopoverApp] {
        let top = max(apps.map(\.value).max() ?? 0, floor)
        return apps.map { item in
            var app = item.app
            app.share = top > 0 ? min(1, max(0, item.value) / top) : nil
            return app
        }
    }
}

extension PopoverReadings {
    /// CPU's line under its figure, as the window writes it (`4.1 of 12 cores`).
    var coresLine: String? {
        guard let cpu, let logicalCores, logicalCores > 0 else { return nil }
        return LookOverviewModel.coresLine(percent: cpu, cores: logicalCores)
    }

    /// RAM's figure and line (UG-PO5): `13.1 GB`, `of 16 GB · swap 2.4 GB`; `nil` until read.
    var memoryFigure: String? { memoryUsed.map { "\(LookOverviewModel.gigabytes(Double($0))) GB" } }
    var memoryLine: String? {
        guard let total = memoryTotal else { return nil }
        let swap = swapUsed.flatMap { $0 > 0 ? " · swap \(LookOverviewModel.gigabytes(Double($0))) GB" : nil } ?? ""
        return "of \(LookOverviewModel.gigabytes(Double(total), digits: 0)) GB" + swap
    }

    /// Disk's figure and line (UG-PO5), as Finder counts: `18` GB free, `of 494 GB · 96% used`.
    var diskFreeFigure: String? { diskFree.map(LookOverviewModel.decimalGB) }
    var diskLine: String? {
        guard let total = diskTotal, total > 0, let used = diskUsed else { return nil }
        return "of \(LookOverviewModel.decimalGB(total)) GB · \(ResourceFormat.percent(Double(used) / Double(total) * 100)) used"
    }

    /// The disk's state: almost full (the app's own flag) is critical, else the cut-offs (`Severity.disk`).
    var diskSeverity: Severity { isCritical(.disk) ? .critical : severity(.disk) }

    /// The Agents page's line under the working count: `19 sessions · 12 idle`.
    var sessionsLine: String? {
        guard let agents else { return nil }
        return "\(agents.live) \(agents.live == 1 ? "session" : "sessions") · \(agents.live - agents.working) idle"
    }

    /// The worktrees line; `nil` hides it: never listed, nothing can go, no git.
    var worktreesLine: PopoverWorktreesLine? {
        worktreesToGo > 0 ? PopoverWorktreesLine(count: worktreesToGo, bytes: worktreesToGoBytes) : nil
    }

    /// The pages' lists while the popover holds them: CPU and RAM every app, Disk the largest apps once Applications has listed.
    func list(_ kind: PopoverListKind) -> [PopoverApp]? {
        switch kind {
        case .cpu: cpuList
        case .memory: memoryList
        case .largest: largestList
        }
    }
}

/// The popover's lines: the last five minutes (UG-PO5), from the background record the window's charts read.
enum PopoverLines {
    static let span: TimeInterval = 5 * 60

    static func cpu(_ record: MachineRecord) -> LookLine { LookOverviewModel.cpuLine(LookHistory(record), span: span) }

    /// Download or upload, each on its own scale (`LookLine.networkCeiling`).
    static func network(_ record: MachineRecord, _ measure: LookHistory.Measure) -> LookLine {
        let history = LookHistory(record)
        let runs = history.runs(last: span, of: measure)
        return LookLine(runs: runs, span: span, newest: history.newest, ceiling: LookLine.networkCeiling(runs))
    }
}

extension PopoverReadings {
    /// Battery's list on the redrawn page: every ranked row, scrolling inside its card (UG-PO6); today's `batteryList` keeps its first
    /// `appRows`.
    var energyList: PopoverBatteryList {
        if case .ranked(let rows) = batteryApps { return .rows(rows) }
        return batteryList
    }
}

/// The redrawn pages' lists from one sample (UG-PO6, FU60): every app by CPU and by memory with its bar, each group's lead process,
/// RAM's parts, and what the search can find (QS-U06). Only the new popover builds them (`NewPopoverSwitch`), once per sample
/// (`PopoverListsCache`).
struct PopoverPageLists {
    let leads: [String: PopoverProcessKey]
    let cpu: [PopoverApp]
    let memory: [PopoverApp]
    let memoryBreakdown: LookBreakdown?
    let search: [PopoverSearchApp]
    /// Groups with agent sessions split out, reused for `memoryBreakdown` on 1-2 s totals ticks without rebuilding lists.
    let withoutSessions: [AppGroup]

    @MainActor init(groups: [AppGroup], sessions: [AgentSession]?, usage: FfiSystemUsage?) {
        leads = PopoverReadings.leads(groups)
        let withoutSessions = ResourceTable.withoutSessions(groups, sessions: sessions ?? [])
        self.withoutSessions = withoutSessions
        // Held by the same lead as a row of the lists above: the whole group's, whatever a session took out of it.
        search = AppState.sortedGroups(withoutSessions, sort: .cpu).map { [leads] in PopoverSearchApp($0, key: leads[$0.id]) }
        let apps = withoutSessions.filter(\.isApplication)
        cpu = PopoverReadings.all(apps.filter { $0.cpuPercent != nil }, by: .cpu, floor: PopoverReadings.oneCore) {
            (ResourceFormat.percent($0.cpuPercent ?? 0), $0.cpuPercent ?? 0)
        }
        memory = PopoverReadings.all(apps.filter { $0.memoryBytes != nil }, by: .memory) {
            (ResourceFormat.bytes(Double($0.memoryBytes ?? 0)), Double($0.memoryBytes ?? 0))
        }
        memoryBreakdown = Self.makeMemoryBreakdown(usage: usage, withoutSessions: withoutSessions, sessions: sessions)
    }

    static func makeMemoryBreakdown(usage: FfiSystemUsage?, withoutSessions: [AppGroup], sessions: [AgentSession]?) -> LookBreakdown? {
        let composition = OverviewRAM(usage: usage).flatMap {
            RAMComposition(ram: $0, apps: withoutSessions, agents: RAMAgents(sessions: sessions ?? []))
        }
        return usage?.memoryTotalBytes.flatMap {
            LookBreakdown.memory(composition?.split, totalGiB: Double($0) / LookOverviewModel.gibibyte)
        }
    }
}

/// What the pages' lists are built from: the sample (`AppState.listGeneration`) and the sessions shown with it.
/// Whole-machine `usage` ticks every 1-2 s and is excluded so the lists are not rebuilt between 25 s process samples.
struct PopoverListsKey: Equatable {
    let generation: Int
    let sessions: [String]?
}

/// The last sample's lists, so a redraw between samples (a click, a tab, a hover, a 1-2 s totals tick) reuses them.
@MainActor final class PopoverListsCache {
    private var key: PopoverListsKey?
    private var lists: PopoverPageLists?
    /// How many times the lists were built; a check reads it.
    private(set) var builds = 0

    func lists(_ key: PopoverListsKey, make: () -> PopoverPageLists) -> PopoverPageLists {
        if key == self.key, let lists { return lists }
        let made = make()
        builds += 1
        self.key = key
        lists = made
        return made
    }
}

extension AppState {
    /// The key of the pages' lists for this sample.
    func popoverListsKey(sessions: [AgentSession]?) -> PopoverListsKey {
        PopoverListsKey(generation: listGeneration, sessions: sessions?.map(\.id))
    }
}

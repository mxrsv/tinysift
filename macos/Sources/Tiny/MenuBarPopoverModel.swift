import Foundation
import TinyEngine

/// The window pages a popover reading belongs to: a card's click opens it, and an active warning names it (`ActiveWarning.page`).
enum PopoverPage: String, CaseIterable, Sendable {
    case cpu, ram, agents, disk

    var title: String {
        switch self {
        case .cpu: "CPU"
        case .ram: "Memory"
        case .agents: "Agents"
        case .disk: "Disk"
        }
    }

    /// The window screen a card opens. Disk goes to Storage.
    var screen: AppState.Screen {
        switch self {
        case .cpu: .cpu
        case .ram: .memory
        case .agents: .agents
        case .disk: .storage
        }
    }
}

/// One row of the Top Processes table: an app or a lone process, its CPU as a share of the whole Mac (the strip's scale, owner
/// 2026-12-05: Xcode 15.2%, not Activity Monitor's 182% of one core), its bar against the busiest row, and its memory.
struct PopoverProcessRow: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    /// `nil` for a lone process, which takes the lists' neutral mark.
    let icon: ItemIconSource?
    /// `15.2%`, or `—` while unmeasured or while the Mac's cores are unknown.
    let cpu: String
    /// 0 to 1 against the busiest row; `nil` draws an empty track.
    let share: Double?
    let memory: String

    /// At most one decimal, none when it is zero (`15.2%`, `8%`, `0.3%`), so a quiet process does not read as `0%`.
    static func cpuFigure(_ percent: Double) -> String {
        percent.formatted(.number.precision(.fractionLength(0...1)).locale(.autoupdatingCurrent)) + "%"
    }

    /// The table's rows from the search's list (every app and lone process, busiest first), on `cores` logical cores.
    static func rows(_ apps: [PopoverSearchApp], cores: Int?) -> [PopoverProcessRow] {
        let whole: (PopoverSearchApp) -> Double? = { app in
            guard let cores, cores > 0, let percent = app.cpuPercent else { return nil }
            return percent / Double(cores)
        }
        let top = apps.compactMap(whole).max() ?? 0
        return apps.map { app in
            let value = whole(app)
            return PopoverProcessRow(id: app.id, name: app.name, icon: app.icon, cpu: value.map(Self.cpuFigure) ?? PopoverReadings.unavailable,
                                     share: value.map { top > 0 ? min(1, max(0, $0 / top)) : 0 },
                                     memory: app.memoryFigure ?? PopoverReadings.unavailable)
        }
    }
}

/// Everything the popover draws, read once per redraw from the newest samples. A `nil` reading shows as unavailable and is never
/// drawn as zero; `sessions` and `searchList` are `nil` until a sample of the popover's own is current.
struct PopoverReadings: Equatable, Sendable {
    /// Live agent sessions; `nil` until a sample of the popover's own is current.
    var sessions: Int?
    /// Every limit window the tools report. They come from the limit reads, which run while the popover is open
    /// (`AppState.popoverOpen`), not from the sample, so they never wait for it.
    var limits: [OverviewLimit] = []
    var cpu: Double?
    /// The Mac's logical cores: a process's CPU over them is its share of the Mac.
    var logicalCores: Int?
    var pressure: FfiMemoryPressure?
    var memoryUsed: UInt64?
    var memoryTotal: UInt64?
    var diskFree: UInt64?
    var diskTotal: UInt64?
    var diskAlmostFull = false
    /// Apps, System, Files and Free once Apps and System are read, as Overview's Storage card has them; used and free before.
    var storage: LookStorage?
    /// `24 GB`, with `at least` or `up to` as Clean writes it; only while Clean keeps a scan with something to clean.
    var cleanFigure: String?
    /// `cleanFigure` as VoiceOver says it.
    var cleanSpoken: String?
    /// What the active warnings read beyond the readings above (FU69): the thermal level, every limit window with what is left of it,
    /// and the fired run-out episodes. From the app's state, they are the ones Overview's badge reads.
    var thermal = ThermalLevel.nominal
    var warningLimits: [AttentionLimit] = []
    var runOuts: [AttentionRunOut] = []
    /// Every app and lone process, busiest first: what the search finds in (QS-U06) and what the table lists. `nil` until a sample
    /// of the popover's own is current.
    var searchList: [PopoverSearchApp]?
    /// Counts the popover's opens.
    var visit = 0

    static let unavailable = "—"

    init() {}

    /// Whole-machine readings come from the popover's own sample while it is current, else from the background record's newest, so the
    /// cards never wait for a sample. `groups` and `sessions` are `nil` until the popover has a current one.
    @MainActor init(usage: FfiSystemUsage?, groups: [AppGroup]?, sessions: [AgentSession]?, disk: FfiDiskCapacity?, diskAlmostFull: Bool,
                    lastScan: CleanLastScan?, apps: UInt64? = nil, system: UInt64? = nil, limits: [AgentLimitTile] = [],
                    thermal: ThermalLevel = .nominal, warningLimits: [AttentionLimit]? = nil, runOuts: [AttentionRunOut] = [], now: Date = Date(),
                    lists: PopoverLists? = nil) {
        self.thermal = thermal
        self.runOuts = runOuts
        // Without the state's list, the tiles' own windows: the same reading, before rounding.
        self.warningLimits = warningLimits ?? limits.flatMap { tile -> [AttentionLimit] in
            guard case .windows(let windows) = tile.content else { return [] }
            return windows.map { AttentionLimit(tool: tile.tool, window: $0.label, percentLeft: $0.percentLeft) }
        }
        if let usage {
            logicalCores = usage.logicalCores.map(Int.init)
            cpu = usage.cpuWarmingUp ? nil : usage.cpuPercent.map(Double.init)
            pressure = usage.memoryPressure
            memoryUsed = usage.memoryUsedBytes
            memoryTotal = usage.memoryTotalBytes
        }
        diskFree = disk?.availableBytes
        diskTotal = disk?.totalBytes
        storage = disk.flatMap { LookStorage($0, apps: apps, system: system) }
        self.diskAlmostFull = diskAlmostFull
        if let lastScan, lastScan.bytes > 0 {
            cleanFigure = lastScan.mark.write(CleanCopy.bytes(lastScan.bytes))
            cleanSpoken = lastScan.spokenWords
        }
        self.limits = OverviewLimitSource.sources(limits, now: now).compactMap(\.limit)
        self.sessions = sessions?.count
        guard let groups else { return }
        searchList = (lists ?? PopoverLists(groups: groups, sessions: sessions)).search
    }

    /// The Top Processes rows, every one; the table draws the first that fit.
    var processes: [PopoverProcessRow]? { searchList.map { PopoverProcessRow.rows($0, cores: logicalCores) } }

    /// The popover's inputs to the active warnings: its own CPU, pressure and disk, so a card's mark agrees with the figure it shows.
    var attentionInputs: AttentionInputs {
        AttentionInputs(cpu: .cpu(cpu), memory: .memory(pressure), disk: diskSeverity, thermal: thermal, limits: warningLimits, runOuts: runOuts)
    }

    /// The active warnings (UG-P2, FU69): each card's mark and the footer's pill.
    func alerts() -> ActiveWarnings { ActiveWarnings(attentionInputs, locked: false) }

    /// The window with the least left: what the Agents bar draws, used up from the left.
    var tightestLimit: OverviewLimit? { limits.min { $0.percentLeft < $1.percentLeft } }

    /// The tightest window at 10% or less: the Agents warning.
    var lowLimit: OverviewLimit? { tightestLimit.flatMap { $0.isLow ? $0 : nil } }

    var diskUsed: UInt64? {
        guard let diskFree, let diskTotal else { return nil }
        return diskTotal > diskFree ? diskTotal - diskFree : 0
    }

    /// The disk's state: nearly full (the app's own flag, or the warning cut-off) is the warning tone; the popover's Disk card turns
    /// orange, never red (owner, 2026-12-05).
    var diskSeverity: Severity {
        guard diskFree != nil else { return .normal }
        if diskAlmostFull { return .warning }
        return diskTotal.map { Severity.disk(usedBytes: diskUsed, totalBytes: $0) == .normal ? .normal : .warning } ?? .normal
    }

    /// A strip column's warning: CPU and memory on the app's cut-offs, Agents while a limit is low or running out.
    func severity(_ page: PopoverPage) -> Severity { alerts().severity(of: page) }

    /// `96% full`, while the disk warns.
    var diskFullWords: String? {
        guard diskSeverity != .normal, let used = diskUsed, let total = diskTotal, total > 0 else { return nil }
        return "\(ResourceFormat.percent(Double(used) / Double(total) * 100)) full"
    }

    /// `18 GB free of 494 GB`, as Finder counts.
    var diskFreeLine: String? {
        guard let free = diskFree, let total = diskTotal else { return nil }
        return "\(LookOverviewModel.decimalGB(free)) GB free of \(LookOverviewModel.decimalGB(total)) GB"
    }

    /// `476 GB used of 494 GB`, the line under the figure while the card leads with what is available.
    var diskUsedLine: String? {
        guard let used = diskUsed, let total = diskTotal else { return nil }
        return "\(LookOverviewModel.decimalGB(used)) GB used of \(LookOverviewModel.decimalGB(total)) GB"
    }

    /// Memory's figure, `11.2` (GB), and its share of the Mac for the bar.
    var memoryFigure: String? { memoryUsed.map { LookOverviewModel.gigabytes(Double($0)) } }
    var memoryShare: Double? {
        guard let used = memoryUsed, let total = memoryTotal, total > 0 else { return nil }
        return min(1, Double(used) / Double(total))
    }
}

extension PopoverReadings {
    /// The popover's readings from the app's state: its own sample while it is current, else the background record.
    @MainActor init(state: AppState, recorder: MachineRecorder) {
        let fresh = state.popoverFresh, now = Date(), attention = state.overviewAttentionInputs(now: now)
        let usage = fresh ? state.systemUsage : recorder.latest, groups = fresh ? state.groups : nil
        let sessions = fresh && state.readsAgents ? state.agentSessions : nil
        // The list once per process sample, not on every 1-2 s totals tick or redraw.
        let lists = groups.map { groups in
            state.popoverLists.lists(state.popoverListsKey(sessions: sessions)) { PopoverLists(groups: groups, sessions: sessions) }
        }
        self.init(usage: usage, groups: groups, sessions: sessions, disk: recorder.disk, diskAlmostFull: recorder.diskAlmostFull,
                  lastScan: state.clean.lastScan, apps: state.lookStorage.savedAppsBytes, system: state.lookStorage.systemBytes,
                  limits: state.agentLimits.tiles(at: now), thermal: attention.thermal, warningLimits: attention.limits,
                  runOuts: attention.runOuts, now: now, lists: lists)
        visit = state.popoverVisit
    }
}

extension AppState {
    /// A card or a result opens the window on the Agents screen, which consumes `opening`.
    func openAgents(_ opening: AgentsOpening) {
        screen = .agents
        if boardSheet != nil { return }
        agentsOpening = opening
    }

    /// A process row opens the window on CPU with the app's row chosen, as an Overview row does.
    func openFromPopover(_ id: String) {
        screen = .cpu
        guard let group = groups.first(where: { $0.id == id }) else { return }
        query = ""
        listTab = group.isApplication ? .apps : .background
        inspectGroup(id)
    }
}

/// The popover's list from one sample: every app and lone process with its lead process (QS-U06), busiest first. Built once per sample
/// (`PopoverListsCache`); what an agent session started stays with Agents.
struct PopoverLists {
    let search: [PopoverSearchApp]

    @MainActor init(groups: [AppGroup], sessions: [AgentSession]?) {
        let withoutSessions = ResourceTable.withoutSessions(groups, sessions: sessions ?? [])
        search = AppState.sortedGroups(withoutSessions, sort: .cpu).map { PopoverSearchApp($0, key: $0.popoverLead) }
    }
}

/// What the list is built from: the sample (`AppState.listGeneration`) and the sessions shown with it. Whole-machine `usage` ticks
/// every 1-2 s and is excluded so the list is not rebuilt between process samples.
struct PopoverListsKey: Equatable {
    let generation: Int
    let sessions: [String]?
}

/// The last sample's list, so a redraw between samples (a click, a hover, a 1-2 s totals tick) reuses it.
@MainActor final class PopoverListsCache {
    private var key: PopoverListsKey?
    private var lists: PopoverLists?
    /// How many times the list was built; a check reads it.
    private(set) var builds = 0

    func lists(_ key: PopoverListsKey, make: () -> PopoverLists) -> PopoverLists {
        if key == self.key, let lists { return lists }
        let made = make()
        builds += 1
        self.key = key
        lists = made
        return made
    }
}

extension AppState {
    /// The key of the popover's list for this sample.
    func popoverListsKey(sessions: [AgentSession]?) -> PopoverListsKey {
        PopoverListsKey(generation: listGeneration, sessions: sessions?.map(\.id))
    }
}

extension OverviewLimit {
    /// A window that has run out reads critical; at or under 10% left, warning (UG-PO3, `[I 5]`). The menu bar's Agents reading and the
    /// popover's Agents column share it.
    var popoverSeverity: Severity { percentLeft <= 0 ? .critical : isLow ? .warning : .normal }
}

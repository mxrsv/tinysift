import Foundation
import TinyEngine

/// The pages of the popover's rail, in the sidebar's order. Battery is the sixth, on a Mac whose battery is listed
/// (`PopoverReadings.pages`).
enum PopoverPage: String, CaseIterable, Sendable {
    case agents, cpu, ram, network, disk, battery

    var title: String {
        switch self {
        case .agents: "Agents"
        case .cpu: "CPU"
        case .ram: "RAM"
        case .network: "Network"
        case .disk: "Disk"
        case .battery: "Battery"
        }
    }

    /// What the rail's hover and VoiceOver call it: RAM's value is the pressure, so it says so.
    var railName: String { self == .ram ? "Memory pressure" : title }

    /// The window screen `Open` goes to. Disk goes to Storage, and its button says so.
    var screen: AppState.Screen {
        switch self {
        case .agents: .agents
        case .cpu: .cpu
        case .ram: .memory
        case .network: .network
        case .disk: .storage
        case .battery: .battery
        }
    }

    /// The rail's short label under the symbol (menu bar v2 FR2).
    var railLabel: String { title }

    /// Where the popover opens until the user chooses a page: the first page on the rail.
    static func start(among pages: [PopoverPage] = allCases) -> PopoverPage {
        pages.first ?? .agents
    }

    /// The pages this Mac can show: Battery only where there is a battery.
    static func available(hasBattery: Bool) -> [PopoverPage] { allCases.filter { $0 != .battery || hasBattery } }

    /// `order` with `page` in the place of `target`: a row dropped on another takes its spot and the rows between move over by one.
    static func moved(_ page: PopoverPage, to target: PopoverPage, in order: [PopoverPage]) -> [PopoverPage] {
        guard let from = order.firstIndex(of: page), let to = order.firstIndex(of: target), from != to else { return order }
        var next = order
        next.remove(at: from)
        next.insert(page, at: to)
        return next
    }

    var openTitle: String { "Open " + (self == .disk ? AppState.Screen.storage.rawValue : title) }
}

/// One repo on the Agents page (menu bar v2 PG3): the window's Sessions row, without its sessions.
struct PopoverRepo: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let tools: [AgentTool]
    /// `1 working · 2 idle`
    let words: String
    /// CPU now of its working sessions, else how long it has been idle.
    let last: String
    var lastMark = CleanSizeMark.exact
    /// Only idle sessions.
    let dimmed: Bool

    var lastText: String { lastMark.write(last) }
    var lastSpoken: String { [lastMark.spokenLead, last].filter { !$0.isEmpty }.joined(separator: " ") }
}

extension PopoverRepo {
    init(_ row: AgentsSessionRow) {
        self.init(id: row.id, name: row.name, tools: row.tools, words: row.words, last: row.last, lastMark: row.lastMark, dimmed: row.dimmed)
    }
}

/// The Agents page under its limits (PG3): the sessions counted, then one row per repo in the held order.
struct PopoverAgents: Equatable, Sendable {
    let live: Int
    let working: Int
    let ended: Int
    let repos: [PopoverRepo]

    /// `sessions · 3 working · 17 idle · 1 ended`, after the count.
    var summary: String { "\(live == 1 ? "session" : "sessions") · \(working) working · \(live - working) idle · \(ended) ended" }
}

struct PopoverApp: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let icon: ItemIconSource?
    let figure: String
    /// The row's bar, 0 to 1 against the list's longest (`PopoverApp.shared`); `nil` draws none.
    var share: Double?
}

/// What the area under the Battery page's battery holds. The area keeps one height whatever it holds, so the cell above does
/// not move when the apps arrive.
enum PopoverBatteryList: Equatable, Sendable {
    /// The app list is off (`BatteryPage.showsApps`): the battery alone.
    case noList
    /// Waiting for the popover's own sample: the space, with nothing in it and no row invented.
    case blank
    case note(String)
    /// At most `PopoverReadings.appRows`.
    case rows([BatteryAppRow])
}

/// Everything the popover draws, read once per redraw from the newest samples. A `nil` reading shows as unavailable and is
/// never drawn as zero; `agents`, `topCPU` and `topMemory` are `nil` until a sample of the popover's own is current.
struct PopoverReadings: Equatable, Sendable {
    /// `nil` until a sample of the popover's own is current.
    var agents: PopoverAgents?
    /// Every limit window the tools report, one line each (MV-26). They come from the limit reads, which run while the popover is open
    /// (`AppState.popoverOpen`), not from the sample, so they never wait for it.
    var limits: [OverviewLimit] = []
    /// Tools whose limits are not turned on: one muted line each (MV-27).
    var limitsOff: [AgentTool] = []
    var cpu: Double?
    var cores: [Double?] = []
    var pressure: FfiMemoryPressure?
    var memoryUsed: UInt64?
    var memoryTotal: UInt64?
    var memoryApps: UInt64?
    var memoryWired: UInt64?
    var memoryCompressed: UInt64?
    var swapUsed: UInt64?
    /// Whole-machine bytes per second; `nil` while core sets its baseline or could read no port, never zero.
    var networkReceived: UInt64?
    var networkSent: UInt64?
    var diskFree: UInt64?
    var diskTotal: UInt64?
    var diskAlmostFull = false
    /// "24 GB to clean", only while Clean keeps a scan.
    var cleanTotal: String?
    /// `cleanTotal` as VoiceOver says it: `at least 24 GB to clean`.
    var cleanTotalSpoken: String?
    /// Storage Explorer or Large Files is scanning: the Disk item carries the loading spinner (status-display SR8, SD25, SD28).
    var diskScanning = false
    var topCPU: [PopoverApp]?
    var topMemory: [PopoverApp]?
    /// The Disk page's apps by the size of the app itself, its data not counted; `nil` until Apps has listed them this session.
    var largestApps: [PopoverApp]?
    /// The Battery page's level and state. `nil` on a Mac whose battery is not listed: it has no rail item and no page (R9).
    var battery: BatteryHeadline?
    var batteryApps = BatteryApps.waiting
    /// The rail's items in the user's order, without the pages switched off (PP1); Battery only where it is listed. Set once, with
    /// `battery`, which a reading never changes afterwards.
    private(set) var pages: [PopoverPage] = []
    /// `Network speed` (MO2): the unit of every rate the popover draws.
    private(set) var networkUnit = NetworkSpeedUnit.bytes
    /// What the active warnings read beyond the readings above (FU69): the thermal level, every limit window with what is left of it,
    /// and the fired run-out episodes. From the app's state, they are the ones Overview's badge reads.
    var thermal = ThermalLevel.nominal
    private(set) var warningLimits: [AttentionLimit] = []
    var runOuts: [AttentionRunOut] = []
    /// `AlertCountSwitch`: the rail's marks read the active warnings. A check sets it.
    var alertCountOn = AlertCountSwitch.built
    /// What waits behind the new popover's Clean rail (UG-PO9, `PopoverFrameModel`): app updates where App updates is built (`nil`
    /// elsewhere), and the worktrees that can go in the last list the Agents page read, with their size once measured.
    var appUpdates: Int?
    var worktreesToGo = 0
    var worktreesToGoBytes: UInt64?

    // MARK: Pages (feature upgrades plan task 08, UG-PO5 to UG-PO12)

    /// The Mac's logical cores, for CPU's `4.1 of 12 cores`.
    var logicalCores: Int?
    /// RAM's parts as the window's Breakdown names them (Apps, Agents, macOS, Free; FU60, `[I 6]`); `nil` until a sample of the
    /// popover's own is current.
    var memoryBreakdown: LookBreakdown?
    /// Every app by CPU (% of one core) and by memory, each with its bar; `nil` until a sample of the popover's own is current. Today's
    /// `topCPU` and `topMemory` are their first `appRows`.
    var cpuList: [PopoverApp]?
    var memoryList: [PopoverApp]?
    /// Every app by the size of the app itself, with its bar; `nil` until Applications has listed once (UG-PO12).
    var largestList: [PopoverApp]?
    /// Why `largestList` stays `nil`: Applications could not read the installed apps. `nil` while it is still listing.
    var largestNote: String?
    /// `Turn on notifications` under the limits (FU73, UG-P4): an alert is on and macOS has not been asked.
    var asksNotifications = false
    /// Counts the popover's opens, so a list's held order lets go on the next one (UG-PO6).
    var visit = 0
    /// Every group's lead process (PID and start time) by group id, what a picked row is held by (UG-PO6, `[I 7]`); `nil` until a
    /// sample of the popover's own is current.
    var leads: [String: PopoverProcessKey]?
    /// What the search finds its matches in (QS-U06): every app and lone process, busiest first; `nil` until a sample of the popover's
    /// own is current.
    var searchList: [PopoverSearchApp]?

    static let unavailable = "—"
    /// Rows of the top-app and battery lists: as many as fill the 440 × 520 popover (menu bar v2 PG6).
    static let appRows = 7
    /// The core grid keeps the height of two rows of six; a Mac with more cores shares it.
    static let placeholderCores = 12

    /// Whole-machine readings come from the popover's own sample while it is current, else from the background record's
    /// newest, so the rail never waits for a sample. `groups` and `sessions` are `nil` until the popover has a current one; `idle` and
    /// `ended` are the facts the window's and the popover's samples both feed.
    @MainActor init(usage: FfiSystemUsage?, groups: [AppGroup]?, sessions: [AgentSession]?, disk: FfiDiskCapacity?, diskAlmostFull: Bool,
         lastScan: CleanLastScan?, battery: BatteryHeadline? = nil, batteryApps: BatteryApps = .waiting,
         installed: [FfiInstalledApp]? = nil, settings: AppSettings? = nil, limits: [AgentLimitTile] = [], idle: AgentIdleTracker = AgentIdleTracker(),
         ended: Int = 0, order: [String]? = nil, thermal: ThermalLevel = .nominal, warningLimits: [AttentionLimit]? = nil,
         runOuts: [AttentionRunOut] = [], now: Date = Date(), redrawn: Bool = NewPopoverSwitch.built, lists: PopoverPageLists? = nil) {
        self.battery = battery
        self.thermal = thermal
        self.runOuts = runOuts
        // Without the state's list, the tiles' own windows: the same reading, before rounding.
        self.warningLimits = warningLimits ?? limits.flatMap { tile -> [AttentionLimit] in
            guard case .windows(let windows) = tile.content else { return [] }
            return windows.map { AttentionLimit(tool: tile.tool, window: $0.label, percentLeft: $0.percentLeft) }
        }
        let available = PopoverPage.available(hasBattery: battery != nil)
        pages = settings?.visiblePopoverPages(available: available) ?? available
        networkUnit = settings?.networkUnit ?? .bytes
        if redrawn {
            largestList = installed.map(Self.largestAll)
            largestApps = largestList.map { Array($0.prefix(Self.appRows)) }
        } else {
            largestApps = installed.map(Self.largest)
        }
        self.batteryApps = batteryApps
        if let usage {
            logicalCores = usage.logicalCores.map(Int.init)
            cpu = usage.cpuWarmingUp ? nil : usage.cpuPercent.map(Double.init)
            let count = usage.cpuCores.isEmpty ? Int(usage.logicalCores ?? UInt32(Self.placeholderCores)) : usage.cpuCores.count
            cores = usage.cpuWarmingUp || usage.cpuCores.isEmpty
                ? Array(repeating: nil, count: count) : usage.cpuCores.map { $0.map(Double.init) }
            pressure = usage.memoryPressure
            memoryUsed = usage.memoryUsedBytes
            memoryTotal = usage.memoryTotalBytes
            memoryApps = usage.memoryAppsBytes
            memoryWired = usage.memoryWiredBytes
            memoryCompressed = usage.memoryCompressedBytes
            swapUsed = usage.swapUsedBytes
            if !usage.networkWarmingUp, let network = usage.network {
                networkReceived = network.receivedBytesPerSecond
                networkSent = network.sentBytesPerSecond
            }
        } else {
            cores = Array(repeating: nil, count: Self.placeholderCores)
        }
        diskFree = disk?.availableBytes
        diskTotal = disk?.totalBytes
        self.diskAlmostFull = diskAlmostFull
        if let lastScan, lastScan.bytes > 0 {
            cleanTotal = lastScan.mark.write(CleanCopy.bytes(lastScan.bytes)) + " to clean"
            cleanTotalSpoken = (lastScan.spokenWords ?? "") + " to clean"
        }
        self.limits = OverviewLimitSource.sources(limits, now: now).compactMap(\.limit)
        limitsOff = limits.filter { if case .offer = $0.content { true } else { false } }.map(\.tool)
        if let sessions {
            // No session is "above one core" here: a fresh popover cannot know for how long (MV-23).
            let model = AgentsSessionsModel(live: sessions, working: idle.isWorking, hot: [], ended: [], tracker: idle, order: order, now: now)
            agents = PopoverAgents(live: sessions.count, working: sessions.count - model.idleSessions.count, ended: ended,
                                   repos: model.repos.map(PopoverRepo.init))
        }
        guard let groups else { return }
        // The redrawn pages' lists (`redrawn`, the new popover's): every app with its bar, the lead processes and RAM's parts. Today's
        // popover draws only the top rows, so with the switch off it does only that work.
        if redrawn {
            let lists = lists ?? PopoverPageLists(groups: groups, sessions: sessions, usage: usage)
            leads = lists.leads
            cpuList = lists.cpu
            memoryList = lists.memory
            memoryBreakdown = PopoverPageLists.makeMemoryBreakdown(usage: usage, withoutSessions: lists.withoutSessions, sessions: sessions)
            searchList = lists.search
            topCPU = Array(lists.cpu.prefix(Self.appRows))
            topMemory = Array(lists.memory.prefix(Self.appRows))
        } else {
            let apps = ResourceTable.withoutSessions(groups, sessions: sessions ?? []).filter(\.isApplication)
            topCPU = Self.top(apps.filter { $0.cpuPercent != nil }, by: .cpu) { ResourceFormat.percent($0.cpuPercent ?? 0) }
            topMemory = Self.top(apps.filter { $0.memoryBytes != nil }, by: .memory) { ResourceFormat.bytes(Double($0.memoryBytes ?? 0)) }
        }
    }

    /// Today's popover's largest apps: the first rows only, without bars.
    static func largest(_ apps: [FfiInstalledApp]) -> [PopoverApp] {
        apps.sorted { $0.sizeBytes > $1.sizeBytes }.prefix(appRows).map {
            PopoverApp(id: $0.path, name: $0.name, icon: .app(bundlePath: $0.path), figure: CleanCopy.bytes($0.sizeBytes))
        }
    }

    /// Today's popover's top apps: the first rows in the order the window sorts them, without bars.
    @MainActor private static func top(_ groups: [AppGroup], by sort: AppState.Sort, figure: (AppGroup) -> String) -> [PopoverApp] {
        AppState.sortedGroups(groups, sort: sort).prefix(appRows).map { group in
            PopoverApp(id: group.id, name: group.name, icon: group.bundlePath.map { .app(bundlePath: $0) }, figure: figure(group))
        }
    }

    /// Every listed app by its own size, largest first, each bar against the largest.
    static func largestAll(_ apps: [FfiInstalledApp]) -> [PopoverApp] {
        PopoverApp.shared(apps.sorted { $0.sizeBytes > $1.sizeBytes }.map {
            (PopoverApp(id: $0.path, name: $0.name, icon: .app(bundlePath: $0.path), figure: CleanCopy.bytes($0.sizeBytes)), Double($0.sizeBytes))
        })
    }

    /// Every group in the order the window sorts it, each bar against the list's longest (at least `floor`).
    @MainActor static func all(_ groups: [AppGroup], by sort: AppState.Sort, floor: Double = 0,
                                       figure: (AppGroup) -> (text: String, value: Double)) -> [PopoverApp] {
        PopoverApp.shared(AppState.sortedGroups(groups, sort: sort).map { group in
            let measure = figure(group)
            return (PopoverApp(id: group.id, name: group.name, icon: group.bundlePath.map { .app(bundlePath: $0) }, figure: measure.text), measure.value)
        }, floor: floor)
    }

    /// CPU bars run on one full core, or on the busiest row above it.
    static let oneCore: Double = 100

    /// The value under the rail's icon.
    func railValue(_ page: PopoverPage) -> String {
        switch page {
        case .agents: agents.map { String($0.live) } ?? Self.unavailable
        case .cpu: cpu.map { ResourceFormat.percent($0) } ?? Self.unavailable
        case .ram:
            switch pressure {
            case .normal: "Normal"
            case .warning: "Warning"
            case .critical: "Critical"
            case nil: Self.unavailable
            }
        case .network: networkTotal.map { ResourceFormat.rate(Double($0), unit: networkUnit) } ?? Self.unavailable
        case .disk: diskFree.map { CleanCopy.bytes($0) } ?? Self.unavailable
        case .battery: battery?.percentText ?? Self.unavailable
        }
    }

    /// The page to draw: the chosen one while the rail still has it, else where the popover starts. A Battery page whose
    /// battery went away falls back without forgetting the choice.
    func shown(_ chosen: PopoverPage?) -> PopoverPage {
        if let chosen, pages.contains(chosen) { return chosen }
        return PopoverPage.start(among: pages)
    }

    /// What the Battery page draws under the battery, from the app list's outcome. The window's `collecting` cannot reach the
    /// popover; `firstOpen` has the popover's own words, not the window's (`BatteryApps.listNote`).
    var batteryList: PopoverBatteryList {
        switch batteryApps {
        case .hidden: .noList
        case .waiting, .collecting: .blank
        case .firstOpen: .note(BatteryPage.firstOpenCopy)
        case .quiet: .note(BatteryPage.quietCopy)
        case .unavailable: .note(BatteryPage.unavailableCopy)
        case .ranked(let rows): .rows(Array(rows.prefix(Self.appRows)))
        }
    }

    /// Down and up together: the one figure the rail has room for.
    var networkTotal: UInt64? {
        guard let networkReceived, let networkSent else { return nil }
        return networkReceived + networkSent
    }

    /// "12 MB/s" for each direction; a missing reading is unavailable, never zero.
    var downloadFigure: String { networkReceived.map { ResourceFormat.rate(Double($0), unit: networkUnit) } ?? Self.unavailable }
    var uploadFigure: String { networkSent.map { ResourceFormat.rate(Double($0), unit: networkUnit) } ?? Self.unavailable }

    /// The mark at the top right of a rail item: the same severity the window's sidebar shows. A dot says "fine" only over a real,
    /// normal reading, so a page still waiting for one carries nothing.
    func railMark(_ page: PopoverPage) -> PopoverRailMark? {
        // While the disk is scanned, its item says so first: the scan is usually the answer to the warning (LF4).
        if page == .disk, diskScanning { return .scanning }
        // With the alert count on, the page's most severe active warning (UG-PO3): thermal lights CPU, a spent limit is critical.
        let level = alertCountOn ? alerts().severity(of: page) : isCritical(page) ? .critical : severity(page)
        switch level {
        case .critical: return .critical
        case .warning: return .warning
        case .normal: return railValue(page) == Self.unavailable ? nil : .fine
        }
    }

    /// CPU, memory pressure and startup disk on the app's own cut-offs (`Severity`), and Agents while a limit is low (PG4); the other
    /// pages have none.
    func severity(_ page: PopoverPage) -> Severity {
        switch page {
        case .cpu: .cpu(cpu)
        case .ram: .memory(pressure)
        case .disk: diskTotal.map { .disk(usedBytes: diskUsed, totalBytes: $0) } ?? .normal
        case .agents: lowLimit == nil ? .normal : .warning
        case .network, .battery: .normal
        }
    }

    /// The popover's inputs to the active warnings: its own CPU, pressure and disk, so a page's mark agrees with the figure it shows.
    var attentionInputs: AttentionInputs {
        AttentionInputs(cpu: .cpu(cpu), memory: .memory(pressure), disk: isCritical(.disk) ? .critical : severity(.disk), thermal: thermal,
                        limits: warningLimits, runOuts: runOuts)
    }

    /// The active warnings (UG-P2, UG-PO10, FU69): each page's mark, and the count and target of `N alerts`.
    func alerts() -> ActiveWarnings { ActiveWarnings(attentionInputs, locked: false) }

    /// The window with the least left at 10% or less: the Agents page's warning (PG4).
    var lowLimit: OverviewLimit? { limits.filter(\.isLow).min { $0.percentLeft < $1.percentLeft } }

    /// The disk is almost full: its rail item and page turn red.
    var diskIsCritical: Bool { diskAlmostFull && diskFree != nil }
    func isCritical(_ page: PopoverPage) -> Bool { page == .disk && diskIsCritical }

    var diskUsed: UInt64? {
        guard let diskFree, let diskTotal else { return nil }
        return diskTotal > diskFree ? diskTotal - diskFree : 0
    }

    /// "15.4 / 24 GB": the unit is said once when both sides share it.
    var memoryUsedFigure: String? {
        guard let used = memoryUsed, let total = memoryTotal else { return nil }
        let first = ResourceFormat.bytes(Double(used)), second = ResourceFormat.bytes(Double(total))
        guard let unit = second.split(separator: " ").last, first.hasSuffix(" " + unit),
              let number = first.split(separator: " ").first else { return first + " / " + second }
        return number + " / " + second
    }

    var swapFigure: String? { swapUsed.map { $0 == 0 ? "None" : ResourceFormat.bytes(Double($0)) } }
}

extension PopoverReadings {
    /// The popover's readings from the app's state: its own sample while it is current, else the background record.
    /// `order`: the repos' order, held while the popover is open (PG3).
    @MainActor init(state: AppState, recorder: MachineRecorder, order: [String]? = nil, redrawn: Bool = NewPopoverSwitch.built) {
        let fresh = state.popoverFresh, now = Date(), attention = state.overviewAttentionInputs(now: now)
        let usage = fresh ? state.systemUsage : recorder.latest, groups = fresh ? state.groups : nil
        let sessions = fresh && state.readsAgents ? state.agentSessions : nil
        // The pages' lists once per process sample, not on every 1-2 s totals tick or redraw.
        let lists = redrawn ? groups.map { groups in
            state.popoverLists.lists(state.popoverListsKey(sessions: sessions)) {
                PopoverPageLists(groups: groups, sessions: sessions, usage: usage)
            }
        } : nil
        self.init(usage: usage, groups: groups, sessions: sessions, disk: recorder.disk,
                  diskAlmostFull: recorder.diskAlmostFull, lastScan: state.clean.lastScan,
                  battery: state.batteryHeadline, batteryApps: state.batteryPopoverApps,
                  installed: { if case .loaded(let apps) = state.uninstall.listing { apps } else { nil } }(), settings: state.settings,
                  limits: state.agentLimits.tiles(at: now), idle: state.statsFacts.idle,
                  ended: state.endedOfToolsOn.count, order: order, thermal: attention.thermal, warningLimits: attention.limits,
                  runOuts: attention.runOuts, now: now, redrawn: redrawn, lists: lists)
        diskScanning = (state.sidebarJobs(of: .storage) + state.sidebarJobs(of: state.largeFilesRow)).contains { !$0.isWriting }
        if case .failed = state.uninstall.listing { largestNote = UninstallCopy.listFailed }
        guard redrawn else { return }
        (appUpdates, worktreesToGo, worktreesToGoBytes) = state.cleanRailNews
        asksNotifications = state.alerts.map { $0.permission == .notAsked && !$0.settings.alertsNotifying.isEmpty } ?? false
        visit = state.popoverVisit
    }
}

extension AppState {
    /// A repo row or `Open Agents` opens the window on the Agents screen, which consumes `opening`.
    func openAgents(_ opening: AgentsOpening) {
        screen = .agents
        agentsOpening = opening
    }

    /// A popover row opens the window on that page with the app's row chosen, like an Overview row does.
    func openFromPopover(_ id: String, on screen: Screen) {
        self.screen = screen
        guard let group = groups.first(where: { $0.id == id }) else { return }
        query = ""
        listTab = group.isApplication ? .apps : .background
        inspectGroup(id)
    }
}

/// What a rail item's corner says about its page.
enum PopoverRailMark: Equatable, Sendable {
    /// A reading is in and nothing on the page needs attention: a small green dot.
    case fine
    /// The page's reading is at its warning level: the line triangle in the warning colour.
    case warning
    /// The page's reading is critical.
    case critical
    /// A scan of the disk runs (Disk only): the sidebar's loading spinner.
    case scanning
}

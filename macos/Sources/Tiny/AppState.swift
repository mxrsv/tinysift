import AppKit
import Observation
import TinyEngine

/// The process calls the list and its inspector need; `Engine` in the app, a fake in checks.
protocol ProcessEngine: Sendable {
    func list() async throws -> FfiProcessSnapshot
    func detail(_ identity: ProcessIdentity) async throws -> FfiProcessDetail
    func listeners() async throws -> FfiListeners
    /// The folders agent sessions run from, for naming them; a PID that cannot be read has no entry.
    func workingDirectories(_ pids: [UInt32]) async -> [UInt32: String]
    /// The machine's totals without walking processes, read between process reads (SP96); `nil` when the engine has none.
    func totals() async -> FfiSystemUsage?
    /// Only these processes, read for the open detail panel at the totals' pace (DA-core3, SP96); a PID not yet measured says so
    /// (`cpuMeasured`).
    func listFor(_ pids: [UInt32]) async -> [FfiProcessInfo]
}

extension ProcessEngine {
    /// An engine that cannot read folders leaves every session's folder unknown.
    func workingDirectories(_ pids: [UInt32]) async -> [UInt32: String] { [:] }
    /// An engine without a totals read leaves the totals at the last process read's.
    func totals() async -> FfiSystemUsage? { nil }
    /// An engine without a PID read leaves the open panel on the last list read's figures.
    func listFor(_ pids: [UInt32]) async -> [FfiProcessInfo] { [] }
}

extension Engine: ProcessEngine {
    func totals() async -> FfiSystemUsage? { await machineUsage() }
}

@MainActor @Observable
final class AppState {
    enum Screen: String, CaseIterable {
        case overview = "Overview", agents = "Agents", cpu = "CPU", memory = "RAM", network = "Network", battery = "Battery", clean = "Clean", storage = "Storage",
             apps = "Apps"
        /// The card screens (`NavigationSections`): listed only while the Monitor/Clean sidebar is on; `clean` stays the old screen.
        case cachesLogs = "Caches & Logs", developer = "Developer", filesTrash = "Files & Trash"
        /// Smart Clean, first in CLEAN: one scan of the three card screens' categories. Development builds only, like them.
        case smartClean = "Smart Clean"
        /// Large Files, its own page in CLEAN (LF1); it was a tab of Storage.
        case largeFiles = "Large Files"
        /// Duplicates, in CLEAN after Large Files (spec tiny-cli 2026-12-04-duplicates-page, D1): listed in development builds only
        /// (`DuplicatesSwitch`) until the maintainer turns it on for release.
        case duplicates = "Duplicates"
        /// Browsers, in CLEAN after Large Files (R1, B21, B31): only where look v2's region
        /// `browsers` is on; it has no page in today's look (`NavigationSections.listed`).
        case browsers = "Browsers"
        /// Projects, in CLEAN after Large Files (spec 2026-12-04-projects-page): every project's build output with a sleeping flag. Every build
        /// (`ProjectsPageSwitch`, on). Smart Clean takes the idle build output too; DerivedData is only here.
        case projects = "Projects"
        /// Docker, the board's CLEAN tile and sheet: development builds only (`DockerPageSwitch`).
        case docker = "Docker"
        /// Login Items, last in CLEAN after Storage (spec 2026-12-04-login-items-page, D7).
        case loginItems = "Login Items"

        /// A page that shows Clean's ticks, figure or result: the Clean page, the three card screens and Smart Clean.
        var isCleanSurface: Bool { [.clean, .cachesLogs, .developer, .filesTrash, .smartClean].contains(self) }

        /// What the sidebar lists on a Mac without a battery. Battery would join it only once the battery has answered
        /// (`listed(batteryListed:)`, R9); since 2026-11-28 no build lists it (HN1).
        static var listed: [Screen] {
            listed(batteryListed: false)
        }

        static func listed(batteryListed: Bool) -> [Screen] {
            NavigationSections.listed.filter { $0 != .battery || batteryListed }
        }

        var icon: String {
            switch self {
            case .overview: "square.grid.2x2"
            case .agents: StatsPagesSwitch.agentsSymbol
            case .cpu: "cpu"
            case .memory: "memorychip"
            case .network: "network"
            case .battery: "battery.100"
            case .clean: "paintbrush.pointed"
            case .storage: "internaldrive"
            case .apps: "plus.app"
            case .cachesLogs: "doc.text"
            case .developer: "chevron.left.forwardslash.chevron.right"
            case .filesTrash: "trash"
            case .smartClean: "paintbrush.pointed"
            case .largeFiles: "doc.text.magnifyingglass"
            case .duplicates: "square.on.square"
            case .browsers: "globe"
            case .projects: "shippingbox"
            case .docker: "square.3.layers.3d"
            case .loginItems: "power"
            }
        }

        /// The screen draws listening ports (Overview's tile, the agents' and the process tables' port chips), so the window
        /// probes them while it shows.
        var showsPorts: Bool {
            switch self {
            case .overview, .agents, .cpu, .memory, .battery: true
            case .network, .clean, .storage, .apps, .cachesLogs, .developer, .filesTrash, .smartClean, .largeFiles, .duplicates, .browsers, .projects, .docker, .loginItems: false
            }
        }

        var subtitle: String {
            switch self {
            case .overview: "Your apps, and the work behind them."
            case .agents: ""
            case .cpu: "Whole-machine usage and the apps using your CPU."
            case .memory: "System memory and the apps using your RAM."
            case .network: "Download and upload across this Mac’s ports."
            case .battery: ""
            case .clean: "Caches, build output and leftovers you can clean."
            case .apps: "Installed apps and the files they leave behind."
            case .storage, .cachesLogs, .developer, .filesTrash, .smartClean, .largeFiles, .duplicates, .browsers, .projects, .docker, .loginItems: ""
            }
        }

        /// Clean and Storage scan with Full Disk Access; Clean and Uninstall move items to the Trash through Finder.
        var usesPermissions: Bool {
            switch self {
            case .clean, .storage, .apps, .cachesLogs, .developer, .filesTrash, .smartClean, .largeFiles, .duplicates, .browsers, .projects, .docker: true
            case .overview, .agents, .cpu, .memory, .network, .battery, .loginItems: false
            }
        }
    }
    /// Which half of the list is showing: applications, or system and background processes.
    enum ListTab: String, CaseIterable {
        case apps = "Apps", background = "Background"
    }
    enum Sort: String, CaseIterable {
        case cpu = "CPU", memory = "Memory", name = "Name"
    }
    var query = ""
    var sort: Sort = .cpu {
        didSet {
            guard (sort == .memory) != (oldValue == .memory) else { return }
            overviewRanking = OverviewRanking().updated(with: overviewRows, sort: overviewSort)
        }
    }
    var listTab: ListTab = .apps
    /// The first scan's Full Disk Access question is asked in the Smart Clean sheet; it goes with the sheet.
    var boardScanAskInSheet = false
    /// The onboarding cards (spec 2026-12-24-onboarding-and-tour).
    @ObservationIgnored lazy var guided = GuidedClean(defaults: defaults)
    /// The newest release's label on the top bar (D369).
    @ObservationIgnored lazy var whatsNew = WhatsNew(defaults: defaults)
    /// The Result sheet's one-time offer to tell when the disk runs low.
    @ObservationIgnored lazy var lowSpaceInvite = LowSpaceInvite(defaults: defaults)
    /// `Scan Everything`: its run and where each tool stands in it.
    @ObservationIgnored lazy var everything = ScanEverythingState(now: folderClock)
    /// Anonymous usage signals; nil in scenes and checks (`shareUsage(with:)`).
    @ObservationIgnored var usage: UsageSharing?
    /// A login launch keeps the window hidden: a frame SwiftUI shows before it is ordered out is no visit. Set by the delegate.
    @ObservationIgnored var windowHeldHidden: () -> Bool = { false }
    /// The board's CPU or Memory popover asked from outside the board (a toast, a notification, the menu bar popover's tile); the SYSTEM
    /// strip opens it and clears this.
    var boardPopoverAsked: BoardPopoverKind?
    /// The board's Battery popover is open, so the energy its list ranks is read (`batteryWindowWanted`).
    var boardBatteryOpen: UUID?
    /// True while `screen`'s observer puts the board back (widget-board D68).
    @ObservationIgnored private var bouncingToBoard = false
    var screen: Screen = .overview {
        didSet {
            // Widget board D68 (owner, 2026-12-14): the board is the whole window and never hands it to a sidebar page. A page the board
            // draws its own way opens that (`openOnBoard`: Smart Clean's Review sheet, Storage's Startup disk sheet); a page with no board
            // drawing yet (a tile, a sheet's link, the menu bar, Search, a notification) stays shut, and a toast names it.
            // Setting `screen` here runs this observer again (Observation); the flag keeps that pass from acting as a page change, which
            // would close the board's open sheet.
            if bouncingToBoard { return }
            if screen != .overview {
                let page = screen
                bouncingToBoard = true
                screen = .overview
                bouncingToBoard = false
                if !openOnBoard(page) { actions.post(BoardNotYet.notice(page)) }
                return
            }
        }
    }

    /// The outcome each CLEAN row's page last showed (`AppStateJobs`).
    var seenOutcomes: [Screen: String] = [:]
    /// The stats pages by role that replace their 0.5.1 page (`StatsPagesSwitch`): a property for the same reason.
    var statsRegions = StatsPagesSwitch.built
    /// The new look's range (NL-F01, `[I 6]`): one pick shared by Overview, Memory and CPU, for this run of the app.
    var lookRange = LookRange.quarter
    /// Overview's Storage split (NL-F13): the system volumes' size and the last Apps total, read off the main actor and kept for the run.
    let lookStorage: LookStorageSplitState
    /// The main window's page (`MainWindowTab`).
    var mainTab = MainWindowTab.board
    /// The board's page (`BoardPage`).
    var boardPage = BoardPage.clean
    /// The Applications sheet comes up on its Leftovers list: the Leftovers tile opened it.
    @ObservationIgnored var boardAppsOnLeftovers = false
    /// Search is open (SB1, D340): the board's field, ⌘F and ⌘K open it.
    var statsSearchOpen = false
    /// The board's open sheet (spec 2026-12-13-widget-board, D31), drawn over the dimmed board; nil when none is open. Closing it closes
    /// the whole trail behind it (D154: Esc and a click on the dimmed board close every sheet).
    var boardSheet: BoardSheet? {
        didSet {
            // Whatever opens or closes a sheet meanwhile shows at once.
            boardSheetReturns()
            if boardSheet == nil { boardTrail = [] }
            if boardSheet?.kind != .review { boardScanAskInSheet = false }
            if boardSheet?.kind != .applications {
                boardUninstallAsk = nil
                boardUpdateAsk = nil
            }
            if boardSheet?.kind != .applications { boardAppShown = nil }
            dropCleansOfClosedSheets()
            if emptiedTrash?.place != boardSheet?.kind { emptiedTrash = nil }
            // However the Review sheet comes up (a tile, a link in another sheet, Back), it shows a scheduled scan's ticks (CA2).
            showDeferredStartIfOpen()
            glowAfterSheet()
            if boardSheet != nil { guidedGivesWay() }
        }
    }
    /// The Trash tile's reading, and an Empty Trash pressed on it.
    let trash: TrashTileState
    /// What Smart Clean's runs left in the Trash, and the Put Back presses (`SmartCleanPutBack.swift`).
    let putBack: PutBackState
    /// What core said of the free space asked for in Search (D371).
    let spaceGoal = SpaceGoalState()
    /// A clean's flight over the board while it plays, and the tiles that light up (`BoardFlight.swift`).
    var boardFlight: BoardFlight?
    var boardGlow: BoardGlow?
    /// The tiles a clean filled while a sheet covered the board.
    @ObservationIgnored var boardGlowWaits: Set<String> = []
    @ObservationIgnored var boardFlightTask: Task<Void, Never>?
    @ObservationIgnored var boardFlightTimes = BoardFlightTimes()
    /// A flight whose clean ended while the person was in another app or in Settings, until they are back at the board (D294), and the run
    /// whose Result sheet waits behind it.
    @ObservationIgnored var boardFlightWaits: BoardFlight?
    @ObservationIgnored var boardResultWaits: UUID?
    /// The open sheet is out of sight while a clean's dots fly; it stays `boardSheet`, drawn where it was.
    var boardSheetAside = false
    /// Smart Clean's Result sheet opens as the flight under way ends, so the sheet that stepped aside for it does not come back first.
    @ObservationIgnored var boardResultFollows = false
    /// TinySift is the app in front; checks replace it.
    @ObservationIgnored var isFront: @MainActor () -> Bool = { NSApp?.isActive ?? false }
    /// macOS's Reduce Motion; checks replace it.
    @ObservationIgnored var reducesMotion: @MainActor () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    /// The person is doing something in the open sheet that hiding it would break off; checks replace it.
    @ObservationIgnored var usesSheet: @MainActor () -> Bool = { SheetStepsAside.inUse }
    /// The Empty Trash that a tool's open sheet still shows the result of; gone with that sheet.
    var emptiedTrash: EmptiedTrash?
    /// What the Trash held before Smart Clean's run `run` began (`readOlderTrash`).
    var olderTrash: (run: UUID, older: FfiTrashOlder)?
    /// The reading under way: a next one waits for it, so walks of a large Trash never pile up.
    @ObservationIgnored var olderTrashReading: Task<FfiTrashOlder?, Never>?
    /// The sheets the open one was opened from, oldest first (D154, D158): each stays drawn, hidden, so Back finds it where it was.
    /// Empty for a sheet opened from a tile, the chip, a toast, Search or the menu bar.
    var boardTrail: [BoardSheet] = []
    /// The disk sheet's `Uninstall…`, until the Applications sheet it opened takes it (`BoardApplicationsSheet.ask`).
    var boardUninstallAsk: BoardUninstallAsk?
    /// Search's `Update…`, taken by the Applications sheet.
    var boardUpdateAsk: BoardUpdateAsk?
    /// The app Search opened the Applications sheet for, by bundle path, until that sheet takes it (`BoardApplicationsSheet.show`).
    var boardAppShown: String?
    /// The apps macOS says are running now, for Search's `Not running` (D284); a check gives its own.
    @ObservationIgnored var searchRunning: @MainActor () -> SearchRunning = { .now() }
    /// The board's saved layout and its Edit Board session.
    @ObservationIgnored lazy var boardEditor: BoardEditor = {
        let editor = BoardEditor(defaults: defaults)
        // Before the board's first frame, so no hidden page's tile is drawn first (D123).
        editor.seed(hiddenPages: settings.hiddenSidebarPages)
        return editor
    }()
    /// The Cleans pressed on a board sheet whose confirmation is not up yet, each with the sheet it was pressed on (`boardCleanAsk`).
    @ObservationIgnored var boardCleanAsks: [(sheet: BoardSheet.Kind?, ask: CleanAsk)] = []
    /// Smart Clean's run a Clean confirmed on the board started, until its report arrives and the Result sheet opens (widget-board D70).
    @ObservationIgnored var boardCleanRun: UUID?
    /// What that run was confirmed with, read as it started (its ticks are cleared when the report arrives): the tile's `of` (D78).
    @ObservationIgnored var boardCleanPlan: SmartCleanRefreshRunPlan?
    /// That run ended while the Startup disk sheet was open: what opens when the disk sheet closes (D70).
    @ObservationIgnored var boardAfterDisk: BoardAfterDisk?
    /// Search asked a page to open one item's popover (`StatsOpenRequest`); the page takes it and clears it. Nothing sets it while search is off.
    var statsOpenRequest: StatsOpenRequest?
    /// Where each card screen is open (its cards, a group or a category); one for the app, so a screen reopens where it was left.
    let cleanNavigation = CleanCardsNavigation()
    /// The 240 pt column the welcome page's preview drew its sidebar in, and the width component scenes leave out of the window.
    static let defaultSidebarWidth: CGFloat = 240
    private(set) var groups: [AppGroup] = [] { didSet { groupsVersion &+= 1 } }
    @ObservationIgnored private(set) var groupsVersion = 0
    /// Overview's "Using the most" order, advanced once per sample so it holds steady between them.
    private(set) var overviewRanking = OverviewRanking()
    private(set) var groupSelection: String?
    private(set) var inspectingGroup = false
    private(set) var systemUsage: FfiSystemUsage? {
        didSet {
            let cores = Int(systemUsage?.logicalCores ?? 0)
            if cores != logicalCores { logicalCores = cores }
            let total = systemUsage?.memoryTotalBytes ?? 0
            if total != memoryTotalBytes { memoryTotalBytes = total }
        }
    }
    /// Hardware constants extracted from `systemUsage` so table views that only need cores or total RAM skip 1-2 s totals ticks.
    private(set) var logicalCores = 0
    private(set) var memoryTotalBytes: UInt64 = 0
    /// The machine's CPU in the last list read, the whole its groups' figures were read against; `systemUsage` moves on every totals tick.
    private(set) var listCPUPercent: Float?
    /// Real samples only; kept here so it survives screen navigation.
    private(set) var history = ResourceHistory()
    /// Who used the CPU at each sample the window took, for the CPU page's last hour (DA1); empty while that region is off.
    private(set) var culprits = CulpritRecord()
    /// Battery health, thermal state, time over one core, ended sessions and the limits history (DA4-DA9); empty while their regions are off.
    let statsFacts = StatsFacts()
    private(set) var processes: [FfiProcessInfo] = []
    /// The open detail panel's process (PID plus start time), set by the page that opened it (`AppStateDetailPanel`).
    var detailBound: ProcessIdentity?
    /// The processes of the group that holds it, as of the last list read: the PIDs the totals' tick reads for the panel (SP96).
    @ObservationIgnored var detailMembers: [ProcessIdentity] = []
    /// What those PID reads measured since the last list read; a list read replaces them.
    var detailReads: [ProcessIdentity: FfiProcessInfo] = [:]
    /// The role each process had in its first PID read for a panel (PD-U08), kept across
    /// list reads while the process lives, so the panel's kinds never wait for a CPU measurement. A key whose value is `nil` was read and has
    /// no role. Figures stay in `detailReads`.
    var detailRoles: [ProcessIdentity: FfiProcessRole?] = [:]
    /// The token of the panel's last opening (`openDetailPanel`); a close that carries another one is from a page that has left.
    @ObservationIgnored var detailOwner: UUID?
    private(set) var sampledAt: Date?
    private(set) var listError: String?
    /// A successful sample from this window interval, with no failed refresh since. The popover's own is `popoverFresh`.
    private(set) var snapshotIsCurrent = false
    private(set) var selection: ProcessIdentity?
    private(set) var detail: FfiProcessDetail?
    private(set) var detailError: String?
    private(set) var detailSampledAt: Date?
    private(set) var refreshing = false
    private(set) var detailLoading = false
    private(set) var listeners: FfiListeners?
    private(set) var listenersError: String?
    /// The window is on screen. The window's chart, detail and ports, and the popover's sessions and top apps, each read only
    /// while their own reader is open, and nothing reads while the Mac sleeps. The window's history, freshness and probes
    /// follow `windowReads` alone, so an open popover never changes what the window records; a pause that breaks the line
    /// restarts the history.
    var visible = true {
        didSet {
            reconcile()
            if visible && !oldValue {
                acknowledgeAppsIfShown()
                if !windowHeldHidden() { usageOpened() }
                trash.read()
                boardReturned()
                // A scheduled scan may have run while the window was closed or covered with the Review sheet still open.
                showDeferredStartIfOpen()
            }
        }
    }
    /// The menu bar popover is open: it samples the process list for its pages and stops when it closes.
    var popoverOpen = false {
        didSet {
            if popoverOpen { loopWanted = true }
            reconcile()
            if popoverOpen && !oldValue {
                popoverVisit += 1
                usageOpened()
            }
            watchLimitsForPopover()
        }
    }
    /// Counts the popover's opens: the search's field takes the focus and its Quit line clears on each (QS-U10, UG-PO8).
    var popoverVisit = 0
    /// The popover's last Quit, so its result line shows in the open it was asked from (UG-PO8).
    var popoverQuit: PopoverQuitAsk?
    /// The popover's process list for the last sample (`PopoverReadings(state:recorder:)`).
    @ObservationIgnored let popoverLists = PopoverListsCache()
    /// Per-sample cache for Overview/CPU/Memory ranked rows, lookup indices, and 5-minute CPU sparklines.
    @ObservationIgnored let rankedCache = LookRankedCache()
    /// Reads the limits while the popover is open, as `limitsOnScreen` does for the window, so its Agents page never shows a stale or
    /// missing reading as current (PG5).
    @ObservationIgnored private var popoverLimitsTask: Task<Void, Never>?
    /// The Mac is asleep: no reader samples, whatever is open.
    var asleep = false { didSet { reconcile() } }
    var windowReads: Bool { visible && !asleep }
    var popoverReads: Bool { popoverOpen && !asleep }
    var reading: Bool { windowReads || popoverReads }
    /// The process list holds a sample from the current reading interval, for the popover to show; its reader may have
    /// started after the window's.
    private(set) var popoverFresh = false
    /// Agent sessions in the last process sample; read only when `readsAgents`, and only trustworthy while a sample is current.
    private var sampledSessions: [AgentSession] = [] { didSet { sessionsVersion &+= 1 } }
    @ObservationIgnored private(set) var sessionsVersion = 0
    /// True once the sessions were read a first time. The process list arrives before their folders, so an empty list says nothing until then.
    private(set) var sessionsRead = false
    /// The sessions a launch's first list holds, until they are read: how many, never which of them work.
    private(set) var openingSessions: [AgentSession]?
    /// The sessions of the tools that are on (AT1): the one list every screen, the popover and the alerts read, so a tool switched
    /// off leaves them at once, before the next sample.
    var agentSessions: [AgentSession] {
        let tools = settings.agentToolsOn
        return sampledSessions.filter { tools.contains($0.tool) }
    }
    /// Development builds read the sessions' folders on each sample; a release has no screen for them yet.
    var readsAgents = false
    /// Claude Code runs but no session of it is seen (`UnseenClaudeCheck`): Active Agents says so instead of `No agents`.
    private(set) var unseenClaude = UnseenClaudeCheck()
    /// The delegate's one background record, for window screens to draw history from; `nil` in a release, until cut-over.
    var machine: MachineRecorder? {
        didSet { machine?.onDisk = { [weak self] in self?.storage.adopt(capacity: $0) } }
    }
    /// What each app used over the week (D372); nil before the first background reading, and in the checks and scenes.
    var appHistory: AppHistoryKeeper?
    /// Its file; a check passes its own or none.
    @ObservationIgnored var appHistoryStore = AppHistoryStore.standard()
    /// The Battery page's memory of the process energy counters, kept in memory only and set by `AppStateBattery`: the window's start
    /// (`nil` until `startBatteryWindow`).
    var batteryWindowEnergy: EnergyTracker?
    /// The window's last ranking, kept when its tracker is dropped so a Battery screen shown again has a list while the new span
    /// collects. It is only ever a ranking; no counter is read to keep it.
    var batteryWindowKept: EnergyOutcome?
    /// Reads every readable process's energy counter once; a check replaces it to count the reads.
    @ObservationIgnored var readEnergy: () -> EnergySnapshot = ProcessEnergyReader.snapshot
    /// What each tool last said about its account limits. Read only while `limitsOnScreen` or the popover is open; turn it into tiles at display
    /// time (`AgentLimitReads.tiles(at:)`), since reset times and ages keep moving between reads.
    private var limitReads = AgentLimitReads()
    /// The reads of the tools that are on (AT1): a tool switched off has no tile and no figure.
    var agentLimits: AgentLimitReads {
        var reads = limitReads
        reads.tools = settings.agentToolsOn
        return reads
    }
    /// The user said `Not now` to showing Claude Code's limits: the offer stays as a button without its sentence.
    private(set) var claudeOfferCollapsed: Bool
    /// Why turning Claude Code's limits on or off failed, in words that say what was left alone; cleared by the next try.
    private(set) var claudeLimitsError: String?
    @ObservationIgnored private let limitsHome: URL
    /// The app's store, the one Clean keeps its choices in, so a check with its own store sees both.
    @ObservationIgnored let defaults: UserDefaults
    /// Each Clean page's last found total, kept across launches for 7 days (`SidebarFoundStore`, spec 2026-12-08-sidebar-figures); the
    /// sidebar reads it for a page not scanned this session.
    var foundTotals: [String: CleanLastScan] = [:]
    /// Full Disk Access is on: a scan reads what macOS would otherwise ask the person about, with no question.
    var readsEverything: Bool { UnreadAccess(permissions.observation(.fullDiskAccess)) == .observed }
    /// Pages whose results `recordFound` saw, and pages whose scan it saw start since their total was kept.
    @ObservationIgnored var foundSeen: Set<String> = []
    @ObservationIgnored var foundRescanned: Set<String> = []
    /// Each Clean page's last list, kept across launches beside its figure (`KeptList.swift`); no store keeps none.
    var keptLists: [String: KeptList] = [:]
    @ObservationIgnored var keptListStore: KeptListStore?
    /// When the list was scanned that `Reset all settings` deleted while its page still shows it: that scan is never stored again.
    @ObservationIgnored var foundForgotten: [String: Date] = [:]
    @ObservationIgnored var keptListExpiry: Task<Void, Never>?
    /// What the board's other tiles said last, kept across launches beside the lists (`LaunchMemory.swift`).
    var launchMemory: LaunchMemory?
    /// The tools whose sheet already scanned again by itself in this launch.
    @ObservationIgnored var rescannedOnOpen: Set<RunningScan> = []
    private static let claudeOfferKey = "claudeLimitsOfferCollapsed"
    /// Where the Agents screen should open when something outside it sends the user there; the screen consumes and clears it.
    var agentsOpening: AgentsOpening?
    /// A screen that shows limits is on screen; R3 keeps a background read to the machine record, and a release has no such
    /// screen yet.
    var limitsOnScreen: Bool { readsAgents && windowReads && [.agents, .overview].contains(screen) }

    private func watchLimitsForPopover() {
        guard popoverOpen, readsAgents else { popoverLimitsTask?.cancel(); popoverLimitsTask = nil; return }
        guard popoverLimitsTask == nil else { return }
        popoverLimitsTask = Task { [weak self] in await self?.watchLimits() }
    }
    let actions: ActionState
    let clean: CleanState
    /// The Quit or Stop at work on Smart Clean's sheet for a cache an open app holds.
    let heldFlow = SmartCleanHeldFlow()
    /// The apps macOS lists as open now, replaced in checks (`openAppGroups`).
    @ObservationIgnored var runningApps: @MainActor () -> [RunningApp] = RunningApp.now
    /// Read-only folder sizes and the startup-disk capacity; nothing scans until the user asks.
    let storage: StorageState
    /// Why the disk is full: Storage Explorer's first level in look v2.
    let breakdown: DiskBreakdownState
    /// The Large Files page: a scan on a click, then picks, one confirmation and a move to the Trash.
    let largeFiles: LargeFilesState
    /// Smart Clean on one folder (FS9): set while the page shows that folder, nil on the whole home.
    /// Set only by `AppStateFolderScope.swift`.
    var smartCleanFolder: SmartCleanFolder?
    /// Large Files on one folder (FS12); nil on the whole home. Set only by `AppStateFolderScope.swift`.
    var largeFilesFolder: LargeFilesFolder?
    /// The row Storage Explorer picks after FS14's way back, until the user picks or opens another row.
    var storagePick: String?
    /// Storage's levels below its breakdown.
    let storageLevels = StorageLevels()
    /// A folder a group's level asked to open, while its scan runs on that group's row (A12).
    var storagePendingFolder: String?
    /// What a folder scan of Smart Clean goes through; nil when an injected engine has no folder calls (most checks).
    @ObservationIgnored let cleanFolderEngine: (any CleanFolderEngine)?
    @ObservationIgnored let largeFilesFolderEngine: any LargeFilesEngine
    @ObservationIgnored let duplicatesFolderEngine: any DuplicatesEngine
    @ObservationIgnored let folderClock: () -> Date
    /// What a folder left behind in core, in order (a stopped scan ending, its results' discard): the next folder scan waits for it, so it
    /// never meets a slot still held or has its results cleared.
    @ObservationIgnored var folderDiscard: Task<Void, Never>?
    /// Smart Clean's running folder scan, for the work that must wait for it to end in core.
    @ObservationIgnored var smartCleanFolderScan: Task<Void, Never>?
    /// A folder's Smart Clean state left with ✕ while it scanned: core holds Smart Clean's scan slot until that scan ends, when its
    /// `phase` leaves `.scanning`.
    var smartCleanFolderLeaving: CleanState?
    /// The scan of a Large Files folder left with ✕, until it ends in core (its state calls itself stopped at once).
    var largeFilesFolderLeaving: Task<Void, Never>?
    /// The Duplicates page (development builds only, `DuplicatesSwitch`): a scan on a click, a keeper per group, ticks, one move.
    let duplicates: DuplicatesState
    /// Duplicates on one folder (R1); nil on the whole home. Set only by `AppStateFolderScope.swift`.
    var duplicatesFolder: DuplicatesFolder?
    /// The scan of a Duplicates folder left with ✕, until it ends in core.
    var duplicatesFolderLeaving: Task<Void, Never>?
    /// The Browsers page (look v2 only): a scan on a click, ticks per profile, one Clean.
    let browsers: BrowsersState
    /// The Projects page's state (every build lists the page; `ProjectsPageSwitch`). It scans, ticks and cleans on a `CleanState` of its own (IS1).
    let projects: ProjectsState
    /// Docker's scan, ticks and removal for the board's Docker sheet (`DockerPageSwitch`).
    let docker: DockerState
    /// The Login Items page: one read on opening and on Refresh, one switch at a time.
    let loginItems: LoginItemsState
    /// Installed apps and the uninstall review; opening Apps lists, nothing previews or moves until asked.
    let uninstall: UninstallState
    /// What apps no longer on this Mac left behind, for the Applications sheet's Leftovers list.
    let leftovers: LeftoversState
    /// Get apps and Updates on Homebrew; the Applications page draws Updates in every build. Without `appUpdatesOn` nothing asks
    /// Homebrew until one of those tabs opens.
    let cask: CaskState
    /// Newer versions of apps from anywhere but Homebrew; nil without `releaseServices`, so a check or a scene never asks the network.
    let releases: AppReleasesState?
    /// The background check for app updates (P1); it starts only with `appUpdatesOn`.
    @ObservationIgnored let appUpdates: AppUpdatesJob
    /// P1 is on: development builds until its release removes the switch (AU21). A property so the checks can run both.
    var appUpdatesOn = AppUpdatesSwitch.built
    /// Settings › Alerts and the reads behind it (`AlertsSwitch`): a property so the checks can run both.
    var alertsOn = AlertsSwitch.built
    /// The app's alerts, set by the delegate while `alertsOn`; `nil` in checks and scenes that give none.
    var alerts: AlertMonitor?
    /// Agent worktrees on the Agents page (§3.2) and their Move to Trash: development builds only
    /// until the owner approves it (W17). A property so the checks can run both.
    var agentWorktreesOn = AgentWorktreesSwitch.built
    /// The Projects state reads the agent worktree list: with the Agents page's card, or for the board's Projects sheet while its
    /// own switch is on (widget-board D124). Without the board the Projects page reads none.
    var projectsReadWorktrees: Bool { agentWorktreesOn || AgentWorktreesSwitch.isOn }
    /// The worktrees card's list, ticks, sizes and move; core runs git and moves, this only asks.
    let worktrees: AgentWorktreesState
    @ObservationIgnored private let catalog = AppCatalog()
    /// The permission guides and what macOS reports; nothing here requests a permission by itself.
    let permissions: PermissionsState
    /// The settings store (SW2): one instance, made by the app delegate and shared with every scene.
    let settings: AppSettings
    @ObservationIgnored private let processEngine: any ProcessEngine
    @ObservationIgnored private let limitReader: @Sendable (Set<AgentTool>) -> AgentLimitReads
    /// Asks Anthropic's server for Claude Code's limits; only the app passes one, so no check ever goes online.
    @ObservationIgnored private let claudeServer: ClaudeUsageClient?
    /// The server's figures were shown, so Claude's limit history may hold them; cleared when they are dropped with the switch.
    @ObservationIgnored private var claudeServerShown = false
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var pendingRefresh = false
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var portsDue = true
    @ObservationIgnored private var lastPortsProbe: TimeInterval = -.infinity
    /// The selected process's detail runs its own `lsof` and two process samples, so it keeps the ports' pace, not the list's.
    @ObservationIgnored private var detailDue = true
    @ObservationIgnored private var lastDetailProbe: TimeInterval = -.infinity
    /// Set when the window shows again: CPU from the first sample would average the whole pause.
    @ObservationIgnored private var resumed = false
    /// When the last process read started, on `uptime`'s clock; `nil` before the first, or after a read whose CPU covered too short a
    /// stretch to hold for 25 s (the next tick reads the list again).
    @ObservationIgnored private var lastProcessRead: TimeInterval?
    /// When the last list read started whatever its window, for judging whether the next one's CPU window is short; `lastProcessRead`
    /// only marks the reads held for 25 s.
    @ObservationIgnored private var lastListStart: TimeInterval?
    @ObservationIgnored private var totalsTask: Task<Void, Never>?
    /// Bumped by each list read's `apply`: a totals or PID read that began before it is older than what it applied, and is dropped.
    @ObservationIgnored private(set) var listGeneration = 0
    // The list arrives before the folders. An Agents sheet action must wait for roots from that same list.
    @ObservationIgnored private var agentGeneration: Int?
    var agentSampleReady: Bool { readsAgents && snapshotIsCurrent && agentGeneration == listGeneration }
    /// The clock `tick` decides by; a check replaces it to step through 25 s without waiting.
    @ObservationIgnored var uptime: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    @ObservationIgnored private var visibleInterval = 0
    /// What `reconcile` last saw, to tell which reader started or stopped.
    @ObservationIgnored private var demand = Demand(window: true, popover: false)
    @ObservationIgnored private var loop: Task<Void, Never>?
    /// A reader asked for a sample loop; a state that never did (checks) takes samples only when told to.
    @ObservationIgnored private var loopWanted = false
    @ObservationIgnored private var sleepObservers: [any NSObjectProtocol] = []
    /// What `settingsChanged` last applied, to tell a new pace or a newly hidden sidebar page from a change it already handled.
    @ObservationIgnored private var appliedInterval = AppSettings.Default.refreshInterval
    @ObservationIgnored private var appliedHiddenPages = Set<Screen>()
    /// What Smart Clean and core were last given (`applyCleanChoices`).
    @ObservationIgnored var appliedHiddenCards: Set<String> = []
    /// An import is writing (`importSettings`): no scheduled scan starts between its schedule and its kept paths.
    @ObservationIgnored var importsSettings = false
    @ObservationIgnored var appliedLeftOutFolders: [String] = []
    @ObservationIgnored var leftOutRetry: Task<Void, Never>?
    @ObservationIgnored private var appliedIdleDays = AppSettings.Default.buildOutputIdleDays
    @ObservationIgnored private var appliedProjectFolders: [String] = []
    /// What the menu bar's readings last asked of the background reads (thermal observing, the limit read), to tell a change.
    @ObservationIgnored private var appliedMenuBarNeeds = MenuBarNeeds(heat: false, limits: false)
    /// Whether this Mac has a battery, for the menu bar's rows; a check replaces it.
    @ObservationIgnored var menuBarHasBattery = NavigationSections.macHasBattery
    /// The least time between two probes of the listening ports and the selected process's detail (both run `lsof`); they ride the list
    /// read, so they come at most once per list read, every `ResourceSeries.sampleInterval`, never more often than this.
    nonisolated static let portsMinInterval: TimeInterval = 10
    /// Extra list reads a fresh session takes before CPU is measured (core measures a process from its third read).
    nonisolated static let warmUpReads = 2

    /// `processEngine`, `cleanEngine`, `storageEngine`, `uninstallEngine` and `caskEngine` replace the engine for the process
    /// list, Clean, Storage and Apps only (checks and snapshot fixtures); `browserTabSource` the Browsers page's tabs; `permissions` replaces the defaults and checks the
    /// guides use; `cleanDefaults` and `now` give Clean its own store and clock; `limitReader` replaces the agents' limit
    /// files, `claudeServer` asks Anthropic's server for Claude Code's (the app's own client; `nil` stays offline) and `limitsHome` is where Claude Code's settings are looked for and changed. `settings` is the app's one settings store; without it the state makes its own over `cleanDefaults`, so a check
    /// never touches the standard defaults. The app passes only `settings`.
    init(engine: Engine = Engine(), processEngine: (any ProcessEngine)? = nil, cleanEngine: (any CleanEngine)? = nil,
         storageEngine: (any StorageEngine)? = nil, largeFilesEngine: (any LargeFilesEngine)? = nil,
         duplicatesEngine: (any DuplicatesEngine)? = nil, dockerEngine: (any DockerEngine)? = nil, uninstallEngine: (any UninstallEngine)? = nil,
         leftoversEngine: (any LeftoversEngine)? = nil,
         caskEngine: (any CaskEngine)? = nil, releaseServices: AppReleasesState.Services? = nil, worktreeEngine: (any WorktreeEngine)? = nil, browsersEngine: (any BrowsersEngine)? = nil,
         browserTabSource: (any BrowserTabSource)? = nil, loginItemsEngine: (any LoginItemsEngine)? = nil, markerDirectory: URL = InFlightMarker.defaultDirectory, permissions: PermissionsState? = nil,
         cleanDefaults: UserDefaults = .standard, now: @escaping () -> Date = Date.init,
         limitReader: @escaping @Sendable (Set<AgentTool>) -> AgentLimitReads = { AgentLimitReads.read(tools: $0) },
         claudeServer: ClaudeUsageClient? = nil,
         limitsHome: URL = FileManager.default.homeDirectoryForCurrentUser, settings: AppSettings? = nil,
         terminate: ActionState.Terminate? = nil, quitApp: ActionState.QuitApp? = nil) {
        self.processEngine = processEngine ?? engine
        self.settings = settings ?? AppSettings(defaults: cleanDefaults)
        self.limitReader = limitReader
        self.claudeServer = claudeServer
        self.limitsHome = limitsHome
        defaults = cleanDefaults
        foundTotals = SidebarFoundStore.load(from: cleanDefaults)
        lookStorage = LookStorageSplitState(defaults: cleanDefaults)
        claudeOfferCollapsed = defaults.bool(forKey: Self.claudeOfferKey)
        self.permissions = permissions ?? PermissionsState()
        // `terminate` and `quitApp` replace Quit and Force Quit for a fixture whose PIDs could be real processes on this Mac.
        actions = ActionState(terminate: terminate ?? { try await engine.terminate($0, kind: $1) },
                              quitApp: quitApp ?? { await AppQuit.quit($0) },
                              stopTool: { [stops = cleanEngine ?? engine] in try await stops.cleanStopTool($0) }, marker: InFlightMarker(directory: markerDirectory))
        clean = CleanState(engine: cleanEngine ?? engine, actions: actions, defaults: cleanDefaults, now: now)
        storage = StorageState(engine: storageEngine ?? engine)
        trash = TrashTileState(engine: storageEngine ?? engine)
        putBack = PutBackState(engine: cleanEngine ?? engine, actions: actions)
        breakdown = DiskBreakdownState(engine: storageEngine ?? engine, now: now)
        largeFiles = LargeFilesState(engine: largeFilesEngine ?? engine, actions: actions, now: now)
        if let cleanEngine { cleanFolderEngine = cleanEngine as? any CleanFolderEngine } else { cleanFolderEngine = engine }
        largeFilesFolderEngine = largeFilesEngine ?? engine
        duplicates = DuplicatesState(engine: duplicatesEngine ?? engine, actions: actions, now: now)
        duplicatesFolderEngine = duplicatesEngine ?? engine
        folderClock = now
        let sharedActions = actions
        // Projects and Browsers scan their Clean categories on their own state: never Smart Clean's scan, results or ticks (IS1, IS3).
        let pageBase: any CleanEngine = cleanEngine ?? engine
        browsers = BrowsersState(engine: browsersEngine ?? engine,
                                 clean: Self.pageClean(.browsers, base: pageBase, actions: actions, defaults: cleanDefaults, now: now),
                                 actions: sharedActions,
                                 tabs: browserTabSource.map { BrowserTabsState(source: $0, actions: sharedActions) }, now: now)
        worktrees = AgentWorktreesState(engine: worktreeEngine ?? engine, actions: actions)
        // Projects lists the agent worktrees under their projects and moves them with its one Clean, through the Agents card's state.
        projects = ProjectsState(engine: cleanEngine ?? engine,
                                 clean: Self.pageClean(.projects, base: pageBase, actions: actions, defaults: cleanDefaults, now: now),
                                 actions: sharedActions, worktrees: worktrees, now: now)
        docker = DockerState(engine: dockerEngine ?? engine, actions: actions)
        uninstall = UninstallState(engine: uninstallEngine ?? engine, actions: actions)
        leftovers = LeftoversState(engine: leftoversEngine ?? engine, actions: actions, now: now)
        loginItems = LoginItemsState(engine: loginItemsEngine ?? engine, actions: actions, now: now)
        cask = CaskState(engine: caskEngine ?? engine, actions: actions)
        releases = releaseServices.map { AppReleasesState(services: $0, actions: sharedActions, now: now) }
        appUpdates = AppUpdatesJob(cask: cask, uninstall: uninstall, defaults: cleanDefaults, now: now)
        releases?.onUpdated = { [uninstall] in uninstall.list(keepingRows: true) }
        actions.onFinish = { [weak self] in self?.requestRefresh(includingPorts: true) }
        // The end of a tracked write reads the disk once, for the window and the menu bar alike.
        actions.onTrackedEnd = { [weak self] in self?.trackedWriteEnded() }
        actions.onRemoved = { [weak self] in self?.boardRemoved($0) }
        // A new write makes what an earlier Empty Trash freed old news; that run's own start comes before its figure is set.
        actions.onTrackedBegin = { [weak self] in self?.emptiedTrash = nil }
        storage.onCapacity = { [weak self] in self?.machine?.adopt(disk: $0) }
        storage.holdsCapacity = { [weak self] in self?.holdsDiskFigure ?? false }
        // Core runs scans of different features together and gives a write its gate alone
        // (PR8–PR10): a scan waits only for a write elsewhere, a write for any scan elsewhere.
        // Smart Clean's folder state shares Clean's scan slot in core: each waits for the other (folder-scope FS10).
        // An Undo puts back from the Trash: any run on the shared state that emptied it ends every page's Undo, on screen or not.
        clean.readsContainers = { [weak self] in self?.readsEverything == true }
        clean.reportArrived = { [weak self] in
            self?.trashEmptied(by: $0)
            self?.boardRemoved(by: $0)
        }
        for (page, tile) in [(projects.clean, Screen.projects), (browsers.clean, Screen.browsers)] {
            page.reportArrived = { [weak self] in
                self?.boardRemoved(BoardRemoval(tile: tile.rawValue, freed: $0.bytesFreed, moved: $0.bytesMovedToTrash,
                                                wentWrong: $0.failedCount > 0 || $0.skippedCount > 0 || $0.stopped != nil))
            }
        }
        clean.trashFoundEmpty = { [weak self] in self?.noTrashToEmpty() }
        clean.trashHoldsUndo = { [weak self] in self?.trashHoldsUndo == true }
        clean.writeElsewhere = { [weak self] in self?.runningWrite(besides: .clean) != nil || self?.smartCleanFolderBusy == true }
        // The disk measurement and a folder scan share Storage's scan slot in core: each waits for the other.
        storage.writeElsewhere = { [weak self] in self?.runningWrite(besides: .storage) != nil || self?.breakdown.holdsSlot == true }
        storage.onScanSettled = { [weak self] in self?.storageFolderSettled() }
        storage.onFolder = { [weak self] in
            self?.breakdown.showsDisk = false
            self?.storageFolderAsked()
        }
        putBack.returnedPaths = { [weak self] in self?.filesReturned($0, by: nil) }
        putBack.isFront = { [weak self] in self?.isFront() ?? true }
        breakdown.accessObserved = { [weak self] in
            if case .observed = self?.permissions.observation(.fullDiskAccess) { return true }
            return false
        }
        breakdown.heldBy = { [weak self] in
            guard let self else { return nil }
            return runningWrite(besides: .storage) ?? (storage.holdsSlot ? DiskBreakdownState.folderScanName : nil)
        }
        largeFiles.writeElsewhere = { [weak self] in self?.runningWrite(besides: .largeFiles) != nil || self?.largeFilesFolderBusy == true }
        storage.heldBy = { [weak self] in
            self?.runningWrite(besides: .storage) ?? (self?.breakdown.holdsSlot == true ? DiskBreakdownState.measurementName : nil)
        }
        largeFiles.readsMediaLibraries = { [weak self] in self?.readsEverything == true }
        largeFiles.heldBy = { [weak self] in self?.runningWrite(besides: .largeFiles) }
        largeFiles.runsBesideWrite = { [weak self] in self?.scansBesideHomebrew(.largeFiles) == true && self?.largeFilesFolderBusy != true }
        duplicates.runsBesideWrite = { [weak self] in self?.scansBesideHomebrew(.duplicates) == true && self?.duplicatesFolderBusy != true }
        browsers.runsBesideWrite = { [weak self] in self?.scansBesideHomebrew(.browsers) == true }
        docker.runsBesideWrite = { [weak self] in self?.scansBesideHomebrew(.docker) == true }
        clean.heldBy = { [weak self] in
            guard let self else { return nil }
            return runningWrite(besides: .clean) ?? (smartCleanFolderBusy ? "Smart Clean" : nil)
        }
        clean.scanElsewhere = { [weak self] in
            self?.runningScan(besides: .clean)?.holdsUp ?? (self?.smartCleanFolderScanning == true ? RunningScan.clean.holdsUp : nil)
        }
        largeFiles.scanElsewhere = { [weak self] in
            self?.runningScan(besides: .largeFiles)?.holdsUp ?? (self?.largeFilesFolderScanning == true ? RunningScan.largeFiles.holdsUp : nil)
        }
        // A folder's Duplicates scan shares the home's scan slot in core: each waits for the other.
        duplicates.editsAfterMove = { true }
        duplicates.writeElsewhere = { [weak self] in self?.runningWrite(besides: .duplicates) != nil || self?.duplicatesFolderBusy == true }
        duplicates.scanElsewhere = { [weak self] in
            self?.runningScan(besides: .duplicates)?.holdsUp ?? (self?.duplicatesFolderScanning == true ? RunningScan.duplicates.holdsUp : nil)
        }
        browsers.writeElsewhere = { [weak self] in self?.runningWrite(besides: .browsers) }
        browsers.safariData = self.permissions.safariData
        docker.writeElsewhere = { [weak self] in self?.runningWrite(besides: .docker) }
        docker.scanElsewhere = { [weak self] in self?.runningScan(besides: .docker)?.holdsUp }
        leftovers.writeElsewhere = { [weak self] in self?.runningWrite(besides: .leftovers) }
        leftovers.scanElsewhere = { [weak self] in self?.runningScan(besides: .leftovers)?.holdsUp }
        leftovers.readsContainers = { [weak self] in self?.readsEverything == true }
        uninstall.scanElsewhere = { [weak self] in self?.runningScan(besides: .appList)?.holdsUp }
        cask.scanElsewhere = { [weak self] in self?.scanHoldingHomebrew?.holdsUp }
        uninstall.otherOperation = { [weak self] in self?.runningWrite(besides: .appList) }
        worktrees.scanElsewhere = { [weak self] in self?.runningScans.first?.holdsUp }
        // A worktree takes its build output with it, which Smart Clean and Projects both list.
        worktrees.movedPaths = { [weak self] in self?.filesMoved($0, by: nil) }
        shareMoves(of: largeFiles)
        shareMoves(of: duplicates)
        projects.sessions = { [weak self] in self?.agentSessions ?? [] }
        projects.readsWorktrees = { [weak self] in self?.projectsReadWorktrees == true }
        nameTrashedWorktrees(in: clean)
        for state in pageCleanStates { nameTrashedWorktrees(in: state) }
        clean.hiddenCards = { [settings = self.settings] in settings.hiddenSmartCleanCards }
        clean.buildOutputIdleDays = { [settings = self.settings] in settings.buildOutputIdleDays }
        clean.projectFolders = { [settings = self.settings] in settings.projectFolders }
        // Settings' Trash switch and idle days are bound to the whole home's state, and a folder's state follows them (folder-scope FS9):
        // they wait while either is busy, and a flip reaches the folder's state with its preview dropped.
        // The pages' own states follow the same switches.
        clean.busyElsewhere = { [weak self] in self?.smartCleanFolderBusy == true || self?.pageCleanStates.contains(where: \.isBusy) == true }
        clean.trashesRebuiltChanged = { [weak self] on in
            for state in (self?.smartCleanFolderStates ?? []) + (self?.pageCleanStates ?? []) { state.setTrashesRebuilt(on) }
        }
        followClean(projects.clean, as: .projects)
        followClean(browsers.clean, as: .browsers)
        for state in [clean] + pageCleanStates { shareWrites(of: state) }
        appliedInterval = self.settings.refreshInterval
        appliedMenuBarNeeds = menuBarNeeds
        appliedHiddenPages = NavigationSections.effectiveHidden(self.settings.hiddenSidebarPages)
        appliedIdleDays = self.settings.buildOutputIdleDays
        appliedProjectFolders = self.settings.projectFolders
        CriticalLevels.apply(self.settings.alertLevels, warnings: self.settings.warningLevels)
        SizeUnit.apply(self.settings.sizeUnit)
        // Before anything can scan: core is idle here, so it always takes the list.
        appliedHiddenCards = self.settings.hiddenSmartCleanCards
        let leftOut = self.settings.leftOutFolders
        if !leftOut.isEmpty, (try? clean.useLeftOutFolders(leftOut)) != nil { appliedLeftOutFolders = leftOut }
        observeSettings()
        // What the rows would say at launch was already there: only a job of this session is new.
        markEveryRowSeen()
        trackFound()
        // The scan `Allow Full Disk Access` kept runs once access is observed in this session (B10).
        self.permissions.resumesScan = { [weak self] scan in _ = self?.resumeScan(scan) }
    }

    isolated deinit {
        sleepObservers.forEach(NSWorkspace.shared.notificationCenter.removeObserver)
    }

    /// A finished Clean's report, the whole home's or a folder's: when it says the Trash was emptied, every Undo that puts back from it
    /// ends, Browsers', Large Files' and Duplicates' (the last two on the home's list and a folder's). Any other report changes nothing.
    func trashEmptied(by report: FfiRemovalReport) {
        guard report.results.contains(where: { $0.outcome == .trashEmptied }) else { return }
        browsers.trashEmptied()
        for files in [largeFiles, largeFilesFolder?.files] { files?.trashEmptied() }
        for page in [duplicates, duplicatesFolder?.state] { page?.trashEmptied() }
        noTrashToEmpty()
    }

    /// Nothing to empty, by a run's report or because Empty Trash read the Trash and found nothing in it. The second alone ends no Undo:
    /// the scan reads the home's Trash, and a file from iCloud Drive or another disk goes to its own.
    func noTrashToEmpty() {
        projects.noteTrashEmptied()
        uninstall.noteTrashEmptied()
    }

    /// An Undo that a tool still offers and that puts back from the Trash.
    var trashHoldsUndo: Bool {
        browsers.undoStands || [largeFiles, largeFilesFolder?.files].contains { $0?.lastMove?.moveID != nil }
            || [duplicates, duplicatesFolder?.state].contains { $0?.lastRun?.moveID != nil }
    }

    /// Storage Explorer shows `Find large files` (LF4): the disk reading is not normal
    /// and the Large Files page is in the sidebar.
    var offersLargeFilesFromStorage: Bool {
        LargeFilesEntry.isOffered(disk: diskSeverity, pageListed: listedScreens.contains(.largeFiles))
    }

    /// Starts the background check once, at launch, with `appUpdatesOn` (P1). The Applications row remembers across launches which
    /// updates it last showed in a visible window (UP5), and a Homebrew run that changed an app reads Installed again (UP3).
    @discardableResult
    func startAppUpdates(tick: Duration? = UpdateCheckSchedule.tick) -> Task<Void, Never>? {
        guard appUpdatesOn else { return nil }
        seenOutcomes[.apps] = appUpdates.seenUpdates
        cask.onRunFinished = { [weak self] report in
            if !report.done.isEmpty { self?.uninstall.list(keepingRows: true) }
        }
        appUpdates.onFinish = { [weak self] in self?.acknowledgeAppsIfShown() }
        appUpdates.otherWorkOpen = { [weak self] in
            guard let self else { return false }
            return runningWrite(besides: .caskList) != nil || ([clean] + pageCleanStates).contains { $0.pendingConfirmation != nil }
                || uninstall.isOpen
        }
        return appUpdates.start(tick: tick)
    }

    /// The Apps tab came up: what its tiles show is read now, not when the launch check starts (15 s in). The app list joins a read under
    /// way and is read once; Homebrew busy elsewhere leaves the updates for the next time the tab comes up.
    func readAppsTab() {
        _ = uninstall.loadAutomatically()
        if cask.outdated == .idle { cask.loadOutdated(quietBusy: true) }
    }

    /// Applications is on screen in a visible window: what its row says now counts as seen.
    func acknowledgeAppsIfShown() {
        if appUpdatesOn, showsApplications { markSeen(.apps) }
    }

    /// Opens the Large Files page on the whole home: Storage's `Find Large Files`. Like the sidebar row, it
    /// starts no scan; unlike it, a folder on the page goes first, as its ✕ takes it (folder-scope FS8). A running preview, move or Undo
    /// or an open move confirmation keeps the folder (`holdsFolderPage`), and so does a last move whose Undo is still offered: only the
    /// chip's ✕ gives that Undo up, so the popover's Large Files then opens the folder's page. With the board on, the sheet opens over
    /// the folder as it is, its scan, list and ticks kept, as Search's route does (D94: a scan runs on when the sheet closes); only the
    /// sheet's own `Whole Home` leaves it.
    func openLargeFiles() {
        screen = .largeFiles
    }

    /// The scans running now, each holding one of core's scan slots.
    var runningScans: [RunningScan] {
        var scans: [RunningScan] = []
        if clean.phase == .scanning || smartCleanFolderScanning { scans.append(.clean) }
        if projects.clean.phase == .scanning { scans.append(.projects) }
        // The disk measurement holds Storage's scan slot too, so every write elsewhere waits for it (PR10).
        if storage.holdsSlot || breakdown.holdsSlot { scans.append(.storage) }
        if largeFiles.holdsSlot || largeFilesFolderScanning { scans.append(.largeFiles) }
        if browsers.phase == .scanning || browsers.clean.phase == .scanning { scans.append(.browsers) }
        if duplicates.holdsSlot || duplicatesFolderScanning { scans.append(.duplicates) }
        if uninstall.isListing { scans.append(.appList) }
        if cask.isLoadingLists { scans.append(.caskList) }
        if docker.isScanning { scans.append(.docker) }
        if leftovers.isScanning { scans.append(.leftovers) }
        return scans
    }

    /// A scan of another feature than `own`, which holds up every write `own` could start.
    func runningScan(besides own: RunningScan) -> RunningScan? { runningScans.first { $0 != own } }

    /// The name of a write running on another screen than `own`'s, which holds core's gate alone: no scan starts beside it, except
    /// beside Homebrew's (`scansBesideHomebrew`).
    func runningWrite(besides own: RunningScan) -> String? { runningWrites(besides: own).first?.name }

    /// The writes running on another screen than `own`'s, the one a held control names first.
    func runningWrites(besides own: RunningScan) -> [RunningWrite] {
        var writes: [RunningWrite] = []
        if own != .clean {
            if clean.phase == .executing || smartCleanFolder?.clean.phase == .executing {
                writes.append(.clean)
            } else if clean.protection.isWriting || smartCleanFolder?.clean.protection.isWriting == true {
                writes.append(.keptRule)
            }
        }
        if own != .largeFiles, largeFiles.isWorking || largeFilesFolder?.files.isWorking == true { writes.append(.largeFiles) }
        if own != .projects, projects.cleaning || projects.clean.writes { writes.append(.projects) }
        if own != .browsers, browsers.cleaning || browsers.clean.writes { writes.append(.browsers) }
        if own != .duplicates, duplicates.isWorking || duplicatesFolder?.state.isWorking == true { writes.append(.duplicates) }
        // A review's preview takes the gate as a write too, for as long as core builds it.
        if own != .appList, uninstall.phase == .executing || uninstall.previewLoading { writes.append(.uninstall) }
        if own != .leftovers, leftovers.isMoving { writes.append(.leftovers) }
        if own != .caskList, cask.holdsGate { writes.append(.homebrew) }
        if own != .docker, docker.cleaning { writes.append(.docker) }
        if worktrees.isMoving { writes.append(.worktrees) }
        if loginItems.isChanging { writes.append(.loginItems) }
        if putBack.isWorking { writes.append(.putBack) }
        if let tool = actions.stoppingTool { writes.append(.stoppingTool(tool)) }
        return writes
    }

    /// The scans left to start by themselves (`WaitingStates.swift`): in memory only, so nothing starts at launch.
    var queuedScans: Set<RunningScan> = []
    @ObservationIgnored var watchesQueuedScans = false

    /// Overview's "Find space to clean": opens Smart Clean and, unless Clean is already busy or showing a review, starts its scan.
    /// The button's label says it scans; opening Smart Clean from the sidebar never does. It scans every category of the three
    /// card screens once (SM6), by ID: an empty list would drop the whole discovery.
    /// Before the first scan after a skipped permission step, Smart Clean opens without scanning: its idle page asks first
    /// (R7, Inferred: FX2 is a scan control).
    /// It is the whole home's button (folder-scope FS8, FS11): a folder on the page goes first, as its ✕ takes it. A folder's Clean, rule
    /// change, preview being built or open confirmation keeps it there (`holdsFolderPage`), and then nothing scans: the whole home's scan
    /// would run unseen behind it and hold its controls.
    @discardableResult
    func findSpaceToClean() -> Task<Void, Never>? {
        // The scan runs in the Smart Clean sheet and no page opens (widget-board D68).
        boardScanSmartClean()
    }

    /// Overview's Scan: Smart Clean's own scan, started where the person is (this reverses NL-F14, which had no Scan on Overview).
    /// A folder's Smart Clean page, a scan that must first ask for access, a folder scan still settling, or a scan that is blocked (an operation
    /// runs, or the review is open) goes through Smart Clean's own
    /// entry point, which opens its page for the ask.
    @discardableResult
    func scanSmartCleanFromOverview() -> Task<Void, Never>? {
        boardScanSmartClean()
    }

    /// The scan `Allow Full Disk Access` asked for, after macOS quit and reopened TinySift with access granted (R7, FX4): its page, then
    /// the scan, as the person's own button would start it.
    @discardableResult
    func resumeScan(_ scan: PendingScan) -> Task<Void, Never>? {
        switch scan {
        case .smartClean, .boardSmartClean:
            // The person already asked for this scan: held, it is next. A folder's sheet goes first, since leaving it drops a queued scan.
            leaveSmartCleanFolder()
            if scanJob(for: .clean) != nil { queueScan(.clean) }
            // It may start by itself long after the press (access read on the way back), so it takes no other sheet's place.
            return boardScanSmartClean(opensSheet: boardSheet == nil)
        case .storageHome:
            // The board has no Storage sheet yet (D68): a scan nobody could see would hold core's scan slot. None starts.
            return nil
        case .largeFilesHome:
            // The Large Files sheet opens and shows the scan.
            openLargeFiles()
            guard largeFilesFolder == nil else { return nil }
            // The person already asked for this scan: held, it is next.
            if scanJob(for: .largeFiles) != nil { queueScan(.largeFiles) }
            return largeFiles.scan(in: nil)
        case .everything:
            // As Smart Clean's above: it may start long after the press, so it takes no other sheet's place.
            if boardSheet == nil {
                boardTrail = []
                boardSheet = .everything
            }
            return scanEverything()
        }
    }

    /// The menu bar popover's Review cleanup and disk warning, the menu's and a notification's Smart Clean, Overview's cleanup card: opens
    /// the screen that reviews cleanup, and never scans. Each speaks of the whole home's figure (folder-scope FS11), so a folder on the page
    /// goes first, as its ✕ takes it; a folder's Clean, rule change, preview being built or open confirmation keeps it (`holdsFolderPage`),
    /// so the confirmation is never answered on a state the page no longer draws.
    func openCleanReview() {
        leaveSmartCleanFolder()
        screen = .smartClean
    }

    /// The Smart Clean card whose Review the page opens when it next draws (the Disk map's click); `CleanFlowScreen` takes it and clears it.
    var smartCleanReviewRequest: String?

    /// The Disk map's click on a card: Smart Clean with that card's Review open, or the card's own page (`Browser Caches` opens Browsers),
    /// as a click on its Smart Clean row does. Ticks nothing.
    func openCleanReview(card id: String) {
        // On the board the card's Review row opens with its items (D79, D80), its own page's groups (Browser Caches) included.
        // A folder on Smart Clean goes first, as `openCleanReview` takes it; one that holds its page stays on the Review sheet (FS8).
        leaveSmartCleanFolder()
        openReviewSheet(smartCleanFolder == nil ? .group(id) : .top)
    }

    var selectedGroup: AppGroup? { groups.first { $0.id == groupSelection } }
    /// `groupSelection` outlives navigation, so Clean, Storage and Apps never show an inspector of the screen they came from.
    var inspectorOpen: Bool { inspectingGroup && groupSelection != nil && !screen.hasOwnDetail }
    /// Bundle paths of the apps in the last process sample: what the Apps list marks Running. Uninstall itself checks again.
    var runningBundlePaths: Set<String> { Set(groups.compactMap(\.bundlePath)) }

    /// Read the running PIDs at the press so an app launched since the last process sample can be quit safely.
    func resolveUninstallQuit(path: String, name: String) async -> AppQuit.Resolution {
        let candidates = NSWorkspace.shared.runningApplications.compactMap { app -> AppCandidate? in
            guard !app.isTerminated, let url = app.bundleURL, url.standardizedFileURL.path == path else { return nil }
            return AppCandidate(pid: app.processIdentifier, bundleURL: url, launchDate: app.launchDate)
        }
        let members = await processEngine.listFor(candidates.compactMap { UInt32(exactly: $0.pid) })
        let group = AppGroup(id: path, name: name, bundlePath: path, members: members)
        return AppQuit.resolve(group, candidates: candidates)
    }
    var effectiveSort: Sort {
        switch screen {
        case .cpu: .cpu
        case .memory: .memory
        case .overview, .agents, .network, .battery, .clean, .storage, .apps, .cachesLogs, .developer, .filesTrash, .smartClean, .largeFiles, .duplicates, .browsers, .projects, .docker, .loginItems: sort
        }
    }
    /// The selected tab's groups. Search filters inside the tab; `tabCount` tells whether the other tab matches too.
    var visibleGroups: [AppGroup] { Self.sortedGroups(matchingGroups(in: listTab), sort: effectiveSort) }
    /// Groups in `tab` that match the search; without a search, every group in the tab.
    func tabCount(_ tab: ListTab) -> Int { matchingGroups(in: tab).count }
    private func matchingGroups(in tab: ListTab) -> [AppGroup] {
        let search = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return groups.filter { $0.isApplication == (tab == .apps) && $0.matches(search) }
    }
    var ports: PortsDisplay { PortsDisplay.make(listeners: listeners, error: listenersError) }

    /// Every spoken row names its measures, including unavailable values and partial lower bounds.
    func resourceLabel(for group: AppGroup) -> String {
        let name = group.isApplication ? group.name
            : group.foldedCount > 1 ? "\(group.name), \(ResourceFormat.processes(group.foldedCount))"
            : "\(group.name), PID \(group.members.first?.pid ?? 0)"
        let cpu = "CPU \(group.cpuIsPartial ? "at least " : "")\(group.cpuText)" + (group.cpuPercent == nil ? "" : " of one core")
        let memory = "Memory \(group.memoryIsPartial ? "at least " : "")\(group.memoryText)"
        let resources: [String]
        if screen == .memory {
            let share = memoryShare(of: group).map { "\(group.memoryIsPartial ? "at least " : "")\(ResourceFormat.share($0))" } ?? "Unavailable"
            resources = ["Share of RAM \(share)", memory]
        } else if screen == .cpu {
            if let series = cpuSeries(of: group), let peak = series.peak, let average = series.average, let window = windowText(of: series) {
                resources = [cpu, "CPU trend: peak \(ResourceFormat.percent(peak)), average \(ResourceFormat.percent(average)), \(window)"]
            } else { resources = [cpu] }
        } else { resources = [cpu, memory] }
        return ([name] + resources).joined(separator: ", ")
    }

    static func sortedGroups(_ groups: [AppGroup], sort: Sort) -> [AppGroup] {
        groups.sorted { a, b in
            switch sort {
            case .cpu:
                if a.cpuPercent != b.cpuPercent { return (a.cpuPercent ?? -1) > (b.cpuPercent ?? -1) }
            case .memory:
                switch (a.memoryBytes, b.memoryBytes) {
                case let (.some(a), .some(b)) where a != b: return a > b
                case (.some, .none): return true
                case (.none, .some): return false
                default: break
                }
            case .name:
                let order = a.name.localizedCaseInsensitiveCompare(b.name)
                if order != .orderedSame { return order == .orderedAscending }
            }
            return a.id < b.id
        }
    }
    var selectedProcess: FfiProcessInfo? { selectedGroup?.members.first { $0.identity == selection } }

    func selectGroup(_ id: String?) {
        inspectingGroup = false
        guard id != groupSelection || (id == nil && selection != nil) else { return }
        groupSelection = id
        selection = nil
        resetDetail()
    }

    func toggleGroup(_ id: String) {
        selectGroup(groupSelection == id ? nil : id)
    }

    func inspectGroup(_ id: String) {
        selectGroup(id)
        inspectingGroup = true
        if let group = selectedGroup, !group.isApplication, let process = group.members.first {
            select(process.identity)
        }
    }

    func closeInspector() {
        inspectingGroup = false
        select(nil)
    }

    func select(_ identity: ProcessIdentity?) {
        if identity != nil { inspectingGroup = true }
        guard identity != selection else { return }
        selection = identity
        if let identity {
            // A port probe may know an owner that was not in the last process sample.
            groupSelection = groups.first(where: { $0.members.contains { $0.identity == identity } })?.id
        }
        resetDetail(loading: identity != nil)
        requestRefresh()
    }

    /// Drops the shown detail; a late answer for the earlier selection can no longer apply.
    private func resetDetail(error: String? = nil, loading: Bool = false) {
        generation += 1
        detailDue = true
        detail = nil
        detailError = error
        detailSampledAt = nil
        detailLoading = loading
    }

    private struct Demand: Equatable {
        let window: Bool
        let popover: Bool
        var any: Bool { window || popover }
    }

    /// Applies a change in who reads. The window's own rules are the ones it always had: hiding breaks its history, showing
    /// probes ports at once. Sampling that begins from nothing, for either reader, discards its first sample.
    private func reconcile() {
        let next = Demand(window: windowReads, popover: popoverReads)
        let previous = demand
        guard next != previous else { return }
        demand = next
        let windowChanged = next.window != previous.window
        if windowChanged || next.any != previous.any {
            visibleInterval += 1
            popoverFresh = false
            // A launch hidden between its sample and its sessions' folders would show this count again, hours old.
            openingSessions = nil
        }
        if windowChanged {
            snapshotIsCurrent = false
            if !next.window {
                history.pause()
                statsFacts.windowHidden()
            }
        }
        guard next.any else {
            loop?.cancel()
            loop = nil
            return
        }
        if !previous.any { resumed = true }
        startLoopIfNeeded()
        if next.window && !previous.window { requestRefresh(includingPorts: true) }
        else if !previous.any { requestRefresh() }
    }

    /// Ports are probed with a list read, at most every `portsMinInterval`, or when asked: each probe also
    /// samples, which would otherwise shorten the 2 s CPU interval.
    func requestRefresh(includingPorts: Bool = false) {
        if includingPorts { portsDue = true; detailDue = true }
        guard reading, !refreshing else { pendingRefresh = true; return }
        pendingRefresh = false
        refreshing = true
        refreshTask = Task { [weak self] in await self?.refresh() }
    }

    /// The window's view started: read at once and keep reading for as long as a reader is open.
    func startSampling() {
        loopWanted = true
        browsers.watchesQuits = true
        requestRefresh()
        startLoopIfNeeded()
    }

    /// One loop for every reader, owned here so it outlives the window's view. It ends when the last reader closes, so a
    /// hidden app with no popover wakes for nothing. It ticks at `Update readings every`; `tick` decides what each tick reads.
    private func startLoopIfNeeded() {
        guard loopWanted, reading, loop == nil else { return }
        let pace = Double(settings.refreshInterval)
        loop = Task { [weak self] in
            // `Task.sleep` throws only on cancellation, which ends the loop.
            while (try? await Task.sleep(for: .seconds(pace), tolerance: .seconds(pace / 10))) != nil {
                guard let self else { return }
                self.tick()
            }
        }
    }

    /// One tick of the totals' pace (SP96): the process list when 25 s have passed since the last, otherwise the machine's totals
    /// alone, so the verdicts follow every tick while the grids, the history and the streaks move every 25 s.
    func tick() {
        guard reading, !refreshing else { return }
        // Half a tick of slack, so a 25 s read is not pushed to the tick after the one that lands just short of it.
        let slack = Double(settings.refreshInterval) / 2
        if lastProcessRead.map({ uptime() - $0 >= ResourceSeries.sampleInterval - slack }) ?? true {
            requestRefresh()
        } else {
            readTotals()
        }
    }

    /// Reads the totals into `systemUsage`; a read that began before the readers changed, or overlaps a process read, is dropped.
    private func readTotals() {
        guard totalsTask == nil else { return }
        let interval = visibleInterval
        let members = detailMembers
        let generation = listGeneration
        totalsTask = Task { [weak self] in
            guard let self else { return }
            defer { totalsTask = nil }
            let usage: FfiSystemUsage?
            if let fresh = machine?.recentMenuUsage(maxAge: Double(settings.refreshInterval)) {
                usage = fresh
            } else {
                usage = await processEngine.totals()
            }
            guard let usage, !Task.isCancelled, interval == visibleInterval, !refreshing,
                  generation == listGeneration else { return }
            if systemUsage != usage {
                systemUsage = usage
            }
            // The open panel's PIDs at the same pace: the group's membership changes only on a list read (SP96).
            guard !members.isEmpty else { return }
            let rows = await processEngine.listFor(members.map(\.pid))
            guard !Task.isCancelled, interval == visibleInterval, !refreshing, generation == listGeneration else { return }
            applyDetailReads(rows)
        }
    }

    /// Waits for a totals read `tick` started, for checks.
    func waitForTotals() async { await totalsTask?.value }

    /// Applies the store's settings that act on the app at once and waits for the next change; it also hears `Reset…`.
    private func observeSettings() {
        withObservationTracking {
            _ = settings.refreshInterval
            _ = settings.hiddenSidebarPages
            _ = settings.buildOutputIdleDays
            _ = settings.hiddenSmartCleanCards
            _ = settings.leftOutFolders
            _ = settings.projectFolders
            _ = settings.menuBarStyle
            _ = settings.menuBarReadingsOn
            _ = settings.menuBarReadingOrder
            _ = settings.alertLevels
            _ = settings.warningLevels
            _ = settings.sizeUnit
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.settingsChanged()
                self?.observeSettings()
            }
        }
    }

    /// MO1: a new pace restarts the loop at the new totals' pace. The history, the culprits and the streaks keep theirs: they move with
    /// the process reads, whose 25 s pace no setting changes (SP96).
    /// CA1: a new number of idle days discards the Clean results sorted by the old one.
    /// AL2: the alerts' levels are where CPU and the disk turn critical everywhere.
    /// MO3: a page switched off while it is on screen yields to Overview; only a change does this, so `Open` from the popover or a
    /// warning line still reaches a page the sidebar leaves out.
    func settingsChanged() {
        CriticalLevels.apply(settings.alertLevels, warnings: settings.warningLevels)
        SizeUnit.apply(settings.sizeUnit)
        let interval = settings.refreshInterval
        if interval != appliedInterval {
            appliedInterval = interval
            loop?.cancel()
            loop = nil
            startLoopIfNeeded()
        }
        let hidden = NavigationSections.effectiveHidden(settings.hiddenSidebarPages)
        if hidden.subtracting(appliedHiddenPages).contains(screen) { screen = .overview }
        appliedHiddenPages = hidden
        menuBarReadingsChanged()
        let idleDays = settings.buildOutputIdleDays
        let idleDaysMoved = idleDays != appliedIdleDays
        appliedIdleDays = idleDays
        let folders = settings.projectFolders
        let folderRemoved = !Set(folders).isSuperset(of: appliedProjectFolders)
        appliedProjectFolders = folders
        // A folder's Smart Clean state sorts build output by the same number (folder-scope FS9): it answers the change as the whole
        // home's does, or its old ticks would survive and a Clean take what the new number calls active.
        for state in [clean] + smartCleanFolderStates + pageCleanStates {
            if idleDaysMoved { state.idleDaysSettingChanged() } else if folderRemoved { state.projectFolderRemoved() } else { state.idleDaysChanged() }
        }
        applyCleanChoices()
    }

    /// BR3, BR11: the menu bar now shows or no longer shows Thermal or Agent limit, so thermal observing and the limit read follow at
    /// once. A limit that becomes wanted is read now rather than at the history's next interval.
    private func menuBarReadingsChanged() {
        let needs = menuBarNeeds
        guard needs != appliedMenuBarNeeds else { return }
        let gainedLimits = needs.limits && !appliedMenuBarNeeds.limits
        appliedMenuBarNeeds = needs
        syncStatsBackground()
        guard gainedLimits, !asleep else { return }
        let facts = statsFacts
        Task { await facts.limits.readOnce() }
    }

    private var menuBarNeeds: MenuBarNeeds { MenuBarNeeds(heat: menuBarWatchesHeat, limits: menuBarReadsLimits) }

    func stop() {
        detailLoading = false
        generation += 1
        pendingRefresh = false
        loopWanted = false
        loop?.cancel()
        loop = nil
        refreshTask?.cancel()
        totalsTask?.cancel()
    }

    /// Sleep ends every reader's sampling, the window's and the popover's, and the window need not exist to hear it.
    func observeSleep() {
        guard sleepObservers.isEmpty else { return }
        let center = NSWorkspace.shared.notificationCenter
        sleepObservers = [
            center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.asleep = true }
            },
            center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.asleep = false }
            },
        ]
    }

    func waitForRefresh() async { await refreshTask?.value }

    /// Reads the limits at once and then every `AgentLimitReads.interval` until cancelled; `limitsOnScreen` and the open popover decide
    /// when it runs.
    func watchLimits(every interval: Duration = AgentLimitReads.interval) async {
        while !Task.isCancelled {
            await refreshLimits()
            guard (try? await Task.sleep(for: interval, tolerance: .seconds(5))) != nil else { return }
        }
    }

    /// Asks the reader for the tools that are on only: a tool switched off has its source left unread (AT1).
    func refreshLimits() async {
        let read = limitReader, tools = settings.agentToolsOn
        var reads = await Task.detached(priority: .utility) { read(tools) }.value
        reads.tools = tools
        if tools.contains(.claudeCode), let claudeServer {
            let answer = await claudeServer.reading(at: Date(), asks: settings.asksClaudeServer)
            // Read again: the switch may have gone off while the request was out, and its answer is not shown then.
            reads.claudeServer = settings.asksClaudeServer ? answer : nil
        }
        guard !Task.isCancelled else { return }
        if reads.claudeServer != nil {
            claudeServerShown = true
        } else if claudeServerShown, !settings.asksClaudeServer {
            // The history does not say where a reading came from: it starts over, and the status-line step's reading joins it again below.
            claudeServerShown = false
            statsFacts.limits.forget(.claudeCode)
            observeLimits(reads)
        }
        guard reads != limitReads else { return }
        limitReads = reads
        observeLimits(reads)
    }

    /// The Claude tile's buttons. `notNow` only hides the offer's sentence; the other two change Claude Code's settings on
    /// the user's press alone, then read the limits again so the tile changes at once.
    func claudeLimits(_ action: AgentLimitTile.Action) async {
        switch action {
        case .notNow:
            claudeOfferCollapsed = true
            defaults.set(true, forKey: Self.claudeOfferKey)
        case .turnOn, .turnOff:
            claudeLimitsError = nil
            let home = limitsHome, on = action == .turnOn
            let failure = await Task.detached(priority: .userInitiated) { () -> ClaudeLimitsSetup.Failure? in
                do throws(ClaudeLimitsSetup.Failure) {
                    if on { try ClaudeLimitsSetup.enable(home: home) } else { try ClaudeLimitsSetup.disable(home: home) }
                    return nil
                } catch {
                    return error
                }
            }.value
            claudeLimitsError = failure?.message
            await refreshLimits()
        }
    }

    private func refresh() async {
        let interval = visibleInterval
        defer {
            refreshing = false
            refreshTask = nil
            if pendingRefresh && reading && !Task.isCancelled {
                pendingRefresh = false
                requestRefresh()
            }
        }
        guard reading else { pendingRefresh = true; return }
        // Stamped when the read starts, so 25 s later is 25 s after the CPU window opened, not after the read returned.
        let started = uptime()
        // A read that follows the last one by less than a totals tick measures CPU over that sliver (an action, a selection, a queued
        // refresh); so does one after a pause or a warm-up. Such a list is shown, but the next tick reads again instead of waiting 25 s.
        var listed = false, listedOver: TimeInterval?
        // A launch looks at the ports beside its first lists: a slow look must not hold them back.
        var openingPorts: Task<Void, Never>?
        var shortWindow = resumed || lastListStart.map { started - $0 < Double(settings.refreshInterval) } ?? false
        do {
            // A discarded sample restarts the CPU deltas; the engine spaces the next one.
            if resumed {
                resumed = false
                let (discarded, over) = try await listForHistory()
                // The history alone keeps it: it covers the time nothing was open.
                if appHistory != nil { await keepInAppHistory(discarded, over: over) }
                try Task.checkCancellation()
                guard interval == visibleInterval else { return }
            }
            var (result, over) = try await listForHistory()
            // A list that has not measured CPU yet (a fresh session) reads again 0.25 s later, twice at most, rather than showing no CPU
            // until the third 25 s read.
            // A launch's first figures do not wait for it, and leave with a launch that ends before its sample.
            let opening = sampledAt == nil && ReadyAtLaunchSwitch.isOn
            defer { if opening, sampledAt == nil { (systemUsage, openingSessions) = (nil, nil) } }
            for _ in 0..<Self.warmUpReads where !result.cpuMeasured {
                shortWindow = true
                if opening {
                    try Task.checkCancellation()
                    guard interval == visibleInterval else { return }
                    showOpening(result)
                    if openingPorts == nil { openingPorts = Task { await probePorts(interval: interval) } }
                }
                try await Task.sleep(for: .milliseconds(250))
                guard interval == visibleInterval else { return }
                (result, over) = try await listForHistory()
            }
            try Task.checkCancellation()
            // A read started before hiding cannot make the next visible interval look fresh.
            guard interval == visibleInterval else { return }
            lastListStart = started
            lastProcessRead = shortWindow ? nil : started
            apply(result)
            (listed, listedOver) = (true, over)
        } catch is CancellationError { return }
        catch {
            guard interval == visibleInterval else { return }
            recordListError(error)
        }
        if readsAgents { await refreshAgentSessions(interval: interval) }
        // Before anything else waits: the history reads the energy counters beside the list they belong to.
        if listed, !Task.isCancelled, interval == visibleInterval { await keepInAppHistory(over: listedOver) }
        if !Task.isCancelled, windowReads, let selection { await refreshDetail(selection, generation: generation, interval: interval) }
        else { detailLoading = false }
        guard interval == visibleInterval else { return }
        observeStatsFacts()
        if let openingPorts { await withTaskCancellationHandler { await openingPorts.value } onCancel: { openingPorts.cancel() } }
        await probePorts(interval: interval)
    }

    /// What a launch's list already tells while CPU per process is still being measured: memory from the first, the machine's CPU and
    /// network from the second, and how many sessions are open. The list itself, and who works, wait for `apply`.
    private func showOpening(_ snapshot: FfiProcessSnapshot) {
        systemUsage = snapshot.systemUsage
        if readsAgents { openingSessions = AgentSessions.make(snapshot.processes, workingDirectories: [:], tools: settings.agentToolsOn) }
    }

    private func probePorts(interval: Int) async {
        let now = ProcessInfo.processInfo.systemUptime
        // Only the screens that show ports, and search, read them; the first tick back on one probes at once.
        guard screen.showsPorts || searchIsShowing else { portsDue = true; return }
        guard !Task.isCancelled, windowReads, portsDue || now - lastPortsProbe >= Self.portsMinInterval else { return }
        portsDue = false
        lastPortsProbe = now
        do {
            let result = try await processEngine.listeners()
            try Task.checkCancellation()
            guard interval == visibleInterval else { return }
            applyListeners(result)
        } catch is CancellationError { return }
        catch {
            guard interval == visibleInterval else { return }
            recordListenersError(error)
        }
    }

    /// The app history's read while nothing is open (D372). It changes nothing the window shows; a window opened meanwhile reads for itself.
    func readAppsInBackground() async {
        guard let (result, over) = try? await listForHistory(), !asleep else { return }
        await keepInAppHistory(result, over: over)
    }

    /// A process list, with the seconds its CPU figures cover: core measures them from the list before, whoever asked for that one and whether
    /// or not it was shown.
    private func listForHistory() async throws -> (result: FfiProcessSnapshot, over: TimeInterval?) {
        let result = try await processEngine.list()
        let over = appHistory?.listed()
        // A fresh session measures no CPU in its first lists: they only start the next one's count.
        return (result, result.cpuMeasured ? over : 0)
    }

    /// A list that no screen shows joins the history.
    private func keepInAppHistory(_ result: FfiProcessSnapshot, over: TimeInterval?) async {
        let rows = result.processes, tools = settings.agentToolsOn
        let roots = readsAgents ? AgentSessions.roots(in: rows, tools: tools).map(\.row.pid) : []
        let folders = roots.isEmpty ? [:] : await processEngine.workingDirectories(roots)
        let sessions = readsAgents ? AgentSessions.make(rows, workingDirectories: folders, tools: tools) : []
        await appHistory?.add(groups: AppGroups.make(rows, catalog: catalog.descriptors(for: rows)), sessions: sessions,
                              cores: result.systemUsage.logicalCores.map(Int.init) ?? logicalCores, machine: machine, over: over)
    }

    func applyListeners(_ result: FfiListeners) {
        listeners = result
        listenersError = nil
    }

    /// A failed probe is an error state, never an empty list.
    func recordListenersError(_ error: any Error) {
        listeners = nil
        listenersError = "Cannot read listening ports. \(ActionCopy.describe(error))"
    }

    func recordListError(_ error: any Error) {
        listError = "Cannot refresh processes. \(ActionCopy.describe(error))"
        snapshotIsCurrent = false
        popoverFresh = false
    }

    func apply(_ snapshot: FfiProcessSnapshot) {
        listGeneration += 1
        processes = snapshot.processes
        systemUsage = snapshot.systemUsage
        listCPUPercent = snapshot.systemUsage.cpuWarmingUp ? nil : snapshot.systemUsage.cpuPercent
        detailReads = [:]
        let selectedMembers = Set(selectedGroup?.members.map(\.identity) ?? [])
        groups = AppGroups.make(processes, catalog: catalog.descriptors(for: processes))
        // Same-name processes fold into one group and unfold again as they come and go (SP86): the selection follows its own
        // processes, by PID plus start time, into the group that holds them now. A relaunch has new identities and is not followed.
        if let id = groupSelection, !groups.contains(where: { $0.id == id }), !selectedMembers.isEmpty {
            groupSelection = groups.first { $0.members.contains { selectedMembers.contains($0.identity) } }?.id ?? id
        }
        // Behind the switch the rows depend on this sample's sessions, so the ranking waits for them (`refreshAgentSessions`).
        if !ranksAfterSessions { advanceOverviewRanking() }
        catalog.pruneNames(for: groups)
        refreshDetailMembers()
        let at = Date(timeIntervalSince1970: TimeInterval(snapshot.sampledAt))
        sampledAt = at
        let usage = snapshot.systemUsage
        // The window's chart records only what the window sampled; the popover's reads leave it alone.
        if windowReads {
            let stats = statsSample(usage: usage)
            history.record(at: at, cpu: usage.cpuWarmingUp ? nil : usage.cpuPercent.map { Double($0) },
                           memoryUsed: usage.memoryUsedBytes, groups: (stats.apps ?? groups) + lookTrackedRows(apps: stats.apps ?? groups, sessions: stats.sessions),
                           extras: stats.series)
            culprits.record(stats.culprits, at: at)
        }
        listError = nil
        snapshotIsCurrent = windowReads
        popoverFresh = reading
        if groupSelection == nil, let selection {
            // Resolve only the captured PID + start time, never a later owner of the same PID.
            groupSelection = groups.first(where: { $0.members.contains { $0.identity == selection } })?.id
            if groupSelection == nil {
                actions.post(ActionNotice(tone: .info,
                    text: "The process you chose (PID \(selection.pid)) is not in the current sample. Select a current port owner or process."))
            }
        }
        if let groupSelection, !groups.contains(where: { $0.id == groupSelection }) {
            selection = nil
            // Its row is gone; a relaunch under the same bundle path must not reopen these details.
            inspectingGroup = false
            resetDetail(error: "This app is no longer in the current sample. Select a running app.")
        }
        if selection == nil, selectedGroup != nil { detailError = nil }
        if let selection, selectedGroup?.members.contains(where: { $0.identity == selection }) != true {
            self.selection = nil
            resetDetail(error: "This process exited, changed app, or its PID was reused. Select a current member.")
        }
    }

    /// Sessions from the sample just applied. Only the roots' folders are read; a read that began before the readers changed is dropped.
    private func refreshAgentSessions(interval: Int) async {
        let sample = listGeneration
        let rows = processes
        let tools = settings.agentToolsOn
        let roots = AgentSessions.roots(in: rows, tools: tools).map(\.row.pid)
        let folders = roots.isEmpty ? [:] : await processEngine.workingDirectories(roots)
        guard !Task.isCancelled, interval == visibleInterval else { return }
        sampledSessions = AgentSessions.make(rows, workingDirectories: folders, tools: tools)
        agentGeneration = sample
        // This runs after a failed list too, over the rows of the last good one: with none yet, nothing was read.
        if !sessionsRead, sampledAt != nil { (sessionsRead, openingSessions) = (true, nil) }
        // Core remembers the repos these sessions work in, only when the set of sessions changes and without running git (FU39).
        if projectsReadWorktrees { worktrees.remember(sampledSessions) }
        // `apply` read the panel's members before these sessions replaced the last ones: a session's panel reads this list's processes.
        refreshDetailMembers()
        if ranksAfterSessions { advanceOverviewRanking() }
        await checkUnseenClaude(tools: tools)
    }

    /// Reads the transcripts folder off the main actor, at most once a minute and only while Claude Code is on and none of its
    /// sessions is seen.
    private func checkUnseenClaude(tools: Set<AgentTool>) async {
        guard tools.contains(.claudeCode), !sampledSessions.contains(where: { $0.tool == .claudeCode }) else {
            if unseenClaude != UnseenClaudeCheck() { unseenClaude.clear() }
            return
        }
        let now = Date()
        guard unseenClaude.due(at: now) else { return }
        let projects = ClaudeLimitsSetup.claudeDirectory(limitsHome).appending(path: "projects")
        let written = await Task.detached(priority: .utility) { UnseenClaudeCheck.recentlyWritten(projects: projects, now: now) }.value
        unseenClaude.record(written: written, at: now)
    }

    private var ranksAfterSessions: Bool { readsAgents && hasAgentsScreen }

    private func advanceOverviewRanking() {
        overviewRanking = overviewRanking.updated(with: overviewRows, sort: overviewSort)
    }

    private func refreshDetail(_ identity: ProcessIdentity, generation request: Int, interval: Int) async {
        guard processes.contains(where: { $0.identity == identity }),
              selectedGroup?.members.contains(where: { $0.identity == identity }) == true else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard detailDue || now - lastDetailProbe >= Self.portsMinInterval else { return }
        detailDue = false
        lastDetailProbe = now
        detailLoading = true
        do {
            let result = try await processEngine.detail(identity)
            try Task.checkCancellation()
            guard interval == visibleInterval else { return }
            acceptDetail(result, for: identity, generation: request)
        } catch is CancellationError { return }
        catch {
            guard interval == visibleInterval, selection == identity && generation == request else { return }
            // Preserve last-good detail only for the same identity, visibly marked stale.
            detailError = error.localizedDescription
            detailLoading = false
        }
    }

    func acceptDetail(_ result: FfiProcessDetail, for identity: ProcessIdentity, generation request: Int) {
        guard generation == request, selection == identity, result.process.identity == identity,
              processes.contains(where: { $0.identity == identity }),
              selectedGroup?.members.contains(where: { $0.identity == identity }) == true else { return }
        detail = result
        detailSampledAt = Date()
        detailError = nil
        detailLoading = false
    }
}

enum AgentsOpening: Equatable, Sendable {
    case limits
    /// `AgentSession.id`.
    case session(String)
    /// A repo row's id, its folder: the popover's Agents page opens that row (menu bar v2 PG2).
    case repo(String)
}

/// What the sources last said: the two files off disk, and Claude Code's server answer (`ClaudeUsageClient`). Neither file is
/// written here: Claude Code's exists only once its status line writer is installed, and without it the outcome is `.noReading`.
struct AgentLimitReads: Equatable, Sendable {
    /// Long enough that the reads cost nothing and a tile's minutes stay true.
    static let interval: Duration = .seconds(30)

    /// The status line tap's file.
    var claudeCode = AgentLimitOutcome.noReading
    /// What Anthropic's server said last, for every client of the account; `nil` without a sign-in or an answer.
    var claudeServer: AgentLimitReading?
    var codex = AgentLimitOutcome.noReading
    var claudeSetup = ClaudeLimitsSetup.State.absent
    /// The tools that are on (AT1). A tool left out has no tile and no reading here.
    var tools = AgentTool.all

    /// Claude Code's newest figures: the server's answer unless the tap wrote after it.
    var claudeLatest: AgentLimitOutcome {
        guard let server = claudeServer else { return claudeCode }
        if case .reading(let tap) = claudeCode, tap.readAt > server.readAt { return claudeCode }
        return .reading(server)
    }

    /// What the tools that are on said, for the attention rules and the history.
    var outcomes: [AgentLimitOutcome] {
        [(AgentTool.claudeCode, claudeLatest), (.codex, codex)].filter { tools.contains($0.0) }.map(\.1)
    }

    /// `offerCollapsed`: the user said `Not now`, so Claude's offer is a button without its sentence. `note`: why the last
    /// change to Claude's setup changed nothing. The server's figures need no tap, so they replace the offer; a tap file left
    /// over without them never does.
    func tiles(at now: Date, offerCollapsed: Bool = false, note: String? = nil) -> [AgentLimitTile] {
        let reading = AgentLimitTile(tool: .claudeCode, outcome: claudeLatest, at: now)
        let server = claudeServer.flatMap { AgentLimitTile(tool: .claudeCode, outcome: .reading($0), at: now) }
        var claude: AgentLimitTile? = switch claudeSetup {
        case .absent: reading
        case .available(let statusLine):
            server ?? AgentLimitTile(tool: .claudeCode, content: .offer(collapsed: offerCollapsed, hidesHints: !statusLine))
        case .installed: AgentLimitTile(tool: .claudeCode, content: reading?.content ?? .waiting, removable: true)
        }
        claude?.note = note
        let codexTile = AgentLimitTile(tool: .codex, outcome: codex, at: now)
        return [tools.contains(.claudeCode) ? claude : nil, tools.contains(.codex) ? codexTile : nil].compactMap { $0 }
    }

    /// Reads the source of each tool in `tools` and no other (AT1). Claude Code's setup is its settings file, not a limit source: the
    /// `Claude Code limits` switch shows it even while the tool is off.
    static func read(home: URL = FileManager.default.homeDirectoryForCurrentUser, tools: Set<AgentTool> = AgentTool.all) -> AgentLimitReads {
        let claude = ClaudeLimitsSetup.limitsDirectory(home).appending(path: ClaudeLimitsTap.fileName)
        return AgentLimitReads(claudeCode: tools.contains(.claudeCode) ? ClaudeLimitsTap.read(claude) : .noReading,
                               codex: tools.contains(.codex) ? CodexLimits.latest(in: home.appending(path: ".codex/sessions"),
                                                                                    archive: home.appending(path: ".codex/archived_sessions")) : .noReading,
                               claudeSetup: ClaudeLimitsSetup.state(home: home), tools: tools)
    }
}

/// What the menu bar's readings ask of the background reads (`AppState.menuBarReadingsChanged`).
struct MenuBarNeeds: Equatable {
    let heat: Bool
    let limits: Bool
}

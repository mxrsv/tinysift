import AppKit
import Foundation
import TinyEngine

/// What the popover shows, as a function of the readings it is given: unavailable stays unavailable, the disk warning needs
/// a reading, and a page opens the screen it names.
@MainActor enum MenuBarPopoverTests {
    static func run() async throws {
        try railValuesAreReadingsOrDashes()
        try coresKeepTheirCountWhileUnread()
        try topAppsAreTheBusiestMeasuredRows()
        try agentsAreReposUnderTheirLimits()
        try diskWarningNeedsAReading()
        try cleanTotalIsOnlyAKeptScan()
        try memoryFigureSaysTheUnitOnce()
        try pagesOpenTheirScreens()
        try await aPopoverRowOpensItsAppInTheWindow()
        try theStatusItemGlyphDrawsAMark()
        try closeNoticeIsClaimedOnce()
        try batteryIsOnTheRailOnlyWhenListed()
        try theChosenPageFallsBackToTheStart()
        try batteryRailItemShowsTheLevelAndStaysCalm()
        try theBatteryPageDrawsWhatEachOutcomeSays()
        try await drawingTheBatteryPageNeverReadsEnergy()
        try railMarksSayFineOnlyOverAReading()
        try theRightClickMenuListsItsItemsInOrder()
        try popoverPagesFollowTheStore()
        print("PASS: 19 popover checks (rail values, cores, top apps, agents by repo and limits, disk warning, clean total, memory figure, pages, row opens app, glyph, close notice once, battery rail, start fallback, battery rail value, battery outcomes, no extra energy read, rail marks, right-click menu, the rail follows the settings store)")
    }

    /// PP1: order and visibility from the store reach the rail's page list; the last page cannot go, and the popover opens on a page
    /// that is on. With untouched settings the rail is what the checks above pin.
    private static func popoverPagesFollowTheStore() throws {
        let name = "tinysift-popover-pages-check-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = AppSettings(defaults: defaults)
        func rail(_ battery: BatteryHeadline?) -> PopoverReadings {
            PopoverReadings(usage: nil, groups: nil, sessions: nil, disk: nil, diskAlmostFull: false, lastScan: nil, battery: battery, settings: settings)
        }
        let five: [PopoverPage] = [.agents, .cpu, .ram, .network, .disk]
        try check(rail(nil).pages == five && rail(onBattery).pages == five + [.battery], "untouched settings keep today's rail")
        try check(rail(nil).shown(nil) == .agents, "and the popover opens on Agents")

        settings.popoverPageOrder = [.network, .cpu, .disk]
        try check(rail(nil).pages == [.network, .cpu, .disk, .agents, .ram] && rail(onBattery).pages == [.network, .cpu, .disk, .agents, .ram, .battery],
                  "the order reaches the rail; pages it does not name follow, and Battery stays only where it is listed")
        try check(rail(nil).shown(nil) == .network, "the popover opens on the first page of the user's order")

        settings.hiddenPopoverPages = [.network, .battery]
        try check(rail(onBattery).pages == [.cpu, .disk, .agents, .ram], "a page switched off leaves the rail")
        try check(rail(onBattery).shown(nil) == .cpu && rail(onBattery).shown(.network) == .cpu && rail(onBattery).shown(.disk) == .disk,
                  "the popover never opens on a hidden page, and a chosen page that went falls back to the start")
        try check(PopoverPage.start(among: rail(onBattery).pages) == .cpu && PopoverPage.start(among: []) == .agents, "the start page is one of the rail's")

        let only = PopoverPage.allCases.filter { $0 != .ram }
        settings.hiddenPopoverPages = Set(only)
        let last = rail(onBattery)
        try check(last.pages == [.ram] && last.shown(nil) == .ram && last.shown(.cpu) == .ram, "one page left on stays on the rail and is where the popover opens")
        try check(!settings.canHidePopoverPage(.ram, available: PopoverPage.allCases) && settings.canHidePopoverPage(.cpu, available: PopoverPage.allCases),
                  "the last page left on cannot be switched off")
        settings.hiddenPopoverPages = Set(PopoverPage.allCases)
        try check(rail(onBattery).pages.count == 1 && rail(onBattery).shown(nil) == rail(onBattery).pages[0], "even with every page stored as hidden, one is on")

        let order: [PopoverPage] = [.agents, .cpu, .ram, .network]
        try check(PopoverPage.moved(.agents, to: .ram, in: order) == [.cpu, .ram, .agents, .network], "a row dropped on a lower one takes its place")
        try check(PopoverPage.moved(.network, to: .cpu, in: order) == [.agents, .network, .cpu, .ram], "a row dropped on a higher one takes its place")
        try check(PopoverPage.moved(.cpu, to: .cpu, in: order) == order && PopoverPage.moved(.cpu, to: .battery, in: order) == order,
                  "dropped on itself, or on a page the order does not hold, nothing moves")
        let moved = PopoverPage.moved(.disk, to: .agents, in: settings.popoverPageOrder)
        settings.popoverPageOrder = moved
        try check(AppSettings(defaults: defaults).popoverPageOrder == moved, "a new order survives a new store, as after a restart")
    }

    private static func closeNoticeIsClaimedOnce() throws {
        let suite = "tinysift-close-notice-check-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        try check(MenuBarCloseNotice.claim(defaults), "the first close shows the line")
        try check(!MenuBarCloseNotice.claim(defaults), "the next close does not")
        try check(!MenuBarCloseNotice.claim(UserDefaults(suiteName: suite)!), "a relaunch keeps it shown")
    }

    private static let gibibyte: UInt64 = 1_073_741_824

    private static func usage(cpu: Float? = 38, warming: Bool = false, cores: [Float?] = [], logical: UInt32? = nil,
                              used: UInt64? = nil, total: UInt64? = nil, pressure: FfiMemoryPressure? = .normal, swap: UInt64? = nil,
                              network: FfiNetworkThroughput? = nil, networkWarming: Bool = false) -> FfiSystemUsage {
        FfiSystemUsage(cpuPercent: cpu, cpuWarmingUp: warming, memoryUsedBytes: used, memoryTotalBytes: total, memoryAppsBytes: nil,
                       memoryWiredBytes: nil, memoryCompressedBytes: nil, cpuCores: cores, cpuBrand: nil, logicalCores: logical,
                       loadAverage: nil, swapUsedBytes: swap, swapTotalBytes: nil, memoryPressure: pressure, network: network,
                       networkWarmingUp: networkWarming)
    }

    private static func disk(free: UInt64, total: UInt64 = 500_000_000_000) -> FfiDiskCapacity {
        FfiDiskCapacity(name: "Macintosh HD", mountPoint: "/", totalBytes: total, availableBytes: free)
    }

    private static func readings(usage: FfiSystemUsage? = nil, groups: [AppGroup]? = nil, sessions: [AgentSession]? = nil,
                                 disk: FfiDiskCapacity? = nil, almostFull: Bool = false, scan: CleanLastScan? = nil) -> PopoverReadings {
        PopoverReadings(usage: usage, groups: groups, sessions: sessions, disk: disk, diskAlmostFull: almostFull, lastScan: scan)
    }

    private static func row(_ pid: UInt32, _ name: String, cpu: Float? = 10, memory: UInt64? = 100, app: Bool = false,
                            parent: UInt32? = nil) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name, user: "me", isCurrentUser: true, parentPid: parent, startTime: UInt64(pid), cpuPercent: cpu,
                       cpuMeasured: cpu != nil, memoryBytes: memory, executablePath: app ? "/Applications/\(name).app/Contents/MacOS/\(name)" : nil,
                       refusal: nil)
    }

    private static func railValuesAreReadingsOrDashes() throws {
        let none = readings()
        try check(PopoverPage.allCases.allSatisfy { none.railValue($0) == PopoverReadings.unavailable }, "no reading is a dash on every rail item")
        let some = readings(usage: usage(), sessions: [], disk: disk(free: 412_000_000_000))
        try check(some.railValue(.agents) == "0" && some.railValue(.cpu) == ResourceFormat.percent(38) && some.railValue(.ram) == "Normal"
                  && some.railValue(.disk) == CleanCopy.bytes(412_000_000_000), "a read value shows, and no agents is a count of zero")
        try check(readings(usage: usage(warming: true)).railValue(.cpu) == PopoverReadings.unavailable, "CPU while warming up is unavailable")
        try check(readings(usage: usage(pressure: .critical)).railValue(.ram) == "Critical", "pressure names itself")
        let warming = usage(network: FfiNetworkThroughput(receivedBytesPerSecond: 10, sentBytesPerSecond: 1), networkWarming: true)
        try check(readings(usage: warming).railValue(.network) == PopoverReadings.unavailable, "network while core sets its baseline is unavailable")
        let busy = readings(usage: usage(network: FfiNetworkThroughput(receivedBytesPerSecond: 12_400_000, sentBytesPerSecond: 1_100_000)))
        try check(busy.railValue(.network) == ResourceFormat.rate(13_500_000, unit: .bytes) && busy.downloadFigure == ResourceFormat.rate(12_400_000, unit: .bytes)
                  && busy.uploadFigure == ResourceFormat.rate(1_100_000, unit: .bytes), "the rail adds both directions; the page keeps them apart")
        let silent = readings(usage: usage(network: FfiNetworkThroughput(receivedBytesPerSecond: 0, sentBytesPerSecond: 0)))
        try check(silent.railValue(.network) == ResourceFormat.rate(0, unit: .bytes) && silent.railValue(.network) != PopoverReadings.unavailable,
                  "a measured silence is a zero rate, not a dash")
    }

    private static func coresKeepTheirCountWhileUnread() throws {
        try check(readings(usage: usage(logical: 10)).cores.count == 10 && readings(usage: usage(logical: 10)).cores.allSatisfy { $0 == nil },
                  "unread cores stay empty cells, one per core")
        try check(readings(usage: usage(warming: true, cores: [10, 20], logical: 2)).cores == [nil, nil], "warming up draws no load")
        try check(readings(usage: usage(cores: [10, nil, 30])).cores == [10, nil, 30], "a core that did not report stays empty")
        try check(readings().cores.count == PopoverReadings.placeholderCores, "nothing read draws the mock's twelve")
    }

    private static func topAppsAreTheBusiestMeasuredRows() throws {
        func app(_ name: String, cpu: Float?, memory: UInt64?) -> AppGroup {
            AppGroup(id: name, name: name, bundlePath: "/Applications/\(name).app", members: [row(1, name, cpu: cpu, memory: memory)])
        }
        let groups = [app("A", cpu: 5, memory: 900), app("B", cpu: 80, memory: 100), app("C", cpu: nil, memory: 500), app("D", cpu: 30, memory: 400),
                      app("E", cpu: 60, memory: 300), AppGroup(id: "daemon", name: "daemon", bundlePath: nil, members: [row(2, "daemon", cpu: 99, memory: 999)])]
        let top = readings(groups: groups)
        try check(PopoverReadings.appRows == 7, "the 440 × 520 popover lists seven rows (menu bar v2 PG6)")
        try check(top.topCPU?.map(\.name) == ["B", "E", "D", "A"], "the busiest apps, unmeasured and background left out")
        try check(top.topMemory?.map(\.name) == ["A", "C", "D", "E", "B"], "the biggest apps by memory")
        try check(readings().topCPU == nil && readings().topMemory == nil, "no current sample, no list")

        let editor = "/Applications/Editor.app/Contents/MacOS/Editor"
        let members = [FfiProcessInfo(pid: 3, name: "Editor", user: "me", isCurrentUser: true, parentPid: nil, startTime: 3, cpuPercent: 5, cpuMeasured: true,
                                      memoryBytes: 100, executablePath: editor, refusal: nil),
                       row(4, "claude", cpu: 300, memory: 900, parent: 3)]
        let inside = AppGroup(id: "editor", name: "Editor", bundlePath: "/Applications/Editor.app", members: members)
        let sessions = AgentSessions.make(members, workingDirectories: [4: "/Users/me/dev/a"])
        let shown = readings(groups: [inside], sessions: sessions)
        try check(shown.topCPU?.first?.figure == ResourceFormat.percent(5) && shown.topMemory?.first?.figure == ResourceFormat.bytes(100),
                  "an agent in an editor's terminal counts under Agents, so the editor's row is the editor's own, as on the CPU and RAM screens")
    }

    private static func agentsAreReposUnderTheirLimits() throws {
        let rows = [row(7, "claude", cpu: 40, memory: 2 * gibibyte), row(8, "node", cpu: 10, memory: gibibyte, parent: 7),
                    row(9, "claude", cpu: 0), row(10, "codex", cpu: 0)]
        let sessions = AgentSessions.make(rows, workingDirectories: [7: "/Users/me/dev/tinysift", 9: "/Users/me/dev/tinysift", 10: "/Users/me/dev/core"])
        let agents = PopoverReadings(usage: nil, groups: nil, sessions: sessions, disk: nil, diskAlmostFull: false, lastScan: nil, ended: 2).agents
        try check(agents?.live == 3 && agents?.working == 1 && agents?.summary == "sessions · 1 working · 2 idle · 2 ended",
                  "the summary counts the live sessions and the ended ones (PG3)")
        try check(agents?.repos.map(\.name) == ["tinysift", "core"] && agents?.repos.first?.words == "1 working · 1 idle"
                  && agents?.repos.first?.last == "50%" && agents?.repos.last?.dimmed == true,
                  "one row per repo, working repos first with their CPU now, an idle-only repo dimmed; no row per session")
        let held = PopoverReadings(usage: nil, groups: nil, sessions: sessions, disk: nil, diskAlmostFull: false, lastScan: nil, order: ["/Users/me/dev/core"]).agents
        try check(held?.repos.map(\.name) == ["core", "tinysift"], "the order held while the popover is open wins over the ranking")
        try check(readings().agents == nil && readings().railValue(.agents) == PopoverReadings.unavailable, "no current sample, no repos and no count")
        let partial = AgentSessions.make([row(7, "claude", cpu: 40), row(8, "node", cpu: nil, parent: 7)], workingDirectories: [7: "/Users/me/dev/a"])
        try check(readings(sessions: partial).agents?.repos.first?.lastText == "40%+", "a repo's CPU some processes could not add to says so, never exact")

        func window(_ label: String, _ left: Double) -> AgentLimitWindow { AgentLimitWindow(label: label, percentLeft: left, resetsIn: "2h") }
        let tiles = [AgentLimitTile(tool: .claudeCode, windows: [window("5-hour", 7), window("Weekly", 41)]),
                     AgentLimitTile(tool: .codex, windows: [window("5-hour", 9.5)])]
        let low = PopoverReadings(usage: nil, groups: nil, sessions: [], disk: nil, diskAlmostFull: false, lastScan: nil, limits: tiles)
        try check(low.limits.map(\.id) == ["claudeCode-5-hour", "claudeCode-Weekly", "codex-5-hour"], "one line per window, with or without sessions")
        try check(low.lowLimit?.tool == .claudeCode && low.severity(.agents) == .warning && low.railMark(.agents) == .warning,
                  "a window at 10% or less warns on Agents, naming the one with the least left (PG4)")
        let calm = PopoverReadings(usage: nil, groups: nil, sessions: [], disk: nil, diskAlmostFull: false, lastScan: nil,
                                   limits: [AgentLimitTile(tool: .claudeCode, windows: [window("5-hour", 72)])])
        try check(calm.lowLimit == nil && calm.railMark(.agents) == .fine, "a limit with room warns nothing")
        let off = PopoverReadings(usage: nil, groups: nil, sessions: [], disk: nil, diskAlmostFull: false, lastScan: nil,
                                  limits: [AgentLimitTile(tool: .claudeCode, content: .offer(collapsed: false, hidesHints: false)),
                                           AgentLimitTile(tool: .codex, content: .waiting)])
        try check(off.limitsOff == [.claudeCode] && off.limits.isEmpty, "limits not turned on get their line; a waiting reading shows nothing (MV-27)")
    }

    private static func diskWarningNeedsAReading() throws {
        let low = readings(disk: disk(free: 18_000_000_000), almostFull: true)
        try check(low.diskIsCritical && low.isCritical(.disk) && !low.isCritical(.cpu) && low.railValue(.disk) == "18 GB",
                  "an almost full disk turns its rail item red; no other page carries a warning line")
        try check(!readings(disk: disk(free: 400_000_000_000), almostFull: false).diskIsCritical, "a disk with room warns nothing")
        try check(!readings(disk: nil, almostFull: true).diskIsCritical, "a missing reading is never a warning")
        try check(low.diskUsed == 482_000_000_000 && readings().diskUsed == nil, "used is total minus free, and unknown without a reading")
    }

    private static func cleanTotalIsOnlyAKeptScan() throws {
        let now = Date(timeIntervalSince1970: 0)
        try check(readings(scan: CleanLastScan(bytes: 24_000_000_000, isLowerBound: false, finishedAt: now)).cleanTotal == "24 GB to clean", "a kept scan names its total")
        try check(readings(scan: CleanLastScan(bytes: 24_000_000_000, isLowerBound: true, finishedAt: now)).cleanTotal == "24 GB+ to clean", "a floor says so")
        try check(readings(scan: CleanLastScan(bytes: 24_000_000_000, isLowerBound: false, finishedAt: now, isUpperBound: true)).cleanTotal == "up to 24 GB to clean",
                  "a ceiling says so")
        try check(readings(scan: CleanLastScan(bytes: 0, isLowerBound: false, finishedAt: now)).cleanTotal == nil && readings().cleanTotal == nil,
                  "no scan, or nothing found, hides the line")
    }

    private static func memoryFigureSaysTheUnitOnce() throws {
        try check(readings(usage: usage(used: 8 * gibibyte, total: 24 * gibibyte)).memoryUsedFigure == "8 / 24 GB", "a shared unit is said once")
        try check(readings(usage: usage(used: 512 * 1_048_576, total: 16 * gibibyte)).memoryUsedFigure == "512 MB / 16 GB", "different units are both said")
        try check(readings(usage: usage()).memoryUsedFigure == nil, "an unread total is unavailable")
        try check(readings(usage: usage(swap: 0)).swapFigure == "None" && readings(usage: usage()).swapFigure == nil, "no swap in use says so; unread stays unavailable")
    }

    private static func pagesOpenTheirScreens() throws {
        try check(PopoverPage.allCases.map(\.screen) == [.agents, .cpu, .memory, .network, .storage, .battery], "each page opens its screen in the sidebar's order")
        try check(PopoverPage.disk.openTitle == "Open Storage" && PopoverPage.ram.openTitle == "Open RAM" && PopoverPage.ram.railName == "Memory pressure",
                  "Disk opens Storage, and RAM's rail item is named for its pressure")
        try check(PopoverPage.battery.openTitle == "Open Battery" && PopoverPage.battery.title == "Battery" && PopoverPage.battery.railName == "Battery",
                  "Battery opens Battery")
    }

    private static func aPopoverRowOpensItsAppInTheWindow() async throws {
        let engine = ScriptedProcessEngine()
        let state = AppState(processEngine: engine)
        state.apply(ResourceHistoryTests.snapshot(10, [row(1, "Safari", app: true), row(2, "daemon")], cpu: 10, used: 100))
        state.query = "zzz"
        guard let daemon = state.groups.first(where: { $0.name == "daemon" }) else { throw CheckFailure(message: "the daemon group") }
        state.openFromPopover(daemon.id, on: .cpu)
        try check(state.screen == .cpu && state.query.isEmpty && state.listTab == .background && state.selectedGroup?.id == daemon.id,
                  "the row's screen and tab show, the search is cleared and the group is chosen")
        state.openFromPopover("gone", on: .memory)
        try check(state.screen == .memory, "an app that left still opens the page")
        state.openAgents(.session("claude:1:2"))
        try check(state.screen == .agents && state.agentsOpening == .session("claude:1:2"), "a session bar opens Agents on that session")
        state.stop()
    }

    // MARK: Battery

    private static func batteryReadings(_ battery: BatteryHeadline?, apps: BatteryApps = .waiting) -> PopoverReadings {
        PopoverReadings(usage: nil, groups: nil, sessions: nil, disk: nil, diskAlmostFull: false, lastScan: nil, battery: battery, batteryApps: apps)
    }

    private static let onBattery = BatteryHeadline(percent: 72, state: .onBattery, minutes: 180)
    private static let lowBattery = BatteryHeadline(percent: 12, state: .low, minutes: 24)

    private static func batteryIsOnTheRailOnlyWhenListed() throws {
        let five: [PopoverPage] = [.agents, .cpu, .ram, .network, .disk]
        try check(batteryReadings(nil).pages == five && readings().pages == five, "a Mac without a listed battery has the five items")
        try check(batteryReadings(onBattery).pages == five + [.battery], "a listed battery is the sixth, after Disk")
        let unreadable = batteryReadings(BatteryHeadline(percent: nil, state: nil, minutes: nil))
        try check(unreadable.pages.last == .battery && unreadable.railValue(.battery) == PopoverReadings.unavailable,
                  "a battery that did not answer is listed with its level unavailable, never zero")
    }

    private static func theChosenPageFallsBackToTheStart() throws {
        let listed = batteryReadings(onBattery), absent = batteryReadings(nil)
        try check(PopoverPage.start() == .agents && PopoverPage.start(among: listed.pages) == .agents, "the popover starts on Agents")
        try check(listed.shown(nil) == .agents && listed.shown(.battery) == .battery && listed.shown(.disk) == .disk,
                  "a chosen page stays while the rail has it")
        try check(absent.shown(.battery) == .agents,
                  "Battery chosen with no battery listed falls back to the start page")
    }

    private static func batteryRailItemShowsTheLevelAndStaysCalm() throws {
        let low = batteryReadings(lowBattery)
        try check(batteryReadings(onBattery).railValue(.battery) == "72%" && low.railValue(.battery) == "12%", "the rail shows the level")
        // The approved mock marks the low state on the page only; the rail item keeps its calm look (spec, Battery).
        try check(!low.isCritical(.battery) && !batteryReadings(onBattery).isCritical(.battery), "a low battery does not turn its rail item red")
        let full = PopoverReadings(usage: nil, groups: nil, sessions: nil, disk: disk(free: 18_000_000_000), diskAlmostFull: true, lastScan: nil,
                                   battery: lowBattery)
        try check(full.isCritical(.disk) && !full.isCritical(.battery), "an almost full disk is still the only critical item")
    }

    private static func theBatteryPageDrawsWhatEachOutcomeSays() throws {
        func row(_ name: String, _ place: Int) -> BatteryAppRow {
            BatteryAppRow(id: .group(name), name: name, icon: nil, tool: nil, place: place, ratio: 1 / Double(place), cpuPercent: 10)
        }
        func list(_ apps: BatteryApps) -> PopoverBatteryList { batteryReadings(onBattery, apps: apps).batteryList }
        try check(list(.hidden) == .noList, "with the app list off the page is the battery alone")
        try check(list(.waiting) == .blank && list(.collecting) == .blank, "waiting keeps the space and invents no row")
        try check(list(.firstOpen) == .note("Apps show next time you open this."), "the first open says so in the popover's own words")
        try check(list(.quiet) == .note("No app is using much.") && list(.unavailable) == .note("App energy is not available on this Mac."),
                  "a quiet Mac and an unreadable counter say different things")
        let rows = (1...9).map { row("App \($0)", $0) }
        try check(list(.ranked(Array(rows.prefix(2)))) == .rows(Array(rows.prefix(2))), "ranked rows are shown as they are")
        try check(list(.ranked(rows)) == .rows(Array(rows.prefix(PopoverReadings.appRows))), "never more rows than the page has room for")
        try check(batteryReadings(nil).batteryList == .blank, "a default is waiting, not zero")
    }

    /// Menu bar v2 FR4: a green dot only over a real, normal reading; warning and critical on the sidebar's cut-offs;
    /// nothing while a page still waits.
    private static func railMarksSayFineOnlyOverAReading() throws {
        let waiting = readings()
        try check(waiting.railMark(.cpu) == nil && waiting.railMark(.agents) == nil, "no reading yet, no dot")
        let read = readings(usage: usage(cpu: 38), sessions: [])
        try check(read.railMark(.cpu) == .fine && read.railMark(.agents) == .fine, "a reading with nothing wrong is fine")
        let full = PopoverReadings(usage: nil, groups: nil, sessions: nil, disk: disk(free: 18_000_000_000), diskAlmostFull: true, lastScan: nil)
        try check(full.railMark(.disk) == .critical, "an almost full disk carries the critical mark")
        let roomy = PopoverReadings(usage: nil, groups: nil, sessions: nil, disk: disk(free: 300_000_000_000), diskAlmostFull: false, lastScan: nil)
        try check(roomy.railMark(.disk) == .fine, "a disk with room is fine")
        var scanning = roomy
        scanning.diskScanning = true
        try check(scanning.railMark(.disk) == .scanning && scanning.railMark(.cpu) == roomy.railMark(.cpu),
                  "a disk scan puts the spinner on Disk only (status-display SD25, SD28)")
        var scanningFull = full
        scanningFull.diskScanning = true
        try check(scanningFull.railMark(.disk) == .scanning, "a scan shows over a full disk's mark while it runs: it is the answer to it")
        // The dot never says fine over a reading the window's sidebar marks (Severity).
        try check(readings(usage: usage(pressure: .warning)).railMark(.ram) == .warning, "memory pressure Warning is a warning, not a dot")
        try check(readings(usage: usage(pressure: .critical)).railMark(.ram) == .critical, "memory pressure Critical is critical")
        try check(readings(usage: usage(cpu: 95)).railMark(.cpu) == .critical && readings(usage: usage(cpu: 75)).railMark(.cpu) == .warning,
                  "CPU follows the sidebar's 70% and 90% cut-offs")
        try check(readings(disk: disk(free: 50_000_000_000)).railMark(.disk) == .warning, "a disk 90% used is a warning before it is almost full")
    }

    /// Menu bar v2 RC2: the seven items, their order, the two groups and the two command keys.
    private static func theRightClickMenuListsItsItemsInOrder() throws {
        try check(MenuBarMenuItem.allCases.map(\.title) == ["Open TinySift", "Smart Clean…", "Settings…", "Open at Login", "Check for Updates…",
                                                            "Report a Problem…", "Quit TinySift"], "the menu's items in order")
        try check(MenuBarMenuItem.allCases.filter(\.startsGroup) == [.settings, .quit], "separators before Settings… and Quit")
        try check(MenuBarMenuItem.settings.keyEquivalent == "," && MenuBarMenuItem.quit.keyEquivalent == "q"
                  && MenuBarMenuItem.allCases.filter { !$0.keyEquivalent.isEmpty }.count == 2, "⌘, and ⌘Q only")
    }

    private final class QuietMachineEngine: MachineEngine, @unchecked Sendable {
        func machineUsage() async -> FfiSystemUsage {
            FfiSystemUsage(cpuPercent: 10, cpuWarmingUp: false, memoryUsedBytes: nil, memoryTotalBytes: nil, memoryAppsBytes: nil, memoryWiredBytes: nil,
                           memoryCompressedBytes: nil, cpuCores: [], cpuBrand: nil, logicalCores: nil, loadAverage: nil, swapUsedBytes: nil,
                           swapTotalBytes: nil, memoryPressure: nil)
        }
        func diskCapacity() async -> FfiDiskCapacity? { nil }
    }

    /// Counts the reads of the process energy counters, which only an open popover may cause.
    @MainActor private final class EnergyReads {
        var count = 0
        func read() -> EnergySnapshot {
            count += 1
            return EnergySnapshot(uptime: Double(count) * 100, wall: 2_000, readings: [:], unreadable: 0)
        }
    }

    private static func drawingTheBatteryPageNeverReadsEnergy() async throws {
        let reads = EnergyReads()
        let state = AppState(processEngine: ScriptedProcessEngine())
        state.readEnergy = { reads.read() }
        let recorder = MachineRecorder(engine: QuietMachineEngine(),
                                       battery: { .reading(BatteryReading(percent: 60, state: .onBattery, minutes: 120)) })
        await recorder.sampleOnce()
        state.machine = recorder
        state.popoverOpen = true
        try check(reads.count == 1, "the opening read happens once, in `popoverOpen`")
        for _ in 0..<5 {
            let drawn = PopoverReadings(state: state, recorder: recorder)
            _ = (drawn.railValue(.battery), drawn.batteryList, drawn.pages)
        }
        let drawn = PopoverReadings(state: state, recorder: recorder)
        try check(reads.count == 1 && drawn.battery?.percent == 60 && drawn.pages.last == .battery && drawn.railValue(.battery) == "60%",
                  "drawing the page any number of times reads no energy, and the page comes from the recorder's battery")
        state.popoverOpen = false

        let none = EnergyReads()
        let desktop = AppState(processEngine: ScriptedProcessEngine())
        desktop.readEnergy = { none.read() }
        let bare = MachineRecorder(engine: QuietMachineEngine(), battery: { .absent })
        await bare.sampleOnce()
        desktop.machine = bare
        desktop.popoverOpen = true
        let noBattery = PopoverReadings(state: desktop, recorder: bare)
        try check(none.count == 0 && noBattery.battery == nil && noBattery.pages.count == 5, "a Mac without a battery has five items and reads no energy")
        desktop.stop()
        state.stop()
    }

    /// Without a warning the glyph is a template image; with one it is drawn in colour (MB1). A mark placed outside its frame leaves a
    /// plain tile (or, before the tile, an empty item that still takes room), and a mark that does not cut out leaves nothing to tell it
    /// from a square.
    private static func theStatusItemGlyphDrawsAMark() throws {
        for warning in [false, true] {
            let image = MenuBarGlyph.image(warning: warning)
            let scale = 4
            let width = Int(image.size.width) * scale, height = Int(image.size.height) * scale
            guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
                                             hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
                let context = NSGraphicsContext(bitmapImageRep: rep)
            else { throw CheckFailure(message: "no bitmap to draw the glyph in") }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = context
            image.draw(in: NSRect(x: 0, y: 0, width: width, height: height))
            NSGraphicsContext.restoreGraphicsState()
            var covered = 0
            for y in 0..<height { for x in 0..<width where (rep.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.5 { covered += 1 } }
            let share = Double(covered) / Double(width * height)
            let tile = warning ? 0.30 ... 0.60 : 0.50 ... 0.90
            try check(tile.contains(share), "the glyph (warning \(warning)) is a tile with the mark cut out, not blank or solid: \(share)")
            try check(image.isTemplate == !warning, "only the glyph without a warning is a template image (warning \(warning))")
        }
        // The warning glyph: an orange triangle beside a logo in the menu bar's colour for the appearance, light and dark.
        for (name, expectLight) in [(NSAppearance.Name.aqua, false), (.darkAqua, true)] {
            guard let appearance = NSAppearance(named: name) else { throw CheckFailure(message: "no \(name) appearance") }
            let image = MenuBarGlyph.image(warning: true, appearance: appearance)
            let scale = 4
            let width = Int(image.size.width) * scale, height = Int(image.size.height) * scale
            guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
                                             hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
                let context = NSGraphicsContext(bitmapImageRep: rep)
            else { throw CheckFailure(message: "no bitmap to draw the warning glyph in") }
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = context
            image.draw(in: NSRect(x: 0, y: 0, width: width, height: height))
            NSGraphicsContext.restoreGraphicsState()
            // A pixel of the tile left of its mark; a pixel of the triangle left of its exclamation mark, which is a hole.
            guard let logo = rep.colorAt(x: 2 * scale, y: height / 2)?.usingColorSpace(.sRGB),
                let triangle = rep.colorAt(x: (16 + 3 + 3) * scale, y: Int(Double(height) * 0.72))?.usingColorSpace(.sRGB)
            else { throw CheckFailure(message: "no pixel to read in the warning glyph") }
            let luminance = 0.2126 * logo.redComponent + 0.7152 * logo.greenComponent + 0.0722 * logo.blueComponent
            try check((luminance > 0.5) == expectLight, "the logo is drawn in the menu bar's text colour under \(name.rawValue): \(luminance)")
            try check(triangle.redComponent > 0.8 && triangle.blueComponent < 0.35 && triangle.redComponent > triangle.greenComponent,
                      "the triangle is system Orange under \(name.rawValue): \(triangle)")
        }
    }
}

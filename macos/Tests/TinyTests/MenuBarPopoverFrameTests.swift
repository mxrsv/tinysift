import Foundation
import TinyEngine

/// The new popover's frame (UG-PO1–UG-PO3, UG-PO9, UG-PO10; AC-PO2, AC-PO3, AC-PO6, AC-PO9):
/// fixed tabs whatever Settings stored, dots and `N alerts` from the active warnings, a Clean rail that only opens pages and asks for no
/// list, no Quit TinySift, and a height that caps to a short screen.
@MainActor enum MenuBarPopoverFrameTests {
    static func run() async throws {
        try tabsKeepTheirOrderWhateverSettingsStored()
        try theSettingsHaveNoPopoverOrderWithTheNewFrame()
        try dotsAndAlertsReadTheActiveWarnings()
        try aCalmMacShowsNoAlerts()
        try theRailMarksOnlyNews()
        try await theRailOpensPagesAndStartsNothing()
        try theFooterHasNoQuit()
        try theHeightCapsToAShortScreen()
        print("PASS: 8 popover frame checks (fixed tabs, no Menu Bar settings, dots and alerts, calm, rail news, rail opens only, no Quit, short screen)")
    }

    private static let battery = BatteryHeadline(percent: 72, state: .onBattery, minutes: 180)

    private static func readings(battery: BatteryHeadline? = battery, settings: AppSettings? = nil, limits: [AgentLimitTile] = [],
                                 thermal: ThermalLevel = .nominal, runOuts: [AttentionRunOut] = []) -> PopoverReadings {
        PopoverReadings(usage: usage, groups: nil, sessions: [], disk: nil, diskAlmostFull: false, lastScan: nil, battery: battery,
                        settings: settings, limits: limits, thermal: thermal, runOuts: runOuts)
    }

    private static let usage = FfiSystemUsage(cpuPercent: 20, cpuWarmingUp: false, memoryUsedBytes: nil, memoryTotalBytes: nil,
                                              memoryAppsBytes: nil, memoryWiredBytes: nil, memoryCompressedBytes: nil, cpuCores: [],
                                              cpuBrand: nil, logicalCores: nil, loadAverage: nil, swapUsedBytes: nil, swapTotalBytes: nil,
                                              memoryPressure: .normal, network: nil, networkWarmingUp: false)

    /// AC-PO2 as amended by HN2: CPU, RAM, Agents, Disk, even after the old Settings stored another order and hid pages; the same four
    /// tabs on a Mac with or without a battery; the popover opens on CPU.
    private static func tabsKeepTheirOrderWhateverSettingsStored() throws {
        let name = "tinysift-popover-frame-check-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        let settings = AppSettings(defaults: defaults)
        settings.popoverPageOrder = [.network, .disk, .agents]
        settings.hiddenPopoverPages = [.cpu, .ram]
        let stored = readings(settings: settings)
        try check(stored.pages != PopoverPage.tabOrder, "the old rail still follows the store")
        try check(stored.tabs == [.cpu, .ram, .agents, .disk], "the tabs ignore it: the fixed order, nothing hidden, no Network or Battery (HN2)")
        try check(PopoverFrameModel(stored).tabs.map(\.page) == PopoverPage.tabOrder, "the frame draws those tabs")
        let noBattery = readings(battery: nil, settings: settings)
        try check(noBattery.tabs == stored.tabs, "a Mac without a battery has the same four tabs")
        try check(stored.shownTab(nil) == .cpu && stored.shownTab(.battery) == .cpu && stored.shownTab(.network) == .cpu
                  && stored.shownTab(.disk) == .disk,
                  "the popover opens on CPU, keeps a chosen tab, and a Battery or Network page with no tab falls back to CPU")
    }

    /// AC-PO2: with the new frame Settings lists no Menu Bar page, so it has no popover order or hide control; today it keeps it.
    private static func theSettingsHaveNoPopoverOrderWithTheNewFrame() throws {
        let fixed = SettingsSection.listed(hasAlerts: true, hasPopoverOrder: false)
        try check(!fixed.contains(.menuBar) && fixed.count == SettingsSection.allCases.count - 1, "the new frame: no Menu Bar page")
        try check(SettingsSection.listed(hasAlerts: true).contains(.menuBar), "today's popover keeps it")
    }

    /// AC-PO3: each tab's dot is the most severe active warning on its page, thermal on CPU, Agents amber during a fired run-out episode
    /// with every limit above 10%; `N alerts` is the shared count (two low limits count two), its dot the worst, its target that page.
    private static func dotsAndAlertsReadTheActiveWarnings() throws {
        func window(_ label: String, _ left: Double) -> AgentLimitWindow { AgentLimitWindow(label: label, percentLeft: left, resetsIn: "2h") }
        var hot = readings(limits: [AgentLimitTile(tool: .claudeCode, windows: [window("5-hour", 7), window("Weekly", 41)]),
                                    AgentLimitTile(tool: .codex, windows: [window("5-hour", 9.5)])], thermal: .serious)
        hot.pressure = .warning
        hot.diskTotal = 1_000
        hot.diskFree = 30
        hot.diskAlmostFull = true
        hot.networkReceived = 1_000
        hot.networkSent = 1_000
        hot.alertCountOn = false
        let model = PopoverFrameModel(hot)
        let warnings = hot.alerts()
        func mark(_ page: PopoverPage) -> PopoverRailMark? { model.tabs.first { $0.page == page }?.mark }
        try check(mark(.cpu) == .warning, "thermal lights CPU's dot, whatever the old rail's switch says")
        try check(mark(.ram) == .warning && mark(.agents) == .warning && mark(.disk) == .critical, "RAM and Agents amber, the full disk red")
        try check(mark(.network) == nil && mark(.battery) == nil, "HN2: Network and Battery have no tab, so no dot")
        try check(hot.tabMark(.network) == .fine && hot.tabMark(.battery) == .fine, "a page with a reading and no warning is green")
        for tab in model.tabs where tab.mark != .fine {
            let expected: PopoverRailMark = warnings.severity(of: tab.page) == .critical ? .critical : .warning
            try check(tab.mark == expected, "\(tab.page.title)'s dot is its most severe warning")
        }
        try check(model.alerts == PopoverAlertCount(count: 5, worst: .critical, target: .disk) && warnings.count == 5,
                  "thermal, memory, two low limits and the disk: 5 alerts, red, opening Disk")
        try check(model.alerts?.title == "5 alerts", "the footer says 5 alerts")

        let episode = readings(limits: [AgentLimitTile(tool: .claudeCode, windows: [window("5-hour", 34)])],
                               runOuts: [AttentionRunOut(tool: .claudeCode, window: "5-hour")])
        let fired = PopoverFrameModel(episode)
        try check(fired.tabs.first { $0.page == .agents }?.mark == .warning, "a fired run-out episode makes Agents amber")
        try check(fired.alerts == PopoverAlertCount(count: 1, worst: .warning, target: .agents) && fired.alerts?.title == "1 alert",
                  "and is 1 alert, opening Agents")
    }

    private static func aCalmMacShowsNoAlerts() throws {
        let calm = PopoverFrameModel(readings())
        try check(calm.alerts == nil, "nothing active: no N alerts")
        var waiting = readings()
        waiting.cpu = nil
        try check(PopoverFrameModel(waiting).tabs.first?.mark == nil, "a tab still waiting for its reading carries no dot")
    }

    /// UG-PO9, FU72: news only where something waits; Large Files never; hovering gives the figure and the page.
    private static func theRailMarksOnlyNews() throws {
        let quiet = PopoverFrameModel(readings()).rail
        try check(quiet.map(\.item) == [.smartClean, .largeFiles, .applications, .worktrees], "four items in the mock's order")
        try check(quiet.map(\.item.title) == ["Smart Clean", "Large Files", "Applications", "Worktrees"], "named as the mock names them")
        try check(quiet.allSatisfy { !$0.news }, "nothing waits: no dot")
        try check(quiet.map(\.hint) == ["Opens Smart Clean", "Opens Large Files", "Opens Applications", "Opens Agents"], "hover says where it goes")

        var busy = readings()
        busy.cleanTotal = "24 GB to clean"
        busy.appUpdates = 3
        busy.worktreesToGo = 2
        busy.worktreesToGoBytes = 4_100_000_000
        let rail = PopoverFrameModel(busy).rail
        try check(rail.map(\.news) == [true, false, true, true], "found space, updates and worktrees that can go; Large Files has none")
        try check(rail[0].hint == "24 GB to clean · Opens Smart Clean" && rail[2].hint == "3 updates · Opens Applications"
                  && rail[3].hint == "2 worktrees · \(CleanCopy.bytes(4_100_000_000)) · Opens Agents", "hover gives the figure")
        busy.appUpdates = 0
        try check(!PopoverFrameModel(busy).rail[2].news, "no updates, no dot")
    }

    /// AC-PO6: each item opens its page and nothing more: the fake Clean engine records nothing, no worktree list is asked for, and no
    /// action is claimed. The rail's news reads the worktrees card's last list and never asks for one.
    private static func theRailOpensPagesAndStartsNothing() async throws {
        let clean = FakeCleanEngine()
        let worktrees = FakeWorktreeEngine(list: AgentWorktreesTests.list, sizes: [])
        let state = AppState(processEngine: ScriptedProcessEngine(), cleanEngine: clean, worktreeEngine: worktrees)
        defer { state.stop() }
        let expected: [(PopoverCleanItem, AppState.Screen)] = [(.smartClean, state.cleanRow), (.largeFiles, .largeFiles), (.applications, .storage),
                                                               (.worktrees, .agents)]
        for (item, screen) in expected {
            state.screen = .overview
            state.openFromCleanRail(item)
            try check(state.screen == screen, "\(item.title) opens \(screen.rawValue)")
            if item == .applications { try check(state.showsApplications, "the Applications shortcut opens the table inside Storage") }
        }
        try check(state.agentsOpening == .limits, "Worktrees opens Agents as Open Agents does")
        let calls = await clean.callLog, executed = await clean.executed
        try check(calls.isEmpty && executed.isEmpty, "the Clean engine was asked nothing")
        try check(worktrees.counts == (0, 0, 0) && state.worktrees.model == .waiting, "no worktree list or size was read")
        try check(state.actions.pending == nil && state.actions.running == nil, "no action was claimed")

        let before = state.cleanRailNews
        try check(before.worktreesToGo == 0 && before.worktreesBytes == nil && worktrees.counts.list == 0,
                  "before the Agents page has listed, Worktrees carries no dot and reading it asks for nothing")
        await state.worktrees.open(sessions: []).value
        let listed = state.cleanRailNews
        try check(listed.worktreesToGo == 3 && listed.worktreesBytes == 600, "the last list's three that can go, 600 bytes")
        _ = state.cleanRailNews
        try check(worktrees.counts.list == 1, "reading the news again asks for no new list")
        try check((state.appUpdatesOn ? listed.appUpdates != nil : listed.appUpdates == nil), "updates count only where App updates is built")
    }

    /// FU65, AC-PO6: the footer is `Open <page>` and `N alerts`; Quit TinySift stays in the right-click menu.
    private static func theFooterHasNoQuit() throws {
        try check(PopoverPage.tabOrder.allSatisfy { $0.openTitle.hasPrefix("Open ") } && PopoverPage.disk.openTitle == "Open Storage",
                  "the footer's button opens the page's screen")
        try check(MenuBarMenuItem.allCases.last == .quit && MenuBarMenuItem.quit.title == "Quit TinySift", "the right-click menu keeps Quit TinySift")
    }

    /// AC-PO9, FU70: 480 × 660 where it fits; on a 1024 × 640 screen the height caps under the menu bar; on any shorter frame it still
    /// caps to it, never taller than the screen.
    private static func theHeightCapsToAShortScreen() throws {
        try check(PopoverFrameSize.width == 480 && PopoverFrameSize.height(visible: nil) == 660 && PopoverFrameSize.height(visible: 1_000) == 660,
                  "480 × 660 on a screen that holds it")
        try check(PopoverFrameSize.height(visible: 556) == 522, "a 1024 × 640 screen: its visible 556 less the chrome's 26 and an 8 pt gap")
        try check(PopoverFrameSize.height(visible: 450) == 416 && PopoverFrameSize.height(visible: 300) == 266,
                  "under a 694 pt frame it still caps to the frame, less the chrome and the gap")
        try check([556, 600, 693, 694, 1_000].allSatisfy { visible in
            PopoverFrameSize.popoverContentSize(visible: CGFloat(visible)).height + PopoverFrameSize.chromeHeight <= CGFloat(visible)
        }, "the window, chrome included, ends above the screen's bottom edge")
        try check([0, 10, 24, 200, 463, 464, 600].allSatisfy { visible in
            let height = PopoverFrameSize.height(visible: CGFloat(visible))
            return height >= 0 && height + PopoverFrameSize.screenMargin <= max(CGFloat(visible), PopoverFrameSize.screenMargin)
        }, "never outgrows the screen")
    }
}

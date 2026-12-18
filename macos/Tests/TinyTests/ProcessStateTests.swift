import Foundation
import TinyEngine

@main @MainActor enum ProcessStateTests {
    static func main() async {
        let arguments = CommandLine.arguments
        if arguments.count == 3 && arguments[1] == ActionTests.markerKillFlag { ActionTests.markerThenKill(arguments[2]) }
        do {
            if arguments.count == 2 && arguments[1] == "--updater-startup-check" {
                try UpdaterTests.configuredStartup()
                return
            }
            try await EngineTests.run()
            try searchAndSortKeepUnavailableLast()
            try sidebarRoutesPreserveStateAndRankResources()
            try inlineActionsOnlyInspectOnRequest()
            try closingInspectorRejectsLateDetail()
            try refreshRetainsSelectionAndRejectsPidReuse()
            try obsoleteDetailNeverReplacesNewSelection()
            try errorsKeepLastGoodSampleAndReportStale()
            try cancelledResponseCannotInstallDetail()
            try portInspectionResolvesAfterTheNextSample()
            try portInspectionRejectsMissingOrReusedIdentities()
            try portInspectionCancellationRejectsLateResponses()
            try resourceRowLabelsNameUnavailableAndPartialMeasures()
            try resourceRowLabelsIncludeMeasuredContext()
            print("PASS: 13 process state checks")
            try AppGroupTests.run()
            try IconArtworkTests.run()
            try await CaskTests.run()
            try await AppUpdatesTests.run()
            try await CaskAdapterTests.run()
            try await AppsTabsTests.run()
            try OverviewRankingTests.run()
            try WindowPolicyTests.run()
            try await OverviewDiskMapModelTests.run()
            try await OverviewDashboardModelTests.run()
            try ResourceFormatTests.run()
            try await ResourceHistoryTests.run()
            try await SamplingReaderTests.run()
            try await MenuBarPopoverTests.run()
            try await MenuBarPopoverFrameTests.run()
            try await MenuBarPopoverActTests.run()
            try MenuBarPopoverSearchTests.run()
            try await MachineRecordTests.run()
            try AgentSessionTests.run()
            try BatteryTests.run()
            try await BatteryPageTests.run()
            try SeverityTests.run()
            try await ActionTests.run()
            try UpdaterTests.run()
            try await CleanTests.run()
            try await CleanStageTests.run()
            try await CleanRowLineTests.run()
            try await CleanHeroCopyTests.run()
            try await CleanCatalogTests.run()
            try await CleanModelTests.run()
            try await CleanCardModelTests.run()
            try await CleanScopeTests.run()
            try await CleanHeadroomTests.run()
            try await CleanCardsAdapterTests.run()
            try await CleanNavigationTests.run()
            try await SidebarFoundTests.run()
            try await SmartCleanTests.run()
            try await SmartCleanRefreshTests.run()
            try await SmartCleanCardsTests.run()
            try await SmartCleanFigureRuleTests.run()
            try await SmartCleanManualTests.run()
            try await SmartCleanPerfTests.run()
            try await SmartCleanPhase2Tests.run()
            try await CleanReviewPanesTests.run()
            try await CleanReviewPanelTests.run()
            try await SmartCleanReviewFlowTests.run()
            try await CleanIdleDaysTests.run()
            try await CleanDoneTests.run()
            try await CleanRunReportTests.run()
            try CleanRoundButtonTests.run()
            try ReadingHueTests.run()
            try await CleanRunOutcomeTests.run()
            try await SmartCleanRefreshRunTests.run()
            try await CleanSectionSelectionTests.run()
            try await StorageTests.run()
            try await LargeFilesTests.run()
            try await LargeFilesDetailsTests.run()
            try await LargeFilesElsewhereTests.run()
            try await LargeFilesCopiesTests.run()
            try await ParallelScansTests.run()
            try await LargeFilesPageTests.run()
            try await FolderScopeTests.run()
            // Look v2 region browsers
            try await BrowsersPageTests.run()
            try await BrowsersTableHeroTests.run()
            try await ProjectsPageTests.run()
            try await ProjectsWorktreeTests.run()
            try ProjectsCleanCopyTests.run()
            try await BrowserTabsTests.run()
            // End of look v2 region browsers
            try await LoginItemsTests.run()
            try await DockerPageTests.run()
            try BoardTests.run()
            try DevFlagsTests.run()
            try BoardStripsTests.run()
            try BoardEditTests.run()
            try await BoardKeysTests.run()
            try await BoardPopoverTests.run()
            try await BoardDiskSheetTests.run()
            try await BoardScanTests.run()
            try await BoardReviewTests.run()
            try await BoardReviewItemsTests.run()
            try await BoardResultTests.run()
            try await BoardLargeFilesSheetTests.run()
            try await BoardDuplicatesSheetTests.run()
            try await BoardProjectsSheetTests.run()
            try await BoardDockerSheetTests.run()
            try await BoardBrowsersSheetTests.run()
            try await BoardApplicationsSheetTests.run()
            try await BoardProcessesSheetTests.run()
            try await BoardReasonTests.run()
            try MenuBarBoardTests.run()
            try await DuplicatesTests.run()
            try await LookLargeFilesHubTests.run()
            try await ScanHeroTests.run()
            try SidebarJobsTests.run()
            try await PermissionTests.run()
            try await PermissionWarningsTests.run()
            try AppSettingsTests.run()
            try await CleanStatsReporterTests.run()
            try await GitHubStarTests.run()
            try await AgentToolSwitchTests.run()
            try SettingsSectionsTests.run()
            try SceneSurfaceTests.run()
            try await MonitorSettingsTests.run()
            try await MenuBarReadingsTests.run()
            try MenuBarReorderTests.run()
            try MenuBarItemImageTests.run()
            try await AlertsTests.run()
            try await MenuBarToastTests.run()
            try await MenuBarToastPopoverTests.run()
            try await GlobalShortcutTests.run()
            try AlertLevelEntryTests.run()
            try await AppQuitControlTests.run()
            try await SmartCleanHeldQuitTests.run()
            try await ScheduledScanTests.run()
            try await RunOutAlertTests.run()
            try await LaunchPresentationTests.run()
            try FirstRunLookTests.run()
            try await ProblemReportTests.run()
            try await UninstallTests.run()
            try await AppsTableTests.run()
            try StorageRowsTests.run()
            try await LookStorageTests.run()
            try await DiskBreakdownTests.run()
            try await StorageMergeTests.run()
            try ListKitTests.run()
            try StatsBlocksTests.run()
            try ResourceScreenTests.run()
            try await BatteryScreenTests.run()
            try StatsPagesSwitchTests.run()
            try LookBlocksTests.run()
            try LookV2BlocksTests.run()
            // Look v2 06b
            try BroomGlyphTests.run()
            // End of look v2 06b
            // Look v2 region agents
            try LookAgentsTests.run()
            // End of look v2 region agents
            // Look v2 region cpu-memory-network
            try LookRegionCPUMemoryNetworkTests.run()
            // End of look v2 region cpu-memory-network
            // Look v2 region smartClean
            try await LookSmartCleanTests.run()
            // End of look v2 region smartClean
            // Look v2 region overview
            try LookOverviewStatusTests.run()
            // End of look v2 region overview
            // Look v2 region settings
            try LookSettingsTests.run()
            // End of look v2 region settings
            // Look v2 region large-files
            try await LargeFilesFilterTests.run()
            // End of look v2 region large-files
            try TypeScaleTests.run()
            try NewLookTests.run()
            try await LookOverviewTests.run()
            try await LookCleanupTests.run()
            try await LookRangeTests.run()
            try LookPagesTests.run()
            try LookProcessTableTests.run()
            try LookAppsTests.run()
            try LookRealDataTests.run()
            try await LookInteractionTests.run()
            try await CulpritRecordTests.run()
            try DiskRecordTests.run()
            try ChangeArrowTests.run()
            try DenseListTests.run()
            try PopoverContentTests.run()
            try AttentionRulesTests.run()
            try await ActiveWarningsTests.run()
            try BatteryHealthTests.run()
            try SessionBranchTests.run()
            try await OverCoreStreaksTests.run()
            try await LimitHistoryTests.run()
            try await OverviewBoardTests.run()
            try SearchIndexTests.run()
            try CPUSuspectsTests.run()
            try StatsCategoriesTests.run()
            try await RAMCardsTests.run()
            try await StatsDetailPanelTests.run()
            try ProcessKindGroupsTests.run()
            try await AppRelaunchTests.run()
            try DropToQuitTests.run()
            try DetailPanelOutsideClickTests.run()
            try BackgroundMouseMovesTests.run()
            try await AgentsBoardTests.run()
            try await AgentWorktreesTests.run()
            try await ClaudeUsageTests.run()
            try await AgentWorktreesMoveTests.run()
            try StatsLandingTests.run()
            try StatsPanelRulesTests.run()
            print("PASS: all native checks")
        } catch {
            FileHandle.standardError.write(Data("FAIL: \(error)\n".utf8))
            exit(1)
        }
    }

    private static func searchAndSortKeepUnavailableLast() throws {
        // Rows without an executable path are background groups; only the first has a bundle.
        let rows = [process(3, name: "Safari", user: "alice", cpu: 25, memory: 4096, executable: "/Applications/Safari.app/Contents/MacOS/Safari"),
                    process(1, name: "helper", user: "root", cpu: nil, memory: nil),
                    process(2, name: "worker", user: "alice", cpu: 150, memory: 0)]
        let state = AppState()
        state.apply(snapshot(rows))
        try check(state.listTab == .apps && state.visibleGroups.flatMap(\.members).map(\.pid) == [3], "Apps tab is the default")
        try check(state.tabCount(.apps) == 1 && state.tabCount(.background) == 2, "tab counts without a search")
        state.query = "SAF"
        try check(state.visibleGroups.flatMap(\.members).map(\.pid) == [3], "group member case-insensitive search")
        try check(state.tabCount(.apps) == 1 && state.tabCount(.background) == 0, "counts follow the search")
        state.query = "  alice  "
        try check(state.visibleGroups.flatMap(\.members).map(\.pid) == [3], "search stays inside the selected tab")
        try check(state.tabCount(.apps) == 1 && state.tabCount(.background) == 1, "a background match shows in its tab count")
        state.listTab = .background
        try check(state.visibleGroups.flatMap(\.members).map(\.pid) == [2], "group owner search and CPU sort in Background")
        state.query = "1"
        try check(state.visibleGroups.flatMap(\.members).map(\.pid) == [1], "group member PID search")
        state.query = ""
        try check(state.visibleGroups.flatMap(\.members).map(\.pid) == [2, 1], "Background tab lists every background group")
        state.sort = .memory
        try check(state.visibleGroups.flatMap(\.members).map(\.pid) == [2, 1], "group memory nil after zero")
        state.sort = .name
        try check(state.visibleGroups.flatMap(\.members).map(\.pid) == [1, 2], "group name sort")
    }

    private static func refreshRetainsSelectionAndRejectsPidReuse() throws {
        let state = AppState()
        let old = process(42)
        state.apply(snapshot([old]))
        state.select(old.identity)
        state.stop()
        state.apply(snapshot([old, process(1)]))
        try check(state.selection == old.identity && state.selectedProcess?.pid == 42, "stable selection")
        state.apply(snapshot([process(42, start: 99)]))
        try check(state.selection == nil && state.selectedProcess == nil, "reused PID not selected")
        try check(state.detail == nil && state.detailError?.contains("no longer") == true, "explicit exited state")
    }

    private static func sidebarRoutesPreserveStateAndRankResources() throws {
        let state = AppState()
        let rows = [process(1, name: "Alpha", cpu: 5, memory: 4096),
                    process(2, name: "Beta", cpu: 80, memory: 1024),
                    process(3, name: "Gamma", cpu: 1, memory: 8192),
                    process(4, name: "Unknown", cpu: nil, memory: nil)]
        state.apply(snapshot(rows))
        state.listTab = .background
        state.sort = .name
        state.selectGroup(state.visibleGroups.first?.id)
        let selection = state.groupSelection
        try check(state.screen == .overview, "start in Overview")
        state.screen = .cpu
        try check(state.visibleGroups.flatMap(\.members).map(\.pid) == [2, 1, 3, 4], "CPU screen ranks CPU, unknown last")
        state.screen = .memory
        try check(state.visibleGroups.flatMap(\.members).map(\.pid) == [3, 1, 2, 4], "RAM screen ranks memory, unknown last")
        state.query = "Beta"
        state.screen = .clean
        try check(state.clean.phase == .idle && state.actions.pending == nil, "navigation never scans or acts")
        state.screen = .overview
        try check(state.sort == .name && state.query == "Beta", "navigation retains search and sort")
        try check(state.groupSelection == selection, "navigation retains app selection")
        state.query = ""
        try check(state.visibleGroups.flatMap(\.members).map(\.pid) == [1, 2, 3, 4], "Overview restores chosen sort")
        try check(state.sidebarWidth == AppState.openingSidebarWidth && AppState.openingSidebarWidth == Theme.Space.s2 + 204,
                  "the sidebar opens at the card's width")
        try check(AppState.clampSidebar(0) == 180 && AppState.clampSidebar(250) == 250 && AppState.clampSidebar(900) == 320,
                  "a dragged or saved sidebar width stays between 180 and 320")
    }

    private static func inlineActionsOnlyInspectOnRequest() throws {
        let state = AppState()
        let app = process(10, executable: "/Applications/Editor.app/Contents/MacOS/Editor")
        let background = process(20)
        state.apply(snapshot([app, background]))
        let appID = state.groups.first { $0.isApplication }!.id
        let processID = state.groups.first { !$0.isApplication }!.id
        state.toggleGroup(appID)
        try check(state.groupSelection == appID && !state.inspectorOpen && state.selection == nil,
                  "expanding an app shows actions without opening details")
        try check(state.actions.pending == nil && !state.refreshing, "expansion neither quits nor requests process details")
        state.toggleGroup(processID)
        try check(state.groupSelection == processID && !state.inspectorOpen, "only the newly selected row stays expanded")
        state.toggleGroup(processID)
        try check(state.groupSelection == nil && !state.inspectorOpen, "clicking the expanded row collapses it")
        state.inspectGroup(appID)
        try check(state.inspectorOpen && state.selection == nil, "app View Details opens the app inspector")
        state.closeInspector()
        try check(!state.inspectorOpen && state.groupSelection == appID, "closing details keeps inline actions available")
        state.inspectGroup(processID)
        try check(state.inspectorOpen && state.selection == background.identity, "background View Details selects that exact process")
        state.closeInspector()
        try check(!state.inspectorOpen && state.selection == nil && state.detail == nil,
                  "closing process details clears detail selection")
        state.stop()
        state.apply(snapshot([process(20, start: 99)]))
        try check(state.selectedGroup == nil, "a reused PID does not inherit the expanded actions")
        // The open app quits, then relaunches at the same bundle path: its row id is the same again.
        let relaunching = AppState()
        relaunching.apply(snapshot([app, background]))
        relaunching.inspectGroup(appID)
        relaunching.apply(snapshot([background]))
        relaunching.apply(snapshot([process(11, executable: "/Applications/Editor.app/Contents/MacOS/Editor"), background]))
        try check(!relaunching.inspectorOpen, "details of an app that left the sample never reopen by themselves")
        relaunching.stop()
    }

    private static func closingInspectorRejectsLateDetail() throws {
        let state = AppState()
        let process = process(20)
        state.apply(snapshot([process]))
        state.select(process.identity)
        let groupID = state.groupSelection
        state.acceptDetail(detail(process), for: process.identity, generation: 1)
        try check(state.detail != nil && state.inspectorOpen, "process detail loaded before closing")
        state.closeInspector()
        try check(state.selection == nil && state.detail == nil && state.groupSelection == groupID,
                  "closing loaded details clears them and retains inline actions")
        state.acceptDetail(detail(process), for: process.identity, generation: 1)
        try check(state.detail == nil && !state.inspectorOpen, "late response cannot reopen closed details")
        state.stop()
    }

    private static func obsoleteDetailNeverReplacesNewSelection() throws {
        let state = AppState()
        let first = process(10), next = process(20)
        state.apply(snapshot([first, next]))
        state.select(first.identity) // generation 1
        state.select(next.identity) // generation 2
        state.acceptDetail(detail(first), for: first.identity, generation: 1)
        try check(state.detail == nil, "late previous selection discarded")
        state.acceptDetail(detail(next), for: next.identity, generation: 2)
        try check(state.detail?.process.identity == next.identity, "current detail accepted")
        state.acceptDetail(detail(process(20, start: 99)), for: next.identity, generation: 2)
        try check(state.detail?.process.identity == next.identity, "wrong returned identity discarded")
        state.stop()
    }

    private static func errorsKeepLastGoodSampleAndReportStale() throws {
        let state = AppState()
        state.recordListError(CocoaError(.fileReadNoPermission))
        try check(state.listError != nil && state.sampledAt == nil, "first failure unavailable")
        try check(!state.snapshotIsCurrent && state.overviewRefreshStatus == state.listError
                  && state.overviewSampleContext == "CPU, RAM and app readings are unavailable.",
                  "Overview exposes the first failure without fabricated readings")
        try check(state.cpuReading == .text("Unavailable") && state.memoryReading == .text("Unavailable"),
                  "the first failed CPU and RAM sample says unavailable")
        state.apply(snapshot([process(5)]))
        let sampledAt = state.sampledAt
        try check(state.snapshotIsCurrent && state.overviewRefreshStatus == nil, "a successful visible sample is current")
        state.recordListError(CocoaError(.fileReadNoPermission))
        try check(state.listError != nil && state.processes.map(\.pid) == [5], "failure retains last-good data")
        try check(!state.snapshotIsCurrent && state.sampledAt == sampledAt && !state.overviewGroups.isEmpty
                  && state.overviewRefreshStatus == state.listError && state.overviewSampleContext?.contains("Last-known CPU, RAM and app readings from") == true
                  && state.overviewSampleCaption?.contains("Last known") == true,
                  "retained nonempty rows keep the error, last successful time and stale context visible")
        state.apply(snapshot([process(6)]))
        try check(state.listError == nil && state.processes.map(\.pid) == [6], "successful retry clears stale")
        try check(state.snapshotIsCurrent && state.overviewRefreshStatus == nil && state.overviewSampleContext == nil,
                  "successful retry clears all stale presentation")
    }

    private static func cancelledResponseCannotInstallDetail() throws {
        let state = AppState()
        let row = process(10)
        state.apply(snapshot([row]))
        state.select(row.identity)
        state.stop()
        state.acceptDetail(detail(row), for: row.identity, generation: 1)
        try check(state.detail == nil, "cancelled response discarded")
        try check(!state.detailLoading, "cancellation clears detail spinner")
    }

    private static func portInspectionResolvesAfterTheNextSample() throws {
        let previous = process(10), owner = process(20, name: "port-owner")
        for hasPreviousSelection in [false, true] {
            let state = AppState()
            state.apply(snapshot([previous]))
            if hasPreviousSelection { state.selectGroup(state.groups.first?.id) }
            state.select(owner.identity)
            state.stop()
            state.recordListError(CocoaError(.fileReadNoPermission))
            try check(state.selection == owner.identity, "a failed refresh retains the pending exact identity")
            state.apply(snapshot([previous, owner]))
            try check(state.selectedProcess?.identity == owner.identity && state.selectedGroup?.members.contains(owner) == true,
                      "Ports Inspect resolves a newly sampled owner, with or without a prior group")
            try check(state.inspectorOpen && state.detailError == nil, "resolved port owner opens its inspector")
        }
    }

    private static func portInspectionRejectsMissingOrReusedIdentities() throws {
        let owner = process(20, name: "port-owner")
        for rows in [[], [process(20, start: 99)]] {
            let state = AppState()
            state.apply(snapshot([]))
            state.select(owner.identity)
            state.stop()
            state.apply(snapshot(rows))
            try check(state.selection == nil && state.selectedProcess == nil, "missing and reused port owners are never selected")
            try check(state.detailError != nil && !state.detailLoading, "a successful missing sample ends pending inspection explicitly")
            try check(state.actions.notice?.text.contains("PID 20") == true, "a missing pending owner leaves a visible status naming the target")
            state.apply(snapshot([owner]))
            try check(state.selection == nil, "a rejected inspection is not replayed on a later sample")
        }
    }

    private static func portInspectionCancellationRejectsLateResponses() throws {
        let previous = process(10), owner = process(20)
        let state = AppState()
        state.apply(snapshot([previous]))
        state.select(previous.identity) // generation 1
        state.select(owner.identity) // generation 2, waiting for its group
        state.acceptDetail(detail(previous), for: previous.identity, generation: 1)
        try check(state.detail == nil, "an old group's response cannot replace pending port inspection")
        state.selectGroup(nil)
        state.stop()
        state.apply(snapshot([previous, owner]))
        state.acceptDetail(detail(owner), for: owner.identity, generation: 2)
        try check(state.selection == nil && state.groupSelection == nil && state.detail == nil,
                  "closing pending inspection cancels selection and rejects its late response")
    }

    private static func resourceRowLabelsNameUnavailableAndPartialMeasures() throws {
        let state = AppState()
        let unknown = AppGroup(id: "process:10:10", name: "unknown", bundlePath: nil,
                               members: [process(10, cpu: nil, memory: nil)])
        let unavailable = state.resourceLabel(for: unknown)
        try check(unavailable.contains("PID 10") && unavailable.contains("CPU Unavailable")
                  && unavailable.contains("Memory Unavailable"), "unknown row names both unavailable measures, never bare dashes")
        let partial = AppGroup(id: "app:Editor", name: "Editor", bundlePath: "/Applications/Editor.app",
                               members: [process(20), process(21, cpu: nil, memory: nil)])
        let summary = state.resourceLabel(for: partial)
        try check(summary.contains("CPU at least") && summary.contains("of one core") && summary.contains("partial")
                  && summary.contains("Memory at least"), "partial app totals are spoken as lower bounds with measure names")
        state.screen = .cpu
        try check(!state.resourceLabel(for: partial).contains("Memory"), "CPU screen speaks only its displayed resource")
        state.screen = .memory
        let memory = state.resourceLabel(for: partial)
        try check(memory.contains("Share of RAM Unavailable") && memory.contains("Memory at least"),
                  "RAM screen distinguishes unavailable share from a measured partial memory total")
        let warming = process(30, cpu: nil)
        try check(ActionCopy.memberResourceLabel(warming, memory: false).contains("CPU Warming up"), "member CPU warming is named")
        try check(ActionCopy.memberResourceLabel(unknown.members[0], memory: true).contains("Memory Unavailable"),
                  "member unavailable memory is named")
    }

    private static func resourceRowLabelsIncludeMeasuredContext() throws {
        let state = AppState()
        let executable = "/Applications/LabelFixture.app/Contents/MacOS/LabelFixture"
        let usage = FfiSystemUsage(cpuPercent: 10, cpuWarmingUp: false, memoryUsedBytes: 2_048,
                                  memoryTotalBytes: 4_096, memoryAppsBytes: nil, memoryWiredBytes: nil, memoryCompressedBytes: nil, cpuCores: [], cpuBrand: nil, logicalCores: nil,
                                  loadAverage: nil, swapUsedBytes: nil, swapTotalBytes: nil, memoryPressure: nil)
        for (time, cpu): (UInt64, Float) in [(100, 10), (102, 30)] {
            state.apply(FfiProcessSnapshot(processes: [process(20, cpu: cpu, memory: 1_024, executable: executable)],
                                           sampledAt: time, cpuMeasured: true, systemUsage: usage))
        }
        state.screen = .cpu
        let cpu = state.resourceLabel(for: state.groups[0])
        try check(cpu.contains("CPU \(ResourceFormat.percent(30, digits: 1)) of one core")
                  && cpu.contains("peak 30%, average 20%, last 2 s"),
                  "the spoken CPU trend includes measured peak, average and its actual history span: \(cpu)")
        state.screen = .memory
        try check(state.resourceLabel(for: state.groups[0]).contains("Share of RAM \(ResourceFormat.share(0.25))"),
                  "the spoken RAM share uses the measured app total and whole-machine capacity")
        state.apply(FfiProcessSnapshot(processes: [process(20, memory: 1_024, executable: executable),
                                                   process(21, memory: nil, executable: executable)],
                                       sampledAt: 104, cpuMeasured: true, systemUsage: usage))
        let partial = state.resourceLabel(for: state.groups[0])
        try check(partial.contains("Share of RAM at least \(ResourceFormat.share(0.25))")
                  && partial.contains("Memory at least"),
                  "both measured RAM share and memory total identify a partial reading as a lower bound")
    }

    private static func process(_ pid: UInt32, start: UInt64 = 10, name: String = "sample", user: String = "alice",
                                cpu: Float? = 10, memory: UInt64? = 1024, executable: String? = nil) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name, user: user, isCurrentUser: true, parentPid: nil,
                       startTime: start, cpuPercent: cpu, cpuMeasured: cpu != nil, memoryBytes: memory, executablePath: executable, refusal: nil)
    }
    private static func snapshot(_ rows: [FfiProcessInfo]) -> FfiProcessSnapshot {
        FfiProcessSnapshot(processes: rows, sampledAt: 100, cpuMeasured: true, systemUsage: FfiSystemUsage(cpuPercent: nil, cpuWarmingUp: true, memoryUsedBytes: nil, memoryTotalBytes: nil, memoryAppsBytes: nil, memoryWiredBytes: nil, memoryCompressedBytes: nil, cpuCores: [], cpuBrand: nil, logicalCores: nil, loadAverage: nil, swapUsedBytes: nil, swapTotalBytes: nil, memoryPressure: nil))
    }
    private static func detail(_ row: FfiProcessInfo) -> FfiProcessDetail {
        FfiProcessDetail(process: row, parent: .none, children: [], ports: nil, portsError: "Unavailable")
    }
}

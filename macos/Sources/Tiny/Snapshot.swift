#if TINY_SNAPSHOTS
// Snapshot scenes and their fixtures: development builds only (scripts/build-native-app.sh passes TINY_SNAPSHOTS).
import AppKit
import SwiftUI
import TinyEngine

/// In-process rendering of the app's own views with real data, without Screen
/// Recording. Scenes only select, scan (read-only) or preview; nothing is
/// confirmed or executed against a real engine (the display engine's report is
/// canned), and the marker directory is throwaway.
extension Main {
    enum SnapshotScene: String, CaseIterable { case overview, member, app, cpu, cpuApp = "cpu-app", ram, ramApp = "ram-app", notice, minimum, smartCleanLive = "smart-clean-live", review, reviewFixture = "review-fixture", reviewAll = "review-all", reviewEmpty = "review-empty",
         reviewRules = "review-rules", reviewScope = "review-scope", reviewFailed = "review-failed", report,
         cleanSettings = "clean-settings", reviewClean = "review-clean",
         newLookStorage = "new-look-storage", newLookStorage1024 = "new-look-storage-1024", newLookStorage1440 = "new-look-storage-1440",
         newLookStorageIdle = "new-look-storage-idle", newLookStorageScanning = "new-look-storage-scanning", newLookStorageOpening = "new-look-storage-opening",
         newLookStorageCancelled = "new-look-storage-cancelled", newLookStorageFailed = "new-look-storage-failed",
         newLookStorageUnavailable = "new-look-storage-unavailable", newLookStoragePartial = "new-look-storage-partial",
         newLookStorageOther = "new-look-storage-other", newLookStorageFile = "new-look-storage-file", newLookStorageFull = "new-look-storage-full",
         newLookLargeFiles = "new-look-large-files", newLookLargeFilesIdle = "new-look-large-files-idle",
         newLookLargeFilesScanning = "new-look-large-files-scanning", newLookLargeFilesPicked = "new-look-large-files-picked",
         newLookLargeFilesPanel = "new-look-large-files-panel", newLookLargeFilesMoved = "new-look-large-files-moved",
         newLookLargeFilesNone = "new-look-large-files-none", newLookLargeFilesUnreadable = "new-look-large-files-unreadable",
         overviewNoDisk = "overview-no-disk", dialog,
         apps, appsReview = "apps-review", appsReviewRunning = "apps-review-running", appsReviewUnsearched = "apps-review-unsearched",
         appsReport = "apps-report", appsReportDetails = "apps-report-details", appsLoading = "apps-loading", appsFailed = "apps-failed",
         appsEmpty = "apps-empty", appsReportLoading = "apps-report-loading",
         appsGetReview = "apps-get-review",
         appsGetAdmin = "apps-get-admin", appsGetWarning = "apps-get-warning",
         appsUpdates = "apps-updates", appsUpdatesReview = "apps-updates-review", appsUpdatesBlocked = "apps-updates-blocked",
         appsUpdatesWarning = "apps-updates-warning", appsUpdatesWorking = "apps-updates-working", appsUpdatesWorkingNext = "apps-updates-working-next",
         appsUpdatesDone = "apps-updates-done", appsUpdatesFailed = "apps-updates-failed", appsNoBrew = "apps-nobrew",
         appsGetLoading = "apps-get-loading", appsGetUnread = "apps-get-unread", appsUpdatesLoading = "apps-updates-loading",
         appsUpdatesUnread = "apps-updates-unread", appsUpdatesLong = "apps-updates-versions",
         appsUpdatesReviewMissing = "apps-updates-review-missing",
         landingOverview = "landing-overview", landingStorage = "landing-storage",
         landingApps = "landing-apps", appActions = "app-actions", processActions = "process-actions",
         permissionsIntro = "permissions-intro", permissionsFullDisk = "permissions-fda", permissionsFinder = "permissions-finder",
         permissionsSettings = "permissions-settings", permissionsUnavailable = "permissions-unavailable",
         settingsPermissions = "settings-permissions", settingsClean = "settings-clean", settingsUpdates = "settings-updates",
         settingsAbout = "settings-about", settingsKept = "settings-kept", settingsKeepDialog = "settings-keep-dialog", settingsPermissionsBusy = "settings-permissions-busy",
         settingsCleanTrash = "settings-clean-trash", settingsCleanBusy = "settings-clean-busy",
         settingsUpdatesReady = "settings-updates-ready", settingsUpdatesChecking = "settings-updates-checking",
         settingsPermissionsObserved = "settings-permissions-observed", settingsKeptEmpty = "settings-kept-empty",
         settingsKeptUnavailable = "settings-kept-unavailable", settingsGeneral = "settings-general",
         settingsGeneralLoginOff = "settings-general-login-off",
         settingsGeneralShortcut = "settings-general-shortcut", settingsGeneralRecording = "settings-general-recording", settingsGeneralKeypad = "settings-general-keypad",
         settingsGeneralShortcutSet = "settings-general-shortcut-set", settingsAlertsWidest = "settings-alerts-widest", appQuitControl = "app-quit-control",
         settingsMenuBar = "settings-menu-bar", settingsMenuBarNumbers = "settings-menu-bar-numbers",
         settingsMenuBarWarn = "settings-menu-bar-warn", settingsMenuBarWide = "settings-menu-bar-wide", settingsMonitor = "settings-monitor", settingsAgents = "settings-agents",
         settingsAlerts = "settings-alerts", settingsAlertsDenied = "settings-alerts-denied", settingsAlertsAllowed = "settings-alerts-allowed",
         settingsPermissionsNotifications = "settings-permissions-notifications",
         permissionsReview = "permissions-review", permissionsDenied = "permissions-denied",
         overviewHealthy = "overview-healthy", overviewStale = "overview-stale", overviewUnavailable = "overview-unavailable",
         overviewIncomplete = "overview-incomplete", overviewPaused = "overview-paused",
         overviewWarning = "overview-warning", overviewCritical = "overview-critical", overviewPopover = "overview-popover",
         overviewPopoverRAM = "overview-popover-ram", overviewPopoverDisk = "overview-popover-disk",
         cpuPopover = "cpu-popover", ramPopover = "ram-popover", cpuFixture = "cpu-fixture", ramFixture = "ram-fixture",
         sidebarDrag = "sidebar-drag",
         statsSessionBar = "stats-session-bar", statsCoreGrid = "stats-core-grid", statsRAMBar = "stats-ram-bar", statsRail = "stats-rail",
         statsLimitTile = "stats-limit-tile", statsTable = "stats-table", statsTableAgents = "stats-table-agents", statsTableStates = "stats-table-states",
         statsControls = "stats-controls",
         menuBarAgents = "menu-bar-agents", menuBarNone = "menu-bar-none", menuBarCPU = "menu-bar-cpu", menuBarRAM = "menu-bar-ram",
         menuBarDisk = "menu-bar-disk", menuBarCPULow = "menu-bar-cpu-low", menuBarDiskLow = "menu-bar-disk-low",
         menuBarWaiting = "menu-bar-waiting", menuBarCloseNotice = "menu-bar-close-notice",
         menuBarAgentsLow = "menu-bar-agents-low", menuBarAgentsOff = "menu-bar-agents-off",
         menuBarNetwork = "menu-bar-network", menuBarBattery = "menu-bar-battery", menuBarBatteryLow = "menu-bar-battery-low", menuBarBatteryCharging = "menu-bar-battery-charging",
         menuBarBatteryPlugged = "menu-bar-battery-plugged", menuBarBatteryFirst = "menu-bar-battery-first",
         menuBarBatteryQuiet = "menu-bar-battery-quiet", menuBarBatteryWaiting = "menu-bar-battery-waiting",
         menuBarBatteryUnreadable = "menu-bar-battery-unreadable", menuBarBatteryNoList = "menu-bar-battery-no-list",
         menuBarBatteryDiskLow = "menu-bar-battery-disk-low", menuBarNoBattery = "menu-bar-no-battery",
         popoverFrameCPU = "popover-frame-cpu", popoverFrameRAM = "popover-frame-ram", popoverFrameAgents = "popover-frame-agents",
         popoverFrameNetwork = "popover-frame-network", popoverFrameDisk = "popover-frame-disk", popoverFrameBattery = "popover-frame-battery",
         popoverFrameCalm = "popover-frame-calm", popoverFrameShort = "popover-frame-short", popoverFrameNoBattery = "popover-frame-no-battery",
         agentsLimits = "agents-limits", agentsSessions = "agents-sessions", agentsEnded = "agents-ended", agentsEndedLimits = "agents-ended-limits", agentsNone = "agents-none", agentsWaiting = "agents-waiting", agentsLimitStates = "agents-limit-states", agentsNoLimits = "agents-no-limits",
         resourceNetwork = "resource-network", resourceNetworkWaiting = "resource-network-waiting",
         batteryOn = "battery-on", batteryLow = "battery-low", batteryCharging = "battery-charging", batteryPlugged = "battery-plugged",
         batteryCollecting = "battery-collecting", batteryQuiet = "battery-quiet", batteryUnavailable = "battery-unavailable",
         batteryHidden = "battery-hidden", batteryUnreadable = "battery-unreadable", batteryGap = "battery-gap",
         windowAgents = "window-agents", windowCPU = "window-cpu", windowRAM = "window-ram", windowOverview = "window-overview",
         windowBattery = "window-battery",
         windowNetwork = "window-network",
         newLookBlocks = "new-look-blocks", newLookBlocksWaiting = "new-look-blocks-waiting", newLookTable = "new-look-table", newLookToast = "new-look-toast",
         newLookOverview = "new-look-overview", newLookOverviewHot = "new-look-overview-hot", newLookMemory = "new-look-memory",
         newLookCPU = "new-look-cpu", newLookCleanup = "new-look-cleanup", newLookOverviewReal = "new-look-overview-real",
         newLookMemoryReal = "new-look-memory-real", newLookCPUReal = "new-look-cpu-real",
         newLookApps = "new-look-apps", newLookAppsFree = "new-look-apps-free", newLookAppsQuit = "new-look-apps-quit", newLookAppsNames = "new-look-apps-names",
         newLookAppsUpdates = "new-look-apps-updates", newLookAppsUpdating = "new-look-apps-updating", newLookAppsLoading = "new-look-apps-loading",
         newLookAppsFailed = "new-look-apps-failed", newLookAppsEmpty = "new-look-apps-empty", newLookAppsNoBrew = "new-look-apps-no-brew",
         smartCleanRefreshIdle = "smart-clean-refresh-idle", smartCleanRefreshScanning = "smart-clean-refresh-scanning",
         smartCleanRefreshResults = "smart-clean-refresh-results", smartCleanRefreshReview = "smart-clean-refresh-review",
         smartCleanRefreshReviewSelected = "smart-clean-refresh-review-selected",
         smartCleanRefreshCleaning = "smart-clean-refresh-cleaning", smartCleanRefreshDone = "smart-clean-refresh-done",
         smartCleanRefreshCleaningSmall = "smart-clean-refresh-cleaning-1024", smartCleanRefreshDoneStopped = "smart-clean-refresh-done-stopped",
         smartCleanRefreshDoneTrash = "smart-clean-refresh-done-trash",
         smartCleanRefreshResultsSmall = "smart-clean-refresh-results-1024", smartCleanRefreshResultsLarge = "smart-clean-refresh-results-1440",
         smartCleanRefreshIdleSmall = "smart-clean-refresh-idle-1024", smartCleanRefreshIdleLarge = "smart-clean-refresh-idle-1440",
         smartCleanRefreshScanningSmall = "smart-clean-refresh-scanning-1024", smartCleanRefreshScanningLarge = "smart-clean-refresh-scanning-1440",
         smartCleanRefreshReviewSmall = "smart-clean-refresh-review-1024", smartCleanRefreshReviewLarge = "smart-clean-refresh-review-1440",
         smartCleanRefreshReviewInUse = "smart-clean-refresh-review-in-use",
         smartCleanRefreshReviewModels = "smart-clean-refresh-review-models",
         smartCleanRefreshReviewNarrow = "smart-clean-refresh-review-narrow", smartCleanRefreshReviewSelectedSmall = "smart-clean-refresh-review-selected-1024",
         smartCleanRefreshReviewSelectedLarge = "smart-clean-refresh-review-selected-1440", smartCleanRefreshCleaningLarge = "smart-clean-refresh-cleaning-1440",
         smartCleanRefreshDoneSmall = "smart-clean-refresh-done-1024", smartCleanRefreshDoneLarge = "smart-clean-refresh-done-1440",
         smartCleanRefreshDoneStoppedSmall = "smart-clean-refresh-done-stopped-1024", smartCleanRefreshDoneStoppedLarge = "smart-clean-refresh-done-stopped-1440",
         smartCleanRefreshDoneTrashSmall = "smart-clean-refresh-done-trash-1024", smartCleanRefreshDoneTrashLarge = "smart-clean-refresh-done-trash-1440",
         smartCleanRefreshScanningStill = "smart-clean-refresh-scanning-reduce-motion", smartCleanRefreshResultsFloor = "smart-clean-refresh-results-floor", smartCleanRefreshResultsStill = "smart-clean-refresh-results-reduce-motion",
         cleanRowsDeveloper = "clean-rows-developer", cleanRowsStates = "clean-rows-states", cleanRowsMarked = "clean-rows-marked",
         roundButtonReady = "round-button-ready", roundButtonCleaning = "round-button-cleaning", roundButtonDone = "round-button-done",
         roundButtonPartial = "round-button-partial", cleanRowsCleaning = "clean-rows-cleaning",
         windowSmartCleanIdle = "window-smart-clean", windowSmartCleanResults = "window-smart-clean-results",
         windowSmartCleanMine = "window-smart-clean-mine",
         windowSmartCleanBusy = "window-smart-clean-busy",
         windowStatusSidebar = "window-status-sidebar",
         reviewPanesDeveloper = "review-panes-developer", reviewPanesCaches = "review-panes-caches", reviewPanesFiles = "review-panes-files",
         reviewPanesXcode = "review-panes-xcode",
         cleanCardsLiveCaches = "clean-cards-live-caches", cleanCardsLiveDeveloper = "clean-cards-live-developer", cleanCardsLiveFiles = "clean-cards-live-files",
         windowCleanNavCaches = "window-clean-nav-caches", windowCleanNavDeveloper = "window-clean-nav-developer",
         windowCleanNavFiles = "window-clean-nav-files", windowCleanNavApps = "window-clean-nav-apps",
         windowCleanNavStorage = "window-clean-nav-storage",
         agentsBoardDefault = "stats-pages-agents-default", agentsBoardOne = "stats-pages-agents-one", agentsBoardCalm = "stats-pages-agents-calm",
         agentsBoardPanelSession = "stats-pages-agents-panel-session", agentsBoardPanelRepo = "stats-pages-agents-panel-repo",
         agentsBoardNone = "stats-pages-agents-none", agentsBoardLimitsOff = "stats-pages-agents-limits-off",
         agentsBoardWaiting = "stats-pages-agents-waiting",
         agentsBoardToolsOff = "stats-pages-agents-tools-off",
         agentWorktrees = "agent-worktrees", agentWorktreesMeasuring = "agent-worktrees-measuring",
         agentWorktreesNone = "agent-worktrees-none", agentWorktreesNoGit = "agent-worktrees-no-git",
         agentWorktreesConfirm = "agent-worktrees-confirm", agentWorktreesMoving = "agent-worktrees-moving",
         agentWorktreesPartial = "agent-worktrees-partial",
         popoverPageCPU = "popover-page-cpu", popoverPageRAM = "popover-page-ram", popoverPageAgents = "popover-page-agents",
         popoverPageNetwork = "popover-page-network", popoverPageDisk = "popover-page-disk", popoverPageBattery = "popover-page-battery",
         popoverPageCPUScrolled = "popover-page-cpu-scrolled", popoverPageRAMHover = "popover-page-ram-hover",
         popoverPageRAMHoverName = "popover-page-ram-hover-name", popoverPageFirstOpen = "popover-page-first-open",
         popoverPageDiskFirstOpen = "popover-page-disk-first-open", popoverPageAgentsNone = "popover-page-agents-none",
         popoverPageAgentsOff = "popover-page-agents-off", popoverPageAgentsNotify = "popover-page-agents-notify",
         popoverPageBatteryFirst = "popover-page-battery-first",
         popoverActCPU = "popover-act-cpu", popoverActRAM = "popover-act-ram", popoverActBattery = "popover-act-battery",
         popoverActRefused = "popover-act-refused", popoverActLongName = "popover-act-worst-name", popoverActConfirm = "popover-act-confirm",
         popoverActResult = "popover-act-result",
         popoverSearchTyping = "popover-search-typing", popoverSearchOne = "popover-search-one", popoverSearchNone = "popover-search-none",
         popoverSearchWorst = "popover-search-worst", popoverSearchWaiting = "popover-search-waiting",
         popoverSearchRefused = "popover-search-refused", popoverSearchUnmeasured = "popover-search-unmeasured",
         popoverSearchLeft = "popover-search-left", popoverSearchShort = "popover-search-short",
         menuBarItemLogo = "menu-bar-item-logo", menuBarItemNumbers = "menu-bar-item-numbers",
         statsPagesVerdict = "stats-pages-verdict", statsPagesVerdictCalm = "stats-pages-verdict-calm",
         statsPagesLogos = "stats-pages-logos", statsPagesCards = "stats-pages-cards",
         statsPagesPopoverCPU = "stats-pages-popover-cpu", statsPagesPopoverRAM = "stats-pages-popover-ram",
         statsPagesSidebar = "stats-pages-sidebar", searchResults = "stats-pages-search-results", searchActions = "stats-pages-search-actions",
         searchConfirm = "stats-pages-search-confirm", searchNone = "stats-pages-search-none",
         processDetailChrome = "process-detail-chrome", processDetailChromeOpen = "process-detail-chrome-open",
         processDetailCodeCPU = "process-detail-code-cpu", processDetailSafari = "process-detail-safari", processDetailEnded = "process-detail-ended",
         processDetailProtected = "process-detail-protected", processDetailFold = "process-detail-fold",
         processDetailSession = "process-detail-session", processDetailDrag = "process-detail-drag",
         processDetailDragRefused = "process-detail-drag-refused", processDetailCPUWorst = "process-detail-cpu-worst", welcome
        // Look v2 blocks A
        case lookBlocksToolbar = "look-blocks-toolbar", lookBlocksNotice = "look-blocks-notice", lookBlocksSurfaces = "look-blocks-surfaces",
             lookBlocksSidebarHidden = "look-blocks-sidebar-hidden"
        // Look v2 blocks B (task 07, BM4): the shared blocks' specimens, `LookV2BlocksSnapshot.swift`.
        case lookV2BlocksLanes = "look-blocks-lanes", lookV2BlocksLanesWorst = "look-blocks-lanes-worst",
             lookV2BlocksBar = "look-blocks-bar", lookV2BlocksBarWorst = "look-blocks-bar-worst",
             lookV2BlocksHub = "look-blocks-hub", lookV2BlocksHubWorst = "look-blocks-hub-worst",
             lookV2BlocksLargeFiles = "look-blocks-large-files", lookV2BlocksLargeFilesWorst = "look-blocks-large-files-worst",
             lookV2BlocksAvatar = "look-blocks-avatar", lookV2BlocksQuitLine = "look-blocks-quit-line"
        // End of look v2 blocks B
        // Look v2 06b
        case lookV2Broom = "look-broom"
        // End of look v2 06b
        // Look v2 region agents (task 12): the Agents page on worst-case data, `AgentsBoardSnapshot.swift`.
        case agentsBoardWorst = "stats-pages-agents-worst"
        // The gaps of the page × state checklist (task 16b): a CPU read in part, End Idle Sessions' toast, worktrees that could not be listed.
        case agentsBoardPartial = "stats-pages-agents-partial", agentsBoardEnded = "stats-pages-agents-ended-toast",
             agentWorktreesFailed = "agent-worktrees-failed"
        // End of look v2 region agents
        // Look v2 region cpu-memory-network (task 11): `LookRegionCPUMemoryNetworkSnapshot.swift`.
        case lookRegionCPUEmpty = "look-region-cpu-empty", lookRegionCPUHot = "look-region-cpu-hot", lookRegionCPUWorst = "look-region-cpu-worst",
             lookRegionMemoryEmpty = "look-region-memory-empty", lookRegionMemoryHot = "look-region-memory-hot",
             lookRegionMemoryWorst = "look-region-memory-worst", lookRegionNetwork = "look-region-network",
             lookRegionNetworkEmpty = "look-region-network-empty", lookRegionNetworkHot = "look-region-network-hot",
             lookRegionNetworkWorst = "look-region-network-worst",
             lookRegionCPUError = "look-region-cpu-error", lookRegionCPUPartial = "look-region-cpu-partial",
             lookRegionMemoryError = "look-region-memory-error", lookRegionMemoryPartial = "look-region-memory-partial"
        // The processes table's filter (UR-C1 to UR-C3): a typed query, a query nothing matches, 3,000 processes with a
        // name that never fits, and the count at seven digits, `LookProcessTableSnapshot.swift`.
        case lookProcessCPUFilter = "look-process-cpu-filter", lookProcessCPUNoMatch = "look-process-cpu-no-match",
             lookProcessCPUCrowded = "look-process-cpu-crowded", lookProcessMemoryFilter = "look-process-memory-filter",
             lookProcessMemoryNoMatch = "look-process-memory-no-match", lookProcessMemoryCrowded = "look-process-memory-crowded",
             lookProcessCount = "look-process-count"
        // End of look v2 region cpu-memory-network
        // Look v2 region applications (task 13): the outdated list's states, `NewLookAppsSnapshot.swift`.
        case newLookStorageSearch = "new-look-storage-search", newLookStorageSearchWorst = "new-look-storage-search-worst"
        // Storage's Applications level, `AppsTableSnapshot.swift`.
        case appsTable = "apps-table", appsTableCalc = "apps-table-calc", appsTableIdle = "apps-table-idle",
             appsTablePick = "apps-table-pick", appsTableUpdate = "apps-table-update", appsTableWaiting = "apps-table-waiting",
             appsTableMeasuring = "apps-table-measuring", appsTableQuit = "apps-table-quit", appsTableRefuse = "apps-table-refuse",
             appsTableFail = "apps-table-fail", appsTableUpdating = "apps-table-updating", appsTableNoBrew = "apps-table-nobrew"
        case newLookAppsFilter = "new-look-apps-filter", newLookAppsFilterNone = "new-look-apps-filter-none",
             newLookAppsFilterFollow = "new-look-apps-filter-follow"
        case newLookAppsUpdatesNames = "new-look-apps-updates-names", newLookAppsUpdatesEmpty = "new-look-apps-updates-empty",
             newLookAppsUpdatesLoading = "new-look-apps-updates-loading", newLookAppsUpdatesFailed = "new-look-apps-updates-failed",
             newLookAppsUpdatesDone = "new-look-apps-updates-done", newLookAppsUpdatesPartial = "new-look-apps-updates-partial"
        // End of look v2 region applications
        // Look v2 region smartClean (task 09, `LookSmartCleanSnapshot.swift`)
        case lookSmartCleanIdle = "look-smart-clean-idle", lookSmartCleanWaiting = "look-smart-clean-waiting",
             lookSmartCleanFailed = "look-smart-clean-failed", lookSmartCleanScanning = "look-smart-clean-scanning",
             lookSmartCleanResults = "look-smart-clean-results", lookSmartCleanTicked1 = "look-smart-clean-ticked-1",
             lookSmartCleanTicked5 = "look-smart-clean-ticked-5", lookSmartCleanTicked7 = "look-smart-clean-ticked-7",
             lookSmartCleanEmpty = "look-smart-clean-empty", lookSmartCleanWorst = "look-smart-clean-worst",
             lookSmartCleanReview = "look-smart-clean-review", lookSmartCleanCleaning = "look-smart-clean-cleaning",
             lookSmartCleanDone = "look-smart-clean-done", lookSmartCleanDoneStopped = "look-smart-clean-done-stopped",
             lookSmartCleanDoneTrash = "look-smart-clean-done-trash", lookSmartCleanDoneSmall = "look-smart-clean-done-small",
             lookSmartCleanScanningWorst = "look-smart-clean-scanning-worst",
             lookSmartCleanResultsFinder = "look-smart-clean-results-finder", lookSmartCleanCleaningWorst = "look-smart-clean-cleaning-worst",
             lookSmartCleanDoneEmpty = "look-smart-clean-done-empty",
             lookSmartCleanDoneWorst = "look-smart-clean-done-worst", lookSmartCleanDoneFailed = "look-smart-clean-done-failed",
             lookSmartCleanReviewSmall = "look-smart-clean-review-small", lookSmartCleanReviewTrash = "look-smart-clean-review-trash",
             lookSmartCleanReviewKeep = "look-smart-clean-review-keep", lookSmartCleanResultsHeld = "look-smart-clean-results-held",
             lookSmartCleanResultsHeldSmall = "look-smart-clean-results-held-small",
             lookSmartCleanResultsHeldTool = "look-smart-clean-results-held-tool", lookSmartCleanResultsRefused = "look-smart-clean-results-refused",
             lookSmartCleanResultsHuge = "look-smart-clean-results-huge", lookSmartCleanSidebar = "look-smart-clean-sidebar",
             lookSmartCleanReviewTranscripts = "look-smart-clean-review-transcripts", lookSmartCleanReviewToolchains = "look-smart-clean-review-toolchains",
             lookSmartCleanReviewOutput = "look-smart-clean-review-output", lookSmartCleanReviewAI = "look-smart-clean-review-ai"
        // End of look v2 region smartClean
        // Smart Clean's board (AC3, `LookSmartCleanBoardSnapshot.swift`)
        case smartCleanBoardResults = "smart-clean-board-results", smartCleanBoardReview = "smart-clean-board-review",
             smartCleanBoardRunning = "smart-clean-board-running", smartCleanBoardDone = "smart-clean-board-done",
             smartCleanBoardWorst1024 = "smart-clean-board-worst-1024", smartCleanBoardLittle = "smart-clean-board-little",
             smartCleanBoardNone = "smart-clean-board-none", smartCleanBoardDetails = "smart-clean-board-details",
             smartCleanBoardConfirm = "smart-clean-board-confirm", smartCleanBoardConfirm1024 = "smart-clean-board-confirm-1024",
             smartCleanBoardNone1024 = "smart-clean-board-none-1024",
             smartCleanBoardWResults1024 = "smart-clean-board-w-results-1024", smartCleanBoardWResults1180 = "smart-clean-board-w-results-1180",
             smartCleanBoardWReview1024 = "smart-clean-board-w-review-1024", smartCleanBoardWReview1180 = "smart-clean-board-w-review-1180",
             smartCleanBoardWRunning1024 = "smart-clean-board-w-running-1024", smartCleanBoardWRunning1180 = "smart-clean-board-w-running-1180",
             smartCleanBoardWDone1024 = "smart-clean-board-w-done-1024", smartCleanBoardWDone1180 = "smart-clean-board-w-done-1180",
             smartCleanBoardWDoneDetails1024 = "smart-clean-board-w-done-details-1024", smartCleanBoardWDoneDetails1180 = "smart-clean-board-w-done-details-1180",
             smartCleanBoardWDetails1024 = "smart-clean-board-w-details-1024", smartCleanBoardWDetails1180 = "smart-clean-board-w-details-1180"
        // Smart Clean and Large Files on one folder (AC3, `FolderScopeSnapshot.swift`)
        case folderStorage = "folder-storage", folderStorageOutside = "folder-storage-outside", folderStorageOpaque = "folder-storage-opaque",
             folderStorageGuarded = "folder-storage-guarded",
             folderStorageWorst = "folder-storage-worst", folderSmartCleanScanning = "folder-smart-clean-scanning",
             folderSmartCleanResults = "folder-smart-clean-results", folderSmartCleanReview = "folder-smart-clean-review",
             folderSmartCleanConfirm = "folder-smart-clean-confirm", folderSmartCleanDone = "folder-smart-clean-done",
             folderSmartCleanDoneHome = "folder-smart-clean-done-home", folderSmartCleanEmpty = "folder-smart-clean-empty",
             folderSmartCleanResultsWorst = "folder-smart-clean-results-worst", folderSmartCleanDoneWorst = "folder-smart-clean-done-worst",
             folderLargeFiles = "folder-large-files", folderLargeFilesWorst = "folder-large-files-worst"
        // End of folder scope
        // Scan automatically card (`ScanAutomaticallySnapshot.swift`)
        case scanAutoWeekly = "scan-auto-card-weekly", scanAutoOff = "scan-auto-card-off", scanAutoMonthly = "scan-auto-card-monthly",
             scanAutoMissed = "scan-auto-card-missed", scanAutoPower = "scan-auto-card-power", scanAutoFailed = "scan-auto-card-failed",
             scanAutoRunning = "scan-auto-card-running", scanAutoNotificationsOff = "scan-auto-card-notifications-off",
             scanAutoDesktop = "scan-auto-card-desktop", scanAutoNarrow = "scan-auto-card-narrow"
        // Look v2 region overview (task 08): the page with nothing read, and on worst-case data, `LookOverviewSnapshot.swift`.
        case lookOverviewEmpty = "new-look-overview-empty", lookOverviewWorst = "new-look-overview-worst",
             lookOverviewPartial = "new-look-overview-partial"
        // End of look v2 region overview
        // Look v2 region storage (task 14): a folder with nothing counted, and worst-case data, `NewLookStorageSnapshot.swift`.
        case newLookStorageEmpty = "new-look-storage-empty", newLookStorageWorst = "new-look-storage-worst"
        // End of look v2 region storage
        // Why the disk is full: Storage Explorer's first level, `DiskBreakdownSnapshot.swift`.
        case storageDiskNever = "storage-disk-never", storageDiskMeasuring = "storage-disk-measuring", storageDisk = "storage-disk",
             storageDiskSystem = "storage-disk-system", storageDiskFailed = "storage-disk-failed", storageDiskWorst = "storage-disk-worst",
             storageDiskSaved = "storage-disk-saved"
        // Applications joins Storage: back from Applications with its row lit, and each
        // level below the breakdown, `DiskBreakdownSnapshot.swift`. `-min` renders the window at its least size.
        case storageDiskBack = "storage-disk-back", storageLevelApplications = "storage-level-applications", storageLevelGroup = "storage-level-group",
             storageLevelGap = "storage-level-gap", storageLevelFolder = "storage-level-folder"
        // Look v2 region settings (task 15): Settings with every pane listed, `PermissionSnapshot.swift`.
        case settingsPanes = "settings-panes", settingsGeneralApproval = "settings-general-approval"
        // End of look v2 region settings
        // Look v2 region large-files (task 10): Large Files' filters, group 5's panel, worst case and a
        // failed scan; the hub with no list over a folder's scan, under the floating notice and with a sentence at its worst
        // (task 02), `NewLookLargeFilesSnapshot.swift`.
        case newLookLargeFilesFiltered = "new-look-large-files-filtered", newLookLargeFilesFilterEmpty = "new-look-large-files-filter-empty",
             newLookLargeFilesSmall = "new-look-large-files-small", newLookLargeFilesElsewhere = "new-look-large-files-elsewhere",
             newLookLargeFilesWorst = "new-look-large-files-worst", newLookLargeFilesPanelNarrow = "new-look-large-files-panel-narrow", newLookLargeFilesFailed = "new-look-large-files-failed",
             newLookLargeFilesStopped = "new-look-large-files-stopped", newLookLargeFilesBusy = "new-look-large-files-busy",
             newLookLargeFilesNoneFolder = "new-look-large-files-none-folder", newLookLargeFilesNoneMoved = "new-look-large-files-none-moved",
             newLookLargeFilesIdleStale = "new-look-large-files-idle-stale",
             newLookLargeFilesMoving = "new-look-large-files-moving", newLookLargeFilesMoveStopped = "new-look-large-files-move-stopped",
             newLookLargeFilesUnreadableWorst = "new-look-large-files-unreadable-worst", newLookLargeFilesFailedWorst = "new-look-large-files-failed-worst"
        // End of look v2 region large-files
        // Look v2 region browsers (task 08): the Browsers page in every mock state, `LookBrowsersSnapshot.swift`.
        case browsersReady = "browsers-ready", browsersScanning = "browsers-scanning", browsersRunning = "browsers-running",
             browsersPerm = "browsers-perm", browsersCleaned = "browsers-cleaned", browsersEmpty = "browsers-empty",
             browsersWorst = "browsers-worst", browsersIdle = "browsers-idle"
        // Scan-prep heroes: the page's states with no list, as its hub. The first scan
        // under way, no browsers found, a failed scan and its longest message, and before a scan with eight, one and no browsers on
        // the ring.
        case browsersFirstScan = "browsers-first-scan", browsersFirstScanEight = "browsers-first-scan-eight", browsersNone = "browsers-none",
             browsersFailed = "browsers-failed", browsersFailedWorst = "browsers-failed-worst", browsersIdleEight = "browsers-idle-eight",
             browsersIdleOne = "browsers-idle-one", browsersIdleZero = "browsers-idle-zero"
        // Large Files scanning one folder with a long name: `In <folder>` under Stop gives way in the middle.
        case newLookLargeFilesScanningFolder = "new-look-large-files-scanning-folder"
        // End of scan-prep heroes
        // Task 09: the Open tabs card and the head's memory and CPU.
        case browsersTabs = "browsers-tabs", browsersTabsAsk = "browsers-tabs-ask", browsersTabsDenied = "browsers-tabs-denied",
             browsersTabsFirefox = "browsers-tabs-firefox", browsersTabsTimeout = "browsers-tabs-timeout", browsersTabsWorst = "browsers-tabs-worst"
        // End of look v2 region browsers
        // Missing-permission warnings (AC1 to AC7), `PermissionWarningsSnapshot.swift`.
        case permissionWarningsSmart = "permission-warnings-smart", permissionWarningsSmartSix = "permission-warnings-smart-six",
             permissionWarningsSmartUnverified = "permission-warnings-smart-unverified", permissionWarningsSmartObserved = "permission-warnings-smart-observed",
             permissionWarningsLarge = "permission-warnings-large", permissionWarningsLargeLong = "permission-warnings-large-folder",
             permissionWarningsStorage = "permission-warnings-storage", permissionWarningsStorageFull = "permission-warnings-storage-full",
             permissionWarningsTrash = "permission-warnings-trash", permissionWarningsTrashRefused = "permission-warnings-trash-refused",
             permissionWarningsWelcome = "permission-warnings-welcome", permissionWarningsFirstSmart = "permission-warnings-first-smart",
             permissionWarningsFirstLarge = "permission-warnings-first-large", permissionWarningsFirstStorage = "permission-warnings-first-storage"
    }

    /// Fixture scenes read and write the delete mode here, never in the app's own defaults; emptied for every scene.
    /// One suite per process: the native checks render scenes side by side, and one must not empty another's.
    static let cleanDefaultsSuite = "tinysift-snapshot-clean-\(ProcessInfo.processInfo.processIdentifier)"
    @MainActor static let cleanDefaults = UserDefaults(suiteName: cleanDefaultsSuite)!

    /// "ram-app-min-long" is the `ram-app` scene at the minimum window size, sampled for over a minute.
    /// A `-light` suffix renders in the light appearance; the default is dark. A `-glass` suffix renders the surfaces in Liquid
    /// Glass (`lookMaterial`). Offscreen there is nothing to sample, so each glass draws its tint flat (`drawsSystemGlass`): the render
    /// shows shapes, selection tints and the absent edges, never the glass itself, which only the real window shows.
    /// A `-1024` suffix draws the scene with the window at its 1024 × 640 minimum (`snapshotWindow`), unless the scene is itself named `…-1024`.
    static func parseScene(_ name: String)
        -> (scene: SnapshotScene, minimum: Bool, long: Bool, light: Bool, glass: Bool, narrow: Bool)? {
        var rest = name, minimum = false, long = false, light = false, glass = false, narrow = false
        for _ in 0..<5 {
            if rest.hasSuffix("-1024"), SnapshotScene(rawValue: rest) == nil { narrow = true; rest.removeLast(5) }
            else if rest.hasSuffix("-long") { long = true; rest.removeLast(5) }
            else if rest.hasSuffix("-min") { minimum = true; rest.removeLast(4) }
            else if rest.hasSuffix("-light") { light = true; rest.removeLast(6) }
            else if rest.hasSuffix("-glass") { glass = true; rest.removeLast(6) }
        }
        return SnapshotScene(rawValue: rest).map { ($0, minimum, long, light, glass, narrow) }
    }

    /// Set once per `--snapshot` run by `runSnapshot` and `snapshot(to:)`; `render` applies them to the offscreen window.
    @MainActor static var snapshotAppearance = NSAppearance.Name.darkAqua
    @MainActor private(set) static var snapshotMaterial = LookMaterial.solid

    /// Resource scenes take real samples about 2 s apart through `AppState`; `long` runs past the 60 s the Change column needs.
    private static let resourceScreens: [SnapshotScene: AppState.Screen] = [
        .overview: .overview, .overviewNoDisk: .overview, .app: .overview, .member: .overview, .minimum: .overview,
        .cpu: .cpu, .cpuApp: .cpu, .ram: .memory, .ramApp: .memory,
        .appActions: .overview, .processActions: .overview,
        .windowAgents: .agents, .windowCPU: .cpu, .windowRAM: .memory, .windowBattery: .battery, .windowOverview: .overview, .windowNetwork: .network]

    /// Harness only: `TINY_SNAPSHOT_SAMPLES=160` takes that many real 2 s samples (about 5.5 minutes) before rendering,
    /// instead of 4 (10 s) or, with `-long`, 32. The history is whatever the sampler recorded; nothing is injected.
    private static var sampleCountOverride: Int? {
        ProcessInfo.processInfo.environment["TINY_SNAPSHOT_SAMPLES"].flatMap(Int.init).map { max(0, $0) }
    }

    @MainActor static func snapshot(to url: URL, scene: SnapshotScene, minimum: Bool = false, long: Bool = false, light: Bool = false) async throws {
        // `Main.startAsAgentApp` ran before AppKit started, so this process was born without a Dock tile. One born a Dock app
        // would add and drop a tile per scene; the render fails rather than let that back in unnoticed.
        if ProcessInfo.processInfo.environment["TINY_SNAPSHOT_INTERACTIVE"] != "1", NSApplication.shared.activationPolicy() == .regular {
            throw NSError(domain: "Tiny", code: 1, userInfo: [NSLocalizedDescriptionKey:
                "A scene render started as a Dock app; Main.startAsAgentApp no longer takes effect."])
        }
        NSApplication.shared.setActivationPolicy(.prohibited)
        snapshotAppearance = light ? .aqua : .darkAqua
        let markers = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-snapshot-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: markers) }
        cleanDefaults.removePersistentDomain(forName: cleanDefaultsSuite)
        defer { cleanDefaults.removePersistentDomain(forName: cleanDefaultsSuite) }
        if scene == .welcome {
            try await renderWelcome(to: url)
            return
        }
        if try await renderLookV2Scene(scene, markers: markers, to: url) { return }
        if statsBlockScenes.contains(scene) {
            try await renderStatsBlocks(scene, to: url)
            return
        }
        if statsPagesScenes.contains(scene) {
            try await renderStatsPages(scene, to: url)
            return
        }
        if searchScenes.contains(scene) {
            try await renderSearch(scene, to: url)
            return
        }
        if processDetailClustersScenes.contains(scene) {
            try await renderProcessDetailClusters(scene, to: url)
            return
        }
        if agentsBoardScenes.contains(scene) {
            try await renderAgentsBoard(scene, to: url)
            return
        }
        if menuBarPopoverScenes.contains(scene) {
            try await renderMenuBarPopover(scene, to: url)
            return
        }
        if popoverPageScenes.contains(scene) {
            try await renderPopoverPage(scene, to: url)
            return
        }
        if menuBarItemScenes.contains(scene) {
            try await renderMenuBarItem(scene, to: url)
            return
        }
        if popoverFrameScenes.contains(scene) {
            try await renderPopoverFrame(scene, to: url)
            return
        }
        if popoverActScenes.contains(scene) {
            try await renderPopoverAct(scene, to: url)
            return
        }
        if popoverSearchScenes.contains(scene) {
            try await renderPopoverSearch(scene, to: url)
            return
        }
        if resourceScenes.contains(scene) {
            try await renderResource(scene, to: url)
            return
        }
        if newLookScenes.contains(scene) {
            try await renderNewLook(scene, to: url)
            return
        }
        if newLookPageScenes.contains(scene) {
            try await renderNewLookPage(scene, to: url)
            return
        }
        if appsTableScenes.contains(scene) {
            try await renderAppsTable(scene, long: long, markers: markers, to: url)
            return
        }
        if newLookAppsScenes.contains(scene) {
            try await renderNewLookApps(scene, markers: markers, to: url)
            return
        }
        if smartCleanRefreshScenes.contains(scene) {
            try await renderSmartCleanRefresh(scene, markers: markers, to: url)
            return
        }
        if batteryScenes.contains(scene) {
            try await renderBattery(scene, to: url)
            return
        }
        if agentsScreenScenes.contains(scene) {
            try await renderAgentsScreen(scene, to: url)
            return
        }
        if cleanNavigationScenes.contains(scene) {
            try await renderCleanNavigation(scene, minimum: minimum, markers: markers, to: url)
            return
        }
        if let run = CleanRunScene(rawValue: scene.rawValue) {
            try await renderCleanRun(run, minimum: minimum, markers: markers, to: url)
            return
        }
        if let roundButton = CleanRoundButtonScene(rawValue: scene.rawValue) {
            try await renderCleanRoundButton(roundButton, to: url)
            return
        }
        if scene == .windowStatusSidebar {
            try await renderStatusSidebar(minimum: minimum, markers: markers, to: url)
            return
        }
        if let window = [SnapshotScene.windowSmartCleanIdle: SmartCleanScene.idle, .windowSmartCleanResults: .results,
                         .windowSmartCleanMine: .mine, .windowSmartCleanBusy: .busy][scene] {
            try await renderSmartCleanWindow(window, minimum: minimum, markers: markers, to: url)
            return
        }
        if let panes = CleanReviewPanesScene(rawValue: scene.rawValue) {
            try await renderCleanReviewPanes(panes, minimum: minimum, markers: markers, to: url)
            return
        }
        if cleanRowScenes.contains(scene) {
            try await renderCleanRows(scene, minimum: minimum, to: url)
            return
        }
        if cleanCardLiveScenes.contains(scene) {
            try await renderCleanCardsLive(scene, minimum: minimum, markers: markers, to: url)
            return
        }
        if scene == .cleanSettings {
            try await renderCleanSettings(markers: markers, to: url)
            return
        }
        if scene == .notice { try InFlightMarker(directory: markers).begin(UUID(), summary: "Force Quit “sleep” (PID 4242)") }
        if scene == .sidebarDrag {
            try await renderSidebarDrag(markers: markers, to: url)
            return
        }
        if landingScenes.contains(scene) {
            try await renderLanding(scene, markers: markers, to: url)
            return
        }
        if refreshScenes.contains(scene) {
            try await renderRefresh(scene, markers: markers, to: url)
            return
        }
        if appQuitControlScenes.contains(scene) {
            try await renderAppQuitControl(markers: markers, to: url)
            return
        }
        if permissionScenes.contains(scene) {
            try await renderPermissions(scene, markers: markers, to: url)
            return
        }
        if settingsScenes.contains(scene) {
            try await renderSettings(scene, minimum: minimum, long: long, markers: markers, to: url)
            return
        }
        if fixtureReviewScenes.contains(scene) {
            try await renderFixtureReview(scene, minimum: minimum, markers: markers, to: url)
            return
        }
        if diskBreakdownScenes.contains(scene) {
            try await renderDiskBreakdown(scene, minimum: minimum, markers: markers, to: url)
            return
        }
        if newLookStorageScenes.contains(scene) {
            try await renderNewLookStorage(scene, markers: markers, to: url)
            return
        }
        if newLookLargeFilesScenes.contains(scene) {
            try await renderNewLookLargeFiles(scene, markers: markers, to: url)
            return
        }
        if uninstallScenes.contains(scene) {
            try await renderApps(scene, minimum: minimum, markers: markers, to: url)
            return
        }
        if caskScenes.contains(scene) {
            try await renderCask(scene, minimum: minimum, to: url)
            return
        }
        if scene == .dialog {
            try await renderDialogs(markers: markers, to: url)
            return
        }
        if scene == .report {
            try await render(CleanReportView(report: sampleReport(), frees: true, names: CleanCopy.runtimeNames(DisplayCleanEngine.matrixCategories()),
                                             adminItems: ["sim-dyld"], trashRows: ["trash-row"],
                                             scanAgain: {}).padding(26).background(Backdrop()).environment(\.reviewHome, ReviewFixture.home),
                             size: NSSize(width: 1188, height: 1180), to: url)
            print("Rendered a sample report with every outcome to \(url.path)")
            return
        }
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/bin/sleep")
        child.arguments = ["60"]
        try child.run()
        defer { if child.isRunning { child.terminate(); child.waitUntilExit() } }
        // `overview-no-disk` reads no capacity, to show the unavailable tile; every other scene reads the real one.
        let now = Date()
        let state = AppState(storageEngine: scene == .overviewNoDisk ? DisplayStorageEngine(capacity: nil) : nil, markerDirectory: markers,
                             cleanDefaults: cleanDefaults, now: { now })
        state.requestRefresh()
        await state.waitForRefresh()
        guard state.listError == nil, !state.processes.isEmpty else {
            throw NSError(domain: "Tiny", code: 4, userInfo: [NSLocalizedDescriptionKey: state.listError ?? "No process data"])
        }
        if scene == .smartCleanLive || scene == .review {
            try await renderLiveClean(state, scene: scene, to: url)
            return
        }
        let ownPID = UInt32(ProcessInfo.processInfo.processIdentifier)
        // The switch's slots, in the real window on this Mac's readings: what a development build opens.
        if [.windowAgents, .windowCPU, .windowRAM, .windowBattery, .windowOverview, .windowNetwork].contains(scene) {
            state.readsAgents = true
            // The new look's day file is the app's own: a scene never writes it.
            let recorder = MachineRecorder(engine: Engine(), dayStore: nil)
            await recorder.sampleOnce()
            state.machine = recorder
        }
        // A scene runs no timer, and Overview's limit tiles are the point of this one.
        if scene == .windowOverview { await state.refreshLimits() }
        if let width = ProcessInfo.processInfo.environment["TINY_SNAPSHOT_SIDEBAR_WIDTH"].flatMap(Double.init) {
            state.sidebarWidth = AppState.clampSidebar(width)
        }
        let screen = resourceScreens[scene]
        if let screen { state.screen = screen }
        if screen != nil {
            for _ in 0..<(sampleCountOverride ?? (long ? 32 : 4)) {
                try await Task.sleep(for: .seconds(2))
                state.requestRefresh()
                await state.waitForRefresh()
            }
        }
        // Select after sampling so "first app" follows the screen's real ordering. `member` and `minimum` also open
        // the busiest member's detail inside the panel.
        if [.app, .member, .minimum, .cpuApp, .ramApp, .appActions].contains(scene), let app = state.visibleGroups.first(where: { group in
            group.isApplication && !group.members.contains { $0.pid == ownPID }
        }) {
            if scene == .appActions { state.selectGroup(app.id) }
            else { state.inspectGroup(app.id) }
            if scene == .member || scene == .minimum, let first = app.members(sortedBy: state.effectiveSort).first {
                state.select(first.identity)
                await state.waitForRefresh()
            }
        } else if scene == .processActions {
            state.listTab = .background
            if let group = state.visibleGroups.first { state.selectGroup(group.id) }
        } else if screen == nil, let owned = state.processes.first(where: { $0.pid == UInt32(child.processIdentifier) }) {
            state.select(owned.identity)
            await state.waitForRefresh()
        }
        state.requestRefresh()
        await state.waitForRefresh()
        await state.storage.refreshCapacity().value
        let size = scene == .minimum || minimum ? NSSize(width: ProcessesView.minimumWidth, height: ProcessesView.minimumHeight) :
            NSSize(width: ProcessesView.defaultWidth, height: ProcessesView.defaultHeight)
        try await render(ProcessesView(state: state, startsPolling: false), size: size, to: url)
        let span = state.history.cpu.span.map { String(format: "%.0f s", $0) } ?? "no"
        print("Rendered \(state.processes.count) live processes (\(span) of history) to \(url.path)")
    }

    /// Real, read-only discovery of this Mac. `smart-clean-live` draws Smart Clean's page over the scan Smart Clean runs (every category
    /// of the three card screens, by ID), as the window shows it; its ticks live in this run's defaults suite and nothing moves. The review
    /// scene also asks Rust for a real preview.
    @MainActor private static func renderLiveClean(_ state: AppState, scene: SnapshotScene, to url: URL) async throws {
        if scene == .smartCleanLive {
            state.screen = .smartClean
            await state.clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        } else {
            await state.clean.scan()?.value
        }
        guard state.clean.phase == .ready else {
            throw NSError(domain: "Tiny", code: 10, userInfo: [NSLocalizedDescriptionKey: state.clean.error?.message ?? "Scan failed"])
        }
        guard scene == .review else {
            try await render(ProcessesView(state: state, startsPolling: false),
                             size: NSSize(width: ProcessesView.defaultWidth, height: ProcessesView.defaultHeight), to: url)
            print("Rendered Smart Clean over a real scan of \(state.clean.categories.count) categories to \(url.path)")
            return
        }
        // Stage, never run: tick a safe folder that holds a review item, if real data has one,
        // so the sheet shows Rust's PC-C3 exclusion next to "moves with" rows, plus the first
        // item of each movable category so its evidence shows.
        let selectable = state.clean.categories.filter(CleanState.isSelectable)
        let all = selectable.flatMap(\.candidates)
        if let carrier = all.first(where: { item in
            item.risk == .safe && all.contains { $0.risk != .safe && $0.id != item.id && CleanState.contains(item.path, $0.path) }
        }) {
            state.clean.toggle(candidate: carrier.id)
        }
        for first in selectable.compactMap(\.candidates.first) where !state.clean.selection.contains(first.id) {
            state.clean.toggle(candidate: first.id)
        }
        await state.clean.requestPreview()?.value
        try await render(CleanReviewSheet(clean: state.clean, actions: state.actions).background(Theme.tile),
                         size: NSSize(width: CleanReviewSheet.defaultSize.width, height: CleanReviewSheet.defaultSize.height), to: url)
        print("Rendered a preview of \(state.clean.preview?.items.count ?? 0) items to \(url.path)")
    }

    /// Every confirmation `ConfirmDialog` shows, side by side on the scrim (a child panel cannot be captured offscreen).
    /// Clean's copy comes from a fixture preview; nothing is scanned, quit or moved.
    @MainActor private static func renderDialogs(markers: URL, to url: URL) async throws {
        let actions = ActionState(terminate: { _, _ in .alreadyExited }, quitApp: { _ in .alreadyExited },
                                  marker: InFlightMarker(directory: markers))
        let clean = CleanState(engine: DisplayCleanEngine(protection: .rules(ReviewFixture.rules())), actions: actions, defaults: cleanDefaults)
        await ReviewFixture.prepare(clean, selecting: ReviewFixture.routes)
        await clean.requestPreview()?.value
        // The hero's Clean on the default selection: everything ticked comes back, so the copy says so.
        let hero = CleanState(engine: DisplayCleanEngine(protection: .rules(ReviewFixture.rules())), actions: actions, defaults: cleanDefaults)
        await hero.scan()?.value
        await hero.requestPreview()?.value
        let node = FfiProcessInfo(pid: 48_213, name: "node", user: NSUserName(), isCurrentUser: true, parentPid: nil, startTime: 1,
                                  cpuPercent: 1, cpuMeasured: true, memoryBytes: 200_000_000, executablePath: "/usr/local/bin/node", refusal: nil)
        let copies = [hero.requestMove(), clean.requestMove(), ActionCopy.request(node, kind: .graceful).copy, ActionCopy.request(node, kind: .force).copy,
                      UninstallCopy.confirmation(app: "Slack", names: ["Slack", "Slack data", "Slack caches"], bytes: 412_000_000, dataCount: 1),
                      SupportNavigation.failureCopy(SupportNavigation.userGuide)].compactMap { $0 }
        try await render(ZStack {
            Backdrop()
            Theme.scrim
            HStack(alignment: .top, spacing: Theme.Space.s6) {
                ForEach(copies.indices, id: \.self) { ConfirmDialogCard(copy: copies[$0], respond: { _ in }) }
            }
        }, size: NSSize(width: CGFloat(copies.count) * (ConfirmDialogCard.width + Theme.Space.s6) + Theme.Space.s6, height: 420), to: url)
        print("Rendered \(copies.count) confirmation dialogs to \(url.path)")
    }

    @MainActor static func render(_ view: some View, size: NSSize, to url: URL) async throws {
        let interactive = ProcessInfo.processInfo.environment["TINY_SNAPSHOT_INTERACTIVE"] == "1"
        // Dev-only render override, for the actual viewport sizes used by the narrow-window checks.
        let parts = ProcessInfo.processInfo.environment["TINY_SNAPSHOT_SIZE"]?.split(separator: "x").compactMap { Double($0) }
        let size = if let parts, parts.count == 2, parts.allSatisfy({ $0.isFinite && (320...3000).contains($0) }) {
            NSSize(width: parts[0], height: parts[1])
        } else { size }
        let host = NSHostingView(rootView: view.frame(width: interactive ? nil : size.width, height: interactive ? nil : size.height)
            .environment(\.windowCompact, size.width < WindowLayout.compactWidth).environment(\.playsEntryMotion, false)
            .environment(\.lookMaterial, snapshotMaterial).environment(\.drawsSystemGlass, false))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                              styleMask: interactive ? [.titled, .closable, .resizable] : [.borderless],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.appearance = NSAppearance(named: snapshotAppearance)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .seconds(1))
        try withExtendedLifetime(window) {
            host.layoutSubtreeIfNeeded()
            if ProcessInfo.processInfo.environment["TINY_SNAPSHOT_SCROLL"] == "bottom" {
                var pending: [NSView] = [host]
                while let view = pending.popLast() {
                    if let scroll = view as? NSScrollView, let document = scroll.documentView,
                       document.bounds.height > scroll.contentSize.height {
                        let y = document.isFlipped ? document.bounds.maxY - scroll.contentSize.height : document.bounds.minY
                        scroll.contentView.scroll(to: NSPoint(x: scroll.contentView.bounds.minX, y: y))
                        scroll.reflectScrolledClipView(scroll.contentView)
                    }
                    pending += view.subviews
                }
                host.layoutSubtreeIfNeeded()
            }
            reportHorizontalOverflow(in: host)
            guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { throw CocoaError(.fileWriteUnknown) }
            host.cacheDisplay(in: host.bounds, to: bitmap)
            guard let png = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
            try png.write(to: url, options: .atomic)
        }
        if interactive { showInteractiveSnapshot(window) }
    }

    /// A visible fixture window for native interaction checks. Its caller selects the fixture and its engines.
    @MainActor private static func showInteractiveSnapshot(_ window: NSWindow) {
        let delegate = SnapshotWindowDelegate()
        window.delegate = delegate
        window.title = "TinySift — fixture"
        window.center()
        NSApplication.shared.setActivationPolicy(.regular)
        window.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)
        withExtendedLifetime(delegate) { NSApplication.shared.run() }
    }

    /// CR8: a list wider than its view would grow a horizontal scroller, so say so while rendering.
    @MainActor private static func reportHorizontalOverflow(in root: NSView) {
        var scrollers: [NSScrollView] = [], pending = [root]
        while let view = pending.popLast() {
            if let scroll = view as? NSScrollView { scrollers.append(scroll) }
            pending += view.subviews
        }
        let wide = scrollers.filter { ($0.documentView?.frame.width ?? 0) > $0.contentSize.width + 1 }
        for scroll in wide {
            print("Horizontal overflow: content \(Int(scroll.documentView?.frame.width ?? 0)) pt in \(Int(scroll.contentSize.width)) pt")
        }
        print("Scroll views: \(scrollers.count), with horizontal overflow: \(wide.count)")
    }

    /// Display-only data covering every outcome of the fixture's selection; no cleanup call produces it. Causes and measured bytes are
    /// filled as core fills them: a partly removed project, a venv without Full Disk Access, a changed cache, an app in use.
    static func sampleReport() -> FfiRemovalReport {
        let home = ReviewFixture.home
        let rows: [(String, String, String, UInt64, FfiRemovalOutcome)] = [
            ("rust-a", "rust-targets", "\(home)/Developer/old-parser/target", 2_100_000_000, .deleted),
            ("sim-dyld", "system-simulator-caches", "/Library/Developer/CoreSimulator/Caches/dyld", 13_670_000_000, .deleted),
            ("uv-cache", "uv", "\(home)/.cache/uv", 1_095_000_000, .pruned(bytesFreed: 640_000_000)),
            ("runtime-ios", "simulator-runtimes", "<simulator-runtime:6C1E0E43-0C11-4E86-9F43-2B8A3C1A9D21>", 8_420_000_000, .removalRequested),
            ("trash-row", "trash", "\(home)/.Trash", 15_950_000_000, .trashEmptied),
            ("node-a", "node-modules", "\(home)/Developer/landing-v1/node_modules", 880_000_000,
             .failed(reason: .deleteFailed, detail: "Resource busy (os error 16)", sourceStillPresent: true)),
            ("dl-installer", "downloads-old", "\(home)/Downloads/Xcode_26.xip", 3_200_000_000, .movedToTrash),
            ("dl-invoice", "downloads-old", "\(home)/Downloads/invoice-march.pdf", 480_000, .movedToTrash),
            ("dl-recovery", "downloads-old", "\(home)/Downloads/recovery-codes.txt", 4_096, .movedToTrash),
            ("dl-env", "downloads-old", "\(home)/Downloads/env.txt", 1_024, .movedToTrash),
            ("diagnostic", "user-logs", "\(home)/Library/Logs/DiagnosticReports", 40_000_000, .movedToTrash),
            ("cache-code", "user-caches", "\(home)/Library/Caches/com.microsoft.VSCode", 310_000_000, .skipped(reason: .changed, detail: nil)),
            ("jetbrains", "user-logs", "\(home)/Library/Logs/JetBrains", 120_000_000, .skipped(reason: .appRunning, detail: "IntelliJ IDEA")),
            ("venv-a", "python-venvs", "\(home)/Developer/ml-notes/.venv", 1_400_000_000,
             .failed(reason: .deleteFailed, detail: "Operation not permitted (os error 1)", sourceStillPresent: true)),
            ("cache-old", "user-caches", "\(home)/Library/Caches/com.example.OldTool", 54_000_000, .notAttempted)]
        let measured: [String: (freed: UInt64, left: UInt64, cause: FfiFailureCause?, extent: FfiRemovalExtent)] = [
            "rust-a": (2_100_000_000, 0, nil, .removed), "sim-dyld": (13_670_000_000, 0, nil, .removed), "uv-cache": (640_000_000, 0, nil, .removed),
            "trash-row": (15_950_000_000, 0, nil, .removed), "node-a": (300_000_000, 580_000_000, .inUse, .partlyRemoved),
            "venv-a": (0, 1_400_000_000, .noPermission, .notRemoved), "cache-code": (0, 0, .changedSinceScan, .notRemoved),
            "jetbrains": (0, 0, .inUse, .notRemoved), "runtime-ios": (0, 0, nil, .requested)]
        let results = rows.map { row in
            let fact = measured[row.0]
            return FfiRemovalResult(candidateId: row.0, categoryId: row.1, path: row.2, sizeBytes: row.3, outcome: row.4,
                                    extent: fact?.extent ?? (row.4 == .movedToTrash ? .movedToTrash : .notRemoved), bytesFreed: fact?.freed ?? 0,
                                    bytesLeft: fact?.left ?? 0, cause: fact?.cause)
        }
        return FfiRemovalReport(results: results, bytesSelected: results.reduce(0) { $0 + $1.sizeBytes },
                                bytesFreed: 2_100_000_000 + 13_670_000_000 + 640_000_000 + 15_950_000_000 + 300_000_000, bytesFreedIsUpperBound: true,
                                bytesMovedToTrash: 3_240_485_120, deletedCount: 4, movedCount: 5, failedCount: 2, skippedCount: 2,
                                notAttemptedCount: 1, stopped: nil, bytesRequested: 8_420_000_000, authenticationCancelled: false,
                                partlyRemovedCount: 1, bytesLeft: 1_980_000_000)
    }

    /// A run that met a booted simulator (the root shell saw `launchd_sim`) and a Trash Finder could not empty, so the
    /// moves after it were skipped; the build output and the prune went through.
    static func busyReport() -> FfiRemovalReport {
        let home = ReviewFixture.home
        let busy = FfiRemovalOutcome.skipped(reason: .appRunning, detail: "launchd_sim")
        let notEmptied = FfiRemovalOutcome.skipped(reason: .safetyCheckUnavailable,
                                                   detail: "the Trash was not emptied cleanly, so nothing is moved into it")
        let rows: [(String, String, String, UInt64, FfiRemovalOutcome)] = [
            ("sim-dyld", "system-simulator-caches", "/Library/Developer/CoreSimulator/Caches/dyld", 13_670_000_000, busy),
            ("rust-a", "rust-targets", "\(home)/Developer/old-parser/target", 2_100_000_000, .deleted),
            ("uv-cache", "uv", "\(home)/.cache/uv", 1_095_000_000, .pruned(bytesFreed: 640_000_000)),
            ("trash-row", "trash", "\(home)/.Trash", 15_950_000_000,
             .failed(reason: .trashFailed, detail: "Finder got an error: AppleEvent timed out. (-1712)", sourceStillPresent: true)),
            ("dl-installer", "downloads-old", "\(home)/Downloads/Xcode_26.xip", 3_200_000_000, notEmptied),
            ("diagnostic", "user-logs", "\(home)/Library/Logs/DiagnosticReports", 40_000_000, notEmptied)]
        let results = rows.map { FfiRemovalResult(candidateId: $0.0, categoryId: $0.1, path: $0.2, sizeBytes: $0.3, outcome: $0.4) }
        return FfiRemovalReport(results: results, bytesSelected: results.reduce(0) { $0 + $1.sizeBytes },
                                bytesFreed: 2_100_000_000 + 640_000_000, bytesFreedIsUpperBound: true, bytesMovedToTrash: 0,
                                deletedCount: 2, movedCount: 0, failedCount: 1, skippedCount: 3, notAttemptedCount: 0, stopped: nil,
                                bytesRequested: 0, authenticationCancelled: false)
    }

    /// Settings… › Clean, with the switch as the fixture defaults hold it (off).
    @MainActor private static func renderCleanSettings(markers: URL, to url: URL) async throws {
        try await renderSettings(.settingsClean, minimum: false, long: false, markers: markers, to: url)
    }
}

extension Main {
    /// `--snapshot /absolute/path.png [scene]`; false when the arguments ask for something else.
    @MainActor static func runSnapshot(_ arguments: [String]) async throws -> Bool {
        guard (3...4).contains(arguments.count) && arguments[1] == "--snapshot" else { return false }
        guard arguments[2].hasPrefix("/"), arguments[2].hasSuffix(".png"),
              let parsed = parseScene(arguments.count == 4 ? arguments[3] : "member") else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        if ProcessInfo.processInfo.environment["TINY_SNAPSHOT_INTERACTIVE"] == "1" {
            let fixtures: Set<SnapshotScene> = [.agentsSessions, .apps, .overviewWarning]
            guard fixtures.contains(parsed.scene) else { throw CocoaError(.featureUnsupported) }
        }
        snapshotMaterial = parsed.glass && LookMaterial.systemHasGlass ? .glass : .solid
        snapshotAtMinimum = parsed.narrow
        // Smart Clean's board draws only in its own scenes; every other scene keeps today's list.
        SmartCleanBoardSwitch.isOn = parsed.scene.rawValue.hasPrefix("smart-clean-board")
        try await snapshot(to: URL(fileURLWithPath: arguments[2]), scene: parsed.scene,
                           minimum: parsed.minimum, long: parsed.long, light: parsed.light)
        return true
    }

    static var snapshotUsage: String {
        " | --snapshot /absolute/path.png [\(SnapshotScene.allCases.map(\.rawValue).joined(separator: "|"))][-min][-long][-light][-glass][-1024] [-AppleLocale en_US]"
    }
}
@MainActor private final class SnapshotWindowDelegate: NSObject, NSWindowDelegate {
    func windowWillClose(_ notification: Notification) { NSApplication.shared.stop(nil) }
}
#else
// A distribution build renders no scenes: `--snapshot` would run a real scan and write its paths to any file.
extension Main {
    @MainActor static func runSnapshot(_ arguments: [String]) async throws -> Bool { false }
    static let snapshotUsage = ""
}
#endif

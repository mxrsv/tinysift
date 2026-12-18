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
    enum SnapshotScene: String, CaseIterable {
        // Overview
        case notice = "overview-notice-live", overviewNoDisk = "overview-no-disk-live", landingOverview = "overview-landing",
             overviewHealthy = "overview-healthy", overviewStale = "overview-stale", overviewUnavailable = "overview-unavailable",
             overviewIncomplete = "overview-incomplete", overviewPaused = "overview-paused", overviewWarning = "overview-warning",
             overviewCritical = "overview-critical", sidebarDrag = "sidebar-drag", windowOverview = "overview-live",
             newLookOverview = "overview", newLookOverviewHot = "overview-hot", newLookOverviewReal = "overview-busy",
             windowStatusSidebar = "overview-sidebar-busy", welcome, lookOverviewEmpty = "overview-empty",
             lookOverviewWorst = "overview-worst", lookOverviewPartial = "overview-partial",
             overviewDashboard = "overview-dashboard", overviewDashboardNever = "overview-dashboard-never",
             overviewDashboardScanning = "overview-dashboard-scanning", overviewDashboardWorst = "overview-dashboard-worst",
             overviewDashboardOneColumn = "overview-dashboard-one-column", overviewDashboardBare = "overview-dashboard-bare",
             overviewDashboardLastScan = "overview-dashboard-last-scan",
             overviewDashboardRelaunch = "overview-dashboard-relaunch"
        // CPU
        case cpuFixture = "cpu-landing", windowCPU = "cpu-live", newLookCPU = "cpu", newLookCPUReal = "cpu-busy",
             lookRegionCPUEmpty = "cpu-empty", lookRegionCPUHot = "cpu-hot", lookRegionCPUWorst = "cpu-worst",
             lookRegionCPUError = "cpu-error", lookRegionCPUPartial = "cpu-partial", lookProcessCPUFilter = "cpu-filter",
             lookProcessCPUNoMatch = "cpu-no-match", lookProcessCPUCrowded = "cpu-crowded"
        // Memory
        case ramFixture = "memory-landing", windowRAM = "memory-live", newLookMemory = "memory", newLookMemoryReal = "memory-busy",
             lookRegionMemoryEmpty = "memory-empty", lookRegionMemoryHot = "memory-hot", lookRegionMemoryWorst = "memory-worst",
             lookRegionMemoryError = "memory-error", lookRegionMemoryPartial = "memory-partial", lookProcessMemoryFilter = "memory-filter",
             lookProcessMemoryNoMatch = "memory-no-match", lookProcessMemoryCrowded = "memory-crowded"
        // Agents
        case windowAgents = "agents-live", agentsBoardDefault = "agents", agentsBoardOne = "agents-one", agentsBoardCalm = "agents-calm",
             agentsBoardPanelRepo = "agents-panel-repo", agentsBoardNone = "agents-none",
             agentsBoardLimitsOff = "agents-limits-off", agentsBoardWaiting = "agents-waiting", agentsBoardToolsOff = "agents-tools-off",
             agentWorktrees = "agents-worktrees", agentWorktreesMeasuring = "agents-worktrees-measuring",
             agentWorktreesNone = "agents-worktrees-none", agentWorktreesNoGit = "agents-worktrees-no-git",
             agentWorktreesConfirm = "agents-worktrees-confirm", agentWorktreesMoving = "agents-worktrees-moving",
             agentWorktreesPartial = "agents-worktrees-partial", agentsBoardWorst = "agents-worst", agentsBoardPartial = "agents-partial",
             agentsBoardEnded = "agents-ended-toast", agentWorktreesFailed = "agents-worktrees-failed",
             agentsBoardCollapsed = "agents-collapsed", agentsBoardNoLimits = "agents-no-limits"
        // Storage and its Applications
        case newLookStorage = "storage", newLookStorageIdle = "storage-idle", newLookStorageScanning = "storage-scanning",
             newLookStorageOpening = "storage-opening", newLookStorageCancelled = "storage-cancelled",
             newLookStorageFailed = "storage-failed", newLookStorageUnavailable = "storage-unavailable",
             newLookStoragePartial = "storage-partial", newLookStorageOther = "storage-other", newLookStorageFile = "storage-file",
             newLookStorageFull = "storage-full", apps = "storage-apps-uninstall", appsReview = "storage-apps-uninstall-review",
             appsReviewRunning = "storage-apps-uninstall-review-running",
             appsReviewUnsearched = "storage-apps-uninstall-review-unsearched", appsReport = "storage-apps-uninstall-done",
             appsReportDetails = "storage-apps-uninstall-report", appsLoading = "storage-apps-loading", appsFailed = "storage-apps-failed",
             appsEmpty = "storage-apps-empty", appsReportLoading = "storage-apps-uninstall-done-loading",
             appsUpdatesReview = "storage-apps-update-review", appsUpdatesBlocked = "storage-apps-update-blocked",
             appsUpdatesWarning = "storage-apps-update-warning", appsUpdatesReviewMissing = "storage-apps-update-review-missing",
             landingStorage = "storage-landing", landingApps = "storage-apps-landing", permissionsUnavailable = "storage-refused",
             windowCleanNavStorage = "storage-window", newLookStorageSearch = "storage-search",
             newLookStorageSearchWorst = "storage-search-worst", appsTable = "storage-apps", appsTableCalc = "storage-apps-calc",
             appsTableIdle = "storage-apps-idle", appsTablePick = "storage-apps-pick", appsTableUpdate = "storage-apps-update",
             appsTableWaiting = "storage-apps-waiting", appsTableMeasuring = "storage-apps-measuring", appsTableQuit = "storage-apps-quit",
             appsTableRefuse = "storage-apps-refuse", appsTableFail = "storage-apps-fail", appsTableUpdating = "storage-apps-updating",
             appsTableNoBrew = "storage-apps-nobrew", newLookStorageEmpty = "storage-empty", newLookStorageWorst = "storage-worst",
             storageDiskNever = "storage-disk-never", storageDiskMeasuring = "storage-disk-measuring", storageDisk = "storage-disk",
             storageDiskSystem = "storage-disk-system", storageDiskFailed = "storage-disk-failed", storageDiskWorst = "storage-disk-worst",
             storageDiskSaved = "storage-disk-saved", storageDiskBack = "storage-disk-back",
             storageLevelApplications = "storage-level-applications", storageLevelGroup = "storage-level-group",
             storageLevelGap = "storage-level-gap", storageLevelFolder = "storage-level-folder"
        // Large Files
        case newLookLargeFiles = "large-files", newLookLargeFilesIdle = "large-files-idle",
             newLookLargeFilesScanning = "large-files-scanning", newLookLargeFilesPicked = "large-files-picked",
             newLookLargeFilesPanel = "large-files-panel", newLookLargeFilesMoved = "large-files-moved",
             newLookLargeFilesNone = "large-files-none", newLookLargeFilesUnreadable = "large-files-unreadable",
             newLookLargeFilesFiltered = "large-files-filtered", newLookLargeFilesFilterEmpty = "large-files-filter-empty",
             newLookLargeFilesElsewhere = "large-files-elsewhere",
             newLookLargeFilesWorst = "large-files-worst", newLookLargeFilesPanelNarrow = "large-files-panel-narrow",
             newLookLargeFilesFailed = "large-files-failed", newLookLargeFilesStopped = "large-files-stopped",
             newLookLargeFilesBusy = "large-files-busy", newLookLargeFilesNoneFolder = "large-files-none-folder",
             newLookLargeFilesNoneMoved = "large-files-none-moved", newLookLargeFilesIdleStale = "large-files-idle-stale",
             newLookLargeFilesModal = "large-files-modal", newLookLargeFilesModalWorst = "large-files-modal-worst",
             newLookLargeFilesRowPicked = "large-files-row-picked", newLookLargeFilesMoving = "large-files-moving",
             newLookLargeFilesMoveStopped = "large-files-move-stopped", newLookLargeFilesUnreadableWorst = "large-files-unreadable-worst",
             newLookLargeFilesFailedWorst = "large-files-failed-worst", newLookLargeFilesScanningFolder = "large-files-scanning-folder"
        // Smart Clean
        case smartCleanLive = "smart-clean-live", lookSmartCleanIdle = "smart-clean-idle", lookSmartCleanWaiting = "smart-clean-waiting",
             lookSmartCleanFailed = "smart-clean-failed", lookSmartCleanScanning = "smart-clean-scanning",
             lookSmartCleanScanningWorst = "smart-clean-scanning-worst",
             lookSmartCleanScanningStill = "smart-clean-scanning-reduce-motion", lookSmartCleanResults = "smart-clean-results",
             lookSmartCleanTicked1 = "smart-clean-ticked-1", lookSmartCleanTicked5 = "smart-clean-ticked-5",
             lookSmartCleanTicked7 = "smart-clean-ticked-7", lookSmartCleanEmpty = "smart-clean-empty",
             lookSmartCleanWorst = "smart-clean-worst", lookSmartCleanResultsFinder = "smart-clean-results-finder",
             lookSmartCleanResultsHeld = "smart-clean-results-held", lookSmartCleanResultsHeldTool = "smart-clean-results-held-tool",
             lookSmartCleanResultsRefused = "smart-clean-results-refused", lookSmartCleanResultsHuge = "smart-clean-results-huge",
             lookSmartCleanResultsFloor = "smart-clean-results-floor", lookSmartCleanResultsFew = "smart-clean-results-few",
             lookSmartCleanResultsStill = "smart-clean-results-reduce-motion",
             lookSmartCleanReview = "smart-clean-review", lookSmartCleanReviewSelected = "smart-clean-review-selected",
             lookSmartCleanReviewNarrow = "smart-clean-review-narrow", lookSmartCleanReviewInUse = "smart-clean-review-in-use",
             lookSmartCleanReviewModels = "smart-clean-review-models", lookSmartCleanReviewTrash = "smart-clean-review-trash",
             lookSmartCleanReviewKeep = "smart-clean-review-keep", lookSmartCleanReviewTranscripts = "smart-clean-review-transcripts",
             lookSmartCleanReviewToolchains = "smart-clean-review-toolchains", lookSmartCleanReviewOutput = "smart-clean-review-output",
             lookSmartCleanReviewAgents = "smart-clean-review-agents", lookSmartCleanReviewPackages = "smart-clean-review-packages",
             lookSmartCleanReviewTrashList = "smart-clean-review-trash-list", lookSmartCleanCleaning = "smart-clean-cleaning",
             lookSmartCleanCleaningWorst = "smart-clean-cleaning-worst", lookSmartCleanDone = "smart-clean-done",
             lookSmartCleanDoneStopped = "smart-clean-done-stopped", lookSmartCleanDoneTrash = "smart-clean-done-trash",
             lookSmartCleanDoneEmpty = "smart-clean-done-empty", lookSmartCleanDoneWorst = "smart-clean-done-worst",
             lookSmartCleanDoneFailed = "smart-clean-done-failed", windowSmartCleanIdle = "smart-clean-window",
             windowSmartCleanResults = "smart-clean-window-results", windowSmartCleanMine = "smart-clean-window-mine",
             windowSmartCleanBusy = "smart-clean-window-busy"
        // Browsers
        case browsersReady = "browsers-ready", browsersScanning = "browsers-scanning", browsersRunning = "browsers-running",
             browsersPerm = "browsers-perm", browsersCleaned = "browsers-cleaned", browsersEmpty = "browsers-empty",
             browsersWorst = "browsers-worst", browsersIdle = "browsers-idle", browsersFirstScan = "browsers-first-scan",
             browsersFirstScanEight = "browsers-first-scan-eight", browsersNone = "browsers-none", browsersFailed = "browsers-failed",
             browsersFailedWorst = "browsers-failed-worst", browsersIdleEight = "browsers-idle-eight",
             browsersIdleOne = "browsers-idle-one", browsersIdleZero = "browsers-idle-zero", browsersTabs = "browsers-tabs",
             browsersTabsAsk = "browsers-tabs-ask", browsersTabsDenied = "browsers-tabs-denied",
             browsersTabsFirefox = "browsers-tabs-firefox", browsersTabsTimeout = "browsers-tabs-timeout",
             browsersTabsWorst = "browsers-tabs-worst",
             browsersPanel = "browsers-panel", browsersPanelRunning = "browsers-panel-running", browsersPanelWorst = "browsers-panel-worst"
        // Login Items
        case loginItems = "login-items", loginItemsPending = "login-items-pending", loginItemsUndo = "login-items-undo",
             loginItemsEmpty = "login-items-empty", loginItemsWorst = "login-items-worst", loginItemsReading = "login-items-reading"
        // Duplicates
        case duplicates = "duplicates", duplicatesNone = "duplicates-none", duplicatesModal = "duplicates-modal",
             duplicatesFamily = "duplicates-family", duplicatesConfirm = "duplicates-confirm", duplicatesMoving = "duplicates-moving",
             duplicatesDone = "duplicates-done", duplicatesIdle = "duplicates-idle", duplicatesScanning = "duplicates-scanning",
             duplicatesEmpty = "duplicates-empty", duplicatesEmptyBlocked = "duplicates-empty-blocked", duplicatesWorst = "duplicates-worst",
             duplicatesWorstModal = "duplicates-worst-modal"
        // Projects
        case projects = "projects", projectsPart = "projects-part", projectsWorktrees = "projects-worktrees",
             projectsConfirm = "projects-confirm", projectsModal = "projects-modal", projectsWorktreeModal = "projects-worktree-modal",
             projectsSleeping = "projects-sleeping", projectsIdle = "projects-idle", projectsScanning = "projects-scanning",
             projectsEmpty = "projects-empty", projectsWorst = "projects-worst"
        // Docker
        case docker = "docker", dockerMany = "docker-many", dockerIdle = "docker-idle", dockerDown = "docker-down", dockerCleaning = "docker-cleaning",
             dockerDone = "docker-done"
        // Folder scope
        case folderStorage = "folder-storage", folderStorageOutside = "folder-storage-outside",
             folderStorageOpaque = "folder-storage-opaque", folderStorageGuarded = "folder-storage-guarded",
             folderStorageWorst = "folder-storage-worst", folderSmartCleanScanning = "folder-smart-clean-scanning",
             folderSmartCleanResults = "folder-smart-clean-results", folderSmartCleanReview = "folder-smart-clean-review",
             folderSmartCleanConfirm = "folder-smart-clean-confirm", folderSmartCleanDone = "folder-smart-clean-done",
             folderSmartCleanDoneHome = "folder-smart-clean-done-home", folderSmartCleanEmpty = "folder-smart-clean-empty",
             folderSmartCleanResultsWorst = "folder-smart-clean-results-worst",
             folderSmartCleanDoneWorst = "folder-smart-clean-done-worst", folderLargeFiles = "folder-large-files",
             folderLargeFilesWorst = "folder-large-files-worst"
        // Search
        case searchResults = "search-results", searchActions = "search-actions", searchConfirm = "search-confirm",
             searchNone = "search-none"
        // Process detail
        case processDetailChrome = "process-detail-chrome", processDetailChromeOpen = "process-detail-chrome-open",
             processDetailCodeCPU = "process-detail-code-cpu", processDetailSafari = "process-detail-safari",
             processDetailEnded = "process-detail-ended", processDetailProtected = "process-detail-protected",
             processDetailFold = "process-detail-fold", processDetailSession = "process-detail-session",
             processDetailDrag = "process-detail-drag", processDetailDragRefused = "process-detail-drag-refused",
             processDetailCPUWorst = "process-detail-cpu-worst"
        // Scan automatically card
        case scanAutoWeekly = "scan-auto-card-weekly", scanAutoOff = "scan-auto-card-off", scanAutoMonthly = "scan-auto-card-monthly",
             scanAutoMissed = "scan-auto-card-missed", scanAutoPower = "scan-auto-card-power", scanAutoFailed = "scan-auto-card-failed",
             scanAutoRunning = "scan-auto-card-running", scanAutoNotificationsOff = "scan-auto-card-notifications-off",
             scanAutoDesktop = "scan-auto-card-desktop", scanAutoNarrow = "scan-auto-card-narrow"
        // Permission warnings
        case permissionWarningsSmart = "permission-warnings-smart", permissionWarningsSmartSix = "permission-warnings-smart-six",
             permissionWarningsSmartUnverified = "permission-warnings-smart-unverified",
             permissionWarningsSmartObserved = "permission-warnings-smart-observed", permissionWarningsLarge = "permission-warnings-large",
             permissionWarningsLargeLong = "permission-warnings-large-folder", permissionWarningsStorage = "permission-warnings-storage",
             permissionWarningsStorageFull = "permission-warnings-storage-full", permissionWarningsTrash = "permission-warnings-trash",
             permissionWarningsTrashRefused = "permission-warnings-trash-refused",
             permissionWarningsWelcome = "permission-warnings-welcome", permissionWarningsFirstSmart = "permission-warnings-first-smart",
             permissionWarningsFirstLarge = "permission-warnings-first-large",
             permissionWarningsFirstStorage = "permission-warnings-first-storage"
        // Permissions onboarding
        case permissionsIntro = "permissions-intro", permissionsFullDisk = "permissions-fda", permissionsFinder = "permissions-finder",
             permissionsSettings = "permissions-settings"
        // Settings
        case settingsPermissions = "settings-permissions", settingsClean = "settings-clean", settingsUpdates = "settings-updates",
             settingsAbout = "settings-about", settingsKept = "settings-kept", settingsPermissionsBusy = "settings-permissions-busy",
             settingsCleanTrash = "settings-clean-trash", settingsCleanBusy = "settings-clean-busy",
             settingsUpdatesReady = "settings-updates-ready", settingsUpdatesChecking = "settings-updates-checking",
             settingsPermissionsObserved = "settings-permissions-observed", settingsKeptEmpty = "settings-kept-empty",
             settingsKeptUnavailable = "settings-kept-unavailable", settingsGeneral = "settings-general",
             settingsGeneralLoginOff = "settings-general-login-off", settingsGeneralShortcut = "settings-general-shortcut",
             settingsGeneralRecording = "settings-general-recording", settingsGeneralKeypad = "settings-general-keypad",
             settingsGeneralShortcutSet = "settings-general-shortcut-set", settingsAlertsWidest = "settings-alerts-widest",
             settingsMenuBar = "settings-menu-bar", settingsMenuBarNumbers = "settings-menu-bar-numbers",
             settingsMenuBarWarn = "settings-menu-bar-warn", settingsMenuBarWide = "settings-menu-bar-wide",
             settingsMonitor = "settings-monitor", settingsAgents = "settings-agents", settingsAlerts = "settings-alerts",
             settingsAlertsDenied = "settings-alerts-denied", settingsAlertsAllowed = "settings-alerts-allowed",
             settingsPermissionsNotifications = "settings-permissions-notifications", settingsPanes = "settings-panes",
             settingsGeneralApproval = "settings-general-approval"
        // Menu bar popover
        case menuBarCloseNotice = "menu-bar-close-notice", menuBarToasts = "menu-bar-toasts", popoverCalm = "popover-calm", popoverWarning = "popover-warning",
             popoverShort = "popover-short",
             popoverFirstOpen = "popover-first-open", popoverSearchTyping = "popover-search-typing", popoverSearchOne = "popover-search-one",
             popoverSearchNone = "popover-search-none", popoverSearchWorst = "popover-search-worst",
             popoverSearchWaiting = "popover-search-waiting", popoverSearchRefused = "popover-search-refused",
             popoverSearchUnmeasured = "popover-search-unmeasured", popoverSearchLeft = "popover-search-left",
             popoverSearchShort = "popover-search-short", menuBarItemLogo = "menu-bar-item-logo",
             menuBarItemNumbers = "menu-bar-item-numbers"
        // Shared blocks and specimens
        case dialog = "blocks-confirm-dialogs", newLookBlocks = "blocks-gallery", newLookBlocksWaiting = "blocks-gallery-waiting",
             newLookTable = "blocks-table", newLookToast = "blocks-toast",
             statsPagesLogos = "blocks-logos", statsPagesSidebar = "blocks-sidebar", lookBlocksToolbar = "blocks-toolbar",
             lookBlocksNotice = "blocks-notice", lookBlocksSurfaces = "blocks-surfaces", lookBlocksSidebarHidden = "blocks-sidebar-hidden",
             lookV2BlocksLanes = "blocks-lanes", lookV2BlocksLanesWorst = "blocks-lanes-worst", lookV2BlocksBar = "blocks-bar",
             lookV2BlocksBarWorst = "blocks-bar-worst", lookV2BlocksHub = "blocks-hub", lookV2BlocksHubWorst = "blocks-hub-worst",
             lookV2BlocksLargeFiles = "blocks-large-files", lookV2BlocksLargeFilesWorst = "blocks-large-files-worst",
             lookV2BlocksAvatar = "blocks-avatar", lookV2BlocksQuitLine = "blocks-quit-line", lookV2Broom = "blocks-broom",
             lookProcessCount = "blocks-process-count", lookSmartCleanSidebar = "blocks-sidebar-smart-clean",
             boardTiles = "blocks-board-tiles"
        // The widget board (development builds only, WidgetBoardSwitch)
        case board, boardFirstScan = "board-first-scan", boardFirstScanAsk = "board-first-scan-ask", boardScanning = "board-scanning"
        case boardCleaning = "board-cleaning"
        case boardWorst = "board-worst"
        case boardCPU = "board-cpu", boardMemory = "board-memory", boardMemoryWorst = "board-memory-worst"
        case boardDisk = "board-disk", boardDiskNever = "board-disk-never", boardDiskGroup = "board-disk-group",
             boardDiskNotMeasured = "board-disk-not-measured", boardDiskWorst = "board-disk-worst"
        case boardDiskMeasuring = "board-disk-measuring", boardDiskFailed = "board-disk-failed"
        case boardReview = "board-review", boardReviewKept = "board-review-kept", boardReviewWorst = "board-review-worst",
             boardEmptyTrash = "board-empty-trash"
        case boardReviewNever = "board-review-never", boardReviewNothing = "board-review-nothing"
        case boardReviewItems = "board-review-items", boardReviewItemsWorst = "board-review-items-worst",
             boardReviewItemsModels = "board-review-items-models"
        case boardEdit = "board-edit", boardEditReset = "board-edit-reset"
        case boardResult = "board-result", boardResultClean = "board-result-clean", boardResultTrash = "board-result-trash",
             boardResultWorst = "board-result-worst", boardReviewAfterClean = "board-review-after-clean"
        case boardScanFailed = "board-scan-failed", boardReasonWorst = "board-reason-worst", boardReviewHeld = "board-review-held",
             boardReviewScanning = "board-review-scanning", boardDiskHeld = "board-disk-held"
        case boardReviewFromDisk = "board-review-from-disk", boardDiskAfterClean = "board-disk-after-clean",
             boardResultStayedOpen = "board-result-stayed-open",
             boardLargeFiles = "board-large-files", boardLargeFilesMoved = "board-large-files-moved", boardLargeFilesNever = "board-large-files-never",
             boardLargeFilesScanning = "board-large-files-scanning", boardLargeFilesNone = "board-large-files-none",
             boardLargeFilesFailed = "board-large-files-failed", boardLargeFilesMore = "board-large-files-more",
             boardLargeFilesFromDisk = "board-large-files-from-disk",
             boardDuplicates = "board-duplicates", boardDuplicatesMoved = "board-duplicates-moved", boardDuplicatesSkipped = "board-duplicates-skipped",
             boardDuplicatesFamily = "board-duplicates-family", boardDuplicatesMore = "board-duplicates-more", boardDuplicatesNever = "board-duplicates-never",
             boardDuplicatesScanning = "board-duplicates-scanning", boardDuplicatesNone = "board-duplicates-none",
             boardDuplicatesBlocked = "board-duplicates-blocked", boardDuplicatesFailed = "board-duplicates-failed",
             boardProjects = "board-projects", boardProjectsConfirm = "board-projects-confirm", boardProjectsConfirmForGood = "board-projects-confirm-for-good",
             boardProjectsCleaned = "board-projects-cleaned", boardProjectsFreed = "board-projects-freed",
             boardProjectsSleeping = "board-projects-sleeping",
             boardProjectsWorktree = "board-projects-worktree", boardProjectsWorktreesOff = "board-projects-worktrees-off",
             boardProjectsNever = "board-projects-never", boardProjectsScanning = "board-projects-scanning", boardProjectsEmpty = "board-projects-empty",
             boardProjectsFailed = "board-projects-failed", boardProjectsMore = "board-projects-more"
        case boardDocker = "board-docker", boardDockerRemoving = "board-docker-removing", boardDockerDone = "board-docker-done",
             boardDockerNotRunning = "board-docker-not-running", boardDockerFirst = "board-docker-first", boardDockerEmpty = "board-docker-empty",
             boardDockerFailed = "board-docker-failed", boardDockerMore = "board-docker-more"
        case boardBrowsers = "board-browsers", boardBrowsersHeld = "board-browsers-held", boardBrowsersCleaned = "board-browsers-cleaned",
             boardBrowsersPerm = "board-browsers-perm", boardBrowsersFirst = "board-browsers-first", boardBrowsersScanning = "board-browsers-scanning",
             boardBrowsersEmpty = "board-browsers-empty", boardBrowsersNone = "board-browsers-none", boardBrowsersFailed = "board-browsers-failed",
             boardBrowsersWorst = "board-browsers-worst", boardBrowsersExtensions = "board-browsers-extensions",
             boardBrowsersTabs = "board-browsers-tabs", boardBrowsersTabsAsk = "board-browsers-tabs-ask"
        case boardApplications = "board-applications", boardApplicationsBlocked = "board-applications-blocked",
             boardApplicationsMany = "board-applications-many", boardApplicationsCalculating = "board-applications-calculating",
             boardApplicationsFirst = "board-applications-first", boardApplicationsEmpty = "board-applications-empty",
             boardApplicationsFailed = "board-applications-failed", boardApplicationsWaiting = "board-applications-waiting",
             boardApplicationsNoMatch = "board-applications-no-match", boardApplicationsNoHomebrew = "board-applications-no-homebrew",
             boardApplicationsQuitRefused = "board-applications-quit-refused", boardApplicationsUpdating = "board-applications-updating",
             boardApplicationsUpdates = "board-applications-updates", boardApplicationsUninstall = "board-applications-uninstall",
             boardApplicationsUninstallRunning = "board-applications-uninstall-running",
             boardApplicationsUninstalled = "board-applications-uninstalled", boardApplicationsReport = "board-applications-report"
        case boardProcesses = "board-processes", boardProcessesMemory = "board-processes-memory", boardProcessesDetail = "board-processes-detail",
             boardProcessesDetailMemory = "board-processes-detail-memory", boardProcessesSession = "board-processes-session",
             boardProcessesFold = "board-processes-fold", boardProcessesRefused = "board-processes-refused",
             boardProcessesEnded = "board-processes-ended", boardProcessesFirst = "board-processes-first",
             boardProcessesUnavailable = "board-processes-unavailable", boardProcessesNoMatch = "board-processes-nomatch",
             boardProcessesWorst = "board-processes-worst"
    }

    /// Fixture scenes read and write the delete mode here, never in the app's own defaults; emptied for every scene.
    /// One suite per process: the native checks render scenes side by side, and one must not empty another's.
    static let cleanDefaultsSuite = "tinysift-snapshot-clean-\(ProcessInfo.processInfo.processIdentifier)"
    @MainActor static let cleanDefaults = UserDefaults(suiteName: cleanDefaultsSuite)!

    /// "memory-live-min-long" is the `memory-live` scene at the minimum window size, sampled for over a minute.
    /// A `-light` suffix renders in the light appearance; the default is dark. A `-glass` suffix renders the surfaces in Liquid
    /// Glass (`lookMaterial`). Offscreen there is nothing to sample, so each glass draws its tint flat (`drawsSystemGlass`): the render
    /// shows shapes, selection tints and the absent edges, never the glass itself, which only the real window shows.
    /// A `-1024` suffix draws the scene with the window at its 740 × 600 minimum (`snapshotWindow`; the suffix keeps the name of the old 1024 pt minimum), unless the scene is itself named `…-1024`.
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
        .overviewNoDisk: .overview, .notice: .overview,
        .windowAgents: .agents, .windowCPU: .cpu, .windowRAM: .memory, .windowOverview: .overview]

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
        // The board stays behind its switch: every other scene draws the window the released app draws.
        WidgetBoardSwitch.override = boardScenes.contains(scene) || boardDiskScenes.contains(scene) || boardReviewScenes.contains(scene)
            || boardResultScenes.contains(scene) || boardLargeFilesScenes.contains(scene) || boardDuplicatesScenes.contains(scene)
            || boardProjectsScenes.contains(scene) || boardDockerScenes.contains(scene) || boardBrowsersScenes.contains(scene)
            || boardApplicationsScenes.contains(scene) || boardProcessesScenes.contains(scene)
        if boardScenes.contains(scene) {
            try await renderBoard(scene, to: url)
            return
        }
        if boardDiskScenes.contains(scene) {
            try await renderBoardDisk(scene, to: url)
            return
        }
        if boardReviewScenes.contains(scene) {
            try await renderBoardReview(scene, markers: markers, to: url)
            return
        }
        if boardLargeFilesScenes.contains(scene) {
            try await renderBoardLargeFiles(scene, markers: markers, to: url)
            return
        }
        if boardDuplicatesScenes.contains(scene) {
            try await renderBoardDuplicates(scene, markers: markers, to: url)
            return
        }
        if boardProjectsScenes.contains(scene) {
            try await renderBoardProjects(scene, markers: markers, to: url)
            return
        }
        if boardDockerScenes.contains(scene) {
            try await renderBoardDocker(scene, markers: markers, to: url)
            return
        }
        if boardBrowsersScenes.contains(scene) {
            try await renderBoardBrowsers(scene, markers: markers, to: url)
            return
        }
        if boardApplicationsScenes.contains(scene) {
            try await renderBoardApplications(scene, markers: markers, to: url)
            return
        }
        if boardProcessesScenes.contains(scene) {
            try await renderBoardProcesses(scene, markers: markers, to: url)
            return
        }
        if boardResultScenes.contains(scene) {
            try await renderBoardResult(scene, markers: markers, to: url)
            return
        }
        if scene == .welcome {
            try await renderWelcome(to: url)
            return
        }
        if try await renderLookV2Scene(scene, markers: markers, to: url) { return }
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
        if menuBarCloseNoticeScenes.contains(scene) {
            try await renderMenuBarCloseNotice(to: url)
            return
        }
        if scene == .menuBarToasts {
            try await renderMenuBarToasts(to: url)
            return
        }
        if menuBarItemScenes.contains(scene) {
            try await renderMenuBarItem(scene, to: url)
            return
        }
        if menuBarBoardScenes.contains(scene) {
            try await renderMenuBarBoard(scene, to: url)
            return
        }
        if popoverSearchScenes.contains(scene) {
            try await renderPopoverSearch(scene, to: url)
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
        if cleanNavigationScenes.contains(scene) {
            try await renderCleanNavigation(scene, minimum: minimum, markers: markers, to: url)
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
        if permissionScenes.contains(scene) {
            try await renderPermissions(scene, markers: markers, to: url)
            return
        }
        if settingsScenes.contains(scene) {
            try await renderSettings(scene, minimum: minimum, long: long, markers: markers, to: url)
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
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/bin/sleep")
        child.arguments = ["60"]
        try child.run()
        defer { if child.isRunning { child.terminate(); child.waitUntilExit() } }
        // `overview-no-disk-live` reads no capacity, to show the unavailable tile; every other scene reads the real one.
        let now = Date()
        let state = AppState(storageEngine: scene == .overviewNoDisk ? DisplayStorageEngine(capacity: nil) : nil, markerDirectory: markers,
                             cleanDefaults: cleanDefaults, now: { now })
        state.requestRefresh()
        await state.waitForRefresh()
        guard state.listError == nil, !state.processes.isEmpty else {
            throw NSError(domain: "Tiny", code: 4, userInfo: [NSLocalizedDescriptionKey: state.listError ?? "No process data"])
        }
        if scene == .smartCleanLive {
            try await renderLiveClean(state, scene: scene, to: url)
            return
        }
        // The switch's slots, in the real window on this Mac's readings: what a development build opens.
        if [.windowAgents, .windowCPU, .windowRAM, .windowOverview].contains(scene) {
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
        if screen == nil, let owned = state.processes.first(where: { $0.pid == UInt32(child.processIdentifier) }) {
            state.select(owned.identity)
            await state.waitForRefresh()
        }
        state.requestRefresh()
        await state.waitForRefresh()
        await state.storage.refreshCapacity().value
        let size = minimum ? NSSize(width: ProcessesView.minimumWidth, height: ProcessesView.minimumHeight) :
            NSSize(width: ProcessesView.defaultWidth, height: ProcessesView.defaultHeight)
        try await render(ProcessesView(state: state, startsPolling: false), size: size, to: url)
        let span = state.history.cpu.span.map { String(format: "%.0f s", $0) } ?? "no"
        print("Rendered \(state.processes.count) live processes (\(span) of history) to \(url.path)")
    }

    /// Real, read-only discovery of this Mac. `smart-clean-live` draws Smart Clean's page over the scan Smart Clean runs, as the window
    /// shows it; its ticks live in this run's defaults suite and nothing moves.
    @MainActor private static func renderLiveClean(_ state: AppState, scene: SnapshotScene, to url: URL) async throws {
        state.screen = .smartClean
        await state.clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        guard state.clean.phase == .ready else {
            throw NSError(domain: "Tiny", code: 10, userInfo: [NSLocalizedDescriptionKey: state.clean.error?.message ?? "Scan failed"])
        }
        try await render(ProcessesView(state: state, startsPolling: false),
                         size: NSSize(width: ProcessesView.defaultWidth, height: ProcessesView.defaultHeight), to: url)
        print("Rendered Smart Clean over a real scan of \(state.clean.categories.count) categories to \(url.path)")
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
            CutTextCensus.report(size: host.bounds.size)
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
}

extension Main {
    /// `--snapshot /absolute/path.png [scene]`, `--check-scenes` or `--read-scene-text <folder>`; false when the arguments ask for
    /// something else.
    @MainActor static func runSnapshot(_ arguments: [String]) async throws -> Bool {
        if arguments.count == 2 && arguments[1] == "--check-scenes" {
            try checkScenes()
            return true
        }
        if arguments.count == 3 && arguments[1] == "--read-scene-text" {
            try CutTextCensus.read(folder: URL(fileURLWithPath: arguments[2]))
            return true
        }
        guard (3...4).contains(arguments.count) && arguments[1] == "--snapshot" else { return false }
        guard arguments[2].hasPrefix("/"), arguments[2].hasSuffix(".png"),
              let parsed = parseScene(arguments.count == 4 ? arguments[3] : SnapshotScene.windowOverview.rawValue) else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        if ProcessInfo.processInfo.environment["TINY_SNAPSHOT_INTERACTIVE"] == "1" {
            let fixtures: Set<SnapshotScene> = [.agentsBoardDefault, .apps, .overviewWarning]
            guard fixtures.contains(parsed.scene) else { throw CocoaError(.featureUnsupported) }
        }
        snapshotMaterial = parsed.glass && LookMaterial.systemHasGlass ? .glass : .solid
        snapshotAtMinimum = parsed.narrow
        try await snapshot(to: URL(fileURLWithPath: arguments[2]), scene: parsed.scene,
                           minimum: parsed.minimum, long: parsed.long, light: parsed.light)
        // test-native.sh reads this line for the scenes in scripts/table-scenes.txt (60 rows or more).
        print("Longest scrolling table: \(LookTableCensus.longest) rows; taller than its card: \(LookTableCensus.overflows ? "yes" : "no")")
        return true
    }

    /// `--check-scenes`: every scene declares what it draws in `SceneSurface.byScene`, every entry names a scene, and each declared page,
    /// the popover or a Settings section is one the app reaches (R3). The view types are `scripts/check-scene-views.py`'s.
    static func checkScenes() throws {
        let scenes = Set(SnapshotScene.allCases.map(\.rawValue))
        let declared = Set(SceneSurface.byScene.keys)
        var failures = scenes.subtracting(declared).sorted().map { "\($0) declares no surface in SceneSurfaces.swift" }
        failures += declared.subtracting(scenes).sorted().map { "SceneSurfaces.swift names \($0), which is no scene" }
        failures += SceneSurface.byScene.sorted { $0.key < $1.key }.compactMap { scene, surface in
            surface.unreachable.map { "\(scene) draws a surface the app does not reach: \($0)" }
        }
        guard failures.isEmpty else {
            for failure in failures { FileHandle.standardError.write(Data("FAIL: \(failure)\n".utf8)) }
            throw NSError(domain: "Tiny", code: 14, userInfo: [NSLocalizedDescriptionKey: "\(failures.count) scene check failures"])
        }
        print("PASS: \(scenes.count) scenes each declare a surface the app reaches")
    }

    static var snapshotUsage: String {
        " | --check-scenes | --snapshot /absolute/path.png [\(SnapshotScene.allCases.map(\.rawValue).joined(separator: "|"))][-min][-long][-light][-glass][-1024] [-AppleLocale en_US]"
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

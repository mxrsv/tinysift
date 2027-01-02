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
        // Search
        case searchPanel = "search-panel", searchPanelApp = "search-panel-app", searchPanelActions = "search-panel-actions",
             searchPanelUninstall = "search-panel-uninstall", searchPanelNone = "search-panel-none", searchPanelMany = "search-panel-many",
             searchPanelGoal = "search-panel-goal", searchPanelGoalShort = "search-panel-goal-short"
        // Permissions onboarding
        case permissionsFullDisk = "permissions-fda", permissionsFullDiskObserved = "permissions-fda-observed",
             permissionsFullDiskReopen = "permissions-fda-reopen", permissionsFinder = "permissions-finder",
             permissionsSettings = "permissions-settings"
        // Settings
        case settingsPermissions = "settings-permissions", settingsClean = "settings-clean", settingsUpdates = "settings-updates",
             settingsAbout = "settings-about", settingsKept = "settings-kept", settingsPermissionsBusy = "settings-permissions-busy",
             settingsCleanTrash = "settings-clean-trash", settingsCleanBusy = "settings-clean-busy",
             settingsCleanSchedule = "settings-clean-schedule", settingsCleanScheduleDenied = "settings-clean-schedule-denied",
             settingsCleanLowSpace = "settings-clean-low-space",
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
             settingsPermissionsNotifications = "settings-permissions-notifications",
             settingsGeneralApproval = "settings-general-approval", settingsSearch = "settings-search"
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
        case dialog = "blocks-confirm-dialogs", newLookToast = "blocks-toast",
             statsPagesLogos = "blocks-logos", lookBlocksNotice = "blocks-notice", lookBlocksSurfaces = "blocks-surfaces",
             lookV2Broom = "blocks-broom", boardTiles = "blocks-board-tiles"
        // The board's Agents sheet
        case agentsSheet = "agents-sheet"
        case agentsSheetEmpty = "agents-sheet-empty"
        case agentsSheetOff = "agents-sheet-off"
        case agentsSheetWaiting = "agents-sheet-waiting"
        case agentsSheetOffer = "agents-sheet-offer"
        case agentsSheetLimit = "agents-sheet-limit"
        case agentsSheetUnavailable = "agents-sheet-unavailable"
        case agentsSheetWorst = "agents-sheet-worst"
        // An agent session's popover
        case agentsSheetSessionPopover = "agents-sheet-session-popover"
        case boardSessionPopoverWorst = "board-session-popover-worst"
        // The widget board
        case board, boardFirstScan = "board-first-scan",
             boardScanning = "board-scanning"
        case boardCleaning = "board-cleaning"
        case boardLastScan = "board-last-scan"
        case boardRunning = "board-running"
        case boardReady = "board-ready", boardFreed = "board-freed"
        case boardTrashEmpty = "board-trash-empty", boardTrashAccess = "board-trash-access",
             boardFlight = "board-flight"
        case boardWorst = "board-worst"
        case boardCPU = "board-cpu", boardMemory = "board-memory", boardMemoryWorst = "board-memory-worst"
        case boardCPUMoment = "board-cpu-moment", boardMemoryGrowth = "board-memory-growth", boardBatteryUnplugged = "board-battery-unplugged"
        case boardDisk = "board-disk", boardDiskNever = "board-disk-never", boardDiskGroup = "board-disk-group",
             boardDiskFolder = "board-disk-folder", boardDiskNotMeasured = "board-disk-not-measured", boardDiskWorst = "board-disk-worst"
        case boardDiskSystem = "board-disk-system", boardDiskMeasuring = "board-disk-measuring", boardDiskFailed = "board-disk-failed"
        case boardDiskApplications = "board-disk-applications", boardDiskMacOS = "board-disk-macos"
        case boardDiskChanged = "board-disk-changed", boardDiskChangedFirst = "board-disk-changed-first"
        case boardReview = "board-review", boardReviewKept = "board-review-kept", boardReviewWorst = "board-review-worst",
             boardEmptyTrash = "board-empty-trash", boardEmptyTrashUnread = "board-empty-trash-unread",
             boardCleanTick = "board-clean-tick", boardCleanTicked = "board-clean-ticked",
             boardCleanTickedApps = "board-clean-ticked-apps"
        case boardReviewNever = "board-review-never", boardReviewNothing = "board-review-nothing",
             boardReviewUnread = "board-review-unread", boardReviewUnreadOpen = "board-review-unread-open",
             boardReviewHeldCaches = "board-review-held-caches",
             boardReviewAppCaches = "board-review-app-caches", boardReviewNoContainers = "board-review-no-containers",
             boardReviewOfflineApps = "board-review-offline-apps",
             boardReviewHeldQuitting = "board-review-held-quitting", boardReviewHeldOnly = "board-review-held-only",
             boardReviewGoal = "board-review-goal", boardReviewOpenApps = "board-review-open-apps", boardReviewOpenAppsAdded = "board-review-open-apps-added",
             boardReviewOpenAppsMany = "board-review-open-apps-many", boardReviewOpenAppsAll = "board-review-open-apps-all", boardReviewLocked = "board-review-locked",
             boardReviewFoundMore = "board-review-found-more", boardReviewFoundMoreOpen = "board-review-found-more-open",
             boardResultUnread = "board-result-unread",
             boardResultLowSpace = "board-result-low-space", boardResultLowSpaceOn = "board-result-low-space-on",
             boardResultLowSpaceOff = "board-result-low-space-off"
        case boardReviewItems = "board-review-items", boardReviewItemsWorst = "board-review-items-worst",
             boardReviewItemsModels = "board-review-items-models", boardReviewBuildOutput = "board-review-build-output",
             boardReviewBuildOutputOpen = "board-review-build-output-open", boardReviewBuildOutputClean = "board-review-build-output-clean"
        case boardEdit = "board-edit", boardEditReset = "board-edit-reset"
        case boardApps = "board-apps", boardAppsWorst = "board-apps-worst", boardMonitor = "board-monitor", boardMonitorWorst = "board-monitor-worst"
        case boardPorts = "board-ports", boardPortsWorst = "board-ports-worst", boardBattery = "board-battery", boardBatteryWaiting = "board-battery-waiting",
             boardNetwork = "board-network", boardHeat = "board-heat", boardClaudeWait = "board-claude-wait"
        /// The top bar's label after an update, and its panel (D369).
        case boardWhatsNew = "board-whats-new", boardWhatsNewPanel = "board-whats-new-panel"
        case boardResult = "board-result", boardResultClean = "board-result-clean", boardResultTrash = "board-result-trash", boardResultOlder = "board-result-older",
             boardResultPutBack = "board-result-put-back", boardPutBack = "board-put-back", boardPutBackAfter = "board-put-back-after",
             boardPutBackMany = "board-put-back-many", boardPutBackPast = "board-put-back-past",
             boardReviewPastCleans = "board-review-past-cleans",
             boardResultWorst = "board-result-worst", boardReviewAfterClean = "board-review-after-clean"
        case boardScanFailed = "board-scan-failed", boardReasonWorst = "board-reason-worst", boardReviewHeld = "board-review-held",
             boardReviewScanning = "board-review-scanning", boardReviewRescanning = "board-review-rescanning", boardReviewCleaning = "board-review-cleaning", boardDiskHeld = "board-disk-held"
        case boardReviewFromDisk = "board-review-from-disk", boardReviewFolder = "board-review-folder",
             boardDiskAfterClean = "board-disk-after-clean",
             boardResultStayedOpen = "board-result-stayed-open",
             boardLargeFiles = "board-large-files", boardLargeFilesMoved = "board-large-files-moved", boardLargeFilesNever = "board-large-files-never",
             boardLargeFilesScanning = "board-large-files-scanning", boardLargeFilesRescanning = "board-large-files-rescanning",
             boardLargeFilesNone = "board-large-files-none",
             boardLargeFilesFailed = "board-large-files-failed", boardLargeFilesMore = "board-large-files-more",
             boardLargeFilesFromDisk = "board-large-files-from-disk", boardLargeFilesEmptied = "board-large-files-emptied",
             boardLargeFilesLeftOut = "board-large-files-left-out",
             boardDuplicates = "board-duplicates", boardDuplicatesMoved = "board-duplicates-moved", boardDuplicatesSkipped = "board-duplicates-skipped",
             boardDuplicatesFamily = "board-duplicates-family", boardDuplicatesMore = "board-duplicates-more", boardDuplicatesNever = "board-duplicates-never",
             boardDuplicatesScanning = "board-duplicates-scanning", boardDuplicatesNone = "board-duplicates-none",
             boardDuplicatesBlocked = "board-duplicates-blocked", boardDuplicatesFailed = "board-duplicates-failed",
             boardWaiting = "board-waiting", boardWaitingNext = "board-waiting-next", boardWaitingFooter = "board-waiting-footer",
             boardWaitingStop = "board-waiting-stop", boardWaitingTiles = "board-waiting-tiles",
             boardProjects = "board-projects", boardProjectsConfirm = "board-projects-confirm", boardProjectsConfirmForGood = "board-projects-confirm-for-good",
             boardProjectsCleaned = "board-projects-cleaned", boardProjectsFreed = "board-projects-freed",
             boardProjectsSleeping = "board-projects-sleeping",
             boardProjectsWorktree = "board-projects-worktree", boardProjectsWorktreesOff = "board-projects-worktrees-off",
             boardProjectsNever = "board-projects-never", boardProjectsKept = "board-projects-kept",
             boardProjectsKeptScanning = "board-projects-kept-scanning", boardProjectsScanning = "board-projects-scanning", boardProjectsEmpty = "board-projects-empty",
             boardProjectsFailed = "board-projects-failed", boardProjectsMore = "board-projects-more",
             boardProjectsMove = "board-projects-move", boardProjectsMoved = "board-projects-moved",
             boardProjectsEmptyTrash = "board-projects-empty-trash", boardCleanHistory = "board-clean-history", boardInterrupted = "board-interrupted",
             boardProjectsReasons = "board-projects-reasons"
        case boardDocker = "board-docker", boardDockerRemoving = "board-docker-removing", boardDockerDone = "board-docker-done",
             boardDockerNotRunning = "board-docker-not-running", boardDockerFirst = "board-docker-first", boardDockerEmpty = "board-docker-empty",
             boardDockerFailed = "board-docker-failed", boardDockerMore = "board-docker-more"
        case boardLoginItems = "board-login-items", boardLoginItemsUndo = "board-login-items-undo",
             boardLoginItemsPending = "board-login-items-pending", boardLoginItemsLocked = "board-login-items-locked",
             boardLoginItemsReading = "board-login-items-reading", boardLoginItemsEmpty = "board-login-items-empty",
             boardLoginItemsFailed = "board-login-items-failed", boardLoginItemsWorst = "board-login-items-worst"
        case boardBrowsers = "board-browsers", boardBrowsersHeld = "board-browsers-held", boardBrowsersCleaned = "board-browsers-cleaned",
             boardBrowsersPerm = "board-browsers-perm", boardBrowsersLocked = "board-browsers-locked",
             boardBrowsersFirst = "board-browsers-first", boardBrowsersScanning = "board-browsers-scanning",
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
             boardApplicationsUninstallNamed = "board-applications-uninstall-named",
             boardApplicationsUninstalled = "board-applications-uninstalled", boardApplicationsReport = "board-applications-report",
             boardApplicationsLeftovers = "board-applications-leftovers"
        // The onboarding cards over the board, and the Full Disk Access question in Smart Clean's sheet
        case onboardingWelcome = "onboarding-welcome", onboardingScan = "onboarding-scan", onboardingClean = "onboarding-clean", onboardingShare = "onboarding-share",
             onboardingAccess = "onboarding-access", onboardingAccessReopen = "onboarding-access-reopen",
             onboardingAccessNote = "onboarding-access-note"
        // The first clean in the welcome, page by page
        case firstCleanWelcome = "first-clean-welcome", firstCleanScanning = "first-clean-scanning", firstCleanFound = "first-clean-found",
             firstCleanFoundMany = "first-clean-found-many", firstCleanNothing = "first-clean-nothing", firstCleanAccess = "first-clean-access",
             firstCleanCleaning = "first-clean-cleaning", firstCleanDone = "first-clean-done"
        case boardReviewAsk = "board-review-ask"
        case boardEverything = "board-everything", boardEverythingScanning = "board-everything-scanning",
             boardEverythingStopped = "board-everything-stopped", boardEverythingAsk = "board-everything-ask"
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
        if boardSessionPopoverScenes.contains(scene) {
            try await renderBoardSessionPopover(scene, to: url)
            return
        }
        if boardScenes.contains(scene) {
            try await renderBoard(scene, to: url)
            return
        }
        if boardEverythingScenes.contains(scene) {
            try await renderBoardEverything(scene, to: url)
            return
        }
        if boardDiskScenes.contains(scene) {
            try await renderBoardDisk(scene, to: url)
            return
        }
        if onboardingScenes.contains(scene) {
            try await renderOnboarding(scene, to: url)
            return
        }
        if firstCleanScenes.contains(scene) {
            try await renderFirstClean(scene, to: url)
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
        if waitingScenes.contains(scene) {
            try await renderWaiting(scene, markers: markers, to: url)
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
        if boardLoginItemsScenes.contains(scene) {
            try await renderBoardLoginItems(scene, markers: markers, to: url)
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
        if try await renderLookV2Scene(scene, markers: markers, to: url) { return }
        if statsPagesScenes.contains(scene) {
            try await renderStatsPages(scene, to: url)
            return
        }
        if searchPanelScenes.contains(scene) {
            try await renderSearchPanel(scene, to: url)
            return
        }
        if agentsSheetScenes.contains(scene) {
            try await renderAgentsSheet(scene, to: url)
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
        if permissionScenes.contains(scene) {
            try await renderPermissions(scene, markers: markers, to: url)
            return
        }
        if settingsScenes.contains(scene) {
            try await renderSettings(scene, minimum: minimum, long: long, markers: markers, to: url)
            return
        }
        if scene == .dialog {
            try await renderDialogs(markers: markers, to: url)
            return
        }
        throw NSError(domain: "Tiny", code: 3, userInfo: [NSLocalizedDescriptionKey: "No renderer for \(scene.rawValue)"])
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
                      SupportNavigation.failureCopy(SupportNavigation.userGuide),
                      LowSpaceCopy.confirmation(levelGB: 20)].compactMap { $0 }
        try await render(ZStack {
            Backdrop()
            Theme.scrim
            HStack(alignment: .top, spacing: Theme.Space.s6) {
                ForEach(copies.indices, id: \.self) { ConfirmDialogCard(copy: copies[$0], respond: { _ in }) }
            }
        }, size: NSSize(width: CGFloat(copies.count) * (ConfirmDialogCard.width + Theme.Space.s6) + Theme.Space.s6
                            + ConfirmDialogCard.rowsWidth - ConfirmDialogCard.width, height: 420), to: url)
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
              let parsed = parseScene(arguments.count == 4 ? arguments[3] : SnapshotScene.board.rawValue) else {
            throw CocoaError(.fileWriteInvalidFileName)
        }
        if ProcessInfo.processInfo.environment["TINY_SNAPSHOT_INTERACTIVE"] == "1" {
            let fixtures: Set<SnapshotScene> = [.board]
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

import Foundation

/// What each `--snapshot` scene draws (spec 2026-12-05-snapshot-scenes-follow-app, R3). Plain code, outside `TINY_SNAPSHOTS`, so the
/// logic checks compile it: a scene that draws a page the sidebar does not list, or a Settings section the
/// window does not list fails `SceneSurfaceTests`; `scripts/check-scene-views.py` fails a `.view` or `.specimen` type nothing in the app
/// reaches; the snapshot binary's `--check-scenes` fails a scene with no entry here, or an entry that names no scene.
/// Why: scenes of retired screens kept rendering green and were read as the app.
enum SceneSurface: Equatable {
    /// A page of the main window, as the sidebar opens it.
    case window(AppState.Screen)
    /// The menu bar popover.
    case popover
    /// A section of the Settings window.
    case settings(SettingsSection)
    /// One app view the scene draws on its own: a sheet, dialog, welcome step, panel or card.
    case view(String)
    /// Shared blocks drawn side by side on a specimen sheet.
    case specimen([String])

    /// Why the app cannot show this surface, or nil when it can. `.view` and `.specimen` are checked by `scripts/check-scene-views.py`.
    var unreachable: String? {
        switch self {
        case .window(let screen):
            // `.apps` is the Applications opener: `AppState.screen` turns it into Storage at its Applications level. Scenes render
            // from a development build, whose sidebar also lists `NavigationSections.developmentOnly`.
            AppState.Screen.listed.contains(screen == .apps ? .storage : screen) || NavigationSections.developmentOnly.contains(screen)
                ? nil : "the sidebar does not list \(screen.rawValue)"
        case .popover:
            nil
        case .settings(let section):
            SettingsSection.listed(hasAlerts: AlertsSwitch.built).contains(section) ? nil : "Settings does not list \(section.rawValue)"
        case .view, .specimen:
            nil
        }
    }

    /// The app view types a `.view` or `.specimen` scene names.
    var viewNames: [String] {
        switch self {
        case .view(let name): [name]
        case .specimen(let names): names
        case .window, .popover, .settings: []
        }
    }

    /// Every scene's surface, keyed by its `--snapshot` name.
    static let byScene: [String: SceneSurface] = table([
        (.window(.overview), ["overview-notice-live", "overview-no-disk-live", "overview-landing", "overview-healthy", "overview-stale",
            "overview-unavailable", "overview-incomplete", "overview-paused", "overview-warning", "overview-critical", "sidebar-drag",
            "overview-live", "overview", "overview-hot", "overview-busy", "overview-sidebar-busy", "overview-empty", "overview-worst",
            "overview-partial", "blocks-sidebar-hidden", "overview-dashboard", "overview-dashboard-never", "overview-dashboard-scanning",
            "overview-dashboard-worst", "overview-dashboard-one-column", "overview-dashboard-bare", "overview-dashboard-last-scan",
            "overview-dashboard-relaunch"]),
        (.view("WelcomeLookPage"), ["welcome"]),
        (.window(.cpu), ["cpu-landing", "cpu-live", "cpu", "cpu-busy", "cpu-empty", "cpu-hot", "cpu-worst", "cpu-error", "cpu-partial",
            "cpu-filter", "cpu-no-match", "cpu-crowded"]),
        (.window(.memory), ["memory-landing", "memory-live", "memory", "memory-busy", "memory-empty", "memory-hot", "memory-worst",
            "memory-error", "memory-partial", "memory-filter", "memory-no-match", "memory-crowded"]),
        (.window(.agents), ["agents-live", "agents", "agents-one", "agents-calm", "agents-panel-repo",
            "agents-none", "agents-limits-off", "agents-waiting", "agents-tools-off", "agents-worktrees", "agents-worktrees-measuring",
            "agents-worktrees-none", "agents-worktrees-no-git", "agents-worktrees-confirm", "agents-worktrees-moving",
            "agents-worktrees-partial", "agents-worst", "agents-partial", "agents-ended-toast", "agents-worktrees-failed", "agents-collapsed",
            "agents-no-limits"]),
        (.window(.storage), ["storage", "storage-idle", "storage-scanning", "storage-opening", "storage-cancelled", "storage-failed",
            "storage-unavailable", "storage-partial", "storage-other", "storage-file", "storage-full", "storage-landing",
            "storage-refused", "storage-window", "storage-search", "storage-search-worst", "storage-empty", "storage-worst",
            "storage-disk-never", "storage-disk-measuring", "storage-disk", "storage-disk-system", "storage-disk-failed",
            "storage-disk-worst", "storage-disk-saved", "storage-disk-back", "storage-level-applications", "storage-level-group",
            "storage-level-gap", "storage-level-folder", "folder-storage", "folder-storage-outside", "folder-storage-opaque",
            "folder-storage-guarded", "folder-storage-worst", "permission-warnings-storage", "permission-warnings-storage-full",
            "permission-warnings-first-storage"]),
        (.window(.apps), ["storage-apps-uninstall", "storage-apps-uninstall-review", "storage-apps-uninstall-review-running",
            "storage-apps-uninstall-review-unsearched", "storage-apps-uninstall-done", "storage-apps-uninstall-report",
            "storage-apps-loading", "storage-apps-failed", "storage-apps-empty", "storage-apps-uninstall-done-loading",
            "storage-apps-update-review", "storage-apps-update-blocked", "storage-apps-update-warning",
            "storage-apps-update-review-missing", "storage-apps-landing", "storage-apps", "storage-apps-calc", "storage-apps-idle",
            "storage-apps-pick", "storage-apps-update", "storage-apps-waiting", "storage-apps-measuring", "storage-apps-quit",
            "storage-apps-refuse", "storage-apps-fail", "storage-apps-updating", "storage-apps-nobrew"]),
        (.window(.largeFiles), ["large-files", "large-files-idle", "large-files-scanning", "large-files-picked", "large-files-panel",
            "large-files-moved", "large-files-none", "large-files-unreadable", "large-files-filtered", "large-files-filter-empty",
            "large-files-elsewhere", "large-files-worst", "large-files-panel-narrow", "large-files-failed",
            "large-files-stopped", "large-files-busy", "large-files-none-folder", "large-files-none-moved", "large-files-idle-stale",
            "large-files-modal", "large-files-modal-worst", "large-files-row-picked", "large-files-moving", "large-files-move-stopped",
            "large-files-unreadable-worst", "large-files-failed-worst", "large-files-scanning-folder", "folder-large-files",
            "folder-large-files-worst", "permission-warnings-large", "permission-warnings-large-folder", "permission-warnings-trash",
            "permission-warnings-trash-refused", "permission-warnings-first-large"]),
        (.window(.smartClean), ["smart-clean-live", "smart-clean-idle", "smart-clean-waiting", "smart-clean-failed",
            "smart-clean-scanning", "smart-clean-scanning-worst", "smart-clean-scanning-reduce-motion", "smart-clean-results",
            "smart-clean-ticked-1", "smart-clean-ticked-5", "smart-clean-ticked-7", "smart-clean-empty", "smart-clean-worst",
            "smart-clean-results-finder", "smart-clean-results-held", "smart-clean-results-held-tool", "smart-clean-results-refused",
            "smart-clean-results-huge", "smart-clean-results-floor", "smart-clean-results-few", "smart-clean-results-reduce-motion", "smart-clean-review",
            "smart-clean-review-selected", "smart-clean-review-narrow", "smart-clean-review-in-use", "smart-clean-review-models",
            "smart-clean-review-trash", "smart-clean-review-keep", "smart-clean-review-transcripts", "smart-clean-review-toolchains",
            "smart-clean-review-output", "smart-clean-review-agents", "smart-clean-review-packages", "smart-clean-review-trash-list",
            "smart-clean-cleaning", "smart-clean-cleaning-worst", "smart-clean-done", "smart-clean-done-stopped",
            "smart-clean-done-trash", "smart-clean-done-empty", "smart-clean-done-worst", "smart-clean-done-failed",
            "smart-clean-window", "smart-clean-window-results", "smart-clean-window-mine", "smart-clean-window-busy",
            "folder-smart-clean-scanning", "folder-smart-clean-results", "folder-smart-clean-review", "folder-smart-clean-confirm",
            "folder-smart-clean-done", "folder-smart-clean-done-home", "folder-smart-clean-empty", "folder-smart-clean-results-worst",
            "folder-smart-clean-done-worst", "permission-warnings-smart", "permission-warnings-smart-six",
            "permission-warnings-smart-unverified", "permission-warnings-smart-observed", "permission-warnings-first-smart"]),
        (.window(.browsers), ["browsers-ready", "browsers-scanning", "browsers-running", "browsers-perm", "browsers-cleaned",
            "browsers-empty", "browsers-worst", "browsers-idle", "browsers-first-scan", "browsers-first-scan-eight", "browsers-none",
            "browsers-failed", "browsers-failed-worst", "browsers-idle-eight", "browsers-idle-one", "browsers-idle-zero",
            "browsers-tabs", "browsers-tabs-ask", "browsers-tabs-denied", "browsers-tabs-firefox", "browsers-tabs-timeout",
            "browsers-tabs-worst", "browsers-panel", "browsers-panel-running", "browsers-panel-worst"]),
        (.window(.loginItems), ["login-items", "login-items-pending", "login-items-undo", "login-items-empty", "login-items-worst",
            "login-items-reading"]),
        (.window(.duplicates), ["duplicates", "duplicates-none", "duplicates-modal", "duplicates-family", "duplicates-confirm",
            "duplicates-moving", "duplicates-done", "duplicates-idle", "duplicates-scanning", "duplicates-empty", "duplicates-empty-blocked",
            "duplicates-worst", "duplicates-worst-modal"]),
        (.window(.projects), ["projects", "projects-part", "projects-worktrees", "projects-confirm", "projects-modal",
            "projects-worktree-modal", "projects-sleeping", "projects-idle", "projects-scanning", "projects-empty", "projects-worst"]),
        (.window(.docker), ["docker", "docker-many", "docker-idle", "docker-down", "docker-cleaning", "docker-done"]),
        (.view("SearchModalView"), ["search-results", "search-actions", "search-confirm", "search-none"]),
        (.view("ProcessDetailClustersView"), ["process-detail-chrome", "process-detail-chrome-open", "process-detail-code-cpu",
            "process-detail-safari", "process-detail-ended", "process-detail-protected", "process-detail-fold", "process-detail-session",
            "process-detail-drag", "process-detail-drag-refused", "process-detail-cpu-worst"]),
        (.view("ScanAutomaticallyCard"), ["scan-auto-card-weekly", "scan-auto-card-off", "scan-auto-card-monthly",
            "scan-auto-card-missed", "scan-auto-card-power", "scan-auto-card-failed", "scan-auto-card-running",
            "scan-auto-card-notifications-off", "scan-auto-card-desktop", "scan-auto-card-narrow"]),
        (.view("PermissionWelcomeStep"), ["permission-warnings-welcome", "permissions-intro"]),
        (.view("PermissionGuideView"), ["permissions-fda", "permissions-finder"]),
        (.settings(.permissions), ["permissions-settings", "settings-permissions", "settings-permissions-busy",
            "settings-permissions-observed", "settings-permissions-notifications"]),
        (.settings(.clean), ["settings-clean", "settings-kept", "settings-clean-trash", "settings-clean-busy", "settings-kept-empty",
            "settings-kept-unavailable"]),
        (.settings(.updates), ["settings-updates", "settings-updates-ready", "settings-updates-checking"]),
        (.settings(.about), ["settings-about"]),
        (.settings(.general), ["settings-general", "settings-general-login-off", "settings-general-shortcut",
            "settings-general-recording", "settings-general-keypad", "settings-general-shortcut-set", "settings-panes",
            "settings-general-approval"]),
        (.settings(.alerts), ["settings-alerts-widest", "settings-alerts", "settings-alerts-denied", "settings-alerts-allowed"]),
        (.settings(.menuBar), ["settings-menu-bar", "settings-menu-bar-numbers", "settings-menu-bar-warn", "settings-menu-bar-wide"]),
        (.settings(.monitor), ["settings-monitor"]),
        (.settings(.agents), ["settings-agents"]),
        (.view("MenuBarCloseNoticeView"), ["menu-bar-close-notice"]),
        (.view("MenuBarToastView"), ["menu-bar-toasts"]),
        (.popover, ["popover-calm", "popover-warning", "popover-short", "popover-first-open"]),
        (.view("PopoverSearchPage"), ["popover-search-typing", "popover-search-one", "popover-search-none", "popover-search-worst",
            "popover-search-waiting", "popover-search-refused", "popover-search-unmeasured", "popover-search-left",
            "popover-search-short"]),
        (.specimen(["MenuBarItemState"]), ["menu-bar-item-logo", "menu-bar-item-numbers"]),
        (.specimen(["ConfirmDialogCard"]), ["blocks-confirm-dialogs"]),
        (.specimen(["LookReadingCard", "LookPageHeader", "LookRangeControl", "LookChip",
                    "LookStateIcon"]), [
            "blocks-gallery"]),
        (.specimen(["LookReadingCard"]), ["blocks-gallery-waiting"]),
        (.specimen(["LookTable"]), ["blocks-table"]),
        (.specimen(["ActionToast"]), ["blocks-toast"]),
        (.specimen(["AgentLogoStack", "StatsRowIconView"]), ["blocks-logos"]),
        (.specimen(["SidebarRow", "SidebarSearchButton"]), ["blocks-sidebar"]),
        (.specimen(["LookPageToolbar", "LookIconButton", "LookRangeControl", "LookSince"]), ["blocks-toolbar"]),
        (.specimen(["LookFloatingNotice", "ActionToast"]), ["blocks-notice"]),
        (.specimen(["LookButton", "LookIconButton", "LookTickBox", "LookBar"]), ["blocks-surfaces"]),
        (.specimen(["LookLaneChart"]), ["blocks-lanes", "blocks-lanes-worst"]),
        (.specimen(["LookSteppedBar", "LookLegend"]), ["blocks-bar", "blocks-bar-worst"]),
        (.specimen(["LookRingHub"]), ["blocks-hub", "blocks-hub-worst"]),
        (.specimen(["LookKindChips", "LookRecognitionSlot"]), ["blocks-large-files",
            "blocks-large-files-worst"]),
        (.specimen(["LookProfileAvatar"]), ["blocks-avatar"]),
        (.specimen(["LookQuitLine"]), ["blocks-quit-line"]),
        (.specimen(["GlyphImage"]), ["blocks-broom"]),
        (.specimen(["LookTable"]), ["blocks-process-count"]),
        (.specimen(["SidebarRowFace"]), ["blocks-sidebar-smart-clean"]),
        // The widget board, behind `WidgetBoardSwitch` (development builds only).
        (.view("BoardView"), ["board", "board-first-scan", "board-first-scan-ask", "board-scanning", "board-cleaning", "board-worst",
                              "board-scan-failed", "board-reason-worst"]),
        (.view("BoardReasonPopoverView"), ["board-scan-failed", "board-reason-worst"]),
        (.view("BoardCPUPopoverView"), ["board-cpu"]),
        (.view("BoardScanAskView"), ["board-first-scan-ask"]),
        (.view("BoardMemoryPopoverView"), ["board-memory", "board-memory-worst"]),
        (.specimen(["BoardTile", "BoardStrip", "BoardRingGlyph"]), ["blocks-board-tiles"]),
        (.view("BoardDiskSheetView"), ["board-disk", "board-disk-never", "board-disk-group", "board-disk-not-measured", "board-disk-worst",
                                       "board-disk-measuring", "board-disk-failed", "board-disk-held",
                                       "board-disk-after-clean"]),
        (.view("BoardReviewSheetView"), ["board-review", "board-review-kept", "board-review-worst", "board-review-never", "board-review-nothing", "board-empty-trash",
                                         "board-review-after-clean", "board-review-items", "board-review-items-worst",
                                         "board-review-items-models", "board-review-held", "board-review-scanning",
                                         "board-review-from-disk"]),
        (.view("BoardLargeFilesSheetView"), ["board-large-files", "board-large-files-moved", "board-large-files-never", "board-large-files-scanning",
                                             "board-large-files-none", "board-large-files-failed", "board-large-files-more",
                                             "board-large-files-from-disk"]),
        (.view("BoardDuplicatesSheetView"), ["board-duplicates", "board-duplicates-moved", "board-duplicates-skipped", "board-duplicates-family",
                                             "board-duplicates-more", "board-duplicates-never", "board-duplicates-scanning", "board-duplicates-none",
                                             "board-duplicates-blocked", "board-duplicates-failed"]),
        (.view("BoardProjectsSheetView"), ["board-projects", "board-projects-confirm", "board-projects-confirm-for-good", "board-projects-cleaned", "board-projects-freed",
                                           "board-projects-sleeping", "board-projects-worktree", "board-projects-worktrees-off", "board-projects-never",
                                           "board-projects-scanning", "board-projects-empty", "board-projects-failed", "board-projects-more"]),
        (.view("BoardDockerSheetView"), ["board-docker", "board-docker-removing", "board-docker-done", "board-docker-not-running",
                                         "board-docker-first", "board-docker-empty", "board-docker-failed", "board-docker-more"]),
        (.view("BoardBrowsersSheetView"), ["board-browsers", "board-browsers-held", "board-browsers-cleaned", "board-browsers-perm",
                                           "board-browsers-first", "board-browsers-scanning", "board-browsers-empty", "board-browsers-none",
                                           "board-browsers-failed", "board-browsers-worst", "board-browsers-extensions", "board-browsers-tabs",
                                           "board-browsers-tabs-ask"]),
        (.view("BoardApplicationsSheetView"), ["board-applications", "board-applications-blocked", "board-applications-many",
                                               "board-applications-calculating", "board-applications-first", "board-applications-empty",
                                               "board-applications-failed", "board-applications-waiting", "board-applications-no-match",
                                               "board-applications-no-homebrew", "board-applications-quit-refused", "board-applications-updating",
                                               "board-applications-updates", "board-applications-uninstall", "board-applications-uninstall-running",
                                               "board-applications-uninstalled", "board-applications-report"]),
        (.view("BoardProcessesSheetHost"), ["board-processes", "board-processes-memory", "board-processes-first", "board-processes-unavailable",
                                            "board-processes-nomatch", "board-processes-worst"]),
        (.view("BoardProcessesLevelView"), ["board-processes-detail", "board-processes-detail-memory", "board-processes-session",
                                            "board-processes-fold", "board-processes-refused", "board-processes-ended"]),
        (.view("BoardEditTopBar"), ["board-edit", "board-edit-reset"]),
        (.view("BoardResultSheetView"), ["board-result", "board-result-clean", "board-result-trash", "board-result-worst",
                                          "board-result-stayed-open"]),
    ])

    private static func table(_ rows: [(SceneSurface, [String])]) -> [String: SceneSurface] {
        var table: [String: SceneSurface] = [:]
        for (surface, scenes) in rows {
            for scene in scenes { table[scene] = surface }
        }
        return table
    }
}

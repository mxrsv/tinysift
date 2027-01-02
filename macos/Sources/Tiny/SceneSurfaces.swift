import Foundation

/// What each `--snapshot` scene draws (spec 2026-12-05-snapshot-scenes-follow-app, R3). Plain code, outside `TINY_SNAPSHOTS`, so the
/// logic checks compile it: a scene that draws a page the sidebar does not list, or a Settings section the
/// window does not list fails `SceneSurfaceTests`; `scripts/check-scene-views.py` fails a `.view` or `.specimen` type nothing in the app
/// reaches; the snapshot binary's `--check-scenes` fails a scene with no entry here, or an entry that names no scene;
/// `scripts/check-scene-list.py` fails a scene named twice here (the second row would replace the first) or one scenes.sh never renders.
/// Why: scenes of retired screens kept rendering green and were read as the app.
enum SceneSurface: Equatable {
    /// A page of the main window, as the sidebar opens it.
    case window(AppState.Screen)
    /// The menu bar popover.
    case popover
    /// A section of Settings, on the main window's tab.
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
        (.view("SearchPanelView"), ["search-panel", "search-panel-app", "search-panel-actions", "search-panel-uninstall", "search-panel-none",
            "search-panel-many", "search-panel-goal", "search-panel-goal-short", "search-panel-find"]),
                        (.view("PermissionGuideView"), ["permissions-fda", "permissions-fda-observed", "permissions-fda-reopen",
                                                        "permissions-finder"]),
        (.settings(.permissions), ["permissions-settings", "settings-permissions", "settings-permissions-busy",
            "settings-permissions-observed", "settings-permissions-notifications"]),
        (.settings(.clean), ["settings-clean", "settings-kept", "settings-clean-trash", "settings-clean-busy", "settings-clean-schedule",
            "settings-clean-schedule-denied", "settings-clean-low-space", "settings-kept-empty",
            "settings-kept-unavailable"]),
        (.settings(.updates), ["settings-updates", "settings-updates-ready", "settings-updates-checking"]),
        (.settings(.about), ["settings-about"]),
        (.settings(.general), ["settings-general", "settings-general-login-off", "settings-general-shortcut",
            "settings-general-recording", "settings-general-keypad", "settings-general-shortcut-set",
            "settings-general-approval"]),
        (.settings(.alerts), ["settings-alerts-widest", "settings-alerts", "settings-alerts-denied", "settings-alerts-allowed", "settings-search"]),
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
                        (.specimen(["ActionToast"]), ["blocks-toast"]),
        (.specimen(["AgentLogoStack", "StatsRowIconView"]), ["blocks-logos"]),
                        (.specimen(["LookFloatingNotice", "ActionToast"]), ["blocks-notice"]),
        (.specimen(["LookButton", "LookIconButton", "LookTickBox", "LookBar"]), ["blocks-surfaces"]),
                                        (.specimen(["GlyphImage"]), ["blocks-broom"]),
        // The board's Agents sheet.
        (.view("AgentsSheetView"), ["agents-sheet", "agents-sheet-empty", "agents-sheet-off", "agents-sheet-waiting",
            "agents-sheet-offer", "agents-sheet-limit", "agents-sheet-unavailable", "agents-sheet-worst"]),
        // An agent session's popover: under a session line of the Agents sheet.
        (.view("BoardSessionPopoverView"), ["board-session-popover-worst", "agents-sheet-session-popover"]),
                        // The widget board: the main window.
        // A scene that draws a popover over the board names the popover's view, its own row below.
        (.view("BoardView"), ["board", "board-apps", "board-apps-worst", "board-monitor", "board-monitor-worst",
                                "board-first-scan", "board-scanning", "board-cleaning", "board-last-scan", "board-running", "board-ready", "board-freed", "board-worst",
                                "board-trash-empty", "board-trash-access", "board-flight", "board-waiting-tiles", "board-whats-new"]),
        (.view("BoardEverythingSheetView"), ["board-everything", "board-everything-scanning", "board-everything-stopped", "board-everything-ask"]),
        (.view("BoardFindSpaceSheetView"), ["board-find-space", "board-find-space-finding", "board-find-space-reached", "board-find-space-short",
                                            "board-find-space-done"]),
        (.view("BoardFindSpaceContinue"), ["board-find-space-continue"]),
        (.view("BoardReasonPopoverView"), ["board-scan-failed", "board-reason-worst"]),
        (.view("BoardCPUPopoverView"), ["board-cpu", "board-cpu-moment"]),
        (.view("BoardPortsPopoverView"), ["board-ports", "board-ports-worst"]),
        (.view("BoardBatteryPopoverView"), ["board-battery", "board-battery-waiting", "board-battery-unplugged"]),
        (.view("BoardNetworkPopoverView"), ["board-network"]),
        (.view("BoardHeatPopoverView"), ["board-heat"]),
        (.view("WhatsNewPanelView"), ["board-whats-new-panel"]),
        (.view("BoardClaudeWaitPopoverView"), ["board-claude-wait"]),
        (.view("BoardMemoryPopoverView"), ["board-memory", "board-memory-worst", "board-memory-growth"]),
        (.specimen(["BoardTile", "BoardStrip", "BoardRingGlyph"]), ["blocks-board-tiles"]),
        (.view("BoardDiskSheetView"), ["board-disk", "board-disk-never", "board-disk-group", "board-disk-folder",
                                       "board-disk-not-measured", "board-disk-worst", "board-disk-measuring", "board-disk-failed",
                                       "board-disk-held", "board-disk-after-clean", "board-disk-system", "board-disk-applications", "board-disk-macos",
                                       "board-disk-changed", "board-disk-changed-first"]),
        (.view("BoardReviewSheetView"), ["board-review", "board-review-kept", "board-review-worst", "board-review-never", "board-review-nothing", "board-empty-trash", "board-empty-trash-unread",
                                         "board-clean-tick", "board-clean-ticked", "board-clean-ticked-apps",
                                         "board-review-after-clean", "board-review-past-cleans", "board-review-items", "board-review-items-worst",
                                         "board-review-items-models", "board-review-build-output", "board-review-build-output-open",
                                         "board-review-build-output-clean", "board-review-held", "board-review-scanning", "board-review-rescanning", "board-review-cleaning",
                                         "board-review-from-disk", "board-review-ask", "board-review-folder", "board-review-unread",
                                         "board-review-unread-open",
                                         "board-review-held-caches", "board-review-held-quitting", "board-review-held-only",
                                         "board-review-goal", "board-review-open-apps", "board-review-open-apps-added", "board-review-open-apps-many",
                                         "board-review-open-apps-all", "board-review-locked", "board-review-found-more", "board-review-found-more-open",
                                         "board-review-app-caches", "board-review-no-containers", "board-review-offline-apps",
                                         "board-waiting", "board-waiting-next"]),
        (.view("GuidedCardView"), ["onboarding-welcome", "onboarding-scan", "onboarding-clean", "onboarding-share", "onboarding-access",
                                   "onboarding-access-reopen", "onboarding-access-note"]),
        (.view("BoardLargeFilesSheetView"), ["board-large-files", "board-large-files-moved", "board-large-files-never", "board-large-files-scanning",
                                             "board-large-files-rescanning",
                                             "board-large-files-none", "board-large-files-failed", "board-large-files-more",
                                             "board-large-files-from-disk", "board-large-files-emptied"]),
        (.view("BoardLargeFilesLeftOutView"), ["board-large-files-left-out"]),
        (.view("BoardDuplicatesSheetView"), ["board-duplicates", "board-duplicates-moved", "board-duplicates-skipped", "board-duplicates-family",
                                             "board-duplicates-more", "board-duplicates-never", "board-duplicates-scanning", "board-duplicates-none",
                                             "board-duplicates-blocked", "board-duplicates-failed", "board-waiting-footer",
                                             "board-waiting-stop"]),
        (.view("BoardProjectsSheetView"), ["board-projects", "board-projects-confirm", "board-projects-confirm-for-good", "board-projects-cleaned", "board-projects-freed",
                                           "board-projects-sleeping", "board-projects-worktree", "board-projects-worktrees-off", "board-projects-never",
                                           "board-projects-kept", "board-projects-kept-scanning",
                                           "board-projects-scanning", "board-projects-empty", "board-projects-failed", "board-projects-more",
                                           "board-projects-move", "board-projects-moved", "board-projects-empty-trash", "board-projects-reasons"]),
        (.view("BoardCleanHistorySheetView"), ["board-clean-history"]),
        (.view("BoardInterruptedSheetView"), ["board-interrupted"]),
        (.view("BoardLoginItemsSheetView"), ["board-login-items", "board-login-items-undo", "board-login-items-pending",
            "board-login-items-locked", "board-login-items-reading", "board-login-items-empty", "board-login-items-failed",
            "board-login-items-worst"]),
        (.view("BoardDockerSheetView"), ["board-docker", "board-docker-removing", "board-docker-done", "board-docker-not-running",
                                         "board-docker-first", "board-docker-empty", "board-docker-failed", "board-docker-more"]),
        (.view("BoardBrowsersSheetView"), ["board-browsers", "board-browsers-held", "board-browsers-cleaned", "board-browsers-perm", "board-browsers-locked",
                                           "board-browsers-first", "board-browsers-scanning", "board-browsers-empty", "board-browsers-none",
                                           "board-browsers-failed", "board-browsers-worst", "board-browsers-extensions", "board-browsers-tabs",
                                           "board-browsers-tabs-ask"]),
        (.view("BoardApplicationsSheetView"), ["board-applications", "board-applications-blocked", "board-applications-many",
                                               "board-applications-calculating", "board-applications-first", "board-applications-empty",
                                               "board-applications-failed", "board-applications-waiting", "board-applications-no-match",
                                               "board-applications-no-homebrew", "board-applications-quit-refused", "board-applications-updating",
                                               "board-applications-updates", "board-applications-uninstall", "board-applications-uninstall-running",
                                               "board-applications-uninstall-named", "board-applications-uninstalled",
                                               "board-applications-report", "board-applications-leftovers"]),
        (.view("BoardProcessesSheetHost"), ["board-processes", "board-processes-memory", "board-processes-first", "board-processes-unavailable",
                                            "board-processes-nomatch", "board-processes-worst"]),
        (.view("BoardProcessesLevelView"), ["board-processes-detail", "board-processes-detail-memory", "board-processes-session",
                                            "board-processes-fold", "board-processes-refused", "board-processes-ended"]),
        (.view("BoardEditTopBar"), ["board-edit", "board-edit-reset"]),
        (.view("BoardResultSheetView"), ["board-result", "board-result-clean", "board-result-trash", "board-result-older", "board-result-worst",
                                          "board-result-stayed-open", "board-result-unread", "board-result-low-space",
                                          "board-result-low-space-on", "board-result-low-space-off", "board-result-put-back"]),
        (.view("BoardPutBackSheetView"), ["board-put-back", "board-put-back-after", "board-put-back-many", "board-put-back-past"]),
    ])

    private static func table(_ rows: [(SceneSurface, [String])]) -> [String: SceneSurface] {
        var table: [String: SceneSurface] = [:]
        for (surface, scenes) in rows {
            for scene in scenes { table[scene] = surface }
        }
        return table
    }
}

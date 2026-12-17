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
                                                                                                                        (.view("SearchModalView"), ["search-results", "search-actions", "search-confirm", "search-none"]),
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
                        (.specimen(["ActionToast"]), ["blocks-toast"]),
        (.specimen(["AgentLogoStack", "StatsRowIconView"]), ["blocks-logos"]),
                        (.specimen(["LookFloatingNotice", "ActionToast"]), ["blocks-notice"]),
        (.specimen(["LookButton", "LookIconButton", "LookTickBox", "LookBar"]), ["blocks-surfaces"]),
                                        (.specimen(["GlyphImage"]), ["blocks-broom"]),
                        // The widget board: the main window.
        (.view("BoardView"), ["board", "board-first-scan", "board-first-scan-ask", "board-scanning", "board-cleaning", "board-worst",
                              "board-scan-failed", "board-reason-worst"]),
        (.view("BoardReasonPopoverView"), ["board-scan-failed", "board-reason-worst"]),
        (.view("BoardCPUPopoverView"), ["board-cpu"]),
        (.view("BoardScanAskView"), ["board-first-scan-ask"]),
        (.view("BoardMemoryPopoverView"), ["board-memory", "board-memory-worst"]),
        (.specimen(["BoardTile", "BoardStrip", "BoardRingGlyph"]), ["blocks-board-tiles"]),
        (.view("BoardDiskSheetView"), ["board-disk", "board-disk-never", "board-disk-group", "board-disk-not-measured", "board-disk-worst",
                                       "board-disk-measuring", "board-disk-failed", "board-disk-held"]),
        (.view("BoardReviewSheetView"), ["board-review", "board-review-kept", "board-review-worst", "board-review-never", "board-review-nothing", "board-empty-trash",
                                         "board-review-after-clean", "board-review-items", "board-review-items-worst",
                                         "board-review-items-models", "board-review-held", "board-review-scanning"]),
        (.view("BoardResultSheetView"), ["board-result", "board-result-clean", "board-result-trash", "board-result-worst"]),
    ])

    private static func table(_ rows: [(SceneSurface, [String])]) -> [String: SceneSurface] {
        var table: [String: SceneSurface] = [:]
        for (surface, scenes) in rows {
            for scene in scenes { table[scene] = surface }
        }
        return table
    }
}

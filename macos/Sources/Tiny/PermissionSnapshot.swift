#if TINY_SNAPSHOTS
import AppKit
import ServiceManagement
import SwiftUI
import TinyEngine

/// A login item that is on, off or waiting for the person's approval in System Settings, and changes nothing.
private struct SnapshotLoginItem: LoginItem {
    let status: SMAppService.Status
    init(on: Bool) { status = on ? .enabled : .notRegistered }
    init(status: SMAppService.Status) { self.status = status }
    func register() throws {}
    func unregister() throws {}
}

/// The `permissions-*` scenes: both guides and Settings over fixed
/// observations and display engines. Nothing probes macOS, writes the real defaults or opens System Settings.
extension Main {
    static let permissionScenes: Set<SnapshotScene> = [.permissionsFullDisk, .permissionsFullDiskObserved, .permissionsFullDiskReopen,
                                                       .permissionsFinder, .permissionsSettings]

    static let settingsScenes: Set<SnapshotScene> = [.settingsPermissions, .settingsPermissionsBusy, .settingsClean, .settingsUpdates, .settingsAbout, .settingsKept,
        .settingsCleanTrash, .settingsCleanBusy, .settingsCleanSchedule, .settingsCleanScheduleDenied, .settingsCleanLowSpace, .settingsUpdatesReady, .settingsUpdatesChecking,
        .settingsPermissionsObserved, .settingsKeptEmpty, .settingsKeptUnavailable, .settingsGeneral, .settingsGeneralLoginOff, .settingsGeneralShortcut, .settingsGeneralRecording, .settingsGeneralKeypad, .settingsGeneralShortcutSet, .settingsMenuBar, .settingsMenuBarNumbers, .settingsMenuBarWarn, .settingsMenuBarWide, .settingsMonitor, .settingsAgents,
        .settingsAlerts, .settingsAlertsDenied, .settingsAlertsAllowed, .settingsAlertsWidest, .settingsPermissionsNotifications,
        // Look v2 region settings
        .settingsGeneralApproval, .settingsSearch]

    /// The real Settings surface over isolated preferences and display-only engines. No scan is needed to inspect rules.
    @MainActor static func renderSettings(_ scene: SnapshotScene, minimum: Bool, long: Bool, markers: URL, to url: URL) async throws {
        let domain = "tinysift-snapshot-settings-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }
        let probes = scene == .settingsPermissionsObserved ? PermissionProbes(
            fullDiskAccess: { .observed(PermissionCopy.fullDiskObserved("~/Library/Safari")) },
            finderAutomation: { .observed(PermissionCopy.finderObserved) }) : fixedProbes(for: .permissionsSettings)
        let permissions = PermissionsState(defaults: defaults, probes: probes, open: { _ in true })
        await permissions.refresh().value
        let actions = ActionState(terminate: { _, _ in .alreadyExited }, quitApp: { _ in .alreadyExited },
                                  marker: InFlightMarker(directory: markers))
        var rules = ReviewFixture.rules()
        if long {
            rules += (1...8).map { index in
                FfiProtectionRule(id: "long-\(index)",
                                  path: "\(ReviewFixture.home)/Developer/a-project-with-a-long-descriptive-name/archive-\(index)/preserved-build-output/node_modules",
                                  scope: .directory, pathExists: false)
            }
        }
        let protection: DisplayCleanEngine.Protection = scene == .settingsKeptUnavailable ? .failsAfterFirstRead
            : .rules(scene == .settingsKeptEmpty ? [] : rules)
        let clean = CleanState(engine: DisplayCleanEngine(protection: protection), actions: actions, defaults: defaults)
        let showsRules = [.settingsKept, .settingsKeptEmpty, .settingsKeptUnavailable].contains(scene)
        if showsRules { await clean.loadProtection(rebuildingPreview: false)?.value }
        if scene == .settingsKeptUnavailable { await clean.loadProtection(rebuildingPreview: false)?.value }
        if scene == .settingsCleanTrash { clean.setTrashesRebuilt(true) }
        let tracked = UUID()
        if scene == .settingsCleanBusy || scene == .settingsUpdatesChecking || scene == .settingsPermissionsBusy {
            guard actions.beginTracked(tracked, summary: "Synthetic operation for a Settings capture") else {
                throw NSError(domain: "TinySnapshot", code: 1, userInfo: [NSLocalizedDescriptionKey: "Could not create fixture mutation guard"])
            }
        }
        defer { if actions.isRunning { actions.endTracked(tracked) } }
        let updater = scene == .settingsUpdatesReady || scene == .settingsUpdatesChecking
            ? AppUpdater.snapshotState(automatic: true, checking: scene == .settingsUpdatesChecking) : AppUpdater()
        let section: SettingsSection = switch scene {
        case .settingsClean, .settingsCleanSchedule, .settingsCleanScheduleDenied, .settingsCleanLowSpace, .settingsKept, .settingsCleanTrash, .settingsCleanBusy, .settingsKeptEmpty, .settingsKeptUnavailable: .clean
        case .settingsUpdates, .settingsUpdatesReady, .settingsUpdatesChecking: .updates
        case .settingsAbout: .about
        case .settingsGeneral, .settingsGeneralApproval, .settingsGeneralLoginOff, .settingsGeneralShortcut, .settingsGeneralRecording, .settingsGeneralKeypad, .settingsGeneralShortcutSet: .general
        case .settingsMenuBar, .settingsMenuBarNumbers, .settingsMenuBarWarn, .settingsMenuBarWide: .menuBar
        case .settingsMonitor: .monitor
        case .settingsAgents: .agents
        case .settingsAlerts, .settingsAlertsDenied, .settingsAlertsAllowed, .settingsAlertsWidest, .settingsSearch: .alerts
        default: .permissions
        }
        // General shows its login rows only with a login item; the scene gives it one that is on. `-login-off` gives it one
        // that is off, which leaves the menu-bar-only switch on and unable to change: every state of the switch on one page.
        let shortcutScene = scene == .settingsGeneralShortcut || scene == .settingsGeneralRecording || scene == .settingsGeneralShortcutSet
        let loginItem = scene == .settingsGeneral || shortcutScene ? LaunchAtLogin(item: SnapshotLoginItem(on: true))
            : scene == .settingsGeneralLoginOff ? LaunchAtLogin(item: SnapshotLoginItem(on: false))
            // macOS lists the login item and waits for the person to allow it (map cell Settings General / Permission): the warning row.
            : scene == .settingsGeneralApproval ? LaunchAtLogin(item: SnapshotLoginItem(status: .requiresApproval)) : nil
        // Agents reads Claude Code's setup from a state: both tools on, and Claude Code ready for its limits to be turned on.
        let agents = AppState(cleanDefaults: defaults, limitReader: { AgentLimitReads(claudeSetup: .available(statusLine: true), tools: $0) })
        await agents.refreshLimits()
        // A 494 GB disk, as the board's scenes have: the two disk notices say their levels in its free space.
        agents.settings.startupDiskBytes = 494_384_795_648
        let alerts = try await alertMonitor(for: scene, settings: agents.settings)
        let live = menuBarLive(for: scene, settings: agents.settings)
        let shortcut = shortcutController(for: scene, settings: agents.settings)
        // The schedule on, its last scan yesterday: every row of `Scan automatically`, over the scene's own store.
        let scanStore = ScheduledScanStore(defaults: defaults)
        if scene == .settingsCleanSchedule || scene == .settingsCleanScheduleDenied {
            agents.settings.scanSchedule = .weekly
            agents.settings.scanHour = 12
            scanStore.lastRunAt = Date(timeIntervalSinceNow: -24 * 60 * 60)
        }
        // `When space runs low` with its level row, as a release draws it; every other scene keeps the switch's own answer.
        if scene == .settingsCleanLowSpace {
            LowSpaceCleanSwitch.override = false
            agents.settings.lowSpaceAction = .ask
        }
        defer { if scene == .settingsCleanLowSpace { LowSpaceCleanSwitch.override = nil } }
        let view = SettingsView(permissions: permissions, clean: clean, updater: updater, initialSection: section,
                                initialProtectionPanel: showsRules ? .rules : .none, launchAtLogin: loginItem,
                                scanStore: scanStore, query: scene == .settingsSearch ? "disk" : "", freeSpace: { 62_400_000_000 }, whatsNew: .latest)
            .environment(\.reviewHome, ReviewFixture.home)
            .environment(\.appSettings, agents.settings).environment(\.agentLimitsControl, agents)
            .environment(\.alertMonitor, alerts).environment(\.menuBarLive, live).environment(\.globalShortcut, shortcut)
        // The main window on its Settings tab (D282), at the board's own size or the window's least. A long page scrolls.
        let least = NSSize(width: WindowLayout.minimumWidth, height: WindowLayout.minimumHeight)
        let own = BoardLayout.defaultWindow
        try await renderInTitledWindow(BoardView(content: BoardFixture.busy(), openSearch: {}, page: AnyView(view))
                                            .ignoresSafeArea(.container, edges: .top).environment(\.colorScheme, .dark),
                                       size: minimum ? least : NSSize(width: own.width, height: own.height), to: url, pageScrolls: true)
        print("Rendered \(scene.rawValue) with synthetic state and no scan to \(url.path)")
    }

    /// Settings › Menu Bar over fixed readings (the approved mock's): the first open (`Logo`, none on), Numbers with CPU and RAM
    /// (the cap full), the same at warning, and Network with Free disk at their widest. The Preview takes the menu bar's appearance
    /// from the scene's (`-light`). Every other settings scene gets the same live values, which only Menu Bar reads.
    @MainActor private static func menuBarLive(for scene: SnapshotScene, settings: AppSettings) -> MenuBarLiveReadings {
        let data = scene == .settingsMenuBarWarn ? 1 : scene == .settingsMenuBarWide ? 3 : 0
        switch scene {
        case .settingsMenuBarNumbers, .settingsMenuBarWarn: settings.chooseMenuBarStyle(.numbers, hasBattery: true)
        case .settingsMenuBarWide:
            settings.menuBarStyle = .numbers
            settings.menuBarReadingsOn = [.network, .freeDisk]
        default: break
        }
        return MenuBarLiveReadings(hasBattery: true, values: { $0.map { MenuBarReadingFixture.value($0, data) } },
                                   diskAlmostFull: scene == .settingsMenuBarWarn, menuBarLight: snapshotAppearance == .aqua)
    }

    /// Settings › General's `Global shortcut` over a fake registrar: `-shortcut` has ⌃⌥Space set and ⌘A refused in words, `-recording`
    /// waits for keys, `-keypad` has ⌃⌥ keypad Enter set, `-shortcut-set` has ⌥⌘T set and is not recording (the clear button shows). Nothing
    /// is registered with the system.
    @MainActor private static func shortcutController(for scene: SnapshotScene, settings: AppSettings) -> GlobalShortcutController? {
        guard scene == .settingsGeneralShortcut || scene == .settingsGeneralRecording || scene == .settingsGeneralKeypad
            || scene == .settingsGeneralShortcutSet else { return nil }
        let registrar = FakeHotKeyRegistrar()
        let controller = GlobalShortcutController(settings: settings, registrar: registrar)
        if scene == .settingsGeneralShortcutSet {
            // ⌥⌘T, as the mock draws it (key code 17 is T).
            settings.globalShortcut = KeyShortcut(keyCode: 17, modifiers: [.option, .command])
            controller.start()
            return controller
        }
        // `-keypad`: ⌃⌥ with the keypad's Enter, a key whose layout character is a control character.
        if scene == .settingsGeneralKeypad {
            settings.globalShortcut = KeyShortcut(keyCode: 76, modifiers: [.control, .option])
            controller.start()
            return controller
        }
        settings.globalShortcut = KeyShortcut(keyCode: 49, modifiers: [.control, .option])
        controller.start()
        controller.beginRecording()
        if scene == .settingsGeneralShortcut {
            registrar.refused = [KeyShortcut(keyCode: 0, modifiers: [.command])]
            controller.handle(keyCode: 0, modifiers: [.command])
        }
        return controller
    }

    /// Settings › Alerts with a fake notifier (UG-A6: a scene never asks the real centre): macOS not asked yet, notifications turned
    /// off, or allowed with the CPU alert also on at 85%. The other settings scenes get the alerts too, so the sidebar lists Alerts as
    /// a development build does; only the release build has none.
    @MainActor private static func alertMonitor(for scene: SnapshotScene, settings: AppSettings) async throws -> AlertMonitor {
        let status: NotificationPermission = switch scene {
        case .settingsAlertsDenied, .settingsCleanScheduleDenied: .turnedOff
        case .settingsAlertsAllowed, .settingsCleanLowSpace: .allowed
        default: .notAsked
        }
        let alerts = AlertMonitor(settings: settings, notifier: FakeNotifier(status: status))
        if scene == .settingsAlertsAllowed {
            settings.alertsNotifying = settings.alertsNotifying.union([.cpuMaxed])
            alerts.setLevel(.cpuMaxed, 85)
        }
        // `-widest`: every level at the top of its range, the widest text the control shows (99% used, 50% left, 99%, 100 GB).
        if scene == .settingsAlertsWidest {
            for kind in AlertKind.allCases { if let spec = kind.level { alerts.setLevel(kind, spec.range.upperBound) } }
        }
        await alerts.refreshPermission()
        guard alerts.permission == status else {
            throw NSError(domain: "TinySnapshot", code: 2, userInfo: [NSLocalizedDescriptionKey: "The fake notifier did not report \(status)"])
        }
        return alerts
    }

    @MainActor static func renderPermissions(_ scene: SnapshotScene, markers: URL, to url: URL) async throws {
        let domain = "tinysift-snapshot-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }
        let permissions = PermissionsState(defaults: defaults, probes: fixedProbes(for: scene), open: { _ in true })
        await permissions.refresh().value
        let actions = ActionState(terminate: { _, _ in .alreadyExited }, quitApp: { _ in .alreadyExited },
                                  marker: InFlightMarker(directory: markers))
        let size: NSSize
        switch scene {
        case .permissionsFullDisk, .permissionsFinder:
            let kind: PermissionKind = scene == .permissionsFinder ? .finderAutomation : .fullDiskAccess
            size = NSSize(width: 540, height: kind == .finderAutomation ? 720 : 400)
            permissions.showGuide(kind)
            try await render(PermissionGuideView(permissions: permissions, kind: kind).background(Theme.tile), size: size, to: url)
        case .permissionsFullDiskObserved:
            // Access observed in a guide opened from Settings, which keeps no scan: Done. A guide `Allow Full Disk Access` opened closes
            // here and its scan runs (B10).
            size = NSSize(width: 540, height: 260)
            permissions.showGuide(.fullDiskAccess, host: .settings)
            await permissions.refresh([.fullDiskAccess]).value
            try await render(PermissionGuideView(permissions: permissions, kind: .fullDiskAccess).background(Theme.tile), size: size, to: url)
        case .permissionsFullDiskReopen:
            size = NSSize(width: 540, height: 400)
            permissions.allowAccess(thenScan: .boardSmartClean)
            try await render(PermissionGuideView(permissions: permissions, kind: .fullDiskAccess, initialReturned: true)
                .background(Theme.tile), size: size, to: url)
        case .permissionsSettings:
            size = NSSize(width: 560, height: 520)
            let clean = CleanState(engine: DisplayCleanEngine(protection: .rules([])), actions: actions, defaults: cleanDefaults)
            try await render(PermissionsSettingsView(permissions: permissions, clean: clean), size: size, to: url)
        default:
            throw NSError(domain: "Tiny", code: 13, userInfo: [NSLocalizedDescriptionKey: "\(scene.rawValue) is not a permission scene"])
        }
        print("Rendered the \(scene.rawValue) scene (\(Int(size.width)) × \(Int(size.height))) to \(url.path)")
    }

    /// Fixed answers, so the scene shows the state it names on any Mac: Full Disk Access blocked and Finder not yet
    /// asked, except the Finder scenes, where macOS reports it off.
    private static func fixedProbes(for scene: SnapshotScene) -> PermissionProbes {
        let finderOff = scene == .permissionsFinder || scene == .permissionsSettings
        let fdaObserved = scene == .permissionsFullDiskObserved
        return PermissionProbes(
            fullDiskAccess: { fdaObserved ? .observed(PermissionCopy.fullDiskObserved("~/Library/Safari"))
                : .blocked(PermissionCopy.fullDiskBlocked("~/Library/Safari")) },
            finderAutomation: { finderOff ? .blocked(PermissionCopy.finderBlocked) : .notVerified(PermissionCopy.finderNotAsked) })
    }
}

#endif

import AppKit
import Combine
import ServiceManagement
import Sparkle
import SwiftUI
import TinyEngine

/// Sparkle owns discovery, download, signature verification, installation and its UI. The app listens to its delegates only to
/// keep `mark`, the box at the end of the sidebar's rail.
@MainActor final class AppUpdater: NSObject, ObservableObject, SPUUpdaterDelegate, SPUStandardUserDriverDelegate {
    @Published private(set) var canCheckForUpdates = false
    @Published private(set) var isAvailable = false
    @Published private(set) var automaticallyChecksForUpdates = false
    @Published private(set) var mark = UpdateMark.none
    private var controller: SPUStandardUpdaterController?
    private var tracker: UpdateTracker?
    private static let recordKey = "updateRecord"

    func start() {
        guard controller == nil else { return }
        #if TINY_SNAPSHOTS
        if startFake() { return }
        #endif
        let info = Bundle.main.infoDictionary ?? [:]
        // Source builds have no feed. Never contact a placeholder or production feed by default.
        guard Self.isConfigured(info) else {
            if info["SUFeedURL"] != nil || info["SUPublicEDKey"] != nil {
                NSLog("TinySift: updates disabled because the feed or public key is invalid.")
            }
            return
        }
        let controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: self)
        do {
            try controller.updater.start()
        } catch {
            NSLog("TinySift: updates unavailable: %@", error.localizedDescription)
            return
        }
        self.controller = controller
        controller.updater.publisher(for: \.canCheckForUpdates)
            .assign(to: &$canCheckForUpdates)
        controller.updater.publisher(for: \.automaticallyChecksForUpdates)
            .assign(to: &$automaticallyChecksForUpdates)
        let saved = UserDefaults.standard.data(forKey: Self.recordKey).flatMap { try? JSONDecoder().decode(UpdateRecord.self, from: $0) }
        tracker = UpdateTracker(record: saved ?? UpdateRecord(), build: info["CFBundleVersion"] as? String ?? "",
                                display: info["CFBundleShortVersionString"] as? String ?? "", isNewer: { Self.isNewer($0, than: $1) })
        mark = tracker?.mark ?? .none
        isAvailable = true
    }

    /// Sparkle's own window: the menu's and Settings' Check for Updates…, and the rail's blue box, which brings back the update
    /// Sparkle found (UF2, UF6).
    func checkForUpdates() {
        #if TINY_SNAPSHOTS
        // No Sparkle here: the click plays the install's outcome, so the box visibly answers during an eye check.
        if fake { fakeCheck(); return }
        #endif
        guard canCheckForUpdates else { return }
        controller?.checkForUpdates(nil)
    }

    /// Sparkle owns persistence and its first-run opt-in. Only an explicit Settings change writes this property.
    func setAutomaticallyChecksForUpdates(_ enabled: Bool) {
        guard let controller, enabled != automaticallyChecksForUpdates else { return }
        controller.updater.automaticallyChecksForUpdates = enabled
    }

    static func isConfigured(_ info: [String: Any]) -> Bool {
        guard let feed = info["SUFeedURL"] as? String,
              !feed.contains(where: { $0.isWhitespace }),
              let url = URLComponents(string: feed), url.scheme == "https",
              let host = url.host, !host.isEmpty, url.user == nil, url.password == nil,
              url.fragment == nil,
              let publicKey = info["SUPublicEDKey"] as? String,
              Data(base64Encoded: publicKey)?.count == 32 else { return false }
        return true
    }

    private static func isNewer(_ candidate: String, than running: String) -> Bool {
        SUStandardVersionComparator.default.compareVersion(candidate, toVersion: running) == .orderedDescending
    }

    private func change(_ step: (inout UpdateTracker) -> Void) {
        guard var tracker else { return }
        step(&tracker)
        self.tracker = tracker
        mark = tracker.mark
        if let data = try? JSONEncoder().encode(tracker.record) { UserDefaults.standard.set(data, forKey: Self.recordKey) }
    }

    // MARK: Sparkle's answers

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        change { $0.found(build: item.versionString, display: item.displayVersionString) }
    }

    /// A newer item Sparkle will not offer (skipped, or not for this macOS) is not "up to date": the rail then shows nothing.
    func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: any Error) {
        let latest = (error as NSError).userInfo[SPULatestAppcastItemFoundKey] as? SUAppcastItem
        if let latest, let tracker, Self.isNewer(latest.versionString, than: tracker.build) {
            change { $0.skipped() }
        } else {
            change { $0.notFound() }
        }
    }

    func updater(_ updater: SPUUpdater, userDidMake choice: SPUUserUpdateChoice, forUpdate updateItem: SUAppcastItem,
                 state: SPUUserUpdateState) {
        if choice == .skip { change { $0.skipped() } }
    }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: (any Error)?) {
        change { $0.cycleFinished(failed: error != nil) }
    }

    // MARK: Gentle reminders (UF5)

    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }

    /// Sparkle shows a scheduled find while the app is frontmost; in the background only the rail's box appears.
    nonisolated func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem,
                                                                         andInImmediateFocus immediateFocus: Bool) -> Bool {
        MainActor.assumeIsolated { NSApp.isActive }
    }

    /// Sparkle requires this once the delegate shows a scheduled find itself; `didFindValidUpdate` has already set the blue box.
    nonisolated func standardUserDriverWillHandleShowingUpdate(_ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem,
                                                               state: SPUUserUpdateState) {}

    #if TINY_SNAPSHOTS
    /// `-TinyFakeUpdate available|up-to-date|checking|failed` on a development build: the rail's box without Sparkle or a feed,
    /// so the real window can be looked at (UF13). Any click on the box then spins and answers "up to date" after a moment.
    private var fake = false

    private func startFake() -> Bool {
        let marks: [String: UpdateMark] = ["available": .available("0.8.0"), "up-to-date": .upToDate(Self.runningDisplay),
                                           "checking": .checking, "failed": .failed]
        guard let value = UserDefaults.standard.string(forKey: "TinyFakeUpdate"), let fakeMark = marks[value] else { return false }
        fake = true
        mark = fakeMark
        isAvailable = true
        canCheckForUpdates = true
        return true
    }

    private func fakeCheck() {
        mark = .checking
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            self?.mark = .upToDate(Self.runningDisplay)
        }
    }

    private static var runningDisplay: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.7.3" }

    /// Visual fixture only: no controller, preference writes or network activity.
    static func snapshotState(automatic: Bool, checking: Bool = false, mark: UpdateMark = .none) -> AppUpdater {
        let updater = AppUpdater()
        updater.isAvailable = true
        updater.automaticallyChecksForUpdates = automatic
        updater.canCheckForUpdates = !checking
        updater.mark = mark
        return updater
    }
    #endif
}

/// Sparkle requests normal AppKit termination before replacing the running app.
/// Refusing it here protects both update installs and ordinary Quit during a mutation.
@MainActor final class TinyAppDelegate: NSObject, NSApplicationDelegate {
    let state: AppState
    let updater = AppUpdater()
    /// Gives every window the Appearance choice (GN2).
    let windowAppearance: WindowAppearance
    /// GN1: set at a login launch that hides the window; cleared by whatever opens it, so no hook shows it before that.
    private(set) var hidesMainWindowAtLaunch = false
#if !TINY_LOGIC_CHECKS
    /// The status item, the record behind it, and the window closing into the menu bar instead of ending the app's presence.
    /// `scripts/test-native.sh` compiles the delegate as logic, without the popover's screens, so it leaves these out.
    let machine: MachineRecorder
    let launchAtLogin = LaunchAtLogin()
    private(set) var menuBar: MenuBarController?
    /// The menu bar's number styles' values, and the timer behind them (task 15 draws them); runs only while a style shows CPU, RAM or
    /// Network.
    private(set) var menuBarReadings: MenuBarReadingsSource?
    /// The scene's window may exist before the controller does; whichever comes second hands it over.
    private weak var mainWindow: NSWindow?
    private var openWindowAction: () -> Void = {}
    private var recording: Task<Void, Never>?
    private var didRegisterOpenWindow = false
    /// Settings › Alerts (`AlertsSwitch`): made with the delegate, before the app finishes launching, so a notification click that
    /// launched TinySift reaches it. `nil` with the switch off.
    private(set) var alerts: AlertMonitor?
    /// GN3: the global shortcut that shows and hides the popover, registered with the system from launch.
    private(set) var globalShortcut: GlobalShortcutController?
    /// CA2: the scheduled scan; it reads only and starts the same scan the user's own button starts.
    private var scheduledScan: ScheduledScan?
    private var lowSpace: LowSpaceWatch?
    private var keepAwake: KeepAwake?
    /// The daily disk measurement (D314).
    private var diskMeasure: DiskMeasureSchedule?
#endif

    override init() {
        // Before anything this launch writes a key: whether the app was ever opened here.
        let domain = Bundle.main.bundleIdentifier.flatMap { UserDefaults.standard.persistentDomain(forName: $0) } ?? [:]
        let fresh = GuidedClean.isFreshInstall(storedKeys: Set(domain.keys))
        let engine = Engine()
        let settings = AppSettings(automaticLook: .automatic(systemHasGlass: LookMaterial.systemHasGlass))
#if TINY_LOGIC_CHECKS
        state = AppState(engine: engine, claudeServer: .live, settings: settings)
#else
        state = AppState(engine: engine, releaseServices: .live, claudeServer: .live, settings: settings)
#endif
        ConfirmDialog.settings = state.settings
        if fresh { state.guided.go(to: .welcome) }
        windowAppearance = WindowAppearance()
        // RM4: the app's own runs write their report; checks and scenes build their own states and write none.
        state.clean.runRecorder.store = CleanRunReportStore.standard()
        for page in state.pageCleanStates { page.runRecorder.store = state.clean.runRecorder.store }
        state.largeFiles.runRecorder.store = CleanRunReportStore.standard()
        // The same for the file of past cleans: a scene's state must never prune the person's own.
        Task { [putBack = state.putBack] in await putBack.followSwitch() }
        state.actions.keepReserve()
        if let store = DiskBreakdownStore.standard() { state.breakdown.keep(in: store) }
        if let store = DiskGrowthStore.standard() { state.breakdown.keepHistory(in: store) }
#if !TINY_LOGIC_CHECKS
        // Never from the checks' binary: it would read and write the person's own lists.
        if let store = KeptListStore.standard() { state.keepLists(in: store) }
        state.keepMemory()
#if TINY_SNAPSHOTS
        // `launch-tiles.log` times one tab a launch: this opens on the tab it times.
        if let page = ProcessInfo.processInfo.environment["TINY_BOARD_PAGE"].flatMap(BoardPage.init(rawValue:)) { state.boardPage = page }
#endif
#endif
        // The total cleaned on tinysift.app: release builds only, while the Clean setting is on.
        let cleanedTotal = CleanStatsReporter(isOn: { [settings = state.settings] in settings.addsToCleanedTotal })
        state.clean.runFreed = { cleanedTotal.report(freedBytes: $0, isUpperBound: $1) }
        // Anonymous usage: release builds only, once the person turned it on.
        state.shareUsage(with: UsageSharing(defaults: .standard, isOn: { [settings = state.settings] in settings.sharesUsage }))
#if !TINY_LOGIC_CHECKS
        machine = MachineRecorder(engine: engine, dayStore: LookDayRecordStore.standard(), daySaveEvery: 5)
#endif
        super.init()
        state.windowHeldHidden = { [weak self] in self?.hidesMainWindowAtLaunch ?? false }
#if !TINY_LOGIC_CHECKS
        if fresh { state.whatsNew.putAway() }
        if state.alertsOn { makeAlerts() }
        // Login Items lists TinySift's own Open at login item with the switch Settings › General shows.
        state.loginItems.ownItem = launchAtLogin
#endif
    }

    init(state: AppState) {
        self.state = state
        windowAppearance = WindowAppearance()
#if !TINY_LOGIC_CHECKS
        machine = MachineRecorder(engine: Engine(), dayStore: LookDayRecordStore.standard(), daySaveEvery: 5)
#endif
        super.init()
    }

    /// Before any window draws: Full Disk Access is read once (R6). Here rather than in
    /// `init`, which checks build without launching.
    func applicationWillFinishLaunching(_ notification: Notification) {
        state.permissions.beginLaunch()
    }

    /// The app is active again, also on the way back from System Settings: both permissions are read again (R9).
    func applicationDidBecomeActive(_ notification: Notification) {
        state.permissions.refreshOnActivation()
        DevBuildLabel.showOnDock()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
#if !TINY_LOGIC_CHECKS
        // First line: the opening event is not readable anywhere earlier, and it is gone once the app has finished launching.
        beginLaunch(event: NSAppleEventManager.shared().currentAppleEvent)
#endif
        DevBuildLabel.showOnDock()
        updater.start()
        state.observeSleep()
        // Defer background app/brew update checks past initial launch so startup UI and first-frame sampling stay responsive.
        Task { @MainActor [weak state] in
            try? await Task.sleep(for: .seconds(15), tolerance: .seconds(3))
            state?.startAppUpdates()
        }
        // The scan `Allow Full Disk Access` asked for, when macOS quit and reopened TinySift with access granted (R7, FX4); never behind a
        // login launch that keeps the window hidden (GN1). Taken either way, so it runs at most once.
        let resumed = !hidesMainWindowAtLaunch ? state.guided.takeResume() : nil
        if let scan = state.permissions.takePendingScan(), !hidesMainWindowAtLaunch {
            state.resumeScan(scan)
        } else if resumed == .access, !state.guidedHasAccess {
            // Still without access: its card again. With it, the board.
            state.guided.go(to: .access)
        }
        // The window starts as on screen, so its first showing is not a change `AppState.visible` tells.
        if state.visible { state.usageOpened() }
#if !TINY_LOGIC_CHECKS
        startMenuBar()
#endif
    }

#if !TINY_LOGIC_CHECKS
    /// GN1. A login launch with `Open in the menu bar only at login` on keeps every window off screen (ordered out, never
    /// closed: the window's view registers the menu bar's `openWindow`, and a close spends the one-time
    /// notice). Any other launch shows the window, and turns the Dock icon on if `Main.main` started without it.
    private func beginLaunch(event: NSAppleEventDescriptor?) {
        let origin = LaunchOrigin(event: event)
        let setting = state.settings.menuBarOnlyAtLogin
        let loginItemEnabled = SMAppService.mainApp.status == .enabled
        let shows = LaunchPresentation.showsWindow(origin: origin, menuBarOnlyAtLogin: setting, loginItemEnabled: loginItemEnabled)
        let windows = NSApp.windows
        LaunchLog.shared.begin(event: event, origin: origin, setting: setting, loginItemEnabled: loginItemEnabled, hidden: !shows, windows: windows,
                               registered: { [weak self] in self?.registration ?? "unknown" })
        if shows {
            if NSApp.activationPolicy() != .regular {
                NSApp.setActivationPolicy(DockPresence.policy(mainWindowOpen: true))
                NSApp.activate()
            }
            return
        }
        hidesMainWindowAtLaunch = true
        // `Main.main` asked for a process born without a Dock icon; where that did not take, the icon goes here.
        if NSApp.activationPolicy() == .regular { NSApp.setActivationPolicy(DockPresence.policy(mainWindowOpen: false)) }
        state.visible = false
        for window in windows { window.orderOut(nil) }
        LaunchLog.shared.note("didFinishLaunching", windows.first)
    }

    /// Whether the menu bar's `Open TinySift` and `Settings…` have the window's action to call yet.
    private var registration: String { "openWindow=\(didRegisterOpenWindow)" }

    /// Any way of opening the window ends the hiding.
    func mainWindowWillShow() { hidesMainWindowAtLaunch = false }

    private func startMenuBar() {
        let actions = PopoverActions(
            openApp: { [weak self] id in
                self?.state.showBoard()
                self?.state.openFromPopover(id)
                self?.menuBar?.openMainWindow()
            },
            openWindow: { [weak self] in self?.menuBar?.openMainWindow() },
            quitApp: { [weak self] group in self?.quitFromPopover(group) },
            openSettings: { [weak self] in self?.openSettings() },
            openTarget: { [weak self] target in
                self?.state.showBoard()
                self?.state.openFromPopoverBoard(target)
                self?.menuBar?.openMainWindow()
            })
        let placement = PopoverPlacement()
        let popoverContent = NSHostingController(rootView: MenuBarPopover(state: state, recorder: machine, actions: actions, placement: placement)
            .environment(\.appSettings, state.settings))
        // The popover's size is set before each show (`willShowOn`), never by the content: the content's size counts the safe area AppKit
        // adds again, and it reached the popover only once it was on screen (`MenuBarBoardSize.popoverContentSize`). Without a size
        // AppKit places a popover of its own default size (320 × 320, or 10 × 10 with `hasFullSizeContent`) under the item.
        popoverContent.sizingOptions = []
        let controller = MenuBarController(recorder: machine, settings: state.settings, content: popoverContent)
        controller.willShowOn = { [weak self] screen in
            placement.visibleHeight = screen?.visibleFrame.height
            // The rows the last sample listed, sessions left out as the table leaves them; none yet (a first open) keeps a full
            // table's room.
            let groups = self.map { ResourceTable.withoutSessions($0.state.groups, sessions: $0.state.agentSessions) } ?? []
            placement.rows = groups.isEmpty ? nil : groups.count
            return placement.contentSize
        }
        // Closing the window hides it like covering it: no sampling, and the next show starts the chart again.
        controller.onMainWindowClose = { [weak self] in
            self?.state.visible = false
            self?.state.mainWindowClosed()
        }
        controller.onPopoverOpenChange = { [weak self] open in self?.state.popoverOpen = open }
        controller.menuActions = menuActions()
        controller.holdsWindowHidden = { [weak self] in self?.hidesMainWindowAtLaunch ?? false }
        controller.onOpenMainWindow = { [weak self] in self?.mainWindowWillShow() }
        controller.onToastOpen = { [weak self] kind in self?.openAlert(kind) }
        controller.toastPlace = { kind in kind == .lowSpace ? LowSpaceStore().place.words : kind.target.place }
        windowAppearance.statusItemWindow = { [weak controller] in controller?.statusItemWindow }
        windowAppearance.onChange = { [weak controller] in controller?.appearance = $0 }
        controller.appearance = windowAppearance.current
        state.readsAgents = true
        state.machine = machine
        machine.onTick = { [weak state] in state?.appHistoryTick() }
        state.startStatsBackground()
        // Login Items' count shows in the sidebar before the page opens (spec 2026-12-08-sidebar-figures, S2); the read runs off the main actor.
        state.loginItems.readIfNeeded()
        startAlerts()
        startGlobalShortcut()
        startScheduledScan()
        startLowSpaceWatch()
        let awake = KeepAwake(isWanted: { [state] in state.holdsMacAwake })
        awake.start()
        keepAwake = awake
        let measure = DiskMeasureSchedule(state: state, power: SystemPowerSource())
        measure.start()
        diskMeasure = measure
        controller.setMainWindow(mainWindow)
        controller.openWindowAction = openWindowAction
        menuBar = controller
        let readings = MenuBarReadingsSource(settings: state.settings, recorder: machine, state: state)
        readings.start()
        menuBarReadings = readings
        controller.readings = readings
        windowAppearance.applyToAll()
        recording = Task { [machine] in await machine.run() }
    }

    /// The alerts' notifier and its click (UG-A6, UG-A7). Nothing here asks macOS for permission (AL5).
    private func makeAlerts() {
        let alerts = AlertMonitor(settings: state.settings, notifier: SystemNotifier.make(), runOutStore: RunOutEpisodeStore(defaults: .standard),
                                    scanStore: ScheduledScanStore(), firedStore: FiredEpisodeStore(defaults: .standard))
        alerts.onOpen = { [weak self] kind in self?.openAlert(kind) }
        alerts.onToast = { [weak self] toast in self?.menuBar?.showToast(toast) }
        alerts.onSwitchesChange = { [weak self] in self?.state.syncStatsBackground() }
        state.alerts = alerts
        self.alerts = alerts
    }

    /// Each reading the record takes goes to the alerts, window open or not (AL6).
    private func startAlerts() {
        guard let alerts else { return }
        machine.onSample = { [weak self, weak alerts] in
            guard let self, let alerts else { return }
            let now = Date()
            let readings = state.alertReadings(usage: machine.latest, disk: machine.disk, at: now)
            Task { await alerts.evaluate(readings, at: now) }
        }
        // AL1: the user's own scans and cleans can end the scan alert's episode, never start it.
        alerts.followCleanResults(of: state.clean)
        Task { await alerts.refreshPermission() }
    }

    /// GN3: the stored shortcut is registered now, and follows the Settings row and Reset from here on.
    private func startGlobalShortcut() {
        let shortcut = GlobalShortcutController(settings: state.settings, registrar: CarbonHotKeyRegistrar())
        shortcut.onPress = { [weak self] in self?.menuBar?.togglePopoverFromShortcut() }
        shortcut.start()
        globalShortcut = shortcut
    }

    /// CA2: looks shortly after launch, so a scan missed while the app was off runs at this start, then every few minutes. Its figure goes
    /// to the scan alert when the app has alerts; a figure that is only an upper bound proves no level and is not reported.
    private func startScheduledScan() {
        let scan = ScheduledScan(settings: state.settings, state: state, power: SystemPowerSource(), store: ScheduledScanStore())
        let state = state
        scan.onFinished = { [weak alerts] found in
            await state.scheduledScanFinished(sayFound: {
                guard found.isUpperBound != true else { return }
                await alerts?.scheduledScanFinished(bytes: found.bytes, isLowerBound: found.isLowerBound, found: found.found)
            }, say: { await alerts?.scheduledCleanFinished($0) })
        }
        scan.start()
        scheduledScan = scan
    }

    /// `When space runs low`: the free space is the background record's, read about once a minute whether a window is open or not.
    private func startLowSpaceWatch() {
        let state = state, store = LowSpaceStore()
        let watch = LowSpaceWatch(settings: state.settings, state: state, store: store, free: { state.freeSpaceLastRead })
        watch.onFinished = { [weak alerts] found in
            await state.lowSpaceScanFinished(found) { notice in
                store.place = notice.place
                return await alerts?.lowSpaceNoticed(notice) ?? false
            }
        }
        watch.start()
        lowSpace = watch
    }

    /// A clicked notification or toast opens the window on its alert's place, also while TinySift has no window and no Dock icon (UG-A7).
    /// That place is the board's sheet or popover, or the menu bar popover for a limit (menubar-toasts T2, T16).
    private func openAlert(_ kind: AlertKind) {
        guard kind != .lowSpace else {
            openAlertWindow { state.openLowSpaceNotice(LowSpaceStore().place) }
            return
        }
        let target = kind.target
        if target == .menuBarPopover {
            menuBar?.showPopoverForAlert()
            return
        }
        openAlertWindow { state.openAlertTarget(target) }
    }

    private func openAlertWindow(_ open: () -> Void) {
        state.showBoard()
        open()
        mainWindowWillShow()
        menuBar?.openMainWindow()
    }

    /// The popover's `Quit <app>` (UG-PO8): the window's request through the shared `ActionState`, its question standing above the
    /// popover, and its result line in the popover. Nothing is sent before the answer; Cancel sends nothing. While another question is
    /// up, the window's or the popover's own, nothing opens (`PopoverAppQuit.quit`).
    private func quitFromPopover(_ group: AppGroup) {
        let state = state, actions = state.actions
        let confirm: ((ActionRequest) -> Void)? = menuBar.map { menuBar in
            { request in
                menuBar.confirm(request.copy) { response in
                    if state.popoverQuit?.request == request.id {
                        state.popoverQuit?.answered = response == .confirm
                        if response == .cancel { state.popoverQuit = nil }
                    }
                    ConfirmDialog.finish(response, request: request, actions: actions)
                }
            }
        }
        state.popoverQuit = PopoverAppQuit.quit(AppQuit.resolve(group), visit: state.popoverVisit, actions: actions,
                                                dialogFree: ConfirmDialog.isFree, confirm: confirm)
    }

    /// The right-click menu (menu bar v2 RC2): each item reaches an action the app already has.
    private func menuActions() -> MenuBarMenuActions {
        MenuBarMenuActions(
            willOpen: { [weak self] in self?.launchAtLogin.refresh() },
            opensAtLogin: { [weak self] in self?.launchAtLogin.isOn ?? false },
            canCheckForUpdates: { [weak self] in self?.updater.canCheckForUpdates ?? false },
            waitingUpdate: { [weak self] in
                if case .available(let version)? = self?.updater.mark { version } else { nil }
            },
            choose: { [weak self] item in self?.chooseMenuItem(item) })
    }

    private func chooseMenuItem(_ item: MenuBarMenuItem) {
        switch item {
        case .openApp: menuBar?.openMainWindow()
        case .smartClean:
            // Clean opens without scanning (RC4).
            state.showBoard()
            state.openCleanReview()
            menuBar?.openMainWindow()
        case .settings: openSettings()
        case .openAtLogin: toggleOpenAtLogin()
        case .checkForUpdates: updater.checkForUpdates()
        case .reportProblem:
            Task { [state] in await ProblemReport.open(permissions: state.permissions) }
        case .quit: NSApp.terminate(nil)
        }
    }

    /// Settings in front even while the app has no window and no Dock icon (RC3): the main window on its Settings tab.
    func openSettings(_ section: SettingsSection? = nil) {
        state.showSettings(section)
        menuBar?.openMainWindow()
    }

    /// RC5: a login item waiting for approval goes to System Settings; a change that fails shows its words in Settings › General.
    private func toggleOpenAtLogin() {
        if launchAtLogin.needsApproval {
            SMAppService.openSystemSettingsLoginItems()
            return
        }
        launchAtLogin.set(!launchAtLogin.isOn)
        if launchAtLogin.failure != nil { openSettings(.general) }
    }

    func openWindowActionAppeared(_ action: @escaping () -> Void) {
        openWindowAction = action
        didRegisterOpenWindow = true
        menuBar?.openWindowAction = action
    }

    func mainWindowAppeared(_ window: NSWindow?) {
        mainWindow = window
        menuBar?.setMainWindow(window)
    }

    /// The main window meets its view: synchronously, before any frame, it takes the dark appearance (DS91) and, at a hidden
    /// login launch, is ordered out. It is checked again on the next turn, in case SwiftUI orders it front after this.
    func mainWindowArrived(_ window: NSWindow) {
        windowAppearance.apply(to: window)
        LaunchLog.shared.mainWindowAppeared()
        guard hidesMainWindowAtLaunch else { return }
        window.orderOut(nil)
        LaunchLog.shared.note("mainWindowArrived", window)
        DispatchQueue.main.async { [weak self, weak window] in
            guard let self, let window, hidesMainWindowAtLaunch else { return }
            window.orderOut(nil)
            LaunchLog.shared.note("mainWindowArrived+1", window)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            mainWindowWillShow()
            menuBar?.openMainWindow()
        }
        return true
    }
#endif

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard state.actions.isRunning else { return .terminateNow }
        state.actions.post(ActionNotice(tone: .warning,
            text: "An operation is still running. Wait for it to finish, then try quitting or installing the update again."))
        return .terminateCancel
    }
}

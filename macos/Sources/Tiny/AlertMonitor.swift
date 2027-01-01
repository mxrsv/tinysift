import Foundation
import Observation

/// Settings › Alerts at work (AL1–AL8, with
/// UG-A1, UG-A6, UG-A7): it reads the switches and levels from the settings store, keeps the episodes, asks macOS for permission only
/// when the user acts (AL5) and posts through its `Notifier`. The app makes one, behind `AlertsSwitch`, and feeds it the record's
/// readings on every tick, window open or not (AL6).
@MainActor @Observable
final class AlertMonitor {
    let settings: AppSettings
    /// What macOS last said; read at start, when Settings shows, and before a notification goes out.
    private(set) var permission = NotificationPermission.notAsked
    /// AL5: alerts that start on and fired while macOS had not been asked. Their warning in the app offers `Turn on notifications`
    /// while this holds any and macOS still has not been asked (`needsTurnOn`).
    private(set) var firedUnasked: Set<AlertKind> = []
    /// The run-out episodes that have fired and not ended, posted or not (UG-A3): the Agents dot is amber while one holds (FU71).
    private(set) var runOutsFired: [RunOutEpisode] = []
    @ObservationIgnored let notifier: any Notifier
    @ObservationIgnored private var episodes = AlertEpisodes()
    /// Where fired run-out episodes outlive a relaunch; `nil` keeps them in memory only (checks and scenes).
    @ObservationIgnored private let runOutStore: RunOutEpisodeStore?
    @ObservationIgnored private var restored = false
    /// Where the scan alert's episode outlives a relaunch (CA2); `nil` keeps it in memory only.
    @ObservationIgnored private let scanStore: ScheduledScanStore?
    /// Where every fired episode outlives a relaunch while the toasts are on (menubar-toasts T6); `nil` keeps them in memory only.
    @ObservationIgnored private let firedStore: FiredEpisodeStore?
    @ObservationIgnored private var lastFired = FiredEpisodes()
    @ObservationIgnored private var scanRestored = false
    /// Clean's phase when `followCleanResults` last looked.
    @ObservationIgnored private var cleanPhase = CleanState.Phase.idle
    /// Told when any `Notify` switch changes, so the background reads follow the switches (UG-A4, UG-A5).
    @ObservationIgnored var onSwitchesChange: @MainActor () -> Void = {}
    /// Told the alert of a clicked notification; the app opens the window on its page (UG-A7).
    @ObservationIgnored var onOpen: @MainActor (AlertKind) -> Void = { _ in }
    /// Told each toast an alert drops under the menu bar item (spec menubar-toasts); the menu bar shows it.
    @ObservationIgnored var onToast: @MainActor (MenuBarToast) -> Void = { _ in }

    /// The clock quiet hours are read by.
    @ObservationIgnored private let now: () -> Date

    init(settings: AppSettings, notifier: any Notifier, runOutStore: RunOutEpisodeStore? = nil, scanStore: ScheduledScanStore? = nil,
         firedStore: FiredEpisodeStore? = nil, now: @escaping () -> Date = Date.init) {
        self.settings = settings
        self.notifier = notifier
        self.runOutStore = runOutStore
        self.scanStore = scanStore
        self.firedStore = firedStore
        self.now = now
        notifier.onOpen = { [weak self] kind in self?.onOpen(kind) }
        observeSwitches()
    }

    /// The `Turn on notifications` button belongs beside a warning (AL5, FU73): an alert that starts on has fired unseen.
    var needsTurnOn: Bool { permission == .notAsked && !firedUnasked.isEmpty }

    func notifies(_ kind: AlertKind) -> Bool { settings.alertsNotifying.contains(kind) }

    /// Every alert drops a toast, whatever its `Notify` (menubar-toasts T3), unless Settings › Alerts turns the toasts off.
    var toasts: Bool { settings.alertToasts }

    /// Turning the toasts off forgets the scan's episode when its Notify is off too, as turning that Notify off does.
    func setToasts(_ on: Bool) {
        settings.alertToasts = on
        if !on { forgetUnwatchedScan() }
    }

    private func forgetUnwatchedScan() {
        guard !watched.contains(.scheduledScan) else { return }
        restoreScanEpisode()
        episodes.forgetScan()
        scanStore?.alertFired = false
    }

    /// Settings were imported: what the switches do when pressed here. `asks` when the file turned an alert or the schedule on.
    func imported(asks: Bool) async {
        forgetUnwatchedScan()
        guard asks else { return }
        await refreshPermission()
        if permission == .notAsked { await turnOnNotifications() }
    }

    /// The alerts whose episodes run: those that notify, and every alert while the toasts are on (T3).
    private var watched: Set<AlertKind> { toasts ? Set(AlertKind.allCases) : settings.alertsNotifying }

    func level(_ kind: AlertKind) -> Int? { settings.alertLevels[kind] }

    func refreshPermission() async { permission = await notifier.permission() }

    /// AL5: turning a `Notify` switch on asks macOS then, if it has not been asked; turning it off never asks.
    func setNotifies(_ kind: AlertKind, _ on: Bool) async {
        let current = settings.alertsNotifying
        settings.alertsNotifying = on ? current.union([kind]) : current.subtracting([kind])
        if !on, kind == .scheduledScan { forgetUnwatchedScan() }
        guard on else { return }
        await refreshPermission()
        if permission == .notAsked { await turnOnNotifications() }
    }

    /// `Scan automatically`, from Settings › Clean or Smart Clean's sheet. The scan's `Notify` starts on, so turning the schedule on is the
    /// press that asks macOS (AL5): the switch alone never would, and the notice would go nowhere without a word (release 0.17 B14).
    func setScanSchedule(_ schedule: ScanSchedule) async {
        settings.scanSchedule = schedule
        guard schedule != .off, notifies(.scheduledScan) else { return }
        await refreshPermission()
        if permission == .notAsked { await turnOnNotifications() }
    }

    /// An alert's level and its limits: over its warning (S6).
    func levelSpec(_ kind: AlertKind) -> AlertLevel? { settings.warningLevels.alertSpec(for: kind) }

    func setLevel(_ kind: AlertKind, _ value: Int) {
        guard let spec = levelSpec(kind) else { return }
        var levels = settings.alertLevels
        levels[kind] = spec.clamped(value)
        settings.alertLevels = levels
    }

    /// AL5's `Turn on notifications`: macOS shows its prompt on this press only.
    func turnOnNotifications() async {
        permission = await notifier.requestPermission()
        if permission != .notAsked { firedUnasked = [] }
    }

    func openSystemSettings() { notifier.openSystemSettings() }

    /// One tick of the record: the episodes move, and each notice they call for is posted if macOS allows it (AL3, AL4). Without
    /// permission nothing is posted, the episode still counts, and an alert that starts on is remembered for `Turn on notifications`.
    func evaluate(_ readings: AlertReadings, at now: Date) async {
        // Before the restore: episodes kept from the last launch were told under this tuning.
        episodes.tuning = settings.alertTuning
        if !restored {
            restored = true
            episodes.restore(runOutStore?.load(at: now) ?? [], at: now)
            if toasts, let firedStore { episodes.restore(fired: firedStore.load(), at: now) }
        }
        let notices = episodes.evaluate(readings, on: watched, levels: settings.alertLevels, at: now)
        let fired = episodes.runOutsFired
        if fired != runOutsFired {
            runOutsFired = fired
            runOutStore?.save(fired)
        }
        let all = episodes.fired
        if toasts, all != lastFired {
            lastFired = all
            firedStore?.save(all)
        }
        await deliver(notices)
    }

    /// CA2: a scheduled scan finished with `bytes` ready to clean, of `found` in all. Once per episode at the alert's level (AL3), through
    /// the same permission rules as every alert (AL5); the click opens Smart Clean (AL1).
    func scheduledScanFinished(bytes: UInt64, isLowerBound: Bool, found: CleanFound? = nil) async {
        restoreScanEpisode()
        let kind = AlertKind.scheduledScan
        let level = settings.alertLevels[kind] ?? kind.level?.standard ?? 0
        let notice = episodes.scanFinished(bytes: bytes, isLowerBound: isLowerBound, found: found, on: watched.contains(kind), levelGB: level)
        scanStore?.alertFired = episodes.scanFired
        await deliver(notice.map { [$0] } ?? [])
    }

    /// The schedule cleaned by itself: said whatever the alert's level, since files moved, and still under its Notify switch.
    func scheduledCleanFinished(_ words: String) async {
        guard watched.contains(.scheduledScan) else { return }
        await deliver([AlertCopy.scheduledCleanNotice(words)])
    }

    /// `When space runs low` has something to say. The choice in Settings › Clean is its switch. False: macOS shows no notification,
    /// or the alerts are paused or in quiet hours, so the app has to say it.
    func lowSpaceNoticed(_ notice: LowSpaceNotice) async -> Bool {
        guard !settings.alertMute.mutes(at: now()) else { return false }
        await deliver([AlertCopy.lowSpaceNotice(notice)])
        return permission == .allowed
    }

    /// Picking a step that notifies is the press that asks macOS (AL5), as for the schedule.
    func setLowSpaceAction(_ action: LowSpaceAction) async {
        settings.lowSpaceAction = action
        guard action != .off else { return }
        await refreshPermission()
        if permission == .notAsked { await turnOnNotifications() }
    }

    /// AL1, AL3: a scan or a clean by hand left `bytes` as the figure the app shows. It can end the scan alert's episode (under the level),
    /// never fire it: only a scheduled scan notifies, so a hand scan at the level says nothing.
    func scanFigureSeen(bytes: UInt64, isLowerBound: Bool) {
        restoreScanEpisode()
        let kind = AlertKind.scheduledScan
        let level = settings.alertLevels[kind] ?? kind.level?.standard ?? 0
        _ = episodes.scanFinished(bytes: bytes, isLowerBound: isLowerBound, on: watched.contains(kind), levelGB: level, mayFire: false)
        scanStore?.alertFired = episodes.scanFired
    }

    /// Feeds the scan alert's episode from Clean's own scans and cleans: each time one ends, the figure the app then shows is seen
    /// (`scanFigureSeen`). A scheduled scan ends the same way and its figure agrees with what it reports itself.
    func followCleanResults(of clean: CleanState) {
        cleanPhase = clean.phase
        withObservationTracking {
            _ = clean.phase
        } onChange: { [weak self, weak clean] in
            Task { @MainActor in
                guard let self, let clean else { return }
                let now = clean.phase
                let busy: Set<CleanState.Phase> = [.scanning, .executing]
                if busy.contains(self.cleanPhase), !busy.contains(now), let found = clean.lastScan, found.isUpperBound != true {
                    self.scanFigureSeen(bytes: found.bytes, isLowerBound: found.isLowerBound)
                }
                self.followCleanResults(of: clean)
            }
        }
    }

    private func restoreScanEpisode() {
        guard !scanRestored else { return }
        scanRestored = true
        episodes.restoreScan(fired: scanStore?.alertFired ?? false)
    }

    /// Drops each notice's toast while the toasts are on (T3), then posts the notices of the alerts that notify if macOS allows it. A step
    /// up to critical only toasts (T13). Without permission nothing is posted, the episode still counts, and an alert that starts on is
    /// remembered for `Turn on notifications` (AL5).
    ///
    /// Paused, or in quiet hours, it does neither: the notice is dropped and its episode stands as told (S18, S23).
    private func deliver(_ all: [AlertNotice]) async {
        guard !settings.alertMute.mutes(at: now()) else { return }
        if toasts { all.compactMap(\.toast).forEach(onToast) }
        let notices = all.filter { !$0.stepUp && notifies($0.kind) }
        guard !notices.isEmpty else { return }
        await refreshPermission()
        switch permission {
        case .allowed: notices.forEach(notifier.post)
        case .notAsked: firedUnasked.formUnion(notices.map(\.kind).filter(\.notifiesByDefault))
        case .turnedOff: break
        }
    }

    private func observeSwitches() {
        withObservationTracking {
            _ = settings.alertsNotifying
            _ = settings.alertToasts
        } onChange: { [weak self] in
            Task { @MainActor in
                self?.onSwitchesChange()
                self?.observeSwitches()
            }
        }
    }
}

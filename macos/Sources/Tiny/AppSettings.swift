import Foundation
import Observation

/// `Network speed` (MO2): a rate shown in bytes or in bits per second.
enum NetworkSpeedUnit: String, CaseIterable, Sendable {
    case bytes, bits
}

/// `Look` (LG-U01): today's solid surfaces, or the system's glass on macOS 26. What a
/// window draws is `LookMaterial.resolve`, which also weighs the system and Reduce Transparency.
enum AppLook: String, CaseIterable, Sendable {
    case standard, liquidGlass

    /// What the `Look` control calls it.
    var title: String {
        switch self {
        // With glass the look nobody picked, "Default" would name the other one.
        case .standard: "Solid"
        case .liquidGlass: "Liquid Glass"
        }
    }

    /// The look while nobody has picked one (D336): the system's own from macOS 26 on, solid below it.
    static func automatic(systemHasGlass: Bool) -> Self { systemHasGlass ? .liquidGlass : .standard }
}

/// Every setting (SW2) that release 1 offers, on this Mac, over one
/// `UserDefaults`. Nothing is cached: a read always shows what is stored, a value that is missing, of the wrong type, unknown
/// or out of range reads as its default, and a write is stored at once and observed at once. A second store on the same
/// defaults sees every change. Defaults are today's behaviour, except `menuBarOnlyAtLogin` (SW3).
@MainActor @Observable
final class AppSettings {
    /// One stored key per setting. `reset()` removes exactly these but `look`, `pickedLook`, `addsToCleanedTotal`, `sharesUsage`,
    /// `asksClaudeServer`, `leftOutFolders` and `projectFolders`, and no other key (SW4, Settings spec S21).
    enum Key {
        static let menuBarOnlyAtLogin = "settings.menuBarOnlyAtLogin"
        /// What versions before D336 stored, at every first launch on macOS 26 with nobody asked, so it is not a person's choice. Only
        /// `GuidedClean.isFreshInstall` still reads it, and nothing writes it.
        static let look = "settings.look"
        /// The look a person picked (D336).
        static let pickedLook = "settings.pickedLook"
        static let refreshInterval = "settings.refreshInterval"
        static let networkUnit = "settings.networkUnit"
        static let hiddenSidebarPages = "settings.hiddenSidebarPages"
        static let agentToolsOff = "settings.agentToolsOff"
        static let asksClaudeServer = "settings.asksClaudeServer"
        static let buildOutputIdleDays = "settings.buildOutputIdleDays"
        static let addsToCleanedTotal = "settings.addsToCleanedTotal"
        static let sharesUsage = "settings.sharesUsage"
        static let startsDeletingForGood = "settings.startsDeletingForGood"
        static let alertNotify = "settings.alertNotify"
        static let alertLevels = "settings.alertLevels"
        static let alertToasts = "settings.alertToasts"
        static let menuBarStyle = "settings.menuBarStyle"
        static let menuBarReadingOrder = "settings.menuBarReadingOrder"
        static let menuBarReadingsOn = "settings.menuBarReadingsOn"
        static let globalShortcut = "settings.globalShortcut"
        static let scanSchedule = "settings.scanSchedule"
        static let scanHour = "settings.scanHour"
        static let scanNeedsPower = "settings.scanNeedsPower"
        static let scanAlsoCleans = "settings.scanAlsoCleans"
        static let lowSpaceAction = "settings.lowSpaceAction"
        static let lowSpaceLevel = "settings.lowSpaceLevelGB"
        static let smartCleanGroupsOff = "settings.smartCleanGroupsOff"
        static let leftOutFolders = "settings.leftOutFolders"
        static let alertsPaused = "settings.alertsPaused"
        static let quietHoursOn = "settings.quietHoursOn"
        static let quietHours = "settings.quietHours"
        static let alertCPUMinutes = "settings.alertCPUMinutes"
        static let alertAgainMinutes = "settings.alertAgainMinutes"
        static let alertMemoryAtWarning = "settings.alertMemoryAtWarning"
        static let warningLevels = "settings.warningLevels"
        static let processOrder = "settings.processOrder"
        static let sizeUnit = "settings.sizeUnit"
        static let projectFolders = "settings.projectFolders"
    }

    /// One default per setting.
    enum Default {
        static let menuBarOnlyAtLogin = true
        static let look = AppLook.standard
        static let refreshInterval = 2
        static let networkUnit = NetworkSpeedUnit.bytes
        static let hiddenSidebarPages = Set<AppState.Screen>()
        static let agentToolsOn = Set(AgentTool.allCases)
        static let asksClaudeServer = true
        static let buildOutputIdleDays = 7
        static let addsToCleanedTotal = true
        static let sharesUsage = false
        static let startsDeletingForGood = false
        static let menuBarStyle = MenuBarStyle.logo
        static let menuBarReadingOrder = MenuBarReading.allCases
        static let menuBarReadingsOn = Set<MenuBarReading>()
        static let globalShortcut: KeyShortcut? = nil
        static let scanSchedule = ScanSchedule.off
        static let scanHour: Int? = nil
        static let scanNeedsPower = true
        static let scanAlsoCleans = false
        static let lowSpaceAction = LowSpaceAction.off
    }

    /// The values the pickers offer; anything else stored reads as the default.
    static let refreshIntervalChoices = [1, 2, 5]
    static let buildOutputIdleDaysChoices = [7, 14, 30]
    /// Overview and Smart Clean have no sidebar switch (MO3), so they can never be hidden.
    static let neverHiddenScreens: Set<AppState.Screen> = [.overview, .smartClean]

    /// What a view reads when nothing injected the app's store: defaults in a suite of its own, thrown away with the process.
    static let unwired = AppSettings(defaults: UserDefaults(suiteName: "tinysift-unwired-settings-" + UUID().uuidString)!)

    @ObservationIgnored private let defaults: UserDefaults

    /// The look while nobody picked one. Only the running app passes the system's (`AppLook.automatic`): scenes and checks stay solid.
    @ObservationIgnored private let automaticLook: AppLook

    /// The startup disk's size, which bounds `lowSpaceLevel`. The app sets it once, before anything reads a level; nil bounds nothing.
    @ObservationIgnored var startupDiskBytes: UInt64?

    init(defaults: UserDefaults = .standard, automaticLook: AppLook = Default.look) {
        self.defaults = defaults
        self.automaticLook = automaticLook
    }

    // MARK: General

    /// GN1: with `Open at login` on, a login launch opens no window.
    var menuBarOnlyAtLogin: Bool {
        get {
            access(keyPath: \.menuBarOnlyAtLogin)
            return defaults.object(forKey: Key.menuBarOnlyAtLogin) as? Bool ?? Default.menuBarOnlyAtLogin
        }
        set { withMutation(keyPath: \.menuBarOnlyAtLogin) { defaults.set(newValue, forKey: Key.menuBarOnlyAtLogin) } }
    }

    /// LG-U13: the look every window draws in. `reset()` leaves it, like Open at login (I8): it is how the app looks, not a
    /// layout preference.
    var look: AppLook {
        get {
            access(keyPath: \.look)
            return stored(Key.pickedLook, AppLook.init(rawValue:)) ?? automaticLook
        }
        set { withMutation(keyPath: \.look) { defaults.set(newValue.rawValue, forKey: Key.pickedLook) } }
    }

    /// GN3: the key combination that shows or hides the popover from any app; `nil` (the default) is none. Stored as a key code and
    /// modifiers; a stored value without Command, Control or Option reads as none.
    var globalShortcut: KeyShortcut? {
        get {
            access(keyPath: \.globalShortcut)
            guard let stored = defaults.object(forKey: Key.globalShortcut) as? [String: Int],
                  let code = stored["keyCode"], let flags = stored["modifiers"], (0...0xFF).contains(code), flags >= 0 else { return Default.globalShortcut }
            let modifiers = ShortcutModifiers(rawValue: UInt32(truncatingIfNeeded: flags)).intersection([.command, .option, .control, .shift])
            return modifiers.holdsPrimary ? KeyShortcut(keyCode: UInt16(code), modifiers: modifiers) : Default.globalShortcut
        }
        set {
            withMutation(keyPath: \.globalShortcut) {
                if let newValue {
                    defaults.set(["keyCode": Int(newValue.keyCode), "modifiers": Int(newValue.modifiers.rawValue)], forKey: Key.globalShortcut)
                } else {
                    defaults.removeObject(forKey: Key.globalShortcut)
                }
            }
        }
    }

    // MARK: Menu bar readings (BR1, BR7, BR8)

    /// BR7: the logo alone (default) or the readings. A stored `Numbers & Graphs` reads as `Numbers` (`MenuBarStyle.init(stored:)`).
    var menuBarStyle: MenuBarStyle {
        get {
            access(keyPath: \.menuBarStyle)
            return stored(Key.menuBarStyle, MenuBarStyle.init(stored:)) ?? Default.menuBarStyle
        }
        set { withMutation(keyPath: \.menuBarStyle) { defaults.set(newValue.rawValue, forKey: Key.menuBarStyle) } }
    }

    /// Every reading, in the user's order. A reading the stored order does not know comes last, in its own order.
    var menuBarReadingOrder: [MenuBarReading] {
        get {
            access(keyPath: \.menuBarReadingOrder)
            let known = (strings(Key.menuBarReadingOrder) ?? []).compactMap(MenuBarReading.init(rawValue:))
            var seen = Set<MenuBarReading>()
            return (known + MenuBarReading.allCases).filter { seen.insert($0).inserted }
        }
        set { withMutation(keyPath: \.menuBarReadingOrder) { defaults.set(newValue.map(\.rawValue), forKey: Key.menuBarReadingOrder) } }
    }

    /// The readings switched on, two at most (SE-42): a write of more is refused, and a stored set of more reads as its first two in the
    /// order. Which reading leads is the order's, not the order they were switched on.
    var menuBarReadingsOn: Set<MenuBarReading> {
        get {
            access(keyPath: \.menuBarReadingsOn)
            let names = Set(strings(Key.menuBarReadingsOn) ?? [])
            let on = menuBarReadingOrder.filter { names.contains($0.rawValue) }
            return Set(on.prefix(MenuBarReadingsModel.limit))
        }
        set {
            guard newValue.count <= MenuBarReadingsModel.limit else { return }
            withMutation(keyPath: \.menuBarReadingsOn) { defaults.set(newValue.map(\.rawValue).sorted(), forKey: Key.menuBarReadingsOn) }
        }
    }

    /// The menu bar's rules over what is stored, for a Mac with or without a battery.
    func menuBarModel(hasBattery: Bool) -> MenuBarReadingsModel {
        MenuBarReadingsModel(style: menuBarStyle, order: menuBarReadingOrder, on: menuBarReadingsOn, hasBattery: hasBattery)
    }

    /// Chooses a style; `Numbers` with no reading on turns on the first two rows that exist here (SE-48).
    func chooseMenuBarStyle(_ style: MenuBarStyle, hasBattery: Bool) {
        let on = menuBarModel(hasBattery: hasBattery).choosing(style)
        menuBarStyle = style
        if on != menuBarReadingsOn { menuBarReadingsOn = on }
    }

    /// Switches one reading; does nothing when its switch does not work (`MenuBarReadingsModel.canSwitch`).
    func setMenuBarReading(_ reading: MenuBarReading, on: Bool, hasBattery: Bool) {
        let next = menuBarModel(hasBattery: hasBattery).switching(reading, on: on)
        if next != menuBarReadingsOn { menuBarReadingsOn = next }
    }

    // MARK: Monitor (MO1 to MO3)

    /// Seconds between live readings: 1, 2 or 5.
    var refreshInterval: Int {
        get {
            access(keyPath: \.refreshInterval)
            return stored(Key.refreshInterval, Self.refreshIntervalChoices) ?? Default.refreshInterval
        }
        set {
            guard Self.refreshIntervalChoices.contains(newValue) else { return }
            withMutation(keyPath: \.refreshInterval) { defaults.set(newValue, forKey: Key.refreshInterval) }
        }
    }

    var networkUnit: NetworkSpeedUnit {
        get {
            access(keyPath: \.networkUnit)
            return stored(Key.networkUnit, NetworkSpeedUnit.init(rawValue:)) ?? Default.networkUnit
        }
        set { withMutation(keyPath: \.networkUnit) { defaults.set(newValue.rawValue, forKey: Key.networkUnit) } }
    }

    /// Sidebar pages switched off. `neverHiddenScreens` are dropped on read and on write.
    var hiddenSidebarPages: Set<AppState.Screen> {
        get {
            access(keyPath: \.hiddenSidebarPages)
            let names = Set(strings(Key.hiddenSidebarPages) ?? [])
            return Set(AppState.Screen.allCases.filter { names.contains(Self.name($0)) }).subtracting(Self.neverHiddenScreens)
        }
        set {
            let hidden = newValue.subtracting(Self.neverHiddenScreens)
            withMutation(keyPath: \.hiddenSidebarPages) { defaults.set(hidden.map(Self.name).sorted(), forKey: Key.hiddenSidebarPages) }
        }
    }

    // MARK: Agents (AT1)

    /// The tools switched on. Stored as the ones switched off, so a tool added later starts on.
    var agentToolsOn: Set<AgentTool> {
        get {
            access(keyPath: \.agentToolsOn)
            let off = Set((strings(Key.agentToolsOff) ?? []).compactMap(AgentTool.init(rawValue:)))
            return Default.agentToolsOn.subtracting(off)
        }
        set {
            let off = Default.agentToolsOn.subtracting(newValue)
            withMutation(keyPath: \.agentToolsOn) { defaults.set(off.map(\.rawValue).sorted(), forKey: Key.agentToolsOff) }
        }
    }

    /// Settings spec S11 (master D128): whether `ClaudeUsageClient` asks `api.anthropic.com` for Claude Code's limits with Claude
    /// Code's sign-in token. Off, nothing is sent and Claude's limit comes from the status-line step alone. `reset()` leaves it (S21),
    /// so a reset never starts sending the token again.
    var asksClaudeServer: Bool {
        get {
            access(keyPath: \.asksClaudeServer)
            return defaults.object(forKey: Key.asksClaudeServer) as? Bool ?? Default.asksClaudeServer
        }
        set { withMutation(keyPath: \.asksClaudeServer) { defaults.set(newValue, forKey: Key.asksClaudeServer) } }
    }

    // MARK: Alerts (AL1)

    /// The alerts whose `Notify` is on. Stored per alert under its name, so an alert added later starts at its own default.
    var alertsNotifying: Set<AlertKind> {
        get {
            access(keyPath: \.alertsNotifying)
            let stored = defaults.object(forKey: Key.alertNotify) as? [String: Bool] ?? [:]
            return Set(AlertKind.allCases.filter { stored[$0.rawValue] ?? $0.notifiesByDefault })
        }
        set {
            let stored = Dictionary(uniqueKeysWithValues: AlertKind.allCases.map { ($0.rawValue, newValue.contains($0)) })
            withMutation(keyPath: \.alertsNotifying) { defaults.set(stored, forKey: Key.alertNotify) }
        }
    }

    /// `Alert at` for each alert that has a level; a stored number outside its range reads as the nearest end.
    var alertLevels: [AlertKind: Int] {
        get {
            access(keyPath: \.alertLevels)
            let stored = defaults.object(forKey: Key.alertLevels) as? [String: Int] ?? [:]
            return Dictionary(uniqueKeysWithValues: AlertKind.allCases.compactMap { kind in
                kind.level.map { (kind, $0.clamped(stored[kind.rawValue] ?? $0.standard)) }
            })
        }
        set {
            let stored = Dictionary(uniqueKeysWithValues: newValue.compactMap { kind, value in
                kind.level.map { (kind.rawValue, $0.clamped(value)) }
            })
            withMutation(keyPath: \.alertLevels) { defaults.set(stored, forKey: Key.alertLevels) }
        }
    }

    /// Every alert drops a toast under the menu bar item (menubar-toasts T3): on until the user turns it off.
    var alertToasts: Bool {
        get {
            access(keyPath: \.alertToasts)
            return defaults.object(forKey: Key.alertToasts) as? Bool ?? true
        }
        set { withMutation(keyPath: \.alertToasts) { defaults.set(newValue, forKey: Key.alertToasts) } }
    }

    // MARK: Alert tuning (S6). `alertTuning` and `alertMute` are what the alerts read.

    /// Pause all alerts (S23).
    var alertsPaused: Bool {
        get {
            access(keyPath: \.alertsPaused)
            return defaults.object(forKey: Key.alertsPaused) as? Bool ?? false
        }
        set { withMutation(keyPath: \.alertsPaused) { defaults.set(newValue, forKey: Key.alertsPaused) } }
    }

    var quietHoursOn: Bool {
        get {
            access(keyPath: \.quietHoursOn)
            return defaults.object(forKey: Key.quietHoursOn) as? Bool ?? false
        }
        set { withMutation(keyPath: \.quietHoursOn) { defaults.set(newValue, forKey: Key.quietHoursOn) } }
    }

    /// The hours kept while the switch is off too. Two equal hours, or one outside the day, read as the standard pair and are not stored.
    var quietHours: AlertMute.Hours {
        get {
            access(keyPath: \.quietHours)
            let stored = defaults.object(forKey: Key.quietHours) as? [String: Int] ?? [:]
            guard let from = stored["from"], let to = stored["to"], Self.areHours(from, to) else {
                return AlertMute.Hours(from: AlertMute.standardFrom, to: AlertMute.standardTo)
            }
            return AlertMute.Hours(from: from, to: to)
        }
        set {
            guard Self.areHours(newValue.from, newValue.to) else { return }
            withMutation(keyPath: \.quietHours) { defaults.set(["from": newValue.from, "to": newValue.to], forKey: Key.quietHours) }
        }
    }

    private static func areHours(_ from: Int, _ to: Int) -> Bool { from != to && (0...23).contains(from) && (0...23).contains(to) }

    /// Minutes CPU stays at its level before the alert: 1, 5 or 15.
    var alertCPUMinutes: Int {
        get {
            access(keyPath: \.alertCPUMinutes)
            return stored(Key.alertCPUMinutes, AlertTuning.cpuMinutesChoices) ?? AlertTuning.standard.cpuMinutes
        }
        set {
            guard AlertTuning.cpuMinutesChoices.contains(newValue) else { return }
            withMutation(keyPath: \.alertCPUMinutes) { defaults.set(newValue, forKey: Key.alertCPUMinutes) }
        }
    }

    /// Minutes a reading stays normal before its alert may come again: 10, 30 or 60.
    var alertAgainMinutes: Int {
        get {
            access(keyPath: \.alertAgainMinutes)
            return stored(Key.alertAgainMinutes, AlertTuning.againMinutesChoices) ?? AlertTuning.standard.againMinutes
        }
        set {
            guard AlertTuning.againMinutesChoices.contains(newValue) else { return }
            withMutation(keyPath: \.alertAgainMinutes) { defaults.set(newValue, forKey: Key.alertAgainMinutes) }
        }
    }

    /// The memory alert comes at macOS's "warning" pressure already, not only at "critical".
    var alertMemoryAtWarning: Bool {
        get {
            access(keyPath: \.alertMemoryAtWarning)
            return defaults.object(forKey: Key.alertMemoryAtWarning) as? Bool ?? false
        }
        set { withMutation(keyPath: \.alertMemoryAtWarning) { defaults.set(newValue, forKey: Key.alertMemoryAtWarning) } }
    }

    /// Where CPU and the startup disk turn amber; a stored number outside its range, or at its alert's level or over it, reads as the nearest that fits.
    var warningLevels: WarningLevels {
        get {
            access(keyPath: \.warningLevels)
            let stored = defaults.object(forKey: Key.warningLevels) as? [String: Int] ?? [:], levels = alertLevels
            func value(_ kind: AlertKind, _ standard: Int) -> Int {
                WarningLevels.spec(for: kind, under: levels[kind] ?? 100)?.clamped(stored[kind.rawValue] ?? standard) ?? standard
            }
            return WarningLevels(cpu: value(.cpuMaxed, WarningLevels.standard.cpu), disk: value(.diskFull, WarningLevels.standard.disk))
        }
        set {
            withMutation(keyPath: \.warningLevels) {
                defaults.set([AlertKind.cpuMaxed.rawValue: newValue.cpu, AlertKind.diskFull.rawValue: newValue.disk], forKey: Key.warningLevels)
            }
        }
    }

    /// The tuning the alert rules use.
    var alertTuning: AlertTuning {
        AlertTuning(cpuMinutes: alertCPUMinutes, againMinutes: alertAgainMinutes, memoryAtWarning: alertMemoryAtWarning)
    }

    var alertMute: AlertMute {
        AlertMute(paused: alertsPaused, quiet: quietHoursOn ? quietHours : nil)
    }

    // MARK: Sizes and the process list (S7)

    var sizeUnit: SizeUnit {
        get {
            access(keyPath: \.sizeUnit)
            return stored(Key.sizeUnit, SizeUnit.init(rawValue:)) ?? .gb
        }
        set { withMutation(keyPath: \.sizeUnit) { defaults.set(newValue.rawValue, forKey: Key.sizeUnit) } }
    }

    var processOrder: ProcessOrder {
        get {
            access(keyPath: \.processOrder)
            return stored(Key.processOrder, ProcessOrder.init(rawValue:)) ?? .use
        }
        set { withMutation(keyPath: \.processOrder) { defaults.set(newValue.rawValue, forKey: Key.processOrder) } }
    }

    /// The order the process list opens in.
    var openingProcessSort: LookTableSort { processOrder.sort }

    // MARK: Clean (CA1)

    /// Days after which a project's build output counts as idle: 7, 14 or 30.
    var buildOutputIdleDays: Int {
        get {
            access(keyPath: \.buildOutputIdleDays)
            return stored(Key.buildOutputIdleDays, Self.buildOutputIdleDaysChoices) ?? Default.buildOutputIdleDays
        }
        set {
            guard Self.buildOutputIdleDaysChoices.contains(newValue) else { return }
            withMutation(keyPath: \.buildOutputIdleDays) { defaults.set(newValue, forKey: Key.buildOutputIdleDays) }
        }
    }

    /// S25: the Smart Clean groups switched off, by card ID. An ID no group has, and a list of them all, count for nothing
    /// (`SmartCleanGroups.valid`); what applies is `hiddenSmartCleanCards`.
    var smartCleanGroupsOff: Set<String> {
        get {
            access(keyPath: \.smartCleanGroupsOff)
            return SmartCleanGroups.valid(Set(strings(Key.smartCleanGroupsOff) ?? []))
        }
        set { withMutation(keyPath: \.smartCleanGroupsOff) { defaults.set(newValue.sorted(), forKey: Key.smartCleanGroupsOff) } }
    }

    /// S26: the folders Smart Clean, Projects, Large Files and Duplicates leave alone, in the order they were added. `reset()` leaves them, like
    /// Kept paths: a reset never lets a scan into a folder the person closed. Write it through `AppState.changeLeftOutFolders`.
    var leftOutFolders: [String] {
        get {
            access(keyPath: \.leftOutFolders)
            var seen = Set<String>()
            return (strings(Key.leftOutFolders) ?? []).filter { $0.hasPrefix("/") && $0 != "/" && seen.insert($0).inserted }
        }
        set { withMutation(keyPath: \.leftOutFolders) { defaults.set(newValue, forKey: Key.leftOutFolders) } }
    }

    /// S8: folders of the home where scans look for projects too, in the order they were added. `reset()` leaves them, like `leftOutFolders`.
    /// Core checks each on every scan (`ProjectFolders`).
    var projectFolders: [String] {
        get {
            access(keyPath: \.projectFolders)
            var seen = Set<String>()
            return (strings(Key.projectFolders) ?? []).filter { $0.hasPrefix("/") && $0 != "/" && seen.insert($0).inserted }
        }
        set { withMutation(keyPath: \.projectFolders) { defaults.set(newValue, forKey: Key.projectFolders) } }
    }

    /// After each Clean, a release build adds the bytes it freed to the total on tinysift.app (`CleanStatsReporter`). On by
    /// default (owner, 2026-11-18); `reset()` leaves it, because sharing is the person's choice, not a layout preference.
    var addsToCleanedTotal: Bool {
        get {
            access(keyPath: \.addsToCleanedTotal)
            return defaults.object(forKey: Key.addsToCleanedTotal) as? Bool ?? Default.addsToCleanedTotal
        }
        set { withMutation(keyPath: \.addsToCleanedTotal) { defaults.set(newValue, forKey: Key.addsToCleanedTotal) } }
    }

    /// Anonymous usage signals (`UsageSharing`). Off until the person turns it on, in the onboarding or in Settings; `reset()` leaves it,
    /// like `addsToCleanedTotal`.
    var sharesUsage: Bool {
        get {
            access(keyPath: \.sharesUsage)
            return defaults.object(forKey: Key.sharesUsage) as? Bool ?? Default.sharesUsage
        }
        set {
            guard newValue != sharesUsage else { return }
            withMutation(keyPath: \.sharesUsage) { defaults.set(newValue, forKey: Key.sharesUsage) }
            sharesUsageChanged(newValue)
        }
    }

    /// Told each time `sharesUsage` changes here. Set by the app's launch; everywhere else it does nothing.
    @ObservationIgnored var sharesUsageChanged: @MainActor (Bool) -> Void = { _ in }

    /// Smart Clean's confirmation opens with `Also delete … for good` ticked (`DeleteForGood`). Off by default; `reset()` turns it off.
    var startsDeletingForGood: Bool {
        get {
            access(keyPath: \.startsDeletingForGood)
            return defaults.object(forKey: Key.startsDeletingForGood) as? Bool ?? Default.startsDeletingForGood
        }
        set { withMutation(keyPath: \.startsDeletingForGood) { defaults.set(newValue, forKey: Key.startsDeletingForGood) } }
    }

    /// CA2: Off (the default) or how often (`ScanSchedule`). The last scan time it runs by is kept apart (`ScheduledScanStore`): it is a fact,
    /// not a setting, so Reset leaves it.
    var scanSchedule: ScanSchedule {
        get {
            access(keyPath: \.scanSchedule)
            return stored(Key.scanSchedule, ScanSchedule.init(rawValue:)) ?? Default.scanSchedule
        }
        set { withMutation(keyPath: \.scanSchedule) { defaults.set(newValue.rawValue, forKey: Key.scanSchedule) } }
    }

    /// `Time` on `Scan automatically` (R2): the hour of the due day from which a
    /// scheduled scan may start, 0–23, or nil for `Any time` (the default). A stored number outside the day reads as nil.
    var scanHour: Int? {
        get {
            access(keyPath: \.scanHour)
            return (defaults.object(forKey: Key.scanHour) as? Int).flatMap { (0...23).contains($0) ? $0 : nil }
        }
        set {
            withMutation(keyPath: \.scanHour) {
                if let newValue, (0...23).contains(newValue) { defaults.set(newValue, forKey: Key.scanHour) } else { defaults.removeObject(forKey: Key.scanHour) }
            }
        }
    }

    /// `Only on power` (R4): a scheduled scan waits for mains power. On by default; a Mac without a battery is always on mains.
    var scanNeedsPower: Bool {
        get {
            access(keyPath: \.scanNeedsPower)
            return defaults.object(forKey: Key.scanNeedsPower) as? Bool ?? Default.scanNeedsPower
        }
        set { withMutation(keyPath: \.scanNeedsPower) { defaults.set(newValue, forKey: Key.scanNeedsPower) } }
    }

    /// The schedule goes on to Clean what core lets it take (`ScheduledCleanFlow`). Off until the person turns it on.
    var scanAlsoCleans: Bool {
        get {
            access(keyPath: \.scanAlsoCleans)
            return defaults.object(forKey: Key.scanAlsoCleans) as? Bool ?? Default.scanAlsoCleans
        }
        set { withMutation(keyPath: \.scanAlsoCleans) { defaults.set(newValue, forKey: Key.scanAlsoCleans) } }
    }

    /// What happens when the startup disk runs low. Off until the person picks a step; `Clean for me` only after its question.
    var lowSpaceAction: LowSpaceAction {
        get {
            access(keyPath: \.lowSpaceAction)
            return (stored(Key.lowSpaceAction, LowSpaceAction.init(rawValue:)) ?? Default.lowSpaceAction).asOffered
        }
        set { withMutation(keyPath: \.lowSpaceAction) { defaults.set(newValue.rawValue, forKey: Key.lowSpaceAction) } }
    }

    /// A step was picked before, `Off` included, so the Result sheet does not offer one.
    var lowSpaceWasPicked: Bool {
        access(keyPath: \.lowSpaceAction)
        return defaults.object(forKey: Key.lowSpaceAction) != nil
    }

    /// The free space, in GB, below which the disk runs low: at most half of the startup disk, or the disk would always be low.
    var lowSpaceLevel: AlertLevel { LowSpaceRule.level(diskBytes: startupDiskBytes) }
    var lowSpaceLevelGB: Int {
        get {
            access(keyPath: \.lowSpaceLevelGB)
            return lowSpaceLevel.clamped(defaults.object(forKey: Key.lowSpaceLevel) as? Int ?? lowSpaceLevel.standard)
        }
        set { withMutation(keyPath: \.lowSpaceLevelGB) { defaults.set(lowSpaceLevel.clamped(newValue), forKey: Key.lowSpaceLevel) } }
    }

    // MARK: Reset (SW4)

    /// Every setting above back to its default. It removes only this store's keys: the look, the Trash switch, the sidebar width,
    /// permissions, the close notice, the cleaned-total and usage switches, asking Anthropic for Claude Code's limits (S21) and Sparkle's keys stay.
    func reset() {
        forget(\.menuBarOnlyAtLogin, Key.menuBarOnlyAtLogin)
        forget(\.refreshInterval, Key.refreshInterval)
        forget(\.networkUnit, Key.networkUnit)
        forget(\.hiddenSidebarPages, Key.hiddenSidebarPages)
        forget(\.agentToolsOn, Key.agentToolsOff)
        forget(\.buildOutputIdleDays, Key.buildOutputIdleDays)
        forget(\.startsDeletingForGood, Key.startsDeletingForGood)
        forget(\.alertsNotifying, Key.alertNotify)
        forget(\.alertLevels, Key.alertLevels)
        forget(\.alertToasts, Key.alertToasts)
        forget(\.menuBarStyle, Key.menuBarStyle)
        forget(\.menuBarReadingOrder, Key.menuBarReadingOrder)
        forget(\.menuBarReadingsOn, Key.menuBarReadingsOn)
        forget(\.globalShortcut, Key.globalShortcut)
        forget(\.scanSchedule, Key.scanSchedule)
        forget(\.scanHour, Key.scanHour)
        forget(\.scanNeedsPower, Key.scanNeedsPower)
        forget(\.scanAlsoCleans, Key.scanAlsoCleans)
        forget(\.lowSpaceAction, Key.lowSpaceAction)
        forget(\.lowSpaceLevelGB, Key.lowSpaceLevel)
        forget(\.smartCleanGroupsOff, Key.smartCleanGroupsOff)
        forget(\.alertsPaused, Key.alertsPaused)
        forget(\.quietHoursOn, Key.quietHoursOn)
        forget(\.quietHours, Key.quietHours)
        forget(\.alertCPUMinutes, Key.alertCPUMinutes)
        forget(\.alertAgainMinutes, Key.alertAgainMinutes)
        forget(\.alertMemoryAtWarning, Key.alertMemoryAtWarning)
        forget(\.warningLevels, Key.warningLevels)
        forget(\.processOrder, Key.processOrder)
        forget(\.sizeUnit, Key.sizeUnit)
    }

    /// SW4: Reset's question, what returns to its default and what stays. Nothing resets before the user confirms. The look is named
    /// only where the page has its row (macOS 26 or later, I3). Asking Anthropic for Claude Code's limits stays as set (Settings spec S21).
    nonisolated static func resetCopy(namesLook: Bool) -> ConfirmationCopy {
        ConfirmationCopy(
            title: "Reset all settings?",
            message: "Open in the menu bar only at login, the global shortcut, what the menu bar shows and in what order, the popover and sidebar "
                + "pages, every alert and its level, quiet hours, alert timing and warning levels, the process list’s order, GB or GiB, "
                + "the update rate, the network unit, agents, Clean’s idle days, which groups Smart Clean leaves out, "
                + "deleting your files for good, what happens when space runs low and automatic scans return to their defaults. The lists kept from your last scans are deleted. Kept paths, "
                + "folders to leave alone, folders to search for projects, permissions, Open at login, "
                + (namesLook ? "the look, " : "") + "the Trash switch, what you share, Claude Code limits"
                + ", asking Anthropic for them and update checks stay as they are.",
            confirmLabel: "Reset", isDestructive: false)
    }

    // MARK: Reading

    private func forget<Value>(_ keyPath: KeyPath<AppSettings, Value>, _ key: String) {
        withMutation(keyPath: keyPath) { defaults.removeObject(forKey: key) }
    }

    private func strings(_ key: String) -> [String]? { defaults.object(forKey: key) as? [String] }

    private func stored<Value>(_ key: String, _ make: (String) -> Value?) -> Value? {
        (defaults.object(forKey: key) as? String).flatMap(make)
    }

    private func stored(_ key: String, _ choices: [Int]) -> Int? {
        (defaults.object(forKey: key) as? Int).flatMap { choices.contains($0) ? $0 : nil }
    }

    /// The case name, not the label: a renamed sidebar title keeps the choice.
    private static func name(_ screen: AppState.Screen) -> String { String(describing: screen) }
}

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
        case .standard: "Default"
        case .liquidGlass: "Liquid Glass"
        }
    }
}

/// Every setting (SW2) that release 1 offers, on this Mac, over one
/// `UserDefaults`. Nothing is cached: a read always shows what is stored, a value that is missing, of the wrong type, unknown
/// or out of range reads as its default, and a write is stored at once and observed at once. A second store on the same
/// defaults sees every change. Defaults are today's behaviour, except `menuBarOnlyAtLogin` (SW3).
@MainActor @Observable
final class AppSettings {
    /// One stored key per setting. `reset()` removes exactly these but `look` and `addsToCleanedTotal`, and no other key (SW4).
    enum Key {
        static let menuBarOnlyAtLogin = "settings.menuBarOnlyAtLogin"
        static let look = "settings.look"
        static let popoverPageOrder = "settings.popoverPageOrder"
        static let hiddenPopoverPages = "settings.hiddenPopoverPages"
        static let refreshInterval = "settings.refreshInterval"
        static let networkUnit = "settings.networkUnit"
        static let hiddenSidebarPages = "settings.hiddenSidebarPages"
        static let agentToolsOff = "settings.agentToolsOff"
        static let buildOutputIdleDays = "settings.buildOutputIdleDays"
        static let addsToCleanedTotal = "settings.addsToCleanedTotal"
        static let alertNotify = "settings.alertNotify"
        static let alertLevels = "settings.alertLevels"
        static let menuBarStyle = "settings.menuBarStyle"
        static let menuBarReadingOrder = "settings.menuBarReadingOrder"
        static let menuBarReadingsOn = "settings.menuBarReadingsOn"
        static let popoverOpensOn = "settings.popoverOpensOn"
        static let globalShortcut = "settings.globalShortcut"
        static let scanSchedule = "settings.scanSchedule"
        static let scanHour = "settings.scanHour"
        static let scanNeedsPower = "settings.scanNeedsPower"
    }

    /// One default per setting.
    enum Default {
        static let menuBarOnlyAtLogin = true
        static let look = AppLook.standard
        static let popoverPageOrder = PopoverPage.allCases
        static let hiddenPopoverPages = Set<PopoverPage>()
        static let refreshInterval = 2
        static let networkUnit = NetworkSpeedUnit.bytes
        static let hiddenSidebarPages = Set<AppState.Screen>()
        static let agentToolsOn = Set(AgentTool.allCases)
        static let buildOutputIdleDays = 7
        static let addsToCleanedTotal = true
        static let menuBarStyle = MenuBarStyle.logo
        static let menuBarReadingOrder = MenuBarReading.allCases
        static let menuBarReadingsOn = Set<MenuBarReading>()
        static let popoverOpensOn = PopoverOpensOn.lastPage
        static let globalShortcut: KeyShortcut? = nil
        static let scanSchedule = ScanSchedule.off
        static let scanHour: Int? = nil
        static let scanNeedsPower = true
    }

    /// The values the pickers offer; anything else stored reads as the default.
    static let refreshIntervalChoices = [1, 2, 5]
    static let buildOutputIdleDaysChoices = [7, 14, 30]
    /// Overview and Smart Clean have no sidebar switch (MO3), so they can never be hidden.
    static let neverHiddenScreens: Set<AppState.Screen> = [.overview, .smartClean]

    /// What a view reads when nothing injected the app's store: defaults in a suite of its own, thrown away with the process.
    static let unwired = AppSettings(defaults: UserDefaults(suiteName: "tinysift-unwired-settings-" + UUID().uuidString)!)

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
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
            return stored(Key.look, AppLook.init(rawValue:)) ?? Default.look
        }
        set { withMutation(keyPath: \.look) { defaults.set(newValue.rawValue, forKey: Key.look) } }
    }

    /// Whether a look is stored at all, by the welcome page, Settings or an upgrade (I2); `look` reads Default either way. Observed
    /// with `look`, so the welcome page goes away the moment Settings stores one.
    var lookIsStored: Bool {
        access(keyPath: \.look)
        return defaults.object(forKey: Key.look) != nil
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

    // MARK: Menu bar popover (PP1)

    /// Every page, in the user's order. A page the stored order does not know (a newer page) comes last, in its own order.
    var popoverPageOrder: [PopoverPage] {
        get {
            access(keyPath: \.popoverPageOrder)
            let known = (strings(Key.popoverPageOrder) ?? []).compactMap(PopoverPage.init(rawValue:))
            var seen = Set<PopoverPage>()
            return (known + PopoverPage.allCases).filter { seen.insert($0).inserted }
        }
        set { withMutation(keyPath: \.popoverPageOrder) { defaults.set(newValue.map(\.rawValue), forKey: Key.popoverPageOrder) } }
    }

    /// Pages the user switched off. Use `visiblePopoverPages(available:)` to show them: it keeps one page on.
    var hiddenPopoverPages: Set<PopoverPage> {
        get {
            access(keyPath: \.hiddenPopoverPages)
            return Set((strings(Key.hiddenPopoverPages) ?? []).compactMap(PopoverPage.init(rawValue:)))
        }
        set {
            withMutation(keyPath: \.hiddenPopoverPages) { defaults.set(newValue.map(\.rawValue), forKey: Key.hiddenPopoverPages) }
            // PP3: switching the chosen page off returns `Opens on` to `Last page`.
            if case .page(let page) = popoverOpensOn, newValue.contains(page) { popoverOpensOn = .lastPage }
        }
    }

    /// PP3: `Last page` (the default) or one page. Use `PopoverOpensOn.page(among:)` to read it against the pages that are on: a chosen
    /// page that is hidden or missing here falls back to `Last page`.
    var popoverOpensOn: PopoverOpensOn {
        get {
            access(keyPath: \.popoverOpensOn)
            return PopoverOpensOn(stored: defaults.object(forKey: Key.popoverOpensOn) as? String)
        }
        set { withMutation(keyPath: \.popoverOpensOn) { defaults.set(newValue.stored, forKey: Key.popoverOpensOn) } }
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

    /// The rail's pages: the available ones, in the user's order, without the hidden ones. When every available page is
    /// hidden, the first in order stays, so the list is empty only when nothing is available.
    func visiblePopoverPages(available: [PopoverPage]) -> [PopoverPage] {
        let present = Set(available)
        let ordered = popoverPageOrder.filter(present.contains)
        let hidden = hiddenPopoverPages
        let shown = ordered.filter { !hidden.contains($0) }
        return shown.isEmpty ? Array(ordered.prefix(1)) : shown
    }

    /// False for the last page left on: its switch cannot be turned off.
    func canHidePopoverPage(_ page: PopoverPage, available: [PopoverPage]) -> Bool {
        let visible = visiblePopoverPages(available: available)
        return visible.count > 1 || !visible.contains(page)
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

    /// After each Clean, a release build adds the bytes it freed to the total on tinysift.app (`CleanStatsReporter`). On by
    /// default (owner, 2026-11-18); `reset()` leaves it, because sharing is the person's choice, not a layout preference.
    var addsToCleanedTotal: Bool {
        get {
            access(keyPath: \.addsToCleanedTotal)
            return defaults.object(forKey: Key.addsToCleanedTotal) as? Bool ?? Default.addsToCleanedTotal
        }
        set { withMutation(keyPath: \.addsToCleanedTotal) { defaults.set(newValue, forKey: Key.addsToCleanedTotal) } }
    }

    /// CA2: Off (the default), Every week or Every month. The last scan time it runs by is kept apart (`ScheduledScanStore`): it is a fact,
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

    // MARK: Reset (SW4)

    /// Every setting above back to its default. It removes only this store's keys: the look, the Trash switch, the sidebar width,
    /// permissions, the close notice, the cleaned-total switch and Sparkle's keys stay.
    func reset() {
        forget(\.menuBarOnlyAtLogin, Key.menuBarOnlyAtLogin)
        forget(\.popoverPageOrder, Key.popoverPageOrder)
        forget(\.hiddenPopoverPages, Key.hiddenPopoverPages)
        forget(\.refreshInterval, Key.refreshInterval)
        forget(\.networkUnit, Key.networkUnit)
        forget(\.hiddenSidebarPages, Key.hiddenSidebarPages)
        forget(\.agentToolsOn, Key.agentToolsOff)
        forget(\.buildOutputIdleDays, Key.buildOutputIdleDays)
        forget(\.alertsNotifying, Key.alertNotify)
        forget(\.alertLevels, Key.alertLevels)
        forget(\.menuBarStyle, Key.menuBarStyle)
        forget(\.menuBarReadingOrder, Key.menuBarReadingOrder)
        forget(\.menuBarReadingsOn, Key.menuBarReadingsOn)
        forget(\.popoverOpensOn, Key.popoverOpensOn)
        forget(\.globalShortcut, Key.globalShortcut)
        forget(\.scanSchedule, Key.scanSchedule)
        forget(\.scanHour, Key.scanHour)
        forget(\.scanNeedsPower, Key.scanNeedsPower)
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

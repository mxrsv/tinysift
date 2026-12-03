import Foundation
import SwiftUI

/// The settings store (SW2 to SW4) over throwaway defaults suites: defaults,
/// persistence across stores, garbage values, the popover page list, the two sidebar pages that cannot go, `reset()`, and the Look
/// setting's material (LG-U01, I3, I4, I8).
@MainActor enum AppSettingsTests {
    static func run() throws {
        try everySettingStartsAtItsDefault()
        try aChangeIsReadBackByASecondStore()
        try garbageStoredValuesReadAsTheDefault()
        try popoverPagesFollowOrderHiddenAndAvailability()
        try overviewAndSmartCleanCannotBeHidden()
        try anInvalidChoiceIsNotStored()
        try resetRestoresEverySettingAndTouchesNoOtherKey()
        try lookMaterialIsGlassOnlyWhenAllThreeAgree()
        print("PASS: 8 settings store checks (defaults, a second store reads a change, garbage reads as the default, popover page order/hidden/unknown/never empty, pages that cannot be hidden, invalid choices refused, reset touches only its keys and keeps Look, Look's material over all 8 cases)")
    }

    private static let foreignKey = "cleanMovesRebuiltToTrash"

    /// A suite of its own, with a cleanup that removes it again.
    private static func suite() -> (UserDefaults, () -> Void) {
        let name = "tinysift-settings-check-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        return (defaults, { defaults.removePersistentDomain(forName: name) })
    }

    private static func everySettingStartsAtItsDefault() throws {
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        let settings = AppSettings(defaults: defaults)
        try check(settings.menuBarOnlyAtLogin == true, "GN1 starts on")
        try check(settings.look == .standard, "LG-U01 starts on Default")
        try check(settings.popoverPageOrder == PopoverPage.allCases && settings.hiddenPopoverPages.isEmpty, "PP1 starts in the sidebar's order, none hidden")
        try check(settings.visiblePopoverPages(available: PopoverPage.allCases) == PopoverPage.allCases, "every page shows")
        try check(settings.refreshInterval == 2, "MO1 starts at 2 s")
        try check(settings.networkUnit == .bytes, "MO2 starts in bytes")
        try check(settings.hiddenSidebarPages.isEmpty, "MO3 hides nothing")
        try check(settings.agentToolsOn == Set(AgentTool.allCases), "AT1 starts with both tools on")
        try check(settings.buildOutputIdleDays == 7, "CA1 starts at 7 days")
        try check(AppState(cleanDefaults: defaults).settings.refreshInterval == 2, "a state without a store makes its own over the defaults it was given")
    }

    private static func aChangeIsReadBackByASecondStore() throws {
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        let first = AppSettings(defaults: defaults)
        first.menuBarOnlyAtLogin = false
        first.look = .liquidGlass
        first.popoverPageOrder = [.network, .cpu]
        first.hiddenPopoverPages = [.disk]
        first.refreshInterval = 5
        first.networkUnit = .bits
        first.hiddenSidebarPages = [.battery, .storage]
        first.agentToolsOn = [.codex]
        first.buildOutputIdleDays = 30
        let second = AppSettings(defaults: defaults)
        try check(second.menuBarOnlyAtLogin == false, "General survives a new store")
        try check(second.look == .liquidGlass && defaults.string(forKey: AppSettings.Key.look) == "liquidGlass", "Look survives, stored by its case name")
        first.look = .standard
        try check(AppSettings(defaults: defaults).look == .standard, "and goes back to Default")
        try check(second.popoverPageOrder == [.network, .cpu, .agents, .ram, .disk, .battery], "the order survives; pages it did not name follow in their own order")
        try check(second.hiddenPopoverPages == [.disk], "hidden popover pages survive")
        try check(second.refreshInterval == 5 && second.networkUnit == .bits && second.buildOutputIdleDays == 30, "Monitor and Clean survive")
        try check(second.hiddenSidebarPages == [.battery, .storage], "hidden sidebar pages survive")
        try check(second.agentToolsOn == [.codex], "the tool switches survive")
        first.agentToolsOn = []
        try check(AppSettings(defaults: defaults).agentToolsOn.isEmpty, "both tools off is a value, not a missing one")
    }

    private static func garbageStoredValuesReadAsTheDefault() throws {
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        let key = AppSettings.Key.self
        defaults.set("yes", forKey: key.menuBarOnlyAtLogin)
        defaults.set("Liquid Glass", forKey: key.look)
        defaults.set(["moon", "cpu", "cpu"], forKey: key.popoverPageOrder)
        defaults.set("cpu", forKey: key.hiddenPopoverPages)
        defaults.set(3, forKey: key.refreshInterval)
        defaults.set(true, forKey: key.networkUnit)
        defaults.set(["Nowhere", "Overview", "Smart Clean", "overview", "smartClean"], forKey: key.hiddenSidebarPages)
        defaults.set(42, forKey: key.agentToolsOff)
        defaults.set(-1, forKey: key.buildOutputIdleDays)
        let settings = AppSettings(defaults: defaults)
        try check(settings.menuBarOnlyAtLogin == true, "a string is not a Bool")
        try check(settings.look == .standard, "a label is not a stored look")
        defaults.set(1, forKey: key.look)
        try check(settings.look == .standard, "a number is not a look")
        try check(settings.popoverPageOrder == [.cpu, .agents, .ram, .network, .disk, .battery], "an unknown page is dropped and a repeated one counts once")
        try check(settings.hiddenPopoverPages.isEmpty, "a value of the wrong type hides nothing")
        try check(settings.refreshInterval == 2, "3 s is not offered")
        try check(settings.networkUnit == .bytes, "a Bool is not a unit")
        try check(settings.hiddenSidebarPages.isEmpty, "unknown names are dropped, and the two fixed pages stay out")
        try check(settings.agentToolsOn == Set(AgentTool.allCases), "a number switches nothing off")
        try check(settings.buildOutputIdleDays == 7, "-1 days reads as 7")
        defaults.set(2.5, forKey: key.refreshInterval)
        defaults.set("14", forKey: key.buildOutputIdleDays)
        try check(settings.refreshInterval == 2 && settings.buildOutputIdleDays == 7, "a fraction and a numeral in a string read as the default")
    }

    private static func popoverPagesFollowOrderHiddenAndAvailability() throws {
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        let settings = AppSettings(defaults: defaults)
        let noBattery = PopoverPage.allCases.filter { $0 != .battery }
        settings.popoverPageOrder = [.disk, .agents, .network]
        settings.hiddenPopoverPages = [.agents]
        try check(settings.visiblePopoverPages(available: noBattery) == [.disk, .network, .cpu, .ram], "order first, then the pages it does not name; the hidden one is gone")
        try check(settings.visiblePopoverPages(available: PopoverPage.allCases).last == .battery, "a page the order does not know goes to the end")
        try check(settings.visiblePopoverPages(available: [.battery, .agents]) == [.battery], "an unavailable page is not listed")
        settings.hiddenPopoverPages = Set(PopoverPage.allCases)
        try check(settings.visiblePopoverPages(available: noBattery) == [.disk], "with every page hidden the first in order stays on")
        try check(settings.visiblePopoverPages(available: [.ram]) == [.ram], "a single available page stays on")
        try check(settings.visiblePopoverPages(available: []).isEmpty, "nothing available lists nothing")
        settings.hiddenPopoverPages = [.cpu, .ram, .network, .agents]
        try check(settings.visiblePopoverPages(available: noBattery) == [.disk], "one page left on")
        try check(!settings.canHidePopoverPage(.disk, available: noBattery), "the last page left on cannot be switched off")
        try check(settings.canHidePopoverPage(.battery, available: PopoverPage.allCases), "Battery can go while Disk stays")
        settings.hiddenPopoverPages = []
        try check(settings.canHidePopoverPage(.disk, available: noBattery), "with several on, any can go")
    }

    private static func overviewAndSmartCleanCannotBeHidden() throws {
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        let settings = AppSettings(defaults: defaults)
        settings.hiddenSidebarPages = Set(AppState.Screen.allCases)
        let hidden = settings.hiddenSidebarPages
        try check(!hidden.contains(.overview) && !hidden.contains(.smartClean), "Overview and Smart Clean stay out of the set")
        try check(hidden == Set(AppState.Screen.allCases).subtracting([.overview, .smartClean]), "the rest is kept")
        try check(AppSettings(defaults: defaults).hiddenSidebarPages == hidden, "and a second store agrees")
    }

    private static func anInvalidChoiceIsNotStored() throws {
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        let settings = AppSettings(defaults: defaults)
        settings.refreshInterval = 5
        settings.refreshInterval = 3
        settings.buildOutputIdleDays = 14
        settings.buildOutputIdleDays = 10
        try check(settings.refreshInterval == 5 && settings.buildOutputIdleDays == 14, "a value the picker does not offer changes nothing")
    }

    private static func resetRestoresEverySettingAndTouchesNoOtherKey() throws {
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        let foreign = [foreignKey: true as Any, "sidebarWidth": 280.0, "SUEnableAutomaticChecks": true, "someFutureKey": "kept"]
        for (key, value) in foreign { defaults.set(value, forKey: key) }
        let settings = AppSettings(defaults: defaults)
        settings.menuBarOnlyAtLogin = false
        settings.look = .liquidGlass
        settings.popoverPageOrder = PopoverPage.allCases.reversed()
        settings.hiddenPopoverPages = [.cpu]
        settings.refreshInterval = 1
        settings.networkUnit = .bits
        settings.hiddenSidebarPages = [.cpu]
        settings.agentToolsOn = []
        settings.buildOutputIdleDays = 14
        settings.reset()
        try check(settings.menuBarOnlyAtLogin, "General is back")
        try check(settings.look == .liquidGlass && AppSettings(defaults: defaults).look == .liquidGlass, "I8: Look stays")
        try check(settings.popoverPageOrder == PopoverPage.allCases && settings.hiddenPopoverPages.isEmpty, "the popover pages are back")
        try check(settings.refreshInterval == 2 && settings.networkUnit == .bytes && settings.hiddenSidebarPages.isEmpty, "Monitor is back")
        try check(settings.agentToolsOn == Set(AgentTool.allCases) && settings.buildOutputIdleDays == 7, "Agents and Clean are back")
        for (key, value) in foreign {
            try check((defaults.object(forKey: key) as? NSObject) == (value as? NSObject), "reset left \(key) alone")
        }
        let key = AppSettings.Key.self
        let own = [key.menuBarOnlyAtLogin, key.popoverPageOrder, key.hiddenPopoverPages, key.refreshInterval, key.networkUnit,
                   key.hiddenSidebarPages, key.agentToolsOff, key.buildOutputIdleDays]
        try check(own.allSatisfy { defaults.object(forKey: $0) == nil }, "reset removes each of its own keys")
    }

    /// I3, I4: glass only for Liquid Glass on a system with glass and Reduce Transparency off; the other seven cases are solid.
    private static func lookMaterialIsGlassOnlyWhenAllThreeAgree() throws {
        var glass: [String] = []
        var solid = 0
        for look in AppLook.allCases {
            for systemHasGlass in [false, true] {
                for reduceTransparency in [false, true] {
                    switch LookMaterial.resolve(look: look, systemHasGlass: systemHasGlass, reduceTransparency: reduceTransparency) {
                    case .glass: glass.append("\(look.rawValue) \(systemHasGlass) \(reduceTransparency)")
                    case .solid: solid += 1
                    }
                }
            }
        }
        try check(glass == ["liquidGlass true false"] && solid == 7, "one glass case of 8, got \(glass) and \(solid) solid")
        try check(EnvironmentValues().lookMaterial == .solid, "a view no root reached draws solid")
        try check(AppLook.allCases.map(\.title) == ["Default", "Liquid Glass"], "the control's labels")
    }
}

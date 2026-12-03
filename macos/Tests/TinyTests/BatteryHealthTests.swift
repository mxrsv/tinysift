import Foundation

/// Battery health and thermal state (DA5, DA6, OV7, R9, AC-S11): parsing from fixture
/// dictionaries, no live IOKit; a Mac without a battery reads nothing; the stores follow their region.
@MainActor enum BatteryHealthTests {
    private final class Calls { var count = 0 }

    static func run() throws {
        try theMaximumIsTheNominalChargeCapacityInsideBatteryData()
        try olderLayoutsKeepTheKeysAtTheTopLevel()
        try anUnreadableValueIsUnavailableNotZero()
        try aMacWithoutABatteryReadsNothing()
        try batteryHealthIsReadOnlyWhenOverviewIsOn()
        try thermalStateFollowsItsNotificationAndRegion()
        print("PASS: 6 battery health and thermal checks (Apple-silicon fixture 93%/105, older layouts, unreadable is nil, no battery reads nothing, Overview only, thermal notification)")
    }

    /// The shape and numbers `ioreg -rn AppleSmartBattery` printed on the Mac this was written on; System Settings said 93%.
    private static let appleSilicon: [String: Any] = [
        "CycleCount": 105, "MaxCapacity": 100, "CurrentCapacity": 80,
        "BatteryData": ["DesignCapacity": 6249, "AppleRawMaxCapacity": 5651, "NominalChargeCapacity": 5803, "MaxCapacity": 100],
    ]

    private static func theMaximumIsTheNominalChargeCapacityInsideBatteryData() throws {
        try check(BatteryHealth.parse(appleSilicon) == BatteryHealth(percent: 93, cycles: 105),
                  "5803 / 6249 = 92.9% reads 93%, as System Settings does, and 105 cycles")
        let rawOnly: [String: Any] = ["CycleCount": 7, "BatteryData": ["DesignCapacity": 6249, "AppleRawMaxCapacity": 5651]]
        try check(BatteryHealth.parse(rawOnly)?.percent == 90, "without a nominal capacity the raw maximum stands in")
        let wrongKeyWins: [String: Any] = ["MaxCapacity": 100, "BatteryData": ["DesignCapacity": 6249, "NominalChargeCapacity": 5803]]
        try check(BatteryHealth.parse(wrongKeyWins)?.percent == 93, "the top-level MaxCapacity of 100 is a percent and is never divided by design")
        let over: [String: Any] = ["BatteryData": ["DesignCapacity": 5000, "NominalChargeCapacity": 5100]]
        try check(BatteryHealth.parse(over)?.percent == 100, "a new battery above its design capacity reads 100%")
    }

    private static func olderLayoutsKeepTheKeysAtTheTopLevel() throws {
        let top: [String: Any] = ["DesignCapacity": 6000, "NominalChargeCapacity": 5400, "CycleCount": 10]
        try check(BatteryHealth.parse(top) == BatteryHealth(percent: 90, cycles: 10), "top-level keys are read too")
        let intel: [String: Any] = ["MaxCapacity": 5200, "DesignCapacity": 5500, "CycleCount": 300]
        try check(BatteryHealth.parse(intel) == BatteryHealth(percent: 95, cycles: 300), "an Intel MaxCapacity in mAh is the maximum")
    }

    private static func anUnreadableValueIsUnavailableNotZero() throws {
        try check(BatteryHealth.parse([:]) == nil, "an empty entry reads nothing")
        let noDesign: [String: Any] = ["CycleCount": 12, "BatteryData": ["NominalChargeCapacity": 5803]]
        try check(BatteryHealth.parse(noDesign) == BatteryHealth(percent: nil, cycles: 12), "no design capacity: cycles only, no percent")
        let zeroDesign: [String: Any] = ["BatteryData": ["DesignCapacity": 0, "NominalChargeCapacity": 5803]]
        try check(BatteryHealth.parse(zeroDesign) == nil, "a zero design capacity is not a divisor")
        let zeroMaximum: [String: Any] = ["BatteryData": ["DesignCapacity": 6249, "NominalChargeCapacity": 0]]
        try check(BatteryHealth.parse(zeroMaximum) == nil, "a zero maximum is not a reading")
        try check(BatteryHealth.parse(["CycleCount": -1]) == nil, "a negative cycle count is not a reading")
    }

    private static func aMacWithoutABatteryReadsNothing() throws {
        let calls = Calls()
        let registry: () -> [String: Any]? = { calls.count += 1; return appleSilicon }
        try check(BatteryHealthReader.read(availability: .absent, properties: registry) == nil && calls.count == 0,
                  "no internal battery: the registry is not touched")
        try check(BatteryHealthReader.read(availability: nil, properties: registry) == nil && calls.count == 0,
                  "before the first power read nothing is asked")
        let reading = BatteryReading(percent: 80, state: .charging, minutes: nil)
        try check(BatteryHealthReader.read(availability: .reading(reading), properties: registry)?.percent == 93 && calls.count == 1,
                  "a Mac with a battery is read once")
        try check(BatteryHealthReader.read(availability: .unreadable, properties: { nil }) == nil, "a registry with no battery entry reads nothing")
    }

    private static func batteryHealthIsReadOnlyWhenOverviewIsOn() throws {
        let calls = Calls()
        let read: (BatteryAvailability?) -> BatteryHealth? = { _ in calls.count += 1; return BatteryHealth(percent: 93, cycles: 105) }
        let release = AppState()
        release.statsRegions = []
        release.refreshBatteryHealth(read: read)
        try check(calls.count == 0 && release.statsFacts.batteryHealth == nil, "with every region off nothing reads battery health")
        let others = AppState()
        others.statsRegions = [.cpu, .ram, .agents, .search]
        others.refreshBatteryHealth(read: read)
        try check(calls.count == 0 && others.statsFacts.batteryHealth == nil, "only Overview reads it")
        let overview = AppState()
        overview.statsRegions = [.overview]
        overview.refreshBatteryHealth(read: read)
        try check(calls.count == 1 && overview.statsFacts.batteryHealth == BatteryHealth(percent: 93, cycles: 105), "Overview reads it once and keeps it")
    }

    private final class State: @unchecked Sendable { var value = ProcessInfo.ThermalState.nominal }

    private static func thermalStateFollowsItsNotificationAndRegion() throws {
        let center = NotificationCenter()
        let system = State()
        let thermal = ThermalState(read: { system.value }, center: center)
        try check(!thermal.isObserving && thermal.level == .nominal, "before start: no observer, nominal")
        system.value = .fair
        center.post(name: ProcessInfo.thermalStateDidChangeNotification, object: nil)
        try check(thermal.level == .nominal, "an unstarted state ignores the notification")
        thermal.start()
        try check(thermal.isObserving && thermal.level == ThermalLevel.fair, "start reads the state once")
        for (state, level) in [(ProcessInfo.ThermalState.serious, ThermalLevel.serious), (.critical, .critical), (.nominal, .nominal)] {
            system.value = state
            center.post(name: ProcessInfo.thermalStateDidChangeNotification, object: nil)
            try check(thermal.level == level, "the notification moves the level to \(level)")
        }
        try check(ThermalLevel.serious > ThermalLevel.fair, "the levels are the attention rules' own")
        thermal.stop()
        system.value = .critical
        center.post(name: ProcessInfo.thermalStateDidChangeNotification, object: nil)
        try check(!thermal.isObserving && thermal.level == .nominal, "stop ends observing")

        // Alerts observe heat whatever is on screen (UG-A5) and are on in every build since 0.10.0; off, the regions alone decide.
        let release = AppState()
        release.alertsOn = false
        release.statsRegions = []
        release.startStatsBackground()
        try check(!release.statsFacts.thermal.isObserving && release.statsFacts.limitsTask == nil, "with every region off nothing is observed and no task starts")
        let overview = AppState()
        overview.alertsOn = false
        overview.statsRegions = [.overview]
        overview.startStatsBackground()
        try check(overview.statsFacts.thermal.isObserving && overview.statsFacts.limitsTask == nil, "Overview observes thermal state, and starts no limits task")
        overview.stopStatsBackground()
        try check(!overview.statsFacts.thermal.isObserving, "stopping ends it")
    }
}

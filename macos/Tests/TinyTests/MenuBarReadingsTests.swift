import Foundation
import TinyEngine

/// The menu bar's readings (BR1 to BR11, PP3, SW4; plan tasks 13 and 14): the store, the
/// pure rules, the values and their colours, and the timer behind the numbers. Logic only; the status item and Settings draw these.
@MainActor enum MenuBarReadingsTests {
    static func run() async throws {
        try storeDefaultsPersistenceAndReset()
        try theCapOfTwoAndTheOrder()
        try rulesFollowTheStyleTheCapAndTheBattery()
        try opensOnFallsBackToTheLastPage()
        try valuesAreBuiltFromTheAppsFigures()
        try severitiesFollowTheAppsOwnRules()
        try unmeasuredReadingsAreDashesAndAbsentOnes()
        try await theTimerRunsOnlyForTheFastReadings()
        try await backgroundReadsFollowThermalAndTheLimit()
        try await theRecordAveragesTheMenuBarReadsInsteadOfCallingCore()
        try theItemFollowsTheOrderOfADragInProgress()
        print("PASS: 11 menu bar readings checks (defaults and reset, cap of two and order, enable rules, first-two rule, no battery row, opens-on fallback, values, severities per BR11, dashes and absent limit, timer only for CPU/RAM/Network at MO1's pace, thermal and limit reads follow the reading, the 10 s record takes the time-weighted average of the menu bar's reads and calls core itself only without them, the item follows a drag's held order)")
    }

    private static func suite() -> (UserDefaults, () -> Void) {
        let name = "tinysift-menubar-readings-check-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: name)!
        return (defaults, { defaults.removePersistentDomain(forName: name) })
    }

    private static func storeDefaultsPersistenceAndReset() throws {
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        let settings = AppSettings(defaults: defaults)
        try check(settings.menuBarStyle == .logo, "BR7: the style starts on Logo")
        try check(settings.menuBarReadingOrder == MenuBarReading.allCases && settings.menuBarReadingsOn.isEmpty, "BR1: seven rows, all off")
        try check(settings.popoverOpensOn == .lastPage, "PP3: starts on Last page")
        settings.menuBarStyle = .numbers
        settings.menuBarReadingOrder = [.thermal, .cpu]
        settings.menuBarReadingsOn = [.cpu, .thermal]
        settings.popoverOpensOn = .page(.network)
        let second = AppSettings(defaults: defaults)
        try check(second.menuBarStyle == .numbers && second.menuBarReadingsOn == [.cpu, .thermal] && second.popoverOpensOn == .page(.network),
                  "a second store reads every change")
        try check(second.menuBarReadingOrder == [.thermal, .cpu, .ram, .network, .freeDisk, .agentLimit, .battery],
                  "the order survives; a reading it did not name follows in its own order")
        defaults.set("graphs", forKey: AppSettings.Key.menuBarStyle)
        try check(second.menuBarStyle == .numbers && second.menuBarReadingsOn == [.cpu, .thermal], "a stored Numbers & Graphs reads as Numbers, its readings kept")
        defaults.set("moon", forKey: AppSettings.Key.menuBarStyle)
        defaults.set(7, forKey: AppSettings.Key.popoverOpensOn)
        try check(second.menuBarStyle == .logo && second.popoverOpensOn == .lastPage, "garbage reads as the default")
        defaults.set("x", forKey: "keep.me")
        second.reset()
        try check(second.menuBarStyle == .logo && second.menuBarReadingsOn.isEmpty && second.popoverOpensOn == .lastPage
                  && second.menuBarReadingOrder == MenuBarReading.allCases, "SW4: reset returns the four settings to their defaults")
        try check(defaults.string(forKey: "keep.me") == "x", "and removes no other key")
    }

    private static func theCapOfTwoAndTheOrder() throws {
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        let settings = AppSettings(defaults: defaults)
        settings.menuBarReadingsOn = [.ram, .battery]
        settings.menuBarReadingsOn = [.cpu, .ram, .network]
        try check(settings.menuBarReadingsOn == [.ram, .battery], "SE-42: a write of three is refused")
        defaults.set(["network", "cpu", "thermal", "moon"], forKey: AppSettings.Key.menuBarReadingsOn)
        try check(settings.menuBarReadingsOn == [.cpu, .network], "a stored set of more reads as its first two in the order")
        settings.menuBarReadingOrder = [.thermal, .network, .cpu]
        try check(settings.menuBarReadingsOn == [.network, .thermal] || settings.menuBarReadingsOn == [.thermal, .network],
                  "the order, not the stored order, decides which two stay")
        settings.menuBarStyle = .numbers
        try check(settings.menuBarModel(hasBattery: true).shownInItem == [.thermal, .network], "and which leads: the order, not the switching order")
        settings.menuBarReadingOrder = [.cpu, .cpu, .ram]
        try check(settings.menuBarReadingOrder.count == MenuBarReading.allCases.count && settings.menuBarReadingOrder.prefix(2) == [.cpu, .ram],
                  "a repeated reading in the stored order counts once")
    }

    private static func rulesFollowTheStyleTheCapAndTheBattery() throws {
        func model(_ style: MenuBarStyle, on: Set<MenuBarReading>, battery: Bool = true) -> MenuBarReadingsModel {
            MenuBarReadingsModel(style: style, on: on, hasBattery: battery)
        }
        try check(!model(.logo, on: []).available.isEmpty && model(.logo, on: [], battery: false).available == [.cpu, .ram, .network, .freeDisk, .agentLimit, .thermal],
                  "BR1: no battery row on a Mac without a battery")
        try check(model(.numbers, on: [.battery, .cpu], battery: false).shownInItem == [.cpu], "a stored Battery is not shown on a Mac without one")
        try check(model(.logo, on: [.cpu, .ram]).shownInItem.isEmpty && model(.logo, on: [.cpu]).rowsInert, "Logo shows no reading; its rows are inert")
        try check(model(.numbers, on: [.thermal, .cpu]).shownInItem == [.cpu, .thermal], "BR8: the rows' order decides")
        // Enable rules.
        let two = model(.numbers, on: [.cpu, .ram])
        try check(two.canSwitch(.cpu) && two.canSwitch(.ram), "on, with two on: can go off")
        try check(!two.canSwitch(.network) && !two.canSwitch(.thermal), "SE-43: off, with two on: dimmed")
        let one = model(.numbers, on: [.cpu])
        try check(!one.canSwitch(.cpu), "the last reading on cannot go off in a number style")
        try check(one.canSwitch(.ram), "with one on another can go on")
        try check(model(.logo, on: [.cpu]).canSwitch(.cpu), "with Logo the last one can still go off")
        try check(!one.canSwitch(.battery) || one.available.contains(.battery), "a row this Mac lacks has no switch")
        try check(!model(.numbers, on: [], battery: false).canSwitch(.battery), "no battery: its switch does not work")
        try check(two.switching(.network, on: true) == [.cpu, .ram], "a switch that does not work changes nothing")
        try check(one.switching(.ram, on: true) == [.cpu, .ram] && two.switching(.cpu, on: false) == [.ram], "switching on and off")
        // The first-two rule.
        try check(model(.logo, on: []).choosing(.numbers) == [.cpu, .ram], "SE-48: numbers with none on turn on the first two")
        try check(model(.logo, on: [.network]).choosing(.numbers) == [.network], "with one on the switches stay")
        try check(model(.numbers, on: [.cpu, .thermal]).choosing(.logo) == [.cpu, .thermal], "Logo keeps the switches")
        try check(MenuBarReadingsModel(style: .logo, order: [.battery, .cpu, .ram], on: [], hasBattery: false).choosing(.numbers) == [.cpu, .ram],
                  "the first two rows that exist here, in the user's order")
        // Through the store.
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        let settings = AppSettings(defaults: defaults)
        settings.chooseMenuBarStyle(.numbers, hasBattery: true)
        try check(settings.menuBarStyle == .numbers && settings.menuBarReadingsOn == [.cpu, .ram], "the store applies the first-two rule")
        settings.setMenuBarReading(.network, on: true, hasBattery: true)
        try check(settings.menuBarReadingsOn == [.cpu, .ram], "a third switch is refused")
        settings.setMenuBarReading(.cpu, on: false, hasBattery: true)
        settings.setMenuBarReading(.ram, on: false, hasBattery: true)
        try check(settings.menuBarReadingsOn == [.ram], "the last one on stays on in a number style")
    }

    private static func opensOnFallsBackToTheLastPage() throws {
        let pages: [PopoverPage] = [.cpu, .ram, .network]
        try check(PopoverOpensOn.lastPage.page(among: pages) == nil, "Last page leaves the popover as it is")
        try check(PopoverOpensOn.page(.ram).page(among: pages) == .ram, "a page that is on opens each time")
        try check(PopoverOpensOn.page(.disk).page(among: pages) == nil, "a page that is hidden falls back to Last page")
        try check(PopoverOpensOn.page(.battery).page(among: PopoverPage.available(hasBattery: false)) == nil, "Battery on a Mac without one falls back")
        let tabbed = PopoverPage.opensOnPages(hasBattery: true, tabbed: true)
        try check(tabbed == [.agents, .cpu, .ram, .disk] && PopoverOpensOn.page(.network).page(among: tabbed) == nil
                  && PopoverOpensOn.page(.battery).page(among: tabbed) == nil,
                  "HN2: with the tabs, Opens on offers no Network or Battery, and a saved one falls back to Last page")
        try check(PopoverPage.opensOnPages(hasBattery: true, tabbed: false) == PopoverPage.allCases, "the old rail's Opens on keeps its pages")
        try check(PopoverOpensOn(stored: "agents") == .page(.agents) && PopoverOpensOn(stored: "lastPage") == .lastPage && PopoverOpensOn(stored: "x") == .lastPage,
                  "stored form")
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        let settings = AppSettings(defaults: defaults)
        settings.popoverOpensOn = .page(.disk)
        settings.hiddenPopoverPages = [.network]
        try check(settings.popoverOpensOn == .page(.disk), "hiding another page leaves the choice")
        settings.hiddenPopoverPages = [.disk]
        try check(settings.popoverOpensOn == .lastPage, "PP3: switching the chosen page off returns the choice to Last page")
        let visible = settings.visiblePopoverPages(available: PopoverPage.allCases)
        try check(!visible.contains(.disk), "and the rail agrees")
    }

    private static let gigabyte: UInt64 = 1_000_000_000
    private static let gibibyte: UInt64 = 1_073_741_824

    private static func inputs(cpu: Double? = 34, pressure: FfiMemoryPressure? = .normal, used: UInt64? = 6 * gibibyte, total: UInt64? = 16 * gibibyte,
                               limits: [AttentionLimit] = [], thermal: ThermalLevel = .nominal, battery: BatteryHeadline? = nil,
                               free: UInt64? = 61 * gigabyte, diskTotal: UInt64? = 500 * gigabyte) -> MenuBarReadingInputs {
        MenuBarReadingInputs(cpu: cpu, memoryUsed: used, memoryTotal: total, pressure: pressure, networkReceived: 1_200_000, networkSent: 100_000,
                             diskFree: free, diskTotal: diskTotal, battery: battery, thermal: thermal, limits: limits)
    }

    private static func valuesAreBuiltFromTheAppsFigures() throws {
        let limits = [AttentionLimit(tool: .claudeCode, window: "5-hour", percentLeft: 62), AttentionLimit(tool: .codex, window: "Weekly", percentLeft: 35.4)]
        let battery = BatteryHeadline(percent: 80, state: .charging, minutes: 30)
        let all = inputs(limits: limits, thermal: .fair, battery: battery)
        func value(_ reading: MenuBarReading) throws -> MenuBarReadingValue { try require(MenuBarReadingValue.make(reading, all), "\(reading) has a value") }

        let cpu = try value(.cpu)
        try check(cpu.label == "CPU" && cpu.value == "34%", "CPU: label and the whole Mac's percent")
        let ram = try value(.ram)
        try check(ram.label == "RAM" && ram.value == "\(LookOverviewModel.gigabytes(Double(6 * gibibyte))) GB" && ram.value?.hasSuffix(" GB") == true, "RAM: the RAM page's figure")
        let network = try value(.network)
        try check(network.label == nil && network.value == ResourceFormat.rate(1_200_000, unit: .bytes) && network.secondary == ResourceFormat.rate(100_000, unit: .bytes), "Network: download over upload in MO2's unit, no label")
        var bits = all
        bits.networkUnit = .bits
        try check(MenuBarReadingValue.make(.network, bits)?.value == ResourceFormat.rate(1_200_000, unit: .bits), "and the chosen unit")
        let disk = try value(.freeDisk)
        try check(disk.label == "FREE" && disk.value == "61 GB", "FREE: decimal file units")
        let limit = try value(.agentLimit)
        try check(limit.tool == .codex && limit.label == "WEEKLY" && limit.value == "35%",
                  "Agent limit: the window closest to running out, tool and window word, percent left")
        let bat = try value(.battery)
        try check(bat.label == "BAT" && bat.value == "80%" && bat.charging, "BAT: percent, bolt while charging")
        let thermal = try value(.thermal)
        try check(thermal.label == "THERMAL" && thermal.value == "Fair", "THERMAL: macOS's state")
        for (level, word) in [(ThermalLevel.nominal, "Normal"), (.fair, "Fair"), (.serious, "Serious"), (.critical, "Critical")] {
            var heat = all
            heat.thermal = level
            try check(MenuBarReadingValue.make(.thermal, heat)?.value == word, "thermal \(word)")
        }
        try check(cpu.spoken == "CPU \(cpu.value ?? "")" && network.spoken == "Network, download \(network.value ?? ""), upload \(network.secondary ?? "")" && bat.spoken == "Battery 80%, charging"
                  && limit.spoken.hasPrefix("Codex") && limit.spoken.contains("WEEKLY"), "VoiceOver reads each reading with its name")
    }

    private static func severitiesFollowTheAppsOwnRules() throws {
        func severity(_ reading: MenuBarReading, _ inputs: MenuBarReadingInputs) -> Severity? { MenuBarReadingValue.make(reading, inputs)?.severity }
        try check(severity(.cpu, inputs(cpu: 69.9)) == .normal && severity(.cpu, inputs(cpu: 70)) == .warning && severity(.cpu, inputs(cpu: 90)) == .critical,
                  "CPU: Severity.cpu at 70 and 90")
        try check(severity(.ram, inputs(pressure: .normal, used: 15 * gibibyte)) == .normal, "RAM: a high share with normal pressure stays normal")
        try check(severity(.ram, inputs(pressure: .warning, used: 1 * gibibyte)) == .warning && severity(.ram, inputs(pressure: .critical)) == .critical,
                  "RAM: the pressure colours it")
        try check(severity(.freeDisk, inputs(free: 80 * gigabyte)) == .normal && severity(.freeDisk, inputs(free: 70 * gigabyte)) == .warning
                  && severity(.freeDisk, inputs(free: 25 * gigabyte)) == .critical, "FREE: Severity.disk at 85 and 95% used")
        func limit(_ left: Double) -> Severity? {
            severity(.agentLimit, inputs(limits: [AttentionLimit(tool: .claudeCode, window: "5-hour", percentLeft: left)]))
        }
        try check(limit(40) == .normal && limit(10) == .warning && limit(0.4) == .critical && limit(0) == .critical, "Agent limit: warning at 10% left, critical at 0")
        try check(severity(.thermal, inputs(thermal: .nominal)) == .normal && severity(.thermal, inputs(thermal: .fair)) == .normal
                  && severity(.thermal, inputs(thermal: .serious)) == .warning && severity(.thermal, inputs(thermal: .critical)) == .critical,
                  "Thermal: SP25, fair is normal")
        for (percent, state) in [(100, BatteryPowerState.charging), (4, .low), (50, .onBattery)] {
            try check(severity(.battery, inputs(battery: BatteryHeadline(percent: percent, state: state, minutes: nil))) == .normal, "Battery is never coloured: \(percent)% \(state)")
        }
        try check(severity(.network, inputs()) == .normal, "Network has no colour")
    }

    private static func unmeasuredReadingsAreDashesAndAbsentOnes() throws {
        let nothing = MenuBarReadingInputs()
        for reading in [MenuBarReading.cpu, .ram, .network, .freeDisk] {
            let value = try require(MenuBarReadingValue.make(reading, nothing), "\(reading) exists")
            try check(value.value == nil && value.displayValue == "—" && value.severity == .normal, "\(reading) unmeasured is a dash, never zero")
        }
        try check(MenuBarReadingValue.make(.network, nothing)?.displaySecondary == "—", "Network's upload is a dash too")
        try check(MenuBarReadingValue.make(.agentLimit, nothing) == nil, "BR4: Agent limit is absent while no limit is known")
        try check(MenuBarReadingValue.make(.agentLimit, inputs(limits: [AttentionLimit(tool: .codex, window: "5-hour", percentLeft: .nan)])) == nil, "a limit with no figure is not known")
        try check(MenuBarReadingValue.make(.battery, nothing) == nil, "no battery: no Battery value")
        let unread = try require(MenuBarReadingValue.make(.battery, inputs(battery: BatteryHeadline(percent: nil, state: nil, minutes: nil))), "an unreadable battery")
        try check(unread.value == nil && !unread.charging, "an unmeasured Battery draws a dash and no bolt")
        // Warming-up readings from core are not measured.
        let warming = FfiSystemUsage(cpuPercent: 0, cpuWarmingUp: true, memoryUsedBytes: nil, memoryTotalBytes: nil, memoryAppsBytes: nil, memoryWiredBytes: nil,
                                     memoryCompressedBytes: nil, cpuCores: [], cpuBrand: nil, logicalCores: nil, loadAverage: nil, swapUsedBytes: nil,
                                     swapTotalBytes: nil, memoryPressure: nil, network: FfiNetworkThroughput(receivedBytesPerSecond: 5, sentBytesPerSecond: 5),
                                     networkWarmingUp: true)
        let fromUsage = MenuBarReadingInputs(usage: warming, disk: nil, battery: nil, thermal: .nominal, limits: [], networkUnit: .bytes)
        try check(fromUsage.cpu == nil && fromUsage.networkReceived == nil, "CPU and Network warming up are not zero")
    }

    private struct Missing: Error { let message: String }
    private static func require<T>(_ value: T?, _ message: String) throws -> T {
        guard let value else { throw Missing(message: message) }
        return value
    }

    private final class CountingMachineEngine: MachineEngine, @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        private var percent: Float = 42
        var calls: Int { lock.withLock { count } }
        func answer(_ value: Float) { lock.withLock { percent = value } }
        func machineUsage() async -> FfiSystemUsage {
            let cpu = lock.withLock { count += 1; return percent }
            return FfiSystemUsage(cpuPercent: cpu, cpuWarmingUp: false, memoryUsedBytes: 8 * 1_073_741_824, memoryTotalBytes: 16 * 1_073_741_824,
                                  memoryAppsBytes: nil, memoryWiredBytes: nil, memoryCompressedBytes: nil, cpuCores: [], cpuBrand: nil, logicalCores: nil,
                                  loadAverage: nil, swapUsedBytes: nil, swapTotalBytes: nil, memoryPressure: .normal)
        }
        func diskCapacity() async -> FfiDiskCapacity? { FfiDiskCapacity(name: "HD", mountPoint: "/", totalBytes: 500_000_000_000, availableBytes: 61_000_000_000) }
    }

    private static func theTimerRunsOnlyForTheFastReadings() async throws {
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        let engine = CountingMachineEngine()
        let processEngine = ScriptedProcessEngine()
        let state = AppState(processEngine: processEngine, settings: AppSettings(defaults: defaults))
        let settings = state.settings
        let recorder = MachineRecorder(engine: engine, battery: { .reading(BatteryReading(percent: 70, state: .onBattery, minutes: 90)) })
        await recorder.sampleOnce()
        let baseline = engine.calls
        let source = MenuBarReadingsSource(settings: settings, recorder: recorder, state: state, hasBattery: true)
        source.start()
        try check(!source.isSampling && source.values.isEmpty, "Logo: no timer and no values")
        try await Task.sleep(for: .milliseconds(150))
        try check(engine.calls == baseline, "Logo: no read at all")

        settings.menuBarReadingsOn = [.freeDisk, .battery]
        settings.menuBarStyle = .numbers
        source.sync()
        try check(!source.isSampling, "Free disk and Battery need no fast reading: no timer")
        try check(source.values.map(\.reading) == [.freeDisk, .battery] && source.values.first?.value == "61 GB" && source.values.last?.value == "70%",
                  "their values come from the recorder's figures")

        settings.menuBarReadingsOn = [.cpu, .thermal]
        source.sync()
        try check(source.isSampling && source.wantsLiveUsage, "CPU in a number style starts the timer")
        try await Task.sleep(for: .milliseconds(200))
        try check(engine.calls > baseline && source.reads >= 1, "it reads the whole machine")
        try check(source.values.first?.value == "42%", "and shows its own newest reading")
        let totals = await processEngine.totalsCalls
        try check(totals == 0, "BR3: no per-process sampling is started")

        settings.menuBarStyle = .logo
        source.sync()
        try check(!source.isSampling && source.values.isEmpty, "back to Logo stops the timer")
        let stopped = engine.calls
        try await Task.sleep(for: .milliseconds(150))
        try check(engine.calls == stopped, "and stops the reads")

        // Asleep: nothing is read, and the first reading after waking is thrown away.
        settings.menuBarStyle = .numbers
        source.sync()
        source.stop()
        let direct = MenuBarReadingsSource(settings: settings, recorder: recorder, state: state, hasBattery: true)
        state.asleep = true
        let before = engine.calls
        await direct.readOnce()
        try check(engine.calls == before && direct.reads == 0, "a sleeping Mac is not read")
        state.asleep = false
        engine.answer(10)
        await direct.readOnce()
        try check(direct.reads == 1 && direct.values.first?.value == "42%", "the first reading after waking averages the sleep and is dropped")
        engine.answer(20)
        await direct.readOnce()
        try check(direct.values.first?.value == "20%", "the next one is shown")

        // A pace change restarts the timer; the observation reaches it without a call.
        settings.menuBarStyle = .numbers
        let live = MenuBarReadingsSource(settings: settings, recorder: recorder, state: state, hasBattery: true)
        live.start()
        try check(live.isSampling, "start follows the stored settings")
        settings.menuBarReadingsOn = [.freeDisk]
        try await Task.sleep(for: .milliseconds(200))
        try check(!live.isSampling, "switching the fast readings off stops the timer by itself")
        live.stop()
        state.stop()
    }

    private static func backgroundReadsFollowThermalAndTheLimit() async throws {
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        let state = AppState(processEngine: ScriptedProcessEngine(), settings: AppSettings(defaults: defaults))
        state.menuBarHasBattery = true
        let settings = state.settings
        try check(!state.menuBarWatchesHeat && !state.menuBarReadsLimits, "with Logo nothing extra runs")
        settings.menuBarReadingsOn = [.agentLimit, .thermal]
        try check(!state.menuBarWatchesHeat && !state.menuBarReadsLimits, "Logo: the readings are not shown, so nothing runs")
        settings.menuBarStyle = .numbers
        try check(state.menuBarWatchesHeat && state.menuBarReadsLimits,
                  "UG-A4 / BR11: Thermal and Agent limit shown turn on the heat observer's need and the limit read's")
        settings.menuBarReadingsOn = [.thermal]
        state.syncStatsBackground()
        // With the Overview region built the observer runs for it whatever the menu bar shows, so "stops" can only be seen without it.
        let overview = state.shows(.overview)
        try check(state.statsFacts.thermal.isObserving && !state.menuBarReadsLimits, "Thermal alone: thermal observing starts, no limit read is asked for")
        settings.menuBarReadingsOn = [.cpu]
        state.syncStatsBackground()
        try check(overview || !state.statsFacts.thermal.isObserving, "Thermal off: the observer stops")
        state.stopStatsBackground()
        state.stop()
    }

    /// A whole-machine engine that answers what a check scripts and counts its calls.
    private final class ScriptedMachineEngine: MachineEngine, @unchecked Sendable {
        private let lock = NSLock()
        private var calls = 0
        private var next: FfiSystemUsage?
        var callCount: Int { lock.withLock { calls } }
        func answer(cpu: Float, received: UInt64 = 0, sent: UInt64 = 0) { lock.withLock { next = usage(cpu: cpu, received: received, sent: sent) } }
        func machineUsage() async -> FfiSystemUsage { lock.withLock { calls += 1; return next ?? usage(cpu: 0, received: 0, sent: 0) } }
        func diskCapacity() async -> FfiDiskCapacity? { nil }
    }

    nonisolated private static func usage(cpu: Float, received: UInt64, sent: UInt64, memory: UInt64 = 8 * 1_073_741_824) -> FfiSystemUsage {
        FfiSystemUsage(cpuPercent: cpu, cpuWarmingUp: false, memoryUsedBytes: memory, memoryTotalBytes: 16 * 1_073_741_824, memoryAppsBytes: nil,
                       memoryWiredBytes: nil, memoryCompressedBytes: nil, cpuCores: [], cpuBrand: nil, logicalCores: nil, loadAverage: nil,
                       swapUsedBytes: nil, swapTotalBytes: nil, memoryPressure: .normal,
                       network: FfiNetworkThroughput(receivedBytesPerSecond: received, sentBytesPerSecond: sent), networkWarmingUp: false)
    }

    /// Core keeps one sampler: a rate is since the previous call from anyone. While the menu bar reads, the 10 s tick makes no call of its own
    /// and records the time-weighted average of those reads; when they stop it calls again.
    private static func theRecordAveragesTheMenuBarReadsInsteadOfCallingCore() async throws {
        let engine = ScriptedMachineEngine()
        var clock = Date(timeIntervalSince1970: 1_800_000_000)
        let begin = clock
        let recorder = MachineRecorder(engine: engine, now: { clock }, battery: { .absent })
        engine.answer(cpu: 50)
        await recorder.sampleOnce()
        try check(engine.callCount == 1 && recorder.record.samples.last?.cpu == 50, "no menu bar reads: the tick calls core as before")
        recorder.feedFromMenuBar(true)
        // Reads at 1 s, 3 s and 10 s into the stretch cover 1, 2 and 7 s.
        for (second, cpu, received) in [(1.0, Float(10), UInt64(100)), (3, 40, 200), (10, 70, 300)] {
            clock = begin.addingTimeInterval(second)
            engine.answer(cpu: cpu, received: received, sent: received / 2)
            _ = await recorder.readUsageNow()
            recorder.keepMenuRead()
        }
        let calls = engine.callCount
        await recorder.sampleOnce()
        let sample = try require(recorder.record.samples.last, "the tick recorded")
        try check(engine.callCount == calls, "while the menu bar reads, the tick makes no call of its own")
        try check(abs((sample.cpu ?? -1) - 58) < 0.001, "CPU is each read's percent weighted by its time: 58, got \(String(describing: sample.cpu))")
        try check(abs((sample.networkReceived ?? -1) - 260) < 0.5 && abs((sample.networkSent ?? -1) - 130) < 0.5,
                  "network is total bytes over total time, got \(String(describing: sample.networkReceived))")
        try check(abs((recorder.latest?.cpuPercent ?? -1) - 58) < 0.001 && recorder.latest?.memoryUsedBytes == 8 * 1_073_741_824, "the newest figure is the average; memory is the newest read's")
        // The next tick has no read since: it calls core itself and records that reading.
        clock = begin.addingTimeInterval(20)
        engine.answer(cpu: 30)
        await recorder.sampleOnce()
        try check(engine.callCount == calls + 1 && recorder.record.samples.last?.cpu == 30, "no read since the last tick: it calls core")
        // The source stopped: the recorder goes back to its own call even with an old read waiting.
        clock = begin.addingTimeInterval(21)
        _ = await recorder.readUsageNow()
        recorder.keepMenuRead()
        recorder.feedFromMenuBar(false)
        clock = begin.addingTimeInterval(30)
        engine.answer(cpu: 20)
        let before = engine.callCount
        await recorder.sampleOnce()
        try check(engine.callCount == before + 1 && recorder.record.samples.last?.cpu == 20, "the menu bar stopped: the tick calls core again")

        // The CPU alert's 5-minute hold reads the record's 10 s figures: at a steady 95 % they are the same with and without the menu bar.
        func series(feeding: Bool) async -> [Double?] {
            let engine = ScriptedMachineEngine()
            var now = begin
            let recorder = MachineRecorder(engine: engine, now: { now }, battery: { .absent })
            engine.answer(cpu: 95)
            await recorder.sampleOnce()
            recorder.feedFromMenuBar(feeding)
            for tick in 1...31 {
                if feeding {
                    for second in 1...9 {
                        now = begin.addingTimeInterval(Double(tick - 1) * 10 + Double(second))
                        _ = await recorder.readUsageNow()
                        recorder.keepMenuRead()
                    }
                }
                now = begin.addingTimeInterval(Double(tick) * 10)
                if feeding { _ = await recorder.readUsageNow(); recorder.keepMenuRead() }
                await recorder.sampleOnce()
            }
            return recorder.record.samples.map(\.cpu)
        }
        let plain = await series(feeding: false), fed = await series(feeding: true)
        try check(plain.count == 32 && plain == fed && fed.allSatisfy { abs(($0 ?? 0) - 95) < 0.001 },
                  "the alert's 5-minute hold sees the same 10 s figures with or without the menu bar's reads")

        // The source tells the recorder: sampling feeds it, Logo does not.
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        let state = AppState(processEngine: ScriptedProcessEngine(), settings: AppSettings(defaults: defaults))
        defer { state.stop() }
        let recorder2 = MachineRecorder(engine: ScriptedMachineEngine(), battery: { .absent })
        let source = MenuBarReadingsSource(settings: state.settings, recorder: recorder2, state: state, hasBattery: false)
        source.start()
        try check(!recorder2.isFedByMenuBar, "Logo: the recorder reads for itself")
        state.settings.menuBarStyle = .numbers
        state.settings.menuBarReadingsOn = [.cpu]
        source.sync()
        try check(source.isSampling && recorder2.isFedByMenuBar, "a sampling source feeds the recorder")
        state.settings.refreshInterval = 5
        source.sync()
        try check(recorder2.isFedByMenuBar, "a new pace keeps it fed")
        state.settings.menuBarStyle = .logo
        source.sync()
        try check(!source.isSampling && !recorder2.isFedByMenuBar, "stopping hands the reading back to the recorder")
        source.stop()
    }

    /// BR8: while a Readings row is held, the status item draws the held order as the Preview does, and goes back on drop or cancel.
    private static func theItemFollowsTheOrderOfADragInProgress() throws {
        let (defaults, cleanup) = suite()
        defer { cleanup() }
        let state = AppState(processEngine: ScriptedProcessEngine(), settings: AppSettings(defaults: defaults))
        defer { state.stop() }
        state.settings.menuBarStyle = .numbers
        state.settings.menuBarReadingsOn = [.cpu, .ram]
        let source = MenuBarReadingsSource(settings: state.settings, recorder: MachineRecorder(engine: ScriptedMachineEngine(), battery: { .absent }),
                                           state: state, hasBattery: false)
        try check(source.values.map(\.reading) == [.cpu, .ram], "the item draws the stored order")
        source.heldOrder = [.ram, .cpu]
        try check(source.values.map(\.reading) == [.ram, .cpu], "a held order is drawn at once")
        source.heldOrder = nil
        try check(source.values.map(\.reading) == [.cpu, .ram], "dropped or cancelled, the stored order is back")
    }
}

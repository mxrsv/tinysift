import Foundation
import TinyEngine

/// The Battery page as both surfaces share it: its words, its drain, its app list and when it reads the energy counters. The
/// counters are fed from fixtures, so a read is counted, never measured.
@MainActor enum BatteryPageTests {
    static func run() async throws {
        try headlineWordsMatchTheMock()
        try headlineLeavesWhatMacOSDidNotGiveUnavailable()
        try theItemIsListedOnlyForABatteryThatAnswered()
        try drainFollowsTheNewestStretchOnBattery()
        try drainHidesOffBatteryAndDashesUntilEnoughIsRecorded()
        try trackersKeepTheirBaselineForTooShortAWindow()
        try appRowsNameSessionsByRepoAndSkipTheQuietAndTheRefused()
        try appRowsSayWhyTheyAreEmpty()
        try await popoverReadsOncePerOpenForAListedBattery()
        try await windowReadsBetweenStartAndStopOnly()
        try await nothingReadsWhileEverythingIsClosedOrThereIsNoBattery()
        try await listsJoinTheCurrentSample()
        print("PASS: 12 battery page checks (words, unavailable fields, listing, drain stretch and limits, trackers, app rows, empty states, popover reads, window reads, no reads, lists)")
    }

    // MARK: Words

    private static func reading(_ percent: Int?, _ state: BatteryPowerState?, minutes: Int? = nil) -> BatteryAvailability {
        .reading(BatteryReading(percent: percent, state: state, minutes: minutes))
    }

    private static func headlineWordsMatchTheMock() throws {
        let onBattery = BatteryPage.headline(reading(72, .onBattery, minutes: 180))
        try check(onBattery?.line == "On battery, 3 h left" && onBattery?.percentText == "72%" && onBattery?.isLow == false, "on battery, 3 h left")
        try check(onBattery?.stateWords == "On battery" && onBattery?.timeKey == "Time left" && onBattery?.timeText == "3 h", "the window splits the same facts")
        let low = BatteryPage.headline(reading(12, .low, minutes: 24))
        try check(low?.line == "On battery, 24 min left" && low?.isLow == true, "low uses the same words and sets the flag")
        let charging = BatteryPage.headline(reading(58, .charging, minutes: 48))
        try check(charging?.line == "Charging, full in 48 min" && charging?.isCharging == true && charging?.timeKey == "Full in" && charging?.timeText == "48 min",
                  "charging, full in 48 min")
        let held = BatteryPage.headline(reading(80, .pluggedNotCharging, minutes: 99))
        try check(held?.line == "Plugged in, not charging" && held?.timeText == nil && held?.timeKey == "Time left", "plugged in has no time, whatever macOS left in it")
        try check(BatteryPage.headline(reading(72, .onBattery, minutes: 192))?.line == "On battery, 3 h 12 min left", "hours and minutes")
        try check([1, 59, 60, 61, 120].map { BatteryPage.duration(minutes: $0) } == ["1 min", "59 min", "1 h", "1 h 1 min", "2 h"], "duration format")
    }

    private static func headlineLeavesWhatMacOSDidNotGiveUnavailable() throws {
        try check(BatteryPage.headline(reading(72, .onBattery))?.line == "On battery", "no minutes is the state words alone, not an estimate")
        try check(BatteryPage.headline(reading(72, .onBattery, minutes: 0))?.line == "On battery", "0 minutes is not an estimate")
        try check(BatteryPage.headline(reading(40, .charging))?.line == "Charging", "charging without minutes")
        let noLevel = BatteryPage.headline(reading(nil, .onBattery, minutes: 30))
        try check(noLevel?.percentText == PopoverReadings.unavailable && noLevel?.line == "On battery, 30 min left", "a missing level is a dash, the rest still shows")
        let noState = BatteryPage.headline(reading(72, nil, minutes: 30))
        try check(noState?.percentText == "72%" && noState?.line == nil && noState?.stateWords == nil && noState?.timeText == nil, "a missing state shows no words")
        let unreadable = BatteryPage.headline(.unreadable)
        try check(unreadable?.percentText == PopoverReadings.unavailable && unreadable?.line == nil && unreadable?.timeText == nil, "unreadable is every figure unavailable")
        try check(BatteryPage.headline(.absent) == nil && BatteryPage.headline(nil) == nil, "no battery and no answer yet have no headline")
    }

    private static func theItemIsListedOnlyForABatteryThatAnswered() throws {
        try check(!BatteryPage.isListed(nil), "before the first tick it is not listed")
        try check(!BatteryPage.isListed(.absent), "a Mac without a battery lists nothing")
        try check(BatteryPage.isListed(.unreadable) && BatteryPage.isListed(reading(50, .onBattery)), "unreadable and read batteries are listed")
        try check(BatteryPage.readsEnergy(reading(50, .onBattery), showsApps: true), "a listed battery with the list on reads")
        try check(!BatteryPage.readsEnergy(reading(50, .onBattery), showsApps: false), "the list off reads nothing")
        try check(!BatteryPage.readsEnergy(.absent, showsApps: true) && !BatteryPage.readsEnergy(nil, showsApps: true), "no battery reads nothing")
    }

    // MARK: Drain

    private static let start = Date(timeIntervalSince1970: 1_800_000_000)

    private typealias Point = (at: TimeInterval, percent: Double?, onBattery: Bool?)

    private static func record(_ points: [Point]) -> MachineRecord {
        var record = MachineRecord()
        for point in points {
            record.append(MachineSample(at: start.addingTimeInterval(point.at), cpu: nil, memoryUsed: nil, batteryPercent: point.percent,
                                        onBattery: point.onBattery))
        }
        return record
    }

    /// Whole percents every 10 s, as the recorder keeps them, falling `perHour` from `level` at `from`.
    private static func falling(from: TimeInterval, to: TimeInterval, level: Double, perHour: Double) -> [Point] {
        stride(from: from, through: to, by: 10).map { ($0, (level - perHour * ($0 - from) / 3600).rounded(), true) }
    }

    private static func rate(_ drain: BatteryDrain) -> Double? {
        if case .rate(let value) = drain { value } else { nil }
    }

    private static func drainFollowsTheNewestStretchOnBattery() throws {
        let steady = rate(BatteryDrain.measure(record(falling(from: 0, to: 1_800, level: 72, perHour: 14))))
        try check(steady.map { (13...15).contains($0) } == true, "14 %/h in whole percents reads about 14: \(String(describing: steady))")
        let light = rate(BatteryDrain.measure(record(falling(from: 0, to: 1_800, level: 72, perHour: 6))))
        try check(light.map { (5...7).contains($0) } == true, "6 %/h reads about 6: \(String(describing: light))")

        // Charging first: its rising level is no part of the drain.
        let charging: [Point] = stride(from: 0.0, through: 1_200, by: 10).map { ($0, 40 + $0 / 60, false) }
        let afterCharging = rate(BatteryDrain.measure(record(charging + falling(from: 1_210, to: 2_410, level: 80, perHour: 12))))
        try check(afterCharging.map { (11...13).contains($0) } == true, "a charging stretch before it is left out: \(String(describing: afterCharging))")

        // A sleep ends the stretch: only what came after it counts, even though the level fell a lot meanwhile.
        let slept = rate(BatteryDrain.measure(record(falling(from: 0, to: 1_200, level: 90, perHour: 12)
                                                      + falling(from: 1_800, to: 2_800, level: 70, perHour: 12))))
        try check(slept.map { (11...13).contains($0) } == true, "a gap longer than the record allows ends the stretch: \(String(describing: slept))")

        // A sample with no level ends it too.
        var withHole = falling(from: 0, to: 500, level: 80, perHour: 12)
        withHole.append((510, nil, true))
        withHole += falling(from: 520, to: 1_020, level: 78, perHour: 12)
        try check(BatteryDrain.measure(record(withHole)) == .unavailable, "a sample without a level ends the stretch")
    }

    private static func drainHidesOffBatteryAndDashesUntilEnoughIsRecorded() throws {
        let falls = falling(from: 0, to: 1_800, level: 72, perHour: 14)
        try check(BatteryDrain.measure(MachineRecord()) == .hidden, "an empty record has no drain to show")
        try check(BatteryDrain.measure(record(falls + [(1_810, 80, false)])) == .hidden, "plugged in or charging now hides Drain")
        try check(BatteryDrain.measure(record(falls + [(1_810, 80, nil)])) == .hidden, "no state now hides Drain")
        try check(BatteryDrain.measure(record(falling(from: 0, to: 840, level: 72, perHour: 14))) == .unavailable, "14 minutes is not enough")
        try check(BatteryDrain.measure(record(falling(from: 0, to: 1_800, level: 72, perHour: 0))) == .unavailable, "a flat level has no rate yet")
        try check(BatteryDrain.measure(record(falling(from: 0, to: 1_800, level: 72, perHour: 2))) == .unavailable, "one percent is not a rate yet")
        // Both limits are inclusive: exactly 15 minutes and exactly two percents is a rate.
        let atLimits = falling(from: 0, to: BatteryDrain.minimumSpan, level: 72, perHour: 8)
        try check(atLimits.first?.percent == 72 && atLimits.last?.percent == 70 && rate(BatteryDrain.measure(record(atLimits))) != nil,
                  "15 minutes and a 2% fall is enough")
        // A missed tick shorter than a sleep does not cut the stretch.
        let missedTick = falling(from: 0, to: 1_800, level: 72, perHour: 14).filter { $0.at != 900 }
        try check(rate(BatteryDrain.measure(record(missedTick))).map { (13...15).contains($0) } == true, "a 20 s silence is not a sleep")
        try check(BatteryDrain.measure(record(falls + [(1_810, nil, true)])) == .unavailable, "on battery with no level now is a dash, not hidden")
        try check(BatteryDrain.hidden.text == nil && BatteryDrain.unavailable.text == PopoverReadings.unavailable, "hidden has no text, unavailable a dash")
        try check(BatteryDrain.rate(14.2).text == "14% per hour" && BatteryDrain.rate(0.4).text == "Under 1% per hour", "the drain text")
    }

    // MARK: Trackers

    private static func id(_ pid: UInt32) -> ProcessIdentity { ProcessIdentity(pid: pid, startTime: UInt64(pid)) }

    private static func snapshot(_ uptime: TimeInterval, _ nanojoules: [ProcessIdentity: UInt64]) -> EnergySnapshot {
        EnergySnapshot(uptime: uptime, wall: 2_000 + uptime, readings: nanojoules.mapValues { EnergyReading(startAbstime: 7, nanojoules: $0) }, unreadable: 0)
    }

    private static func trackersKeepTheirBaselineForTooShortAWindow() throws {
        let first = snapshot(100, [id(1): 1_000_000_000])
        let opened = EnergyTracker.empty.opened(with: first)
        try check(opened.outcome == .needsBaseline && opened.baseline == first, "the first open has only a baseline")

        let early = snapshot(110, [id(1): 9_000_000_000])
        try check(opened.opened(with: early) == opened, "a second open 10 s later keeps the old baseline and the last outcome")

        let exact = snapshot(130, [id(1): 7_000_000_000])
        let ranked = opened.opened(with: exact)
        guard case .window(let window)? = ranked.outcome else { throw CheckFailure(message: "30 s is long enough to rank") }
        try check(window.deltas == [id(1): 6_000_000_000] && window.elapsed == 30, "the span since the first open is ranked")
        try check(ranked.baseline == exact, "a ranking makes this open the next baseline")
        try check(ranked.opened(with: snapshot(140, [id(1): 8_000_000_000])) == ranked, "and a quick open after that keeps both again")

        let zeros = snapshot(300, [id(1): 0, id(2): 0])
        let unsupported = ranked.opened(with: zeros)
        try check(unsupported.outcome == .unavailable && unsupported.baseline == zeros, "a counter that reads zero everywhere is its own outcome")
        try check(EnergyTracker.empty.opened(with: zeros).outcome == .unavailable, "even on the first open")

        // The window ranks since it opened: its baseline never moves.
        let window0 = EnergyTracker.start(with: first)
        try check(window0.outcome == .needsBaseline, "a window that just opened has nothing to rank")
        try check(window0.refreshed(with: snapshot(105, [id(1): 9_000_000_000])) == window0, "a tick a few seconds in changes nothing")
        guard case .window(let sixSeconds)? = window0.refreshed(with: snapshot(106, [id(1): 4_000_000_000])).outcome else {
            throw CheckFailure(message: "the window ranks after 6 s")
        }
        try check(sixSeconds.elapsed == 6 && sixSeconds.deltas == [id(1): 3_000_000_000], "6 s in, the window ranks since it opened")
        let tick = window0.refreshed(with: snapshot(160, [id(1): 4_000_000_000]))
        let later = tick.refreshed(with: snapshot(400, [id(1): 31_000_000_000]))
        guard case .window(let sinceOpened)? = later.outcome else { throw CheckFailure(message: "the window ranks") }
        try check(tick.baseline == first && later.baseline == first && sinceOpened.elapsed == 300 && sinceOpened.deltas == [id(1): 30_000_000_000],
                  "every tick is ranked against the snapshot taken when the window opened")
    }

    // MARK: App rows

    private static func process(_ pid: UInt32, _ name: String, cpu: Float? = 10, app: Bool = false, parent: UInt32? = nil) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name, user: "me", isCurrentUser: true, parentPid: parent, startTime: UInt64(pid), cpuPercent: cpu,
                       cpuMeasured: cpu != nil, memoryBytes: 100, executablePath: app ? "/Applications/\(name).app/Contents/MacOS/\(name)" : nil,
                       refusal: nil)
    }

    private static func group(_ name: String, _ members: [FfiProcessInfo], app: Bool = true) -> AppGroup {
        AppGroup(id: name.lowercased(), name: name, bundlePath: app ? "/Applications/\(name).app" : nil, members: members)
    }

    /// 60 s at 1000 mW is 60e9 nJ; the popover's floor is 100 mW, which is 6e9.
    private static func energy(_ nanojoules: [UInt32: UInt64], elapsed: TimeInterval = 60) -> EnergyOutcome {
        .window(EnergyWindow(deltas: Dictionary(uniqueKeysWithValues: nanojoules.map { (id($0.key), $0.value) }), elapsed: elapsed, unreadable: 2))
    }

    private static func appRowsNameSessionsByRepoAndSkipTheQuietAndTheRefused() throws {
        let chrome = [process(1, "Chrome", cpu: 40, app: true), process(2, "Chrome Helper", cpu: 20, parent: 1)]
        let editor = [process(3, "Editor", cpu: 5, app: true), process(4, "claude", cpu: 80, parent: 3)]
        let rows = chrome + editor + [process(5, "daemon"), process(6, "Mail", app: true), process(7, "Ghost", app: true), process(8, "Notes", cpu: 30, app: true)]
        let sessions = AgentSessions.make(rows, workingDirectories: [4: "/Users/me/dev/tinysift"])
        let groups = [group("Chrome", chrome), group("Editor", editor), group("daemon", [rows[4]], app: false), group("Mail", [rows[5]]),
                      group("Ghost", [rows[6]]), group("Notes", [rows[7]])]
        // Mail spent 50 mW; Ghost's only process refused the read, so it has no delta at all.
        let outcome = energy([1: 60_000_000_000, 2: 30_000_000_000, 3: 12_000_000_000, 4: 45_000_000_000, 5: 30_000_000_000, 6: 3_000_000_000,
                              8: 20_000_000_000])

        guard case .ranked(let popover) = BatteryApps.make(.popover, outcome: outcome, groups: groups, sessions: sessions) else {
            throw CheckFailure(message: "the popover ranks")
        }
        try check(popover.map(\.name) == ["Chrome", "tinysift", "Notes", "Editor"], "the top applications and sessions, background left out before the limit: \(popover.map(\.name))")
        try check(popover.map(\.place) == [1, 2, 3, 4] && popover[3].ratio == 12.0 / 90.0 && popover[0].ratio == 1 && popover[1].ratio == 0.5 && popover[2].ratio == 20.0 / 90.0, "places and bars against the leader")
        try check(popover[1].id == .session(sessions[0].id) && popover[1].tool == .claudeCode && popover[1].icon == nil, "a session is its own row, with its tool")
        try check(popover[0].id == .group("chrome") && popover[0].tool == nil && popover[0].icon == .app(bundlePath: "/Applications/Chrome.app"),
                  "an app row keeps its group id and its icon")
        try check(popover[0].cpuPercent == 60 && popover[1].cpuPercent == 80, "each row carries its CPU")

        guard case .ranked(let window) = BatteryApps.make(.window, outcome: outcome, groups: groups, sessions: sessions) else {
            throw CheckFailure(message: "the window ranks")
        }
        try check(window.map(\.name) == ["Chrome", "tinysift", "daemon", "Notes", "Editor", "Mail"], "the window adds background and keeps the quiet: \(window.map(\.name))")
        try check(window.map(\.place) == [1, 2, 3, 4, 5, 6] && !window.contains { $0.name == "Ghost" }, "a refused process is left out, never ranked as zero")
        try check(window.first { $0.name == "daemon" }?.id == .group("daemon"), "a background row is a group row")

        // The editor's row is what the editor uses itself: the agent below it counts once, under its session.
        let withoutSessions = BatteryApps.make(.popover, outcome: outcome, groups: groups, sessions: [])
        guard case .ranked(let plain) = withoutSessions else { throw CheckFailure(message: "ranks without sessions") }
        try check(plain.map(\.name) == ["Chrome", "Editor", "Notes"], "without sessions the agent's energy stays with its editor: \(plain.map(\.name))")
    }

    private static func appRowsSayWhyTheyAreEmpty() throws {
        let busy = [group("Busy", [process(1, "Busy", app: true)])]
        let tiny = energy([1: 1_000_000_000])
        let popover = BatteryApps.Surface.popover, window = BatteryApps.Surface.window
        try check(BatteryApps.make(popover, outcome: nil, groups: busy, sessions: []) == .waiting, "nothing read yet is waiting")
        try check(BatteryApps.make(popover, outcome: .needsBaseline, groups: nil, sessions: []) == .firstOpen, "the first open needs no sample to say so")
        try check(BatteryApps.make(window, outcome: .needsBaseline, groups: busy, sessions: []) == .collecting, "a window that just opened is collecting")
        try check(BatteryApps.make(popover, outcome: .unavailable, groups: busy, sessions: []) == .unavailable, "a silent counter is not a quiet machine")
        try check(BatteryApps.make(popover, outcome: tiny, groups: nil, sessions: []) == .waiting, "a window waits for the sample it ranks against")
        try check(BatteryApps.make(popover, outcome: tiny, groups: busy, sessions: []) == .quiet, "below the floor the popover shows no rows")
        try check(BatteryApps.make(window, outcome: energy([:]), groups: busy, sessions: []) == .quiet, "nothing measured is quiet in the window")
        try check(BatteryApps.make(popover, outcome: tiny, groups: busy, sessions: [], showsApps: false) == .hidden, "the switch hides the list whatever was read")
        try check(BatteryApps.make(window, outcome: .unavailable, groups: nil, sessions: [], showsApps: false) == .hidden, "on both surfaces")
        try check(popover.scope == "CPU energy since last open" && window.scope == "CPU energy · since you opened Battery", "each surface names its span")
    }

    // MARK: Reads

    private final class QuietMachineEngine: MachineEngine, @unchecked Sendable {
        func machineUsage() async -> FfiSystemUsage {
            FfiSystemUsage(cpuPercent: 10, cpuWarmingUp: false, memoryUsedBytes: nil, memoryTotalBytes: nil, memoryAppsBytes: nil, memoryWiredBytes: nil,
                           memoryCompressedBytes: nil, cpuCores: [], cpuBrand: nil, logicalCores: nil, loadAverage: nil, swapUsedBytes: nil,
                           swapTotalBytes: nil, memoryPressure: nil)
        }
        func diskCapacity() async -> FfiDiskCapacity? { nil }
    }

    /// Counts the energy reads and answers with the counters it is given at the uptime it is given.
    @MainActor private final class EnergyReads {
        var count = 0
        var uptime: TimeInterval = 100
        var nanojoules: [ProcessIdentity: UInt64] = [ProcessIdentity(pid: 1, startTime: 1): 1_000_000_000]
        func read() -> EnergySnapshot {
            count += 1
            return BatteryPageTests.snapshot(uptime, nanojoules)
        }
    }

    /// With a recorder that has answered `battery`, or, for `nil`, one that has not ticked yet.
    private static func makeState(_ battery: BatteryAvailability?, reads: EnergyReads) async -> AppState {
        let state = AppState(processEngine: ScriptedProcessEngine())
        state.readEnergy = { reads.read() }
        let recorder = MachineRecorder(engine: QuietMachineEngine(), battery: { battery ?? .absent })
        if battery != nil { await recorder.sampleOnce() }
        state.machine = recorder
        return state
    }

    private static func popoverReadsOncePerOpenForAListedBattery() async throws {
        let reads = EnergyReads()
        let state = await makeState(reading(60, .onBattery, minutes: 120), reads: reads)
        try check(state.batteryListed && state.batteryHeadline?.line == "On battery, 2 h left", "the recorder's battery lists the page")
        state.popoverOpen = true
        try check(reads.count == 1 && state.batteryPopoverEnergy.outcome == .needsBaseline, "the first open reads once and only sets a baseline")
        state.popoverOpen = true
        try check(reads.count == 1, "setting it open again is not an open")
        state.popoverOpen = false
        try check(reads.count == 1, "closing reads nothing")
        reads.uptime = 110
        state.popoverOpen = true
        state.popoverOpen = false
        try check(reads.count == 2 && state.batteryPopoverEnergy.outcome == .needsBaseline && state.batteryPopoverEnergy.baseline?.uptime == 100,
                  "an open 10 s later reads once and keeps the old baseline and outcome")
        reads.uptime = 160
        reads.nanojoules = [ProcessIdentity(pid: 1, startTime: 1): 13_000_000_000]
        state.popoverOpen = true
        guard case .window(let window)? = state.batteryPopoverEnergy.outcome else { throw CheckFailure(message: "the third open ranks") }
        try check(reads.count == 3 && window.elapsed == 60 && window.deltas.values.first == 12_000_000_000, "a normal window ranks the span since the first open")
        state.popoverOpen = false

        let unreadable = EnergyReads()
        let silent = await makeState(.unreadable, reads: unreadable)
        silent.popoverOpen = true
        try check(unreadable.count == 1 && silent.batteryHeadline?.percentText == PopoverReadings.unavailable, "an unreadable battery is still listed and still reads once")
        silent.stop()
        state.stop()
    }

    private static func windowReadsBetweenStartAndStopOnly() async throws {
        let reads = EnergyReads()
        let state = await makeState(reading(60, .onBattery), reads: reads)
        state.refreshBatteryWindow()
        try check(reads.count == 0 && state.batteryWindowEnergy == nil, "a tick before start reads nothing")
        state.startBatteryWindow()
        state.startBatteryWindow()
        try check(reads.count == 1 && state.batteryWindowEnergy?.outcome == .needsBaseline, "start reads the baseline once, however often it is called")
        reads.uptime = 105
        state.refreshBatteryWindow()
        try check(reads.count == 2 && state.batteryWindowEnergy?.outcome == .needsBaseline, "a tick 5 s in reads and keeps collecting")
        reads.uptime = 160
        reads.nanojoules = [ProcessIdentity(pid: 1, startTime: 1): 7_000_000_000]
        state.refreshBatteryWindow()
        guard case .window(let window)? = state.batteryWindowEnergy?.outcome else { throw CheckFailure(message: "the window ranks after 60 s") }
        try check(reads.count == 3 && window.elapsed == 60 && state.batteryWindowEnergy?.baseline?.uptime == 100, "ranked since the window opened")
        try check(state.batteryPopoverEnergy == .empty, "the popover's memory is its own")

        state.visible = false
        state.refreshBatteryWindow()
        state.stopBatteryWindow()
        state.startBatteryWindow()
        try check(reads.count == 3, "a hidden window reads nothing")
        state.visible = true
        state.asleep = true
        state.startBatteryWindow()
        try check(reads.count == 3, "a sleeping Mac reads nothing")
        state.asleep = false
        try check(state.batteryWindowApps == .waiting, "a stopped window has no list")
        state.startBatteryWindow()
        try check(reads.count == 4 && state.batteryWindowEnergy?.baseline?.uptime == 160, "start after stop takes a new baseline")
        state.stopBatteryWindow()
        state.refreshBatteryWindow()
        try check(reads.count == 4 && state.batteryWindowEnergy == nil, "stop drops the baseline and the reads")
        state.stop()
    }

    private static func nothingReadsWhileEverythingIsClosedOrThereIsNoBattery() async throws {
        for battery in [BatteryAvailability.absent, nil] {
            let reads = EnergyReads()
            let state = await makeState(battery, reads: reads)
            state.popoverOpen = true
            state.popoverOpen = false
            state.startBatteryWindow()
            state.refreshBatteryWindow()
            try check(reads.count == 0 && !state.batteryListed && state.batteryHeadline == nil && state.batteryWindowEnergy == nil,
                      "no battery (\(String(describing: battery))) means no read and no page")
            state.stop()
        }
        let reads = EnergyReads()
        let noRecorder = AppState(processEngine: ScriptedProcessEngine())
        noRecorder.readEnergy = { reads.read() }
        noRecorder.popoverOpen = true
        noRecorder.startBatteryWindow()
        try check(reads.count == 0 && noRecorder.batteryDrain == .hidden, "a release with no recorder never reads")
        noRecorder.stop()

        let listed = await makeState(reading(60, .onBattery), reads: reads)
        listed.requestRefresh()
        await listed.waitForRefresh()
        listed.screen = .cpu
        try check(reads.count == 0, "a listed battery with the popover closed and no window started reads nothing")
        listed.stop()
    }

    private static func listsJoinTheCurrentSample() async throws {
        let reads = EnergyReads()
        reads.nanojoules = [ProcessIdentity(pid: 1, startTime: 1): 1_000_000_000, ProcessIdentity(pid: 2, startTime: 2): 1_000_000_000]
        let state = await makeState(reading(60, .onBattery), reads: reads)
        guard let recorder = state.machine else { throw CheckFailure(message: "the state has the recorder") }
        state.popoverOpen = true
        try check(PopoverReadings(state: state, recorder: recorder).batteryList == .note(BatteryPage.firstOpenCopy),
                  "the popover the user sees says the first open has nothing to compare with")
        state.startBatteryWindow()
        reads.uptime = 160
        reads.nanojoules = [ProcessIdentity(pid: 1, startTime: 1): 61_000_000_000, ProcessIdentity(pid: 2, startTime: 2): 41_000_000_000]
        state.popoverOpen = false
        state.popoverOpen = true
        state.refreshBatteryWindow()
        try check(state.batteryPopoverApps == .waiting, "ranked rows wait for the popover's own sample")
        state.apply(ResourceHistoryTests.snapshot(10, [process(1, "Orchard", app: true), process(2, "daemon")], cpu: 10, used: 100))
        guard case .ranked(let popover) = state.batteryPopoverApps else { throw CheckFailure(message: "the popover lists after a sample") }
        try check(popover.map(\.name) == ["Orchard"], "the popover lists applications only: \(popover.map(\.name))")
        try check(PopoverReadings(state: state, recorder: recorder).batteryList == .rows(popover),
                  "the popover's readings carry the same rows the state ranked")
        guard case .ranked(let window) = state.batteryWindowApps else { throw CheckFailure(message: "the window lists after a sample") }
        try check(window.map(\.name) == ["Orchard", "daemon"] && window.map(\.place) == [1, 2], "the window adds background: \(window.map(\.name))")

        // Hiding the window or leaving the screen drops the baseline, not the list: it stays until the new span ranks (6 s).
        state.stopBatteryWindow()
        try check(state.batteryWindowApps == .ranked(window), "a stopped window keeps showing its last list")
        state.startBatteryWindow()
        try check(state.batteryWindowEnergy?.outcome == .needsBaseline && state.batteryWindowApps == .ranked(window),
                  "a new window collecting still shows the last list, not 'Apps show after 6 seconds'")
        reads.uptime = 165
        state.refreshBatteryWindow()
        try check(state.batteryWindowApps == .ranked(window), "five seconds in it is still the last list")
        reads.uptime = 170
        reads.nanojoules = [ProcessIdentity(pid: 1, startTime: 1): 62_000_000_000, ProcessIdentity(pid: 2, startTime: 2): 91_000_000_000]
        state.refreshBatteryWindow()
        guard case .ranked(let renewed) = state.batteryWindowApps else { throw CheckFailure(message: "the new span ranks after 6 s") }
        try check(renewed.map(\.name) == ["daemon", "Orchard"], "the new span's own ranking replaces the kept one: \(renewed.map(\.name))")
        state.stop()
    }
}

import Foundation
import IOKit.ps
import TinyEngine

/// The battery level and the per-process energy deltas (spec, Battery; R9). The parsers and the ranking run on fixtures;
/// the two live reads only prove they answer coherently on the Mac that runs the checks, not that the numbers are right.
@MainActor enum BatteryTests {
    static func run() throws {
        try noInternalBatteryIsAbsent()
        try fourStatesTellTheChargerFromTheBattery()
        try timesAreNeverZeroOrNegative()
        try levelIsARatioAndNeverGuessed()
        try firstOpenNeedsABaselineAndAnUnsupportedCounterIsNotQuiet()
        try deltasFollowPidPlusStartTime()
        try countersThatMoveBackwardsOrExitAreLeftOut()
        try bornAfterTheBaselineCountsFromZero()
        try groupsSumDeltasAndNeverListNoise()
        try liveReadsAnswerCoherently()
        print("PASS: 10 battery checks (no battery, four states, times, level, baseline and unsupported counter, PID and start time, backwards and exited, new processes, grouping and quiet, live reads)")
    }

    // MARK: Battery level

    private static func internalBattery(current: Int = 80, maximum: Int = 100, power: String = kIOPSACPowerValue,
                                        charging: Bool = false, toEmpty: Int? = 0, toFull: Int? = 0) -> [String: Any] {
        var source: [String: Any] = [
            kIOPSTypeKey: kIOPSInternalBatteryType, kIOPSIsPresentKey: true, kIOPSCurrentCapacityKey: current,
            kIOPSMaxCapacityKey: maximum, kIOPSPowerSourceStateKey: power, kIOPSIsChargingKey: charging,
        ]
        if let toEmpty { source[kIOPSTimeToEmptyKey] = toEmpty }
        if let toFull { source[kIOPSTimeToFullChargeKey] = toFull }
        return source
    }

    private static func noInternalBatteryIsAbsent() throws {
        try check(BatteryReading.parse([], warning: .none) == .absent, "a desktop Mac reports no power source")
        let ups: [String: Any] = [kIOPSTypeKey: kIOPSUPSType, kIOPSCurrentCapacityKey: 90, kIOPSMaxCapacityKey: 100]
        try check(BatteryReading.parse([ups], warning: .none) == .absent, "a UPS is not the Mac's battery")
        var removed = internalBattery()
        removed[kIOPSIsPresentKey] = false
        try check(BatteryReading.parse([removed], warning: .none) == .absent, "a battery that is not present is absent")
        let both = BatteryReading.parse([ups, internalBattery(current: 55)], warning: .none)
        try check(both == .reading(BatteryReading(percent: 55, state: .pluggedNotCharging, minutes: nil)), "the internal battery wins over a UPS")
    }

    private static func fourStatesTellTheChargerFromTheBattery() throws {
        let onBattery = BatteryReading.parse([internalBattery(power: kIOPSBatteryPowerValue, toEmpty: 192)], warning: .none)
        try check(onBattery == .reading(BatteryReading(percent: 80, state: .onBattery, minutes: 192)), "on battery, with time to empty")
        let low = BatteryReading.parse([internalBattery(current: 9, power: kIOPSBatteryPowerValue, toEmpty: 14)], warning: .early)
        try check(low == .reading(BatteryReading(percent: 9, state: .low, minutes: 14)), "the system's own warning makes it low")
        let finalWarning = BatteryReading.parse([internalBattery(current: 4, power: kIOPSBatteryPowerValue, toEmpty: 6)], warning: .final)
        try check(finalWarning == .reading(BatteryReading(percent: 4, state: .low, minutes: 6)), "the final warning is low as well")
        let charging = BatteryReading.parse([internalBattery(current: 40, charging: true, toFull: 75)], warning: .none)
        try check(charging == .reading(BatteryReading(percent: 40, state: .charging, minutes: 75)), "charging, with time to full")
        let held = BatteryReading.parse([internalBattery()], warning: .none)
        try check(held == .reading(BatteryReading(percent: 80, state: .pluggedNotCharging, minutes: nil)), "plugged in and not charging")
        // A warning on the charger means nothing: the Mac is not running down.
        let warnedOnCharger = BatteryReading.parse([internalBattery(charging: true, toFull: 30)], warning: .early)
        try check(warnedOnCharger == .reading(BatteryReading(percent: 80, state: .charging, minutes: 30)), "a warning does not make a charging Mac low")
    }

    private static func timesAreNeverZeroOrNegative() throws {
        // Real values on the 2026-11-01 Mac: `Time to Empty` is 0 on the charger; macOS writes -1 while it works one out.
        let calculating = BatteryReading.parse([internalBattery(power: kIOPSBatteryPowerValue, toEmpty: -1)], warning: .none)
        try check(calculating == .reading(BatteryReading(percent: 80, state: .onBattery, minutes: nil)), "-1 is not a time")
        let zero = BatteryReading.parse([internalBattery(power: kIOPSBatteryPowerValue, toEmpty: 0)], warning: .none)
        try check(zero == .reading(BatteryReading(percent: 80, state: .onBattery, minutes: nil)), "0 minutes is not an estimate")
        let missing = BatteryReading.parse([internalBattery(power: kIOPSBatteryPowerValue, toEmpty: nil)], warning: .none)
        try check(missing == .reading(BatteryReading(percent: 80, state: .onBattery, minutes: nil)), "a missing time is unavailable")
        // Only the time that belongs to the state counts: time to full while on battery is leftover.
        let leftover = BatteryReading.parse([internalBattery(power: kIOPSBatteryPowerValue, toEmpty: 0, toFull: 50)], warning: .none)
        try check(leftover == .reading(BatteryReading(percent: 80, state: .onBattery, minutes: nil)), "time to full is ignored on battery")
    }

    private static func levelIsARatioAndNeverGuessed() throws {
        try check(BatteryReading.percent(current: 4_000, maximum: 5_000) == 80, "a level in units becomes a percent")
        try check(BatteryReading.percent(current: 80, maximum: 100) == 80, "Apple silicon already reports a percent")
        try check(BatteryReading.percent(current: 120, maximum: 100) == 100, "over the maximum stays at 100")
        try check(BatteryReading.percent(current: 80, maximum: 0) == nil, "no maximum is unavailable")
        try check(BatteryReading.percent(current: nil, maximum: 100) == nil, "no level is unavailable")
        try check(BatteryReading.percent(current: -1, maximum: 100) == nil, "a negative level is unavailable")
        var noState = internalBattery()
        noState[kIOPSPowerSourceStateKey] = nil
        try check(BatteryReading.parse([noState], warning: .none) == .reading(BatteryReading(percent: 80, state: nil, minutes: nil)),
                  "an unknown state is unavailable while the level still shows")
    }

    // MARK: Energy deltas

    private static func id(_ pid: UInt32, _ start: UInt64 = 1_000) -> ProcessIdentity { ProcessIdentity(pid: pid, startTime: start) }

    private static func snapshot(uptime: TimeInterval, wall: TimeInterval = 2_000, unreadable: Int = 0,
                                 _ readings: [(ProcessIdentity, UInt64)], abstime: UInt64 = 7) -> EnergySnapshot {
        EnergySnapshot(uptime: uptime, wall: wall, readings: Dictionary(uniqueKeysWithValues: readings.map {
            ($0.0, EnergyReading(startAbstime: abstime, nanojoules: $0.1))
        }), unreadable: unreadable)
    }

    private static func window(_ outcome: EnergyOutcome) throws -> EnergyWindow {
        guard case .window(let window) = outcome else { throw CheckFailure(message: "expected a window, got \(outcome)") }
        return window
    }

    private static func firstOpenNeedsABaselineAndAnUnsupportedCounterIsNotQuiet() throws {
        let now = snapshot(uptime: 100, [(id(1), 5_000)])
        try check(ProcessEnergy.compare(baseline: nil, current: now) == .needsBaseline, "the first open has nothing to compare with")
        try check(ProcessEnergy.compare(baseline: now, current: now) == .needsBaseline, "no time passed is no window")
        let zeros = snapshot(uptime: 130, [(id(1), 0), (id(2), 0)])
        try check(ProcessEnergy.compare(baseline: snapshot(uptime: 100, [(id(1), 0)]), current: zeros) == .unavailable,
                  "a counter that reads zero everywhere is unsupported, not a quiet machine")
        try check(ProcessEnergy.compare(baseline: nil, current: zeros) == .unavailable, "unsupported shows even on the first open")
        try check(ProcessEnergy.compare(baseline: now, current: snapshot(uptime: 130, unreadable: 9, [])) == .unavailable,
                  "nothing readable is unavailable")
    }

    private static func deltasFollowPidPlusStartTime() throws {
        let before = snapshot(uptime: 100, [(id(1), 1_000_000_000), (id(2), 2_000_000_000)])
        let after = snapshot(uptime: 160, unreadable: 3, [(id(1), 1_500_000_000), (id(2), 2_000_000_000)])
        let outcome = try window(ProcessEnergy.compare(baseline: before, current: after))
        try check(outcome.deltas == [id(1): 500_000_000, id(2): 0], "the difference is per process")
        try check(outcome.elapsed == 60 && outcome.unreadable == 3, "elapsed time and the refusals come along")
        // The same PID with another start time is another process: it neither inherits nor subtracts the old counter.
        let reused = snapshot(uptime: 160, [(id(1, 2_050), 40_000)])
        let reusedWindow = try window(ProcessEnergy.compare(baseline: snapshot(uptime: 100, [(id(1, 1_000), 9_000_000_000)]), current: reused))
        try check(reusedWindow.deltas == [id(1, 2_050): 40_000], "a reused PID is a new process, counted from zero")
        // Same second, different kernel start time: the second guard catches it.
        let sameSecond = EnergySnapshot(uptime: 160, wall: 2_100, readings: [id(1, 2_050): EnergyReading(startAbstime: 99, nanojoules: 100)], unreadable: 0)
        let base = EnergySnapshot(uptime: 100, wall: 2_000, readings: [id(1, 2_050): EnergyReading(startAbstime: 55, nanojoules: 900)], unreadable: 0)
        let sameSecondWindow = try window(ProcessEnergy.compare(baseline: base, current: sameSecond))
        try check(sameSecondWindow.deltas == [id(1, 2_050): 100],
                  "a different start time in the kernel's own units is a new process")
    }

    private static func countersThatMoveBackwardsOrExitAreLeftOut() throws {
        let before = snapshot(uptime: 100, [(id(1), 900), (id(2), 100), (id(3), 100)])
        let after = snapshot(uptime: 130, [(id(1), 400), (id(2), 600)])
        let outcome = try window(ProcessEnergy.compare(baseline: before, current: after))
        try check(outcome.deltas == [id(2): 500], "a counter that went backwards and a process that exited have no delta")
        try check(outcome.deltas[id(1)] == nil && outcome.deltas[id(3)] == nil, "neither is shown as zero")
    }

    private static func bornAfterTheBaselineCountsFromZero() throws {
        let before = snapshot(uptime: 100, wall: 2_000, [(id(1), 100)])
        let after = snapshot(uptime: 130, wall: 2_030, [(id(1), 150), (id(4, 2_010), 800), (id(5, 1_500), 700)])
        let outcome = try window(ProcessEnergy.compare(baseline: before, current: after))
        try check(outcome.deltas[id(4, 2_010)] == 800, "a process started inside the window counts everything it spent")
        try check(outcome.deltas[id(5, 1_500)] == nil, "a process that was alive but unseen at the baseline has no known delta")
        try check(outcome.deltas[id(1)] == 50, "an old process keeps its difference")
    }

    private static func groupsSumDeltasAndNeverListNoise() throws {
        // 60 s window; 6_000_000_000 nJ is 100 mW.
        let before = snapshot(uptime: 0, [(id(1), 0), (id(2), 0), (id(3), 0), (id(4), 0), (id(5), 0), (id(6), 0)])
        let after = snapshot(uptime: 60, unreadable: 1, [(id(1), 60_000_000_000), (id(2), 30_000_000_000), (id(3), 30_000_000_000),
                                                         (id(4), 30_000_000_000), (id(5), 600_000_000), (id(6), 90_000_000_000)])
        let outcome = try window(ProcessEnergy.compare(baseline: before, current: after))
        let groups: [(key: String, members: [ProcessIdentity])] = [
            ("Chrome", [id(1), id(2), id(99)]),   // 99 was refused: left out of the sum, not counted as zero
            ("Editor", [id(3)]),
            ("Build", [id(4)]),                   // ties with Editor: the earlier group first
            ("Idle", [id(5)]),                    // 10 mW: below the quiet floor
            ("Refused", [id(98)]),                // no ranked member: not listed at all
            ("Heavy", [id(6)]),
        ]
        let ranks = outcome.rank(groups: groups, limit: 3)
        try check(ranks.map(\.key) == ["Chrome", "Heavy", "Editor"], "deltas are summed per group, then ranked: \(ranks.map(\.key))")
        try check(ranks.map(\.place) == [1, 2, 3], "places run from one")
        try check(ranks[0].nanojoules == 90_000_000_000 && ranks[0].ratio == 1, "the leader is the scale")
        try check(ranks[1].ratio == 1 && ranks[2].ratio == 30.0 / 90.0, "bars are a ratio to the leader")
        try check(outcome.rank(groups: groups, limit: 10).map(\.key) == ["Chrome", "Heavy", "Editor", "Build"], "noise and refusals are never listed")
        try check(outcome.rank(groups: groups, limit: 0).isEmpty, "no room, no rows")
        try check(outcome.rank(groups: groups, limit: 3, quietMilliwatts: 1_000_000).isEmpty, "a quiet machine lists nothing, not three rows")
        let overflow = EnergyWindow(deltas: [id(1): .max, id(2): 5], elapsed: 1, unreadable: 0)
        try check(overflow.rank(groups: [("A", [id(1), id(2)])], limit: 1, quietMilliwatts: 0).first?.nanojoules == .max, "a sum saturates instead of wrapping")
    }

    // MARK: Live

    private static func liveReadsAnswerCoherently() throws {
        switch BatteryReader.read() {
        case .reading(let reading):
            if let percent = reading.percent { try check((0...100).contains(percent), "live level is a percent") }
            if let minutes = reading.minutes { try check(minutes > 0, "live time is a positive number of minutes") }
        case .absent, .unreadable: break
        }
        let first = ProcessEnergyReader.snapshot()
        let me = ProcessIdentity(pid: UInt32(ProcessInfo.processInfo.processIdentifier), startTime: 0)
        let mine = first.readings.first { $0.key.pid == me.pid }
        try check(mine != nil, "this process is readable")
        // A unit mix-up in the list once kept only a tenth of the processes: every process is either read or counted as refused.
        let listed = ProcessEnergyReader.allPIDs().count
        let seen = first.readings.count + first.unreadable
        try check(listed > 20 && abs(seen - listed) * 5 < listed, "every listed process is read or counted as refused (\(seen) of \(listed))")
        var sink = 0.0
        for index in 0..<2_000_000 { sink += Double(index).squareRoot() }
        try check(sink > 0, "keep the loop")
        let second = ProcessEnergyReader.snapshot()
        try check(second.uptime > first.uptime, "the clock moves forward")
        if let mine, let later = second.readings[mine.key] {
            try check(later.startAbstime == mine.value.startAbstime && later.nanojoules >= mine.value.nanojoules,
                      "the same process keeps its start time and its counter does not shrink")
        }
    }
}

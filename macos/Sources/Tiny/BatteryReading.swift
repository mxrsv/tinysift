import Foundation
import IOKit.ps

/// What the battery page says about power. The four states are the ones the macOS battery icon tells apart (spec criterion 15).
enum BatteryPowerState: Equatable, Sendable {
    case onBattery
    /// On battery, and macOS itself reports a low-battery warning (`IOPSGetBatteryWarningLevel`), not a percent chosen here.
    case low
    case charging
    /// On the charger and not charging: full, or held back by the system.
    case pluggedNotCharging
}

/// One reading of the internal battery. A field macOS did not give is `nil` and is shown as unavailable, never as zero (R2, R9).
struct BatteryReading: Equatable, Sendable {
    /// 0 to 100.
    let percent: Int?
    let state: BatteryPowerState?
    /// To empty on battery, to full while charging. `nil` when macOS has no estimate yet or has none to give.
    let minutes: Int?
}

/// What a power-source read found. `absent` is a Mac without an internal battery: the page and its rail item are hidden and
/// no battery data is read again (R9). `unreadable` is a Mac that should have one but did not answer; it is not `absent`.
enum BatteryAvailability: Equatable, Sendable {
    case absent
    case unreadable
    case reading(BatteryReading)
}

/// The system's own low-battery signal, copied so the parser stays testable without IOKit.
enum BatteryWarning: Equatable, Sendable {
    case none, early, final
}

extension BatteryReading {
    /// Reads the descriptions `IOPSGetPowerSourceDescription` returns, one dictionary per power source. Only a source of
    /// type `InternalBattery` counts: a UPS or a missing battery is `absent`, never a reading.
    static func parse(_ sources: [[String: Any]], warning: BatteryWarning) -> BatteryAvailability {
        guard let source = sources.first(where: {
            $0[kIOPSTypeKey] as? String == kIOPSInternalBatteryType && ($0[kIOPSIsPresentKey] as? Bool ?? true)
        }) else { return .absent }
        let percent = percent(current: source[kIOPSCurrentCapacityKey] as? Int, maximum: source[kIOPSMaxCapacityKey] as? Int)
        let state = state(of: source, warning: warning)
        return .reading(BatteryReading(percent: percent, state: state, minutes: minutes(of: source, state: state)))
    }

    /// Apple silicon reports the level as a percent with a maximum of 100; other Macs may report units, so the ratio is taken.
    static func percent(current: Int?, maximum: Int?) -> Int? {
        guard let current, let maximum, maximum > 0, current >= 0 else { return nil }
        return min(100, Int((Double(current) / Double(maximum) * 100).rounded()))
    }

    private static func state(of source: [String: Any], warning: BatteryWarning) -> BatteryPowerState? {
        guard let power = source[kIOPSPowerSourceStateKey] as? String else { return nil }
        if power == kIOPSBatteryPowerValue { return warning == .none ? .onBattery : .low }
        guard power == kIOPSACPowerValue else { return nil }
        let charging = source[kIOPSIsChargingKey] as? Bool ?? false
        return charging ? .charging : .pluggedNotCharging
    }

    /// macOS writes `0` for "nothing to estimate" (on the charger) and `-1` for "still working it out": neither is a time.
    private static func minutes(of source: [String: Any], state: BatteryPowerState?) -> Int? {
        let key: String
        switch state {
        case .onBattery?, .low?: key = kIOPSTimeToEmptyKey
        case .charging?: key = kIOPSTimeToFullChargeKey
        case .pluggedNotCharging?, nil: return nil
        }
        guard let value = source[key] as? Int, value > 0 else { return nil }
        return value
    }
}

/// The only place that calls IOKit. One call asks `powerd`, so only `MachineRecorder`'s 10-second tick makes it, never a tighter loop.
enum BatteryReader {
    static func read() -> BatteryAvailability {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return .unreadable }
        let sources = list.compactMap { IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any] }
        return BatteryReading.parse(sources, warning: warning())
    }

    /// `kIOPSLowBatteryWarningNone` is 1, `Early` 2 and `Final` 3.
    private static func warning() -> BatteryWarning {
        switch IOPSGetBatteryWarningLevel().rawValue {
        case 2: .early
        case 3: .final
        default: .none
        }
    }
}

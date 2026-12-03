import Foundation
import IOKit

/// The battery's wear: maximum capacity as a percent of design capacity, and cycle count (
/// DA5, OV7). A field the registry did not give is `nil` and shown as unavailable, never as zero (R2).
struct BatteryHealth: Equatable, Sendable {
    /// 0 to 100, as System Settings → Battery → Battery Health prints it.
    let percent: Int?
    let cycles: Int?
}

extension BatteryHealth {
    /// Which `AppleSmartBattery` key holds the maximum in mAh, checked on an Apple-silicon MacBook on 2026-11-07
    /// (`ioreg -rn AppleSmartBattery`):
    ///   - top-level `MaxCapacity` is 100: a percent of the current charge ceiling, not mAh, so it is never divided by design;
    ///   - inside the `BatteryData` dictionary, `DesignCapacity` 6249, `AppleRawMaxCapacity` 5651 and `NominalChargeCapacity` 5803
    ///     (all mAh). System Settings said 93%, which is 5803 / 6249 = 92.9%; `AppleRawMaxCapacity` gives 90.4% and is the
    ///     charge ceiling of the moment, which moves with temperature and load. So `NominalChargeCapacity` is the maximum.
    /// `DesignCapacity`, `NominalChargeCapacity` and `AppleRawMaxCapacity` sit only inside `BatteryData` on that Mac; older layouts
    /// keep them at the top level, so both places are read, `BatteryData` first. `CycleCount` is top-level.
    static let maximumKeys = ["NominalChargeCapacity", "AppleRawMaxCapacity"]
    static let designKey = "DesignCapacity"
    static let cycleKey = "CycleCount"
    static let batteryDataKey = "BatteryData"
    /// Intel Macs keep the maximum in mAh under the top-level `MaxCapacity`; a value at or below this is a percent instead.
    static let percentCeiling = 100
    private static let fullPercent = 100.0

    /// Reads the registry entry's properties; `nil` when neither field is readable.
    static func parse(_ properties: [String: Any]) -> BatteryHealth? {
        let nested = properties[batteryDataKey] as? [String: Any] ?? [:]
        func number(_ key: String) -> Int? { ((nested[key] ?? properties[key]) as? NSNumber)?.intValue }
        let maximum = maximumKeys.lazy.compactMap(number).first { $0 > 0 }
            ?? (properties["MaxCapacity"] as? NSNumber).map(\.intValue).flatMap { $0 > percentCeiling ? $0 : nil }
        let percent: Int? = {
            guard let maximum, let design = number(designKey), design > 0 else { return nil }
            return min(Int(fullPercent), Int((Double(maximum) / Double(design) * fullPercent).rounded()))
        }()
        let cycles = number(cycleKey).flatMap { $0 >= 0 ? $0 : nil }
        return percent == nil && cycles == nil ? nil : BatteryHealth(percent: percent, cycles: cycles)
    }
}

/// The only place that reads `AppleSmartBattery` from the registry. One entry, read when Overview shows, never per tick.
enum BatteryHealthReader {
    /// `availability` is what the power-source read said: a Mac without an internal battery (R9) or one not yet read is never
    /// asked. `properties` replaces the registry for a check.
    static func read(availability: BatteryAvailability?, properties: () -> [String: Any]? = registryProperties) -> BatteryHealth? {
        switch availability {
        case .reading?, .unreadable?: properties().flatMap(BatteryHealth.parse)
        case .absent?, nil: nil
        }
    }

    static func registryProperties() -> [String: Any]? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != IO_OBJECT_NULL else { return nil }
        defer { IOObjectRelease(service) }
        var properties: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &properties, kCFAllocatorDefault, 0) == KERN_SUCCESS else { return nil }
        return properties?.takeRetainedValue() as? [String: Any]
    }
}

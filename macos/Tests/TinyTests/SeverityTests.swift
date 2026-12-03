import Foundation
import TinyEngine

/// The provisional severity cut-offs: CPU 70/90, disk 85/95 used, RAM straight from memory pressure.
@MainActor enum SeverityTests {
    static func run() throws {
        try cpuCutoffsAreInclusiveAndMissingIsNormal()
        try diskCutoffsUseTheUsedFraction()
        try memoryFollowsPressureNotUse()
        try screenAttentionListsOnlyWhatIsNotNormal()
        try theAlertLevelIsTheCriticalLevel()
        print("PASS: 5 severity checks (CPU and disk cut-offs, missing readings, RAM from pressure, attention list, the alert level is critical)")
    }

    private static func cpuCutoffsAreInclusiveAndMissingIsNormal() throws {
        for (percent, expected) in [(0.0, Severity.normal), (69.9, .normal), (70, .warning), (89.9, .warning), (90, .critical), (100, .critical)] {
            try check(Severity.cpu(percent) == expected, "CPU \(percent)% is \(expected)")
        }
        try check(Severity.cpu(nil) == .normal, "a missing CPU reading is not a warning")
    }

    private static func diskCutoffsUseTheUsedFraction() throws {
        let total: UInt64 = 1_000
        for (used, expected) in [(UInt64(849), Severity.normal), (850, .warning), (949, .warning), (950, .critical), (1_000, .critical)] {
            try check(Severity.disk(usedBytes: used, totalBytes: total) == expected, "disk \(used) of \(total) is \(expected)")
        }
        try check(Severity.disk(usedBytes: nil, totalBytes: total) == .normal, "an unknown used size is not a warning")
        try check(Severity.disk(usedBytes: 5, totalBytes: 0) == .normal, "a zero total is not a warning")
    }

    /// AL2: the level set in Settings › Alerts moves where CPU and the disk turn critical, the menu bar's triangle with them; a stored
    /// level outside its range is held inside it; an empty store is the defaults the checks above use.
    private static func theAlertLevelIsTheCriticalLevel() throws {
        defer { CriticalLevels.apply([:]) }
        CriticalLevels.apply([.diskFull: 90, .cpuMaxed: 80])
        try check(Severity.disk(usedBytes: 910, totalBytes: 1_000) == .critical, "disk at 91% is critical with the alert at 90%")
        try check(Severity.disk(usedBytes: 860, totalBytes: 1_000) == .warning, "the warning level stays at 85%")
        try check(Severity.cpu(85) == .critical && Severity.cpu(75) == .warning, "CPU at 85% is critical with the alert at 80%")
        CriticalLevels.apply([.diskFull: 99, .cpuMaxed: 5])
        try check(Severity.disk(usedBytes: 960, totalBytes: 1_000) == .warning, "disk at 96% is not critical with the alert at 99%")
        try check(Severity.cpuCritical == 71, "a CPU level under its range is held at 71")
        CriticalLevels.apply([:])
        try check(Severity.cpuCritical == 90 && Severity.diskCritical == 0.95, "no stored level is 90% CPU and 95% disk")
    }

    private static func memoryFollowsPressureNotUse() throws {
        try check(Severity.memory(.normal) == .normal && Severity.memory(nil) == .normal, "normal and unknown pressure are normal")
        try check(Severity.memory(.warning) == .warning && Severity.memory(.critical) == .critical, "warning and critical pressure pass through")
    }

    @MainActor private static func screenAttentionListsOnlyWhatIsNotNormal() throws {
        let state = AppState()
        try check(state.attention.isEmpty, "no sample, nothing needs attention")
        try check(state.severity(of: .clean) == .normal && state.severity(of: .overview) == .normal, "Overview, Clean and Apps carry no dot")
    }
}

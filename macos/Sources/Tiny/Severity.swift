import Foundation
import TinyEngine
import os

/// AL2: the level Settings › Alerts sets is where CPU and the startup disk turn critical everywhere the app shows them (colour, the
/// menu bar item's dot, marks, attention lines), not only where the notification goes out. Read off the main actor by the recorder, so
/// it sits behind a lock; `AppState` writes it from the store at launch and on every change, including `Reset…`.
enum CriticalLevels {
    struct Levels: Equatable, Sendable {
        /// Percent of all cores.
        var cpu: Double
        /// Fraction of the startup disk used.
        var disk: Double
        /// Where each turns amber (Settings spec S6), in the same units.
        var cpuWarning = Double(WarningLevels.standard.cpu)
        var diskWarning = Double(WarningLevels.standard.disk) / 100
    }

    static let standard = Levels(cpu: Double(AlertKind.cpuMaxed.level?.standard ?? 90),
                                 disk: Double(AlertKind.diskFull.level?.standard ?? 95) / 100)
    private static let lock = OSAllocatedUnfairLock(initialState: standard)
    static var current: Levels { lock.withLock { $0 } }

    /// The store's levels, each held inside its alert's range; a level the store does not hold is the alert's default.
    static func levels(from stored: [AlertKind: Int], warnings: WarningLevels = .standard) -> Levels {
        func value(_ kind: AlertKind) -> Int? { kind.level.map { $0.clamped(stored[kind] ?? $0.standard) } }
        return Levels(cpu: Double(value(.cpuMaxed) ?? 90), disk: Double(value(.diskFull) ?? 95) / 100,
                      cpuWarning: Double(warnings.cpu), diskWarning: Double(warnings.disk) / 100)
    }

    static func apply(_ stored: [AlertKind: Int], warnings: WarningLevels = .standard) {
        let levels = levels(from: stored, warnings: warnings)
        lock.withLock { $0 = levels }
    }
}

/// How loud a whole-machine reading is. Normal stays quiet; warning and critical are the colours that carry meaning
/// (D5). The CPU and disk cut-offs are provisional (open question 1);
/// RAM follows the memory pressure macOS reports, never the used fraction.
enum Severity: Int, Comparable, Sendable {
    case normal, warning, critical

    static func < (lhs: Severity, rhs: Severity) -> Bool { lhs.rawValue < rhs.rawValue }

    /// Whole-machine CPU, in percent of all cores. Critical is Settings › Alerts' `Alert at` for CPU (AL2), 90 by default;
    /// warning is its `CPU warning at` (S6), 70 by default.
    static var cpuWarning: Double { CriticalLevels.current.cpuWarning }
    static var cpuCritical: Double { CriticalLevels.current.cpu }
    /// Startup disk, as the fraction used. Critical is the disk alert's `Alert at` (AL2), 95% by default; warning is
    /// `Disk warning at` (S6), 85% by default.
    static var diskWarning: Double { CriticalLevels.current.diskWarning }
    static var diskCritical: Double { CriticalLevels.current.disk }

    /// A missing reading is never a warning: the tile says it is unavailable instead.
    static func cpu(_ percent: Double?) -> Severity {
        guard let percent else { return .normal }
        return percent >= cpuCritical ? .critical : percent >= cpuWarning ? .warning : .normal
    }

    static func disk(usedBytes: UInt64?, totalBytes: UInt64) -> Severity {
        guard let usedBytes, totalBytes > 0 else { return .normal }
        let used = Double(usedBytes) / Double(totalBytes)
        return used >= diskCritical ? .critical : used >= diskWarning ? .warning : .normal
    }

    static func memory(_ pressure: FfiMemoryPressure?) -> Severity {
        switch pressure {
        case .warning: .warning
        case .critical: .critical
        case .normal, nil: .normal
        }
    }
}

extension Severity {
    /// The word that goes with the symbol, per destination: what the reading is doing.
    func word(for screen: AppState.Screen) -> String {
        switch (screen, self) {
        case (_, .normal): "Normal"
        case (.cpu, .warning): "High load"
        case (.cpu, .critical): "Maxed out"
        case (.memory, .warning): "Pressure warning"
        case (.memory, .critical): "Pressure critical"
        case (.storage, .warning): "Getting full"
        case (.storage, .critical): "Almost full"
        case (_, .warning): "Warning"
        case (_, .critical): "Critical"
        }
    }
}

extension AppState {
    enum OverviewHealth: Equatable {
        case checking, incomplete, healthy
        case attention(count: Int, severity: Severity, incomplete: Bool)
    }

    /// Normal thresholds alone say nothing about whether all three resources could be read.
    var overviewHealth: OverviewHealth {
        let usage = systemUsage
        let cpuKnown = usage?.cpuWarmingUp == false
            && usage?.cpuPercent.map { $0.isFinite && (0...100).contains($0) } == true
        let memoryKnown = usage?.memoryPressure != nil && usage?.memoryUsedBytes != nil
            && usage?.memoryTotalBytes.map { $0 > 0 && (usage?.memoryUsedBytes ?? .max) <= $0 } == true
        let diskKnown = storage.diskCapacity.flatMap(StorageState.usedBytes) != nil
        let complete = snapshotIsCurrent && cpuKnown && memoryKnown && diskKnown
        let warnings = attention
        if let worst = warnings.map(\.severity).max() {
            return .attention(count: warnings.count, severity: worst, incomplete: !complete)
        }
        if complete { return .healthy }
        let diskFailed = storage.capacity == .unavailable || (storage.diskCapacity != nil && !diskKnown)
        return sampledAt == nil && listError == nil && !diskFailed ? .checking : .incomplete
    }

    var cpuSeverity: Severity {
        guard let usage = systemUsage, !usage.cpuWarmingUp else { return .normal }
        return .cpu(usage.cpuPercent.map(Double.init))
    }

    var memorySeverity: Severity { .memory(systemUsage?.memoryPressure) }

    var diskSeverity: Severity {
        guard let disk = storage.diskCapacity else { return .normal }
        return .disk(usedBytes: StorageState.usedBytes(disk), totalBytes: disk.totalBytes)
    }

    /// The severity a destination's sidebar item shows (a dot on a row, a card for Storage); Overview, Clean and Apps carry none.
    func severity(of screen: Screen) -> Severity {
        switch screen {
        case .cpu: cpuSeverity
        case .memory: memorySeverity
        case .storage: diskSeverity
        case .overview, .agents, .network, .battery, .clean, .apps, .cachesLogs, .developer, .filesTrash, .smartClean, .largeFiles, .duplicates, .browsers, .projects, .docker, .loginItems: .normal
        }
    }

    /// The readings that are not normal, in screen order: what Overview's header pill counts.
    var attention: [(screen: Screen, severity: Severity)] {
        [Screen.cpu, .memory, .storage].map { ($0, severity(of: $0)) }.filter { $0.1 != .normal }
    }
}

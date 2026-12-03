import Foundation
import TinyEngine

extension AppState {
    /// A limit alert is on, so the limits are read whatever is on screen (UG-A4, AL6).
    var alertsReadLimits: Bool { alertsOn && !settings.alertsNotifying.isDisjoint(with: [.limitLow, .limitRunOut]) }

    /// The heat alert is on, so thermal state is observed whatever is on screen (UG-A5).
    var alertsWatchHeat: Bool { alertsOn && settings.alertsNotifying.contains(.hot) }

    /// What the alert rules read on one tick of the record: its newest whole-machine reading and startup disk, thermal state, and the
    /// newest reading of each limit window of the tools that are on (AL8), with the run-out rule's forecast of each (UG-A3).
    func alertReadings(usage: FfiSystemUsage?, disk: FfiDiskCapacity?, at now: Date = Date()) -> AlertReadings {
        let limits = statsFacts.limits.history.alertLimits(tools: settings.agentToolsOn, at: now)
        return AlertReadings(cpu: usage.flatMap { $0.cpuWarmingUp ? nil : $0.cpuPercent.map(Double.init) },
                             memoryPressure: usage?.memoryPressure, memoryUsed: usage?.memoryUsedBytes, memoryTotal: usage?.memoryTotalBytes,
                             diskUsed: disk.flatMap(StorageState.usedBytes), diskTotal: disk?.totalBytes,
                             thermal: statsFacts.thermal.level, limits: limits)
    }

    /// A click on a notification: the window's page that AL1 names. The caller brings the window forward (UG-A7).
    func openAlertPage(_ page: AlertPage) {
        switch page {
        case .smartClean: openCleanReview()
        case .agents: openAgents(.limits)
        case .cpu: screen = .cpu
        case .ram: screen = .memory
        }
    }
}

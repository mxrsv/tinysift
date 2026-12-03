import Foundation

/// An app whose memory rose or fell over the history window.
struct MemoryMove: Identifiable {
    let group: AppGroup
    let change: ResourceChange
    var id: String { group.id }
}

extension AppState {
    static let changeLimit = 5

    /// Kept beside the readings, not hidden by retained process rows. No clock or extra polling is needed.
    var overviewRefreshStatus: String? {
        if let listError { return listError }
        guard sampledAt != nil, !snapshotIsCurrent else { return nil }
        return windowReads ? "Updating readings…" : "Sampling paused."
    }

    var overviewSampleContext: String? {
        guard !snapshotIsCurrent else { return nil }
        guard let sampledAt else {
            return listError == nil ? nil : "CPU, RAM and app readings are unavailable."
        }
        return "Last-known CPU, RAM and app readings from \(sampledAt.formatted(date: .abbreviated, time: .standard))."
    }

    var overviewSampleCaption: String? {
        guard !snapshotIsCurrent, let sampledAt else { return nil }
        return "Last known · \(sampledAt.formatted(date: .omitted, time: .standard))"
    }

    /// Memory ÷ total RAM. Shares may sum past 100% (compressed and swapped pages count at full size), so they are not normalised.
    func memoryShare(of group: AppGroup) -> Double? {
        guard let bytes = group.memoryBytes, let total = systemUsage?.memoryTotalBytes, total > 0 else { return nil }
        return Double(bytes) / Double(total)
    }

    /// The time axis every chart and sparkline shares: first to last sample of the whole-machine series.
    var historyDomain: ClosedRange<Date>? {
        guard let first = history.cpu.samples.first?.at, let last = history.cpu.samples.last?.at, first < last else { return nil }
        return first...last
    }

    /// Every app CPU bar shares this ceiling, so equal length means equal CPU: 100% (one core), or the highest
    /// current value among all processes. It reads every group, not the visible ones, so a tab or a search never
    /// rescales it.
    var cpuBarCeiling: Double { max(100, groups.compactMap(\.cpuPercent).max() ?? 0) }

    func memoryChange(of group: AppGroup) -> ResourceChangeState { history.appMemory[group.id]?.change ?? .collecting }
    func cpuSeries(of group: AppGroup) -> ResourceSeries? { history.appCPU[group.id] }
    func memorySeries(of group: AppGroup) -> ResourceSeries? { history.appMemory[group.id] }

    /// Applications (not background processes) with a fully measured, non-zero memory change: the largest
    /// rises and falls first. A change is the app's whole total, so it includes processes that started or exited.
    func changeLeaders(limit: Int = AppState.changeLimit) -> [MemoryMove] {
        let moved = groups.filter(\.isApplication).compactMap { group -> MemoryMove? in
            guard case .value(let change) = memoryChange(of: group), change.delta != 0 else { return nil }
            return MemoryMove(group: group, change: change)
        }
        let sorted = moved.sorted { (abs($0.change.delta), $1.id) > (abs($1.change.delta), $0.id) }
        return Array(sorted.prefix(limit))
    }

    /// What Overview ranks by: CPU or memory (`sort` is Overview's own choice, kept across navigation).
    var overviewSort: Sort { sort == .memory ? .memory : .cpu }

    /// Overview's ranking: applications and background processes together, since on a developer Mac a background
    /// process is often what is busy.
    var overviewGroups: [AppGroup] { Self.sortedGroups(groups, sort: overviewSort) }

    /// The menu bar's record runs: `startMenuBar()` sets `machine` in every app build, a release included; only the checks
    /// (`TINY_LOGIC_CHECKS`) and snapshot scenes leave it nil. Not a development switch: the stats pages follow `StatsPagesSwitch`.
    var hasAgentsScreen: Bool { machine != nil }

    /// What "Using the most" ranks and draws.
    var overviewRows: [AppGroup] {
        AppGroup.overviewRows(groups, sessions: agentSessions, hasAgentsScreen: hasAgentsScreen)
    }

    /// The session an Overview row stands for, if it stands for one.
    func overviewSession(of row: AppGroup) -> AgentSession? {
        hasAgentsScreen ? agentSessions.first { $0.usage.id == row.id } : nil
    }

    /// A row on Overview: the screen Overview ranks by, the group's tab with any search cleared so its row is listed,
    /// and its popover open.
    func openFromOverview(_ group: AppGroup) {
        query = ""
        listTab = group.isApplication ? .apps : .background
        screen = overviewSort == .memory ? .memory : .cpu
        inspectGroup(group.id)
    }
}

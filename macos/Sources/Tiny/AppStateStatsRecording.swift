import TinyEngine

/// What one process sample adds for the stats pages (DA1, DA10).
struct StatsSample {
    /// The extra 5-minute series; `nil` while CPU and RAM are both off.
    let series: StatsSeriesInput?
    /// The top groups by CPU for `CulpritRecord`; `nil` while the CPU region is off.
    let culprits: [Culprit]?
    /// The groups without what a session already counts, as the stats pages show them (`ResourceTable.groups`), so an editor's
    /// series is the editor's own and not its agents' too; `nil` while CPU and RAM are both off.
    var apps: [AppGroup]?
    /// The sessions `apps` were taken from, so the new look's rows reuse them instead of finding them again; `nil` with `apps`.
    var sessions: [AgentSession]?

    static let off = StatsSample(series: nil, culprits: nil)
}

extension AppState {
    /// The stats pages' share of a sample the window took. Each store records only for its own region (AC-S11): culprits for CPU,
    /// compressed memory for RAM, the folded Agents series for CPU and RAM, whose lists fold the sessions into one row. With every
    /// region off it returns at once and touches nothing, so a release does no new work and keeps no new store.
    func statsSample(usage: FfiSystemUsage) -> StatsSample {
        let cpu = shows(.cpu), ram = shows(.ram)
        guard cpu || ram else { return .off }
        // The folded group needs the sessions' members only; their folders are not read here.
        let sessions = AgentSessions.make(processes, workingDirectories: [:], tools: settings.agentToolsOn)
        let agents = ResourceTable(sessions: sessions, groups: [], processes: [], current: true).agentsUsage
        let apps = ResourceTable.withoutSessions(groups, sessions: sessions)
        let culprits = cpu ? CulpritRecord.ranked(apps + (agents.map { [$0] } ?? [])) : nil
        return StatsSample(series: StatsSeriesInput(agents: agents, compressed: usage.memoryCompressedBytes, recordsCompressed: ram),
                           culprits: culprits, apps: apps, sessions: sessions)
    }

    /// The new look's CPU table draws `Last 5 min` on every row (`[I 37]`), agent sessions and folded background rows (`name:`, as
    /// `AppGroup.overviewRows` keys them) included, so their series are recorded too. Recorded on every window sample whichever page
    /// shows, as every app's series is: the CPU page draws five minutes the moment it opens. `sessions` are the sample's own
    /// (`StatsSample.sessions`), found again only when the stats regions found none.
    func lookTrackedRows(apps: [AppGroup], sessions found: [AgentSession]? = nil) -> [AppGroup] {
        let sessions = found ?? AgentSessions.make(processes, workingDirectories: [:], tools: settings.agentToolsOn)
        let folded = AppGroup.overviewRows(ResourceTable.withoutSessions(apps, sessions: sessions)).filter { $0.id.hasPrefix("name:") }
        return folded + sessions.map(\.usage)
    }
}

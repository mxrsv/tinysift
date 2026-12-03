import Foundation

extension AppState {
    /// Starts what runs on its own while the app does, for the regions that are on and the alerts whose `Notify` is on: thermal
    /// observing for Overview or the heat alert (UG-A5), and the limits history's interval for Agents or a limit alert (UG-A4).
    func startStatsBackground() {
        syncStatsBackground()
    }

    /// The background reads follow what needs them now: called at start and whenever an alert switch changes. Thermal observing stops
    /// when nothing needs it; the limits interval, once started, keeps its timer and skips each read while nothing needs it.
    func syncStatsBackground() {
        if shows(.overview) || alertsWatchHeat || menuBarWatchesHeat { statsFacts.thermal.start() } else { statsFacts.thermal.stop() }
        guard readsLimitsInBackground, statsFacts.limitsTask == nil else { return }
        let facts = statsFacts
        statsFacts.limitsTask = Task { [weak self] in
            await facts.limits.run { [weak self] in
                guard let self else { return false }
                facts.limits.tools = settings.agentToolsOn
                return readsLimitsInBackground && !asleep
            }
        }
    }

    /// The limits history is read on its interval: the Agents region is on, a limit alert is (UG-A4), or the menu bar shows Agent limit.
    var readsLimitsInBackground: Bool { shows(.agents) || alertsReadLimits || menuBarReadsLimits }

    func stopStatsBackground() {
        statsFacts.thermal.stop()
        statsFacts.limitsTask?.cancel()
        statsFacts.limitsTask = nil
    }

    /// Battery health is read when Overview shows, not per tick (DA5): a Mac without a battery, or one not yet read, is never asked.
    func refreshBatteryHealth(read: (BatteryAvailability?) -> BatteryHealth? = { BatteryHealthReader.read(availability: $0) }) {
        guard shows(.overview) else { return }
        statsFacts.setBatteryHealth(read(machine?.battery))
    }

    /// The readings the tiles' own reads saw, added to the history (DA4).
    func observeLimits(_ reads: AgentLimitReads) {
        guard shows(.agents) else { return }
        statsFacts.limits.observe(reads.outcomes.compactMap {
            if case .reading(let reading) = $0 { reading } else { nil }
        })
    }

    /// What one current sample adds, called after the sample's sessions are read: time at or above one core (DA8) for the regions
    /// that show it, and ended sessions (DA9) for Agents. Idle times and ended sessions also take the popover's own samples, since its
    /// Agents page shows them (menu bar v2 PG3); time above one core and the warning card take the window's only.
    func observeStatsFacts() {
        guard let at = sampledAt else { return }
        let window = windowReads && snapshotIsCurrent
        if readsAgents, (window && shows(.agents)) || (popoverReads && popoverFresh) {
            statsFacts.observeEnded(agentSessions, at: at, tools: settings.agentToolsOn)
            statsFacts.observeIdle(agentSessions, at: at)
        }
        guard window else { return }
        let sessions = readsAgents ? agentSessions : []
        let groupStreaks = shows(.overview) || shows(.cpu), sessionStreaks = shows(.overview) || shows(.agents)
        if groupStreaks || sessionStreaks {
            let apps = groupStreaks ? ResourceTable.withoutSessions(groups, sessions: sessions) : []
            let readings = apps.map { OverCoreStreaks.Reading(subject: .group($0.id), name: $0.name, cpu: $0.cpuPercent) }
                + (sessionStreaks ? sessions.map { OverCoreStreaks.Reading(subject: .session($0.id, $0.tool), name: $0.label, cpu: $0.usage.cpuPercent) } : [])
            statsFacts.observeOverCore(readings, at: at)
        }
        if shows(.agents), readsAgents { statsFacts.observeWarningCard(at: at) }
    }
}

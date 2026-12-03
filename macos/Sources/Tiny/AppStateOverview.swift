import Foundation

extension AppState {
    /// What a list with no row says before anything was sampled: `Collecting…` while the first sample is on its way, `Unavailable`
    /// when the read failed (`listError`), since "No apps" would be a claim about a Mac the app has not read. Nil once sampled: the
    /// list's own empty words stand.
    var unsampledWords: String? {
        guard sampledAt == nil else { return nil }
        return listError == nil ? LookRegionStatus.collecting : LookRegionStatus.unavailable
    }

    /// The startup disk has not been read yet by anything: Storage's own reading is unread, and the machine record that reads it on
    /// its first tick has not finished one. After that a missing reading is one that could not be read. With no recorder at all
    /// nothing is on its way.
    var awaitsDiskReading: Bool { storage.capacity == .unknown && (machine.map { $0.latest == nil } ?? false) }

    /// What the readings need to be attended to (BL7, B5): the severities the app already computes, the real thermal level, the streaks
    /// of time over one core the window counted (DA8) and every limit window still in force with what is left of it.
    func overviewAttentionInputs(now: Date) -> AttentionInputs {
        let limits = agentLimits.outcomes.flatMap { outcome -> [AttentionLimit] in
            if case .reading(let reading) = outcome { reading.attentionLimits(at: now) } else { [] }
        }
        return AttentionInputs(cpu: cpuSeverity, memory: memorySeverity, disk: diskSeverity, thermal: statsFacts.thermal.level, limits: limits,
                               streaks: overCoreStreaks, runOuts: firedRunOuts)
    }

    /// The run-out episodes that have fired and not ended (UG-A3, FU71), of the tools that are on; none while Alerts is off or its
    /// run-out row is. Overview and the popover both read them here.
    var firedRunOuts: [AttentionRunOut] {
        let tools = settings.agentToolsOn
        return (alerts?.runOutsFired ?? []).filter { tools.contains($0.tool) }
            .map { AttentionRunOut(tool: $0.tool, window: AgentLimitWindow.label(minutes: $0.minutes)) }
    }

    /// The active warnings from the window's readings (UG-P2, FU69): Overview's sidebar badge counts them.
    func activeWarnings(now: Date, locked: Bool) -> ActiveWarnings { ActiveWarnings(overviewAttentionInputs(now: now), locked: locked) }

    /// The board's inputs from the live state. Nothing here reads the Mac: it takes what the sample, the machine record, the disk
    /// samples and the facts stores already hold. `ranking` keeps `Using the most` steady between samples.
    func overviewBoardInputs(ranking: OverviewRanking, locked: Bool, now: Date) -> OverviewBoardInputs {
        let sessions = readsAgents ? agentSessions : []
        let phase: OverviewPhase = systemUsage != nil ? .ready : sampledAt == nil && listError == nil ? .connecting : .unavailable
        return OverviewBoardInputs(
            phase: phase, usage: systemUsage, record: machine?.record ?? MachineRecord(), disk: storage.diskCapacity ?? machine?.disk,
            diskRecord: machine?.diskRecord ?? DiskRecord(), battery: machine?.battery, health: statsFacts.batteryHealth,
            attention: overviewAttentionInputs(now: now),
            limits: agentLimits.tiles(at: now, offerCollapsed: claudeOfferCollapsed, note: claudeLimitsError),
            sessions: snapshotIsCurrent && readsAgents ? agentSessions : nil,
            top: OverviewTopApp.top(groups: groups, sessions: sessions, sort: overviewSort, ranking: ranking), locked: locked, now: now,
            networkUnit: settings.networkUnit)
    }

    /// What a reading's popover lists, built from the state when it opens (OV10).
    func overviewPopover(_ reading: OverviewReading) -> OverviewReadingPopover {
        let record = machine?.record ?? MachineRecord()
        switch reading {
        case .cpu: return .cpu(usage: systemUsage, record: record)
        case .ram: return .ram(usage: systemUsage, record: record)
        case .disk: return .disk(capacity: storage.diskCapacity ?? machine?.disk, record: machine?.diskRecord ?? DiskRecord())
        case .network: return .network(usage: systemUsage, record: record, unit: settings.networkUnit)
        case .battery:
            guard let battery = OverviewBattery(availability: machine?.battery, health: statsFacts.batteryHealth) else {
                return OverviewReadingPopover(title: "Battery", facts: [], note: "No battery reading.")
            }
            return .battery(battery, health: statsFacts.batteryHealth, record: record)
        }
    }

    /// An attention line's one button (BL7): every target is a page that already exists; none starts anything but Find space's scan.
    func performOverview(_ action: AttentionAction) {
        switch action {
        case .openCPU: screen = .cpu
        case .openRAM: screen = .memory
        case .findSpace: findSpaceToClean()
        case .limits: openAgents(.limits)
        case .openSession(let id): open(.item(.agents, .session(id, directory: agentSessions.first { $0.id == id }?.directory)))
        case .openGroup(let id): open(.item(.cpu, .group(id, process: groups.first { $0.id == id }?.mainProcess?.identity)))
        }
    }

    /// A reading popover's button (OV10).
    func performOverview(_ action: OverviewPopoverAction) {
        switch action {
        case .openCPU: screen = .cpu
        case .openRAM: screen = .memory
        case .openNetwork: screen = .network
        case .openBattery: screen = .battery
        case .findSpace: findSpaceToClean()
        }
    }

    /// A `Using the most` row: the app's popover on CPU or RAM by the measure ranked, or its 0.5.1 row where that page's region is off.
    func openOverviewApp(_ id: String) {
        guard let group = groups.first(where: { $0.id == id }) else { return }
        open(.item(overviewSort == .memory ? .memory : .cpu, .group(id, process: group.mainProcess?.identity)))
    }
}

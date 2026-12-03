import Foundation

/// The Battery page's state on `AppState`, shared by the popover and the window. Process energy is read only while one of them
/// asks, on a Mac whose battery is listed and while `BatteryPage.showsApps` is on: nothing here runs in the background (R9).
extension AppState {
    /// The Battery item and page exist: a Mac with an internal battery that has answered once.
    var batteryListed: Bool { BatteryPage.isListed(machine?.battery) }

    /// `nil` when the page is not listed.
    var batteryHeadline: BatteryHeadline? { BatteryPage.headline(machine?.battery) }

    /// `.hidden` without a recorder or off battery.
    var batteryDrain: BatteryDrain { machine.map { BatteryDrain.measure($0.record) } ?? .hidden }

    private var readsBatteryEnergy: Bool { BatteryPage.readsEnergy(machine?.battery) }

    // MARK: Popover

    /// `popoverOpen` turned true: one read, ranked against the baseline of the previous open. The read is on every open, whatever
    /// page the popover shows, because the next open on the Battery page needs this one's baseline.
    func batteryPopoverOpened() {
        guard popoverReads, readsBatteryEnergy else { return }
        batteryPopoverEnergy = batteryPopoverEnergy.opened(with: readEnergy())
    }

    /// The popover's list. Ranked rows wait for the popover's own sample (`popoverFresh`), so an old sample's groups are never shown.
    var batteryPopoverApps: BatteryApps {
        BatteryApps.make(.popover, outcome: batteryPopoverEnergy.outcome, groups: popoverFresh ? groups : nil,
                         sessions: readsAgents ? agentSessions : [])
    }

    // MARK: Window

    /// The Battery screen became visible: read the baseline. Call `stopBatteryWindow` first for a new one; a second call keeps it.
    func startBatteryWindow() {
        guard windowReads, readsBatteryEnergy, batteryWindowEnergy == nil else { return }
        batteryWindowEnergy = .start(with: readEnergy())
    }

    /// One read on the window's sample tick, ranked since `startBatteryWindow`. Does nothing before it, after `stopBatteryWindow`,
    /// or while the window is hidden or the Mac sleeps.
    func refreshBatteryWindow() {
        guard windowReads, readsBatteryEnergy, let tracker = batteryWindowEnergy else { return }
        batteryWindowEnergy = tracker.refreshed(with: readEnergy())
    }

    /// The Battery screen went away or the window hid: drop the baseline, so no energy is read until the next start.
    func stopBatteryWindow() {
        if case .window? = batteryWindowEnergy?.outcome { batteryWindowKept = batteryWindowEnergy?.outcome }
        batteryWindowEnergy = nil
    }

    /// The window's list, since the Battery screen was last shown. Until the new span has a ranking of its own, the last one stays
    /// (`batteryWindowKept`), so hiding the window or leaving the screen never empties the list. `.waiting` before the first ranking
    /// ever and while its sample is not current; `.hidden` when the list is off, though no tracker ever starts then.
    var batteryWindowApps: BatteryApps {
        guard BatteryPage.showsApps else { return .hidden }
        let sessions = readsAgents ? agentSessions : []
        switch batteryWindowEnergy?.outcome {
        case .window?:
            return BatteryApps.make(.window, outcome: batteryWindowEnergy?.outcome, groups: snapshotIsCurrent ? groups : nil, sessions: sessions)
        case nil, .needsBaseline?:
            // The groups are the last sample's; with none yet there is nothing to name the kept ranking's rows.
            if let kept = batteryWindowKept, !groups.isEmpty { return BatteryApps.make(.window, outcome: kept, groups: groups, sessions: sessions) }
            guard let tracker = batteryWindowEnergy else { return .waiting }
            return BatteryApps.make(.window, outcome: tracker.outcome, groups: snapshotIsCurrent ? groups : nil, sessions: sessions)
        case .unavailable?:
            return .unavailable
        }
    }
}

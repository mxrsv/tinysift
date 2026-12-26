import Foundation
import TinyEngine

extension AppState {
    /// A sidebar row's name: Applications and Storage Explorer for Apps and Storage.
    func title(of screen: Screen) -> String {
        // `[I 3]`: the new look's page is `Memory`, so its sidebar item is too, while the new look routes it.
        if newLookPage(for: screen) == .memory { return NewLookPage.memoryTitle }
        return screen.navigationTitle
    }

    /// The short reading beside a sidebar row of the menu bar release. `nil` while the sample is not current, and for a row
    /// that carries none, so a row never shows a stale or invented figure.
    func sidebarValue(of screen: Screen) -> String? {
        // The level comes from the background record, not the process sample, so it stays when the sample is not current.
        if screen == .battery { return batteryHeadline?.percentText }
        // Large Files, Duplicates, Projects and Browsers: what that page's own scan found, kept 7 days; blank until a scan (spec
        // 2026-12-08-sidebar-figures, S2).
        if Self.foundScreens.contains(screen) { return foundFigure(of: screen) }
        // Storage: the startup disk's free space, always.
        if screen == .storage { return sidebarFreeSpace }
        // How many items start on their own, from the read at launch (spec 2026-12-08-sidebar-figures, S2).
        if screen == .loginItems { return loginItems.sidebarFigure }
        guard snapshotIsCurrent else { return nil }
        switch screen {
        case .agents:
            guard readsAgents else { return nil }
            // NL-F15 `[I 26]`: the item counts what Overview's Active Agents card counts, the sessions at work, and says so.
            return "\(workingAgentCount) working"
        case .cpu:
            guard let usage = systemUsage, !usage.cpuWarmingUp, let percent = usage.cpuPercent, percent.isFinite else { return nil }
            return ResourceFormat.percent(Double(percent))
        case .memory:
            guard let pressure = systemUsage?.memoryPressure else { return nil }
            // A Mac that refuses the used and total reads leaves the page at `Unavailable` (`LookMemoryModel.reading`), so the
            // row says nothing rather than a pressure the page does not show.
            if let usage = systemUsage, usage.memoryUsedBytes == nil || (usage.memoryTotalBytes ?? 0) <= 0 { return nil }
            switch pressure {
            case .normal: return "Normal"
            case .warning: return "Warning"
            case .critical: return "Critical"
            }
        case .network:
            guard let usage = systemUsage, !usage.networkWarmingUp, let network = usage.network else { return nil }
            return ResourceFormat.rate(Double(network.receivedBytesPerSecond + network.sentBytesPerSecond), unit: settings.networkUnit)
        case .overview, .battery, .clean, .storage, .apps, .cachesLogs, .developer, .filesTrash, .smartClean, .largeFiles, .duplicates, .browsers, .projects, .docker, .loginItems:
            return nil
        }
    }

    /// The agent sessions at work (`AgentIdleTracker.isWorking`): Overview's Active Agents count and, with the new look, the sidebar's.
    var workingAgentCount: Int { workingAgentIDs.count }

    /// The ids of the sessions at work: Active Agents counts them per tool and adds the rows up for its title.
    var workingAgentIDs: Set<String> { Set(agentSessions.filter { statsFacts.idle.isWorking($0) }.map(\.id)) }

    /// What the sidebar and the search list now: Battery only on a Mac whose battery has answered (R9, criterion 18; no build lists it
    /// since HN1), and not the pages the user switched off (MO3). A hidden page still opens from anywhere else.
    /// A page the Develop menu just took off (`DevFlags`) yields to Overview when it is on screen, as a page switched off in Settings does (MO3).
    func devFlagsChanged() {
        if NavigationSections.developmentOnly.contains(screen), !NavigationSections.listed.contains(screen) { screen = .overview }
        // The Docker sheet goes with its page's switch, open or waiting in the trail (it would stay fully working otherwise).
        if !DockerPageSwitch.isOn { boardDrop(.docker) }
        // The kept lists follow their switch at once: off deletes them, on keeps what the pages hold now.
        if let store = keptListStore {
            keepLists(in: store)
            recordFound()
        }
    }

    /// The pages this build has. Monitor's old `Sidebar pages` switches no longer filter it: the board has no sidebar, Settings no
    /// longer shows them (settings-redesign S16), and a page hidden there before the cut-over would stay out of Search with no way back;
    /// the stored set only seeds Edit Board's hidden tiles once (`BoardEditor.seed`).
    var listedScreens: [Screen] {
        NavigationSections.listed.filter { $0 != .battery || batteryListed }
    }
}

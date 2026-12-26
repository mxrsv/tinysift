import AppKit
import TinyEngine

/// The running apps by bundle id and by bundle path. A process's own path is not enough: macOS runs Safari from its own volume while
/// `/Applications` holds the entry, and an app can start a copy of itself from elsewhere. Those keep the bundle id.
struct SearchRunning {
    var ids: Set<String> = []
    var paths: Set<String> = []

    @MainActor static func now() -> SearchRunning {
        let apps = NSWorkspace.shared.runningApplications.filter { !$0.isTerminated }
        return SearchRunning(ids: Set(apps.compactMap(\.bundleIdentifier)), paths: Set(apps.compactMap { $0.bundleURL?.standardizedFileURL.path }))
    }

    func contains(_ app: FfiInstalledApp) -> Bool { paths.contains(app.path) || app.bundleId.map(ids.contains) == true }
}

extension AppState {
    /// The modal is on screen: search is on in this build and ⌘F or the sidebar's field opened it (SB1, SR1). Off, nothing draws and
    /// nothing is read (AC-S11).
    var searchIsShowing: Bool { shows(.search) && statsSearchOpen }

    /// What the modal searches, taken from what the last samples already hold: no read starts here.
    func searchSources(locked: Bool = false) -> SearchSources {
        var ports: [PortRow] = []
        // A port lands on Network's list (`SearchLanding.page`), so ports are searched only while the build lists Network: none since
        // 2026-11-28 (HN1).
        if NavigationSections.listed.contains(.network), case .rows(let rows, _) = self.ports { ports = rows }
        return SearchSources(
            groups: groups, sessions: readsAgents ? agentSessions : [], ports: ports,
            pages: searchPages, installed: SearchWordsSwitch.isOn ? searchInstalled : [],
            settings: SearchWordsSwitch.isOn ? searchSettings : [], words: SearchWordsSwitch.isOn, sessionsLocked: locked)
    }

    /// The Applications list as last read, by name, without the apps that run: those are under `Apps & processes`. Empty until the running
    /// apps are known.
    private var searchInstalled: [SearchSources.InstalledApp] {
        guard !groups.isEmpty else { return [] }
        let rows = AppsTableModel.rows(listed: uninstall.sizing ?? uninstall.apps, sizing: uninstall.sizing != nil, kinds: uninstall.kinds,
                                       details: uninstall.details, failed: uninstall.detailsFailed, running: runningBundlePaths, updates: [])
        let now = searchRunning()
        return rows.filter { !$0.running && !now.contains($0.app) }.sorted { $0.app.name.localizedStandardCompare($1.app.name) == .orderedAscending }
            .map { SearchSources.InstalledApp(name: $0.app.name, path: $0.app.path, bytes: $0.unread ? nil : $0.size) }
    }

    private var searchSettings: [SearchWords.Setting] {
        let listed = SettingsSection.listed(hasAlerts: AlertsSwitch.built)
        return SearchWords.settings.filter { listed.contains($0.section) }
    }

    /// Search lists Applications after Storage and opens it inside that page. Overview is the board itself, so it is no result: opening
    /// it did nothing.
    var searchPages: [(screen: Screen, title: String)] {
        var pages = listedScreens.filter { $0 != .overview }.map { (screen: $0, title: title(of: $0)) }
        if let at = pages.firstIndex(where: { $0.screen == .storage }) {
            pages.insert((screen: .apps, title: AppState.Screen.apps.navigationTitle), at: at + 1)
        }
        return pages
    }

    func closeSearch() { statsSearchOpen = false }

    /// The live target of a result's subject, looked up again when an action runs: an app asks `AppQuit`, a lone process, a session's
    /// root or one of its processes goes to its PID and start time. `nil` once it is gone, so nothing is sent (PO5).
    func searchTarget(of subject: SearchSubject) -> ResourceTarget? {
        switch subject {
        case .group(let id):
            guard let group = groups.first(where: { $0.id == id }) else { return nil }
            if group.isApplication { return .app(group) }
            return group.members.min { ($0.startTime, $0.pid) < ($1.startTime, $1.pid) }.map(ResourceTarget.process)
        case .session(let id):
            return agentSessions.first { $0.id == id }?.rootProcess.map(ResourceTarget.process)
        case .process(let identity):
            return processes.first { $0.identity == identity }.map(ResourceTarget.process)
        case .none:
            return nil
        }
    }
}

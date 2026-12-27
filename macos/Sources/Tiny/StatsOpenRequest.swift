import Foundation
import TinyEngine

/// A request that a page open one item's popover, made when Search's ↵ lands (SR3, SR4, SP40). Search navigates (`AppState.screen`)
/// and stores one of these in `AppState.statsOpenRequest`; the page the request names opens the popover and takes the request.
/// A page is recreated by every navigation (`.id(state.screen)`), so it observes with
/// `.onChange(of: state.statsOpenRequest, initial: true)`, and calls `state.takeStatsOpenRequest(for:)` once it has acted.
struct StatsOpenRequest: Equatable, Sendable {
    /// What to open. Identities are the ones the pages already use, so a renumbered or ended process never receives the request.
    enum Item: Equatable, Sendable {
        /// An app or a lone background process by `AppGroup.id`; `process` is its main process (the oldest), whose PID and start
        /// time the popover binds to (PO1).
        case group(String, process: ProcessIdentity?)
        /// A session by `AgentSession.id`; `directory` names its repo, for the page that opens the idle repo's popover instead.
        case session(String, directory: String?)
    }

    /// A new value for every request, so asking again for the same item fires `onChange` again.
    let id: UUID
    /// The page that opens it: `.cpu`, `.agents`.
    let screen: AppState.Screen
    let item: Item

    init(screen: AppState.Screen, item: Item, id: UUID = UUID()) {
        self.screen = screen
        self.item = item
        self.id = id
    }
}

extension StatsOpenRequest.Item {
    /// The group a `.group` request names, if the sample still holds it with the process the request was made for: an ended group, or
    /// a PID that now has another start time, names nothing (PO1, PO5).
    func group(in groups: [AppGroup]) -> AppGroup? {
        guard case .group(let id, let process) = self, let group = groups.first(where: { $0.id == id }) else { return nil }
        if let process, !group.members.contains(where: { $0.identity == process }) { return nil }
        return group
    }
}

extension AppGroup {
    /// The process a popover is bound to: the group's oldest, which started the others (PO1).
    var mainProcess: FfiProcessInfo? { members.min { ($0.startTime, $0.pid) < ($1.startTime, $1.pid) } }
}

extension AppState {
    /// The request for `screen`, if one waits. Taking it clears it, so a page opens a popover once.
    @discardableResult
    func takeStatsOpenRequest(for screen: Screen) -> StatsOpenRequest? {
        guard let request = statsOpenRequest, request.screen == screen else { return nil }
        statsOpenRequest = nil
        return request
    }

    /// Search's ↵ (SR3, SR4): the page opens with the item's popover. While the target's region is off, its 0.5.1 page opens with the
    /// row chosen, as an Overview row does, and nothing is stored.
    func open(_ landing: SearchLanding) {
        statsSearchOpen = false
        switch landing {
        case .page(let screen):
            self.screen = screen
        case .installed(let path):
            // The page first: opening its sheet clears an older request.
            screen = .apps
            boardAppShown = path
        case .settings(let section):
            // The modal opens the Settings window, which takes this.
            SettingsRoute.shared.section = section
        case .item(let screen, let item):
            guard let region = screen.statsRegion, shows(region) else {
                openOnLegacyPage(screen, item)
                return
            }
            statsOpenRequest = StatsOpenRequest(screen: screen, item: item)
            self.screen = screen
        }
    }

    /// 0.5.1's pages already open a row: CPU and RAM through the inspector, Agents through `AgentsOpening`.
    private func openOnLegacyPage(_ screen: Screen, _ item: StatsOpenRequest.Item) {
        switch item {
        case .group(let id, _):
            query = ""
            self.screen = screen
            guard let group = groups.first(where: { $0.id == id }) else { return }
            listTab = group.isApplication ? .apps : .background
            inspectGroup(id)
        case .session(let id, _):
            openAgents(.session(id))
        }
    }
}

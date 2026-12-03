import Foundation
import TinyEngine

/// What a process line's `⋯` popover offers (SP88).
enum StatsDetailLineAction: Hashable, Sendable {
    case quit, forceQuit, copyPID
    /// A repo's idle session line: ends that session (PO4).
    case end

    var title: String {
        switch self {
        case .end: "End"
        case .quit: AppQuitLabel.bare
        case .forceQuit: "Force Quit"
        case .copyPID: "Copy PID"
        }
    }
}

/// What the panel's action bar offers (SP90, SP91): no `…` in any label. Every Quit and Force Quit only asks.
enum StatsDetailAction: Hashable, Sendable {
    case revealInFinder, quit, forceQuit
    /// A `×N` fold quits as a fold.
    case quitAll(Int), forceQuitAll(Int)
    /// An agent session's or repo's own (PO3, PO4): `End session` for the one idle session, `End all N idle` for a repo's.
    case openFolder, copyPath, endSession
    case endAll(Int)

    var title: String {
        switch self {
        case .revealInFinder: "Reveal in Finder"
        case .quit: AppQuitLabel.bare
        case .forceQuit: "Force Quit"
        case .quitAll(let count): "Quit all \(count)"
        case .forceQuitAll(let count): "Force Quit all \(count)"
        case .openFolder: "Open folder"
        case .copyPath: "Copy path"
        case .endSession: "End session"
        case .endAll(let count): "End all \(count) idle"
        }
    }
}

/// One process of the tile (SP88): name, a `helper` tag when macOS runs it for the app, PID, the page's figure.
struct StatsDetailLine: Equatable, Identifiable, Sendable {
    let identity: ProcessIdentity
    let name: String
    let pid: UInt32
    /// The page's measure for this process: `12%`, `340 MB`, or `—`.
    let figure: String
    /// Joined to the app by its responsible process (SP85), not by living in its bundle.
    let isHelper: Bool
    /// The app's own process: it reads `the app` and has no `⋯`.
    let isApp: Bool
    /// Why core refuses to act on it; such a line offers Copy PID only.
    let refusal: String?
    /// False once this process ended or its PID was reused: nothing is offered for it.
    let isLive: Bool
    let actions: [StatsDetailLineAction]
    /// What the root line reads in place of a `⋯`: `the app`, or `the session` on an agent session's panel.
    var rootNote = "the app"
    /// How far a session's process tree indents the line (PO3).
    var depth = 0

    var id: ProcessIdentity { identity }
    var note: String? { isApp ? rootNote : nil }
}

/// PO1, PO2, PO5, SP87–SP91: what the detail panel shows and offers for one app, background process or `×N` fold, the page's measure
/// leading. Pure rules: the view draws them and `StatsDetailActions` runs them.
@MainActor struct StatsDetailPanelModel: Equatable, Sendable {
    /// The lead, the other measure and the facts (Path, Ports; no PID, which the process lines show, and no Parent: SP92), from the shared popover content.
    let content: ProcessPopoverModel
    let title: String
    /// `App · 5 processes`, `Background · 9 processes`.
    let kind: String
    /// The `×N` beside a fold's name; `nil` for an app or one process.
    let foldCount: Int?
    let page: PopoverLead
    let lines: [StatsDetailLine]
    /// The quiet button (Reveal in Finder), then the two strong ones (Force Quit, Quit); empty strong set once ended or refused.
    let quiet: [StatsDetailAction]
    let strong: [StatsDetailAction]
    /// The process the panel is bound to: the group's oldest at the moment it opened (PO1).
    let bound: ProcessIdentity?
    /// The bound process has ended or its PID was reused: the panel says so and offers no action.
    let ended: Bool

    static let endedNote = "This process has ended."

    var measureHeader: String { page == .cpu ? "CPU" : "Memory" }

    /// `opened` is the group as it was when the panel opened, which fixes the bound process; `current` is the group now (its lines
    /// refresh), or `nil` when the tile left the list. `live` is the sampler's processes now.
    static func make(opened: AppGroup, current: AppGroup?, page: PopoverLead, cpu: ResourceSeries?, memory: ResourceSeries?,
                     totalMemory: UInt64?, ports: [UInt16], live: [FfiProcessInfo]) -> StatsDetailPanelModel {
        let bound = RAMGroupActions.main(of: opened)?.identity
        let ended = bound.flatMap { PopoverBinding.live($0, in: live) } == nil
        let group = current ?? opened
        let isFold = !group.isApplication && group.foldedCount > 1
        let content = ProcessPopoverModel.make(group, lead: page, cpu: cpu, memory: memory, totalMemory: totalMemory, parent: nil,
                                               ports: ended ? [] : ports, ended: ended)
        let alive = Dictionary(live.map { ($0.identity, $0) }, uniquingKeysWith: { first, _ in first })
        let main = RAMGroupActions.main(of: group)?.identity
        let lines = group.members(sortedBy: page == .cpu ? .cpu : .memory).map {
            line($0, group: group, page: page, isApp: group.isApplication && $0.identity == main, live: alive[$0.identity], panelEnded: ended)
        }
        return StatsDetailPanelModel(
            content: content, title: group.name,
            kind: isFold ? "Background · \(ResourceFormat.processes(group.members.count))" : content.kind,
            foldCount: isFold ? group.foldedCount : nil, page: page, lines: lines,
            quiet: ended ? [] : quiet(group), strong: ended ? [] : strong(group, isFold: isFold, alive: alive),
            bound: bound, ended: ended)
    }

    /// A process joined to the app by its responsible process: it has no place in the app's bundle, and macOS names a member of the
    /// group (same PID and start time) as responsible for it.
    static func isHelper(_ process: FfiProcessInfo, in group: AppGroup) -> Bool {
        guard let bundle = group.bundlePath, let pid = process.responsiblePid, let start = process.responsibleStartTime,
              group.members.contains(where: { $0.pid == pid && $0.startTime == start }) else { return false }
        return AppGroups.bundlePath(for: process.executablePath) != bundle
    }

    private static func line(_ member: FfiProcessInfo, group: AppGroup, page: PopoverLead, isApp: Bool, live: FfiProcessInfo?,
                             panelEnded: Bool) -> StatsDetailLine {
        let reading = live ?? member
        let figure = page == .cpu ? AgentsFormat.cpu(reading).map { "\(ProcessPopoverModel.cpuFigure($0))%" }
            : reading.memoryBytes.map(AgentsFormat.memory)
        let refusal = reading.refusal.map(ActionCopy.refusal)
        let actions: [StatsDetailLineAction] = if live == nil || panelEnded || isApp { [] }
            else if refusal != nil { [.copyPID] } else { [.quit, .forceQuit, .copyPID] }
        return StatsDetailLine(identity: member.identity, name: member.name, pid: member.pid, figure: figure ?? PopoverReadings.unavailable,
                               isHelper: isHelper(member, in: group), isApp: isApp, refusal: refusal, isLive: live != nil, actions: actions)
    }

    private static func quiet(_ group: AppGroup) -> [StatsDetailAction] {
        let main = RAMGroupActions.main(of: group)
        return (group.bundlePath != nil || main?.executablePath != nil ? [.revealInFinder] : [])
    }

    /// Force Quit then Quit for an app or one process, unless core refuses it; `Quit all N` and `Force Quit all N` for a fold, over the
    /// members core does not refuse.
    private static func strong(_ group: AppGroup, isFold: Bool, alive: [ProcessIdentity: FfiProcessInfo]) -> [StatsDetailAction] {
        if isFold {
            let count = foldTargets(group, live: Array(alive.values)).count
            return count == 0 ? [] : [.forceQuitAll(count), .quitAll(count)]
        }
        guard let main = RAMGroupActions.main(of: group), (alive[main.identity] ?? main).refusal == nil else { return [] }
        return [.forceQuit, .quit]
    }

    /// The members a fold's Quit all reaches: each as the sampler reads it now, none that ended or core refuses.
    static func foldTargets(_ group: AppGroup, live: [FfiProcessInfo]) -> [FfiProcessInfo] {
        let alive = Dictionary(live.map { ($0.identity, $0) }, uniquingKeysWith: { first, _ in first })
        return group.members.compactMap { alive[$0.identity] }.filter { $0.refusal == nil }.sorted { $0.pid < $1.pid }
    }
}

/// Runs the panel's actions. Each only asks: `ActionState` shows `ConfirmDialog` before anything runs (PO5), and every Quit is bound to
/// the PID plus start time it was read with, so an ended or renumbered process never receives one.
@MainActor enum StatsDetailActions {
    /// The fold's Quit all or Force Quit all, over its members as they stand now: copied once, so the confirmation covers exactly those.
    static func foldRequest(_ group: AppGroup, kind: FfiTerminateKind, live: [FfiProcessInfo]) -> ActionRequest? {
        let members = StatsDetailPanelModel.foldTargets(group, live: live)
        return members.isEmpty ? nil : ActionCopy.request(group: members, name: group.name, kind: kind)
    }

    /// `opened` is the group the panel opened on; the app or process behind it is the one the panel names, never a successor.
    static func perform(_ action: StatsDetailAction, opened: AppGroup, current: AppGroup?, state: AppState) {
        switch action {
        case .quit: RAMGroupActions.quit(opened, state: state)
        case .forceQuit: RAMGroupActions.forceQuit(opened, state: state)
        case .revealInFinder: RAMGroupActions.perform(.revealInFinder, group: opened, state: state)
        case .quitAll: askFold(current ?? opened, kind: .graceful, state: state)
        case .forceQuitAll: askFold(current ?? opened, kind: .force, state: state)
        // A session's and a repo's own: `AgentsDetailActions` runs them.
        case .openFolder, .copyPath, .endSession, .endAll: break
        }
    }

    private static func askFold(_ group: AppGroup, kind: FfiTerminateKind, state: AppState) {
        if let request = foldRequest(group, kind: kind, live: state.processes) { state.actions.request(request) }
    }

    /// One line's action: it reaches that PID only, and only while it is still the process the line named.
    static func perform(_ action: StatsDetailLineAction, line: StatsDetailLine, state: AppState) {
        switch action {
        case .copyPID:
            Finder.copy(String(line.pid))
        case .end:
            break
        case .quit, .forceQuit:
            guard let process = PopoverBinding.live(line.identity, in: state.processes) else { return }
            if let reason = ActionCopy.eligibility(process) {
                state.actions.post(ActionNotice(tone: .warning, text: reason))
            } else {
                state.actions.request(process, kind: action == .quit ? .graceful : .force)
            }
        }
    }
}

/// Which tile's panel a page has open (PO1, PO5, SP87): the tile highlighted and the group as it was when the panel opened, which fixes
/// the process the panel is bound to. One panel at a time: another tile switches it, × or Esc closes it. Opening and closing tell
/// `AppState`, which reads the list at once and then the panel's PIDs at the totals' pace (SP96).
struct StatsDetailSelection {
    /// The highlighted tile's group id now: a fold forming or breaking around the bound process renames it (SP86).
    private(set) var tile: String?
    /// The group as it was at the click; never replaced by a successor.
    private(set) var opened: AppGroup?
    /// The agent session whose panel is open in place of a group's, as it was at the click: a session's row opens the panel Agents opens
    /// on it, on the page the row is on, instead of sending the user to Agents.
    private(set) var session: AgentSession?
    /// The token `AppState` gave this page's last opening: the page's close is honoured only while it is still the panel's (see
    /// `AppState.closeDetailPanel(owner:)`), so a page that left never clears the next page's panel.
    private var owner: UUID?

    var isOpen: Bool { opened != nil || session != nil }

    /// The process the panel is bound to: the group's oldest at the moment it opened.
    @MainActor var bound: ProcessIdentity? { opened.flatMap { RAMGroupActions.main(of: $0) }?.identity }

    @MainActor mutating func open(_ group: AppGroup, in state: AppState) {
        tile = group.id
        session = nil
        opened = group
        owner = state.openDetailPanel(bound: bound)
    }

    /// A click on a session's row: its panel opens on the session's root, unless it is already the open one. Returns whether it opened.
    @MainActor mutating func choose(session picked: AgentSession, in state: AppState) -> Bool {
        guard tile != picked.usage.id else { return false }
        tile = picked.usage.id
        opened = nil
        session = picked
        owner = state.openDetailPanel(bound: picked.root)
        return true
    }

    /// A click on a tile: the panel opens on it, unless it is already the open tile, which stays as it is (reopening would restart the
    /// panel's reads for nothing). Returns whether it opened.
    @MainActor mutating func choose(_ group: AppGroup, in state: AppState) -> Bool {
        guard tile != group.id else { return false }
        open(group, in: state)
        return true
    }

    /// A table row's click on Overview, CPU and Memory: the detail panel on the row's own group, the id the table picks
    /// (`LookTableActions`), or a session's panel in place. Returns the row to mark as picked: `nil` when its app has left since the
    /// row was drawn (NL-F89).
    @MainActor mutating func choose(row id: String, ranked: [AppGroup], sessions: [AgentSession], in state: AppState) -> String? {
        switch LookTableActions.target(of: id, groups: ranked, sessions: sessions) {
        case .session(let session):
            _ = choose(session: session, in: state)
            return id
        case .group(let group):
            _ = choose(group, in: state)
            return id
        case .gone:
            return nil
        }
    }

    @MainActor mutating func close(in state: AppState) {
        let token = owner
        tile = nil
        opened = nil
        session = nil
        owner = nil
        state.closeDetailPanel(owner: token)
    }

    /// The bound process now sits in the tile `id`: the highlight follows, the panel stays bound to the same process.
    mutating func follow(to id: String) {
        if opened != nil { tile = id }
    }
}

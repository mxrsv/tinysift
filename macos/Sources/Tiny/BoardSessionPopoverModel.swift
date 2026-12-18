import Foundation
import TinyEngine

// What an agent session's popover shows (spec 2026-12-13-widget-board, track C item 5: D27, D127, D133). Logic only: `BoardSessionPopoverView`
// draws it, and the checks feed it without a view.
//
// Public API
//   BoardSessionPopover.make(panel:session:live:line:label:held:)   the popover from the session panel's own model (`AgentsDetailPanelModel`)
//   BoardSessionPopover.line(in:session:)                            the session's line of the Agents sheet: working, or idle and for how long
//   BoardTileContent.sessionPopover                                  the session a tile's click opens a popover for, with the switch on
//   AppState.boardSessionPopover(_:opened:board:label:)              the popover on the window's live state
//   BoardSessionPopoverActions.perform(_:session:state:)             Quit…, Open Folder and Copy Path, through the Agents sheet's own calls

/// One agent session as its popover shows it (D127): the tool's logo, the folder and the branch, the session's cores and caption, Ran,
/// Cost and Memory, its ports, PID and Parent, its top five processes in cores, and Quit…, Open Folder and Copy Path. No Force Quit:
/// it lives in the Agents sheet's session `⋯` (D133), and the whole tree in the Processes sheet (D220).
struct BoardSessionPopover: Equatable {
    let tool: AgentTool
    /// The session's name as the tile or the sheet's line shows it: its folder, numbered when the folder holds more than one.
    let title: String
    /// The branch beside the title, the header's quiet word; nil on `main` or where it could not be read (`SessionPopoverModel.subtitle`).
    let branch: String?
    /// `Claude Code · tinysift · feature-x` (`SessionPopoverModel.subtitle`): what VoiceOver says for the header.
    let subtitle: String
    /// `1.1`, or `1.1+` when a process could not be added; `—` while unmeasured, never zero.
    let figure: String
    /// `cores · working`, `cores · idle 42 min`; `This session has ended.` once it ended.
    let caption: String
    /// Ran, Cost and Memory.
    let stats: [PopoverStat]
    let ports: [UInt16]
    /// PID and Parent.
    let facts: [PopoverStat]
    /// The top five processes by CPU, in cores (`BoardPopoverRow.count`), each with no Quit: a process is quit one by one in the Processes sheet.
    let rows: [BoardPopoverRow]
    /// How many processes the session has beyond the five shown.
    let more: Int
    /// Quit… asks through the existing confirmation; false when the root is refused, has ended, or another action holds the window.
    let quits: Bool
    /// Why Quit… is not offered: the core's refusal of the root, or the action that holds the window (`ActionState.blocker`).
    let quitNote: String?
    /// Open Folder and Copy Path: only for a session whose folder was read.
    let folder: Bool
    let ended: Bool
    /// The session's root, which every action is bound to by PID plus start time.
    let bound: ProcessIdentity

    static let endedWords = "This session has ended."
    static let topProcesses = "Top processes"
    static let unit = "cores"

    /// `panel` is the session's panel as the Processes sheet's level reads it (`AppState.agentsSessionPanel`); `session` the same session
    /// with the panel's readings; `live` the sampler's processes now. `line` says whether it works (nil once it ended or before it is listed),
    /// `label` the name the tile or line shows, and `held` the words of an action that holds the window.
    @MainActor static func make(panel: AgentsDetailPanelModel, session: AgentSession, live: [FfiProcessInfo], line: AgentsSessionLine?,
                                label: String? = nil, held: String? = nil) -> BoardSessionPopover {
        let branch = SessionPopoverModel.shownBranch(panel.kind, tool: session.tool, folder: session.folder)
        let figure = cores(session.usage.cpuPercent, partial: session.usage.cpuIsPartial)
        let state: String? = line.map { line in line.working ? "working" : line.figure.hasPrefix("idle") ? line.figure : "idle" }
        let caption = panel.ended ? endedWords : [unit, state].compactMap { $0 }.joined(separator: " · ")
        let stats = panel.stats.filter { $0.label == "Ran" || $0.label == "Cost" }
            + [PopoverStat(label: "Memory", value: AgentsMemory([session]).sheetText)]
        let facts = panel.facts.compactMap { fact -> PopoverStat? in
            guard fact.label == "PID" || fact.label == "Parent", case .text(let value) = fact.value else { return nil }
            return PopoverStat(label: fact.label, value: value)
        }
        let ports = panel.facts.lazy.compactMap { fact -> [UInt16]? in if case .ports(let ports) = fact.value { ports } else { nil } }.first ?? []
        let root = panel.lines.first { $0.identity == panel.bound }
        let canQuit = !panel.ended && panel.strong.contains(.quit)
        let refusal = panel.ended || canQuit ? nil : root?.refusal
        let processes = top(session, live: live)
        return BoardSessionPopover(
            tool: session.tool, title: label ?? panel.title, branch: branch, subtitle: panel.kind, figure: figure, caption: caption,
            stats: panel.ended ? [] : stats, ports: panel.ended ? [] : ports, facts: panel.ended ? [] : facts,
            rows: panel.ended ? [] : processes.rows, more: panel.ended ? 0 : processes.more,
            quits: canQuit && held == nil, quitNote: canQuit ? held : refusal, folder: !panel.ended && !panel.quiet.isEmpty,
            ended: panel.ended, bound: session.root)
    }

    /// A share of one core written in cores, as the tile writes it (`BoardAgents`): `1.1`, `1.1+` for a floor; `—` while unmeasured.
    static func cores(_ percent: Double?, partial: Bool = false) -> String {
        guard let percent, percent.isFinite, percent >= 0 else { return BoardPopoverRow.unread }
        return CleanSizeMark.floor(partial).write(ResourceFormat.decimal(percent / 100, digits: 1))
    }

    /// The session's processes, the busiest first (tree order between equals), at most five; the root wears the tool's logo, a child
    /// the lists' neutral mark of a lone process. Each reads in cores (spec, inferred 2026-12-16: "its five process rows read in cores").
    static func top(_ session: AgentSession, live: [FfiProcessInfo]) -> (rows: [BoardPopoverRow], more: Int) {
        let alive = Dictionary(live.map { ($0.identity, $0) }, uniquingKeysWith: { first, _ in first })
        let tree = SessionPopoverModel.processTree(session).enumerated().map { index, item in (index, alive[item.process.identity] ?? item.process) }
        let ranked = tree.sorted { a, b in
            let x = AgentsFormat.cpu(a.1) ?? -1, y = AgentsFormat.cpu(b.1) ?? -1
            return x == y ? a.0 < b.0 : x > y
        }
        let rows = ranked.prefix(BoardPopoverRow.count).map { _, process in
            BoardPopoverRow(id: "\(process.pid)-\(process.startTime)", name: process.name,
                            icon: process.identity == session.root ? .agent(session.tool) : .item(.symbol(AppGroup.neutralSymbol)),
                            figure: cores(AgentsFormat.cpu(process)), quits: false)
        }
        return (rows, max(0, tree.count - rows.count))
    }

    /// The session's line on the Agents sheet (`AgentsSessionLine`): working, or idle with how long; nil when no repo lists it.
    static func line(in board: AgentsBoardModel, session: AgentSession) -> AgentsSessionLine? {
        guard let row = board.sessions.repos.first(where: { row in row.sessions.contains { $0.id == session.id } }) else { return nil }
        return AgentsSessionLine(session, working: row.workingSessions.contains { $0.id == session.id }, idleSeconds: row.idleSeconds[session.id],
                                 lowerBound: row.lowerBound.contains(session.id))
    }

    /// `7 more in the Processes sheet` under the list when the session has more than five; nil otherwise.
    var moreWords: String? { more > 0 ? "\(more) more in the Processes sheet" : nil }

    /// What VoiceOver says for the figure: `1.1 cores, working`.
    var spokenFigure: String { ended ? caption : "\(figure) \(caption.replacingOccurrences(of: " · ", with: ", "))" }
}

extension SessionPopoverModel {
    /// The branch the subtitle shows: the part after the tool and the folder, which `make` leaves out on `main`.
    static func shownBranch(_ subtitle: String, tool: AgentTool, folder: String?) -> String? {
        let lead = [tool.displayName, folder ?? AgentSessions.unknownFolder].joined(separator: " · ") + " · "
        guard subtitle.hasPrefix(lead) else { return nil }
        let branch = String(subtitle.dropFirst(lead.count))
        return branch.isEmpty ? nil : branch
    }
}

extension BoardTileContent {
    /// The session whose popover this tile opens under itself (D127): an AGENTS session tile while `SessionPopoverSwitch` is on. Off,
    /// nil, and the tile opens the Agents sheet at its repo as before (`BoardTarget.session`).
    var sessionPopover: String? {
        guard SessionPopoverSwitch.isOn, case .session(let id)? = target else { return nil }
        return id
    }

    /// The tile opens a popover under itself: a failed or unavailable tile's reason (D150), a limit's (D136), or a session's (D127).
    var opensPopover: Bool { target == .reason || limit != nil || sessionPopover != nil }
}

extension AppState {
    /// The popover of `opened` (its last live copy) on the window's live state, from the session panel `panel` the Processes sheet's level
    /// reads too (`agentsSessionPanel`), so the two never disagree; the figure is the sample's, as the session's tile reads it.
    func boardSessionPopover(_ panel: AgentsDetailPanelModel, opened: AgentSession, board: AgentsBoardModel, label: String?) -> BoardSessionPopover {
        let live = agentSessions.first { $0.id == opened.id }
        return .make(panel: panel, session: withDetailReads(live ?? opened), live: detailProcesses,
                     line: live.flatMap { BoardSessionPopover.line(in: board, session: $0) }, label: label, held: actions.blocker?.text)
    }
}

/// What the popover's footer does (D127). Each goes through the Agents sheet's own call (`AppState.actOnAgentsSheet`): it waits for a
/// current sample, finds the session again by its root's PID plus start time, and Quit… only asks, through `ActionState` and
/// `ConfirmDialog`. Force Quit is not one of them: it lives in the Agents sheet's session `⋯` (D133).
@MainActor enum BoardSessionPopoverActions {
    enum Action: CaseIterable {
        case quit, openFolder, copyPath

        var popoverAction: PopoverAction {
            switch self {
            case .quit: .quit
            case .openFolder: .openFolder
            case .copyPath: .copyPath
            }
        }
    }

    static func perform(_ action: Action, session: AgentSession, state: AppState) {
        state.actOnAgentsSheet(action.popoverAction, session: session)
    }
}

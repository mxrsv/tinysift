import Foundation
import TinyEngine

/// The development switch for Agent worktrees (§3.2, plan tasks 05 and 06): on in development
/// builds until the owner approves the card by eye, so `main` stays releasable (W17). Off, the Agents page is unchanged, nothing remembers
/// repos or asks core about worktrees, and `paidParts` does not name the move.
enum AgentWorktreesSwitch {
    /// Off in every build since 2026-12-06 (owner): the Agents page no longer lists worktrees, so the card is not drawn and nothing asks core
    /// about them. They move to the Projects page; its work turns this back on where it needs the list. The card, its model and the move stay.
    static let built = false

    nonisolated(unsafe) static var override: Bool?

    /// The board's Projects sheet lists and moves worktrees (widget-board D124), behind its own switch: on in development and canary
    /// builds, where the Develop menu turns it off and on at once (`DevFlags`), off in a release. The Agents page stays on `built`.
    /// Trial build only: off whatever the Develop menu says, since ticking a project also took its worktrees (2026-12-25).
    static var isOn: Bool { override ?? false }
}

/// What the worktrees card asks of core; `Engine` in the app, a fake in checks. Core runs git, never Swift (UG-W7).
protocol WorktreeEngine: Sendable {
    func worktreeRemember(_ sessions: [FfiAgentProcess]) async
    func worktreeList(_ sessions: [FfiAgentProcess]) async throws -> FfiWorktreeList
    func worktreeSizes() async -> [FfiWorktreeSize]
    /// Moves listed worktrees to the Trash and prunes their repos; core checks each again right before it moves, against the branch
    /// and commit the confirmation showed (UG-W8, UG-W9).
    func worktreeMove(_ items: [FfiWorktreeMoveItem], sessions: [FfiAgentProcess], token: CancellationToken,
                      progress: any ProgressListener) async throws -> FfiWorktreeMoveReport
    /// What git ignores in these listed worktrees and no build brings back.
    func worktreeIgnored(_ paths: [String]) async -> [FfiWorktreeIgnored]
    /// The Projects sheet's last runs, newest first; core writes each worktree down before it moves.
    func cleanHistory() async throws -> [FfiCleanRun]
    func cleanHistoryAddBuildOutput(folders: UInt64, projects: UInt64, bytes: UInt64) async
}

extension Engine: WorktreeEngine {}

/// One linked worktree as the card draws it (UG-W1): its title, the tool whose logo leads it, its one status and its size.
struct AgentWorktreeRow: Identifiable, Equatable {
    /// The worktree's folder.
    let id: String
    let title: String
    /// The branch and commit core listed: a move sends them, so core moves the worktree only while git still shows them.
    let branch: String?
    let head: String
    let tool: AgentTool?
    let status: FfiWorktreeStatus
    /// `nil` until measured.
    var bytes: UInt64?

    /// The status table's rule (UG-W4): only Merged and Last change can be ticked.
    var locked: Bool {
        switch status {
        case .merged, .lastChange: false
        default: true
        }
    }

    var statusText: String { AgentWorktreesCopy.status(status) }
    /// What hovering the lock says (UG-W6); `nil` for a row that can be ticked.
    var lockReason: String? { locked ? AgentWorktreesCopy.reason(status) : nil }
}

/// A repo and its worktrees, in core's order.
struct AgentWorktreeGroup: Identifiable, Equatable {
    /// The repo's git directory.
    let id: String
    let name: String
    let rows: [AgentWorktreeRow]

    var selectable: [AgentWorktreeRow] { rows.filter { !$0.locked } }
}

/// The card's data and ticks, and what a move shows on it. Nothing here moves a worktree: `AgentWorktreesState` asks core.
struct AgentWorktreesModel: Equatable {
    enum Phase: Equatable {
        /// Core has not answered yet.
        case waiting
        case listed
        /// git cannot run here (no Command Line Tools): one line, nothing listed.
        case noGit
        /// Core could not list; `detail` is its reason.
        case failed(String)
    }

    var phase = Phase.waiting
    var groups: [AgentWorktreeGroup] = []
    /// The rows ticked: Merged ones when listed (FU20), then whatever the user changes.
    var ticked: Set<String> = []
    /// Core has answered the size read; a row it could not measure stays without a size.
    var sized = false
    /// A move is running: the button counts it and rows leave as each one moves.
    var moving: Moving?
    /// One line after a move that left rows in place, or a move that could not start: what kept them.
    var problem: String?

    /// How far a move is: `done` of the `total` worktrees asked have gone.
    struct Moving: Equatable {
        let total: Int
        var done = 0
    }

    static let waiting = AgentWorktreesModel()

    /// The card for core's answer: Merged rows ticked, nothing else (AC-W3).
    init(list: FfiWorktreeList, home: String = NSHomeDirectory()) {
        if list.gitMissing != nil {
            phase = .noGit
            return
        }
        phase = .listed
        groups = list.repos.map { repo in
            AgentWorktreeGroup(id: repo.gitDir, name: repo.name,
                               rows: repo.worktrees.map { AgentWorktreesCopy.row($0, home: home) })
        }
        ticked = Set(groups.flatMap(\.rows).filter { $0.status == .merged }.map(\.id))
    }

    init(phase: Phase = .waiting, groups: [AgentWorktreeGroup] = [], ticked: Set<String> = [], sized: Bool = false) {
        self.phase = phase
        self.groups = groups
        self.ticked = ticked
        self.sized = sized
    }

    var rows: [AgentWorktreeRow] { groups.flatMap(\.rows) }
    /// The card's count: every row listed (UG-W2).
    var count: Int { rows.count }
    var selectable: [AgentWorktreeRow] { rows.filter { !$0.locked } }
    var selected: [AgentWorktreeRow] { selectable.filter { ticked.contains($0.id) } }
    /// The ticked rows with their repo's name, as the confirmation lists them.
    var selectedByRepo: [(repo: String, row: AgentWorktreeRow)] {
        groups.flatMap { group in group.selectable.filter { ticked.contains($0.id) }.map { (repo: group.name, row: $0) } }
    }
    /// A size is still being measured: rows show without one and the button waits (UG-W12).
    var measuring: Bool { phase == .listed && !sized && rows.contains { $0.bytes == nil } }
    /// The footer's words: `N of M selected`, M the rows that can be ticked (UG-W2).
    var selectionText: String { "\(selected.count) of \(selectable.count) selected" }

    /// What the ticked rows take into the Trash; `nil` while any of them is unmeasured.
    var selectedBytes: UInt64? { Self.sum(selected) }

    /// The group checkbox takes every row of the group that can be ticked, and its header shows that size (FU29).
    func groupBytes(_ group: AgentWorktreeGroup) -> UInt64? { Self.sum(group.selectable) }

    func groupMark(_ group: AgentWorktreeGroup) -> SmartCleanCard.Mark {
        let ticks = group.selectable.filter { ticked.contains($0.id) }.count
        if ticks == 0 { return .off }
        return ticks == group.selectable.count ? .on : .mixed
    }

    /// The button can be pressed: something ticked, every ticked size known, and no move running.
    var canMove: Bool { !selected.isEmpty && selectedBytes != nil && moving == nil }

    mutating func toggle(_ id: String) {
        guard moving == nil, selectable.contains(where: { $0.id == id }) else { return }
        if ticked.contains(id) { ticked.remove(id) } else { ticked.insert(id) }
        settle()
    }

    /// A mixed or empty group ticks all of its rows; a full one unticks them.
    mutating func toggleGroup(_ id: String) {
        guard moving == nil, let group = groups.first(where: { $0.id == id }) else { return }
        let ids = group.selectable.map(\.id)
        if groupMark(group) == .on { ticked.subtract(ids) } else { ticked.formUnion(ids) }
        settle()
    }

    /// Rows that went to the Trash leave, with their ticks; a group left with none leaves too.
    mutating func remove(_ ids: Set<String>) {
        guard !ids.isEmpty else { return }
        groups = groups.compactMap { group in
            let rows = group.rows.filter { !ids.contains($0.id) }
            return rows.isEmpty ? nil : AgentWorktreeGroup(id: group.id, name: group.name, rows: rows)
        }
        ticked.subtract(ids)
    }

    /// A change of ticks clears the last move's line: the footer counts again.
    private mutating func settle() {
        problem = nil
    }

    /// Fills in the sizes core measured; a row it could not measure keeps none.
    mutating func apply(_ sizes: [FfiWorktreeSize]) {
        let bytes = Dictionary(sizes.map { ($0.path, $0.bytes) }, uniquingKeysWith: { first, _ in first })
        groups = groups.map { group in
            AgentWorktreeGroup(id: group.id, name: group.name, rows: group.rows.map { row in
                var row = row
                if let measured = bytes[row.id] { row.bytes = measured ?? row.bytes }
                return row
            })
        }
    }

    private static func sum(_ rows: [AgentWorktreeRow]) -> UInt64? {
        rows.reduce(UInt64(0) as UInt64?) { total, row in
            guard let total, let bytes = row.bytes else { return nil }
            return total + bytes
        }
    }
}

/// The card's words, one place for each status (glossary: "worktree", "Last change", "Move to Trash").
enum AgentWorktreesCopy {
    static let title = "Agent worktrees"
    static let move = "Move to Trash"
    static let none = "No agent worktrees"
    static let noGit = "Git is not installed, so worktrees cannot be listed"
    static let failed = "Worktrees could not be listed"
    /// The lock's hover on a group whose every row is locked.
    static let groupLocked = "None of these worktrees can go to the Trash"
    private static let shortCommit = 7

    static func row(_ worktree: FfiWorktree, home: String) -> AgentWorktreeRow {
        AgentWorktreeRow(id: worktree.path, title: title(worktree, home: home), branch: worktree.branch, head: worktree.head,
                         tool: tool(worktree), status: worktree.status, bytes: worktree.bytes)
    }

    /// The branch, `(detached) <short sha>`, or for a tool-managed worktree its path (UG-W1).
    static func title(_ worktree: FfiWorktree, home: String) -> String {
        if case .managed = worktree.status { return abbreviated(worktree.path, home: home) }
        if let branch = worktree.branch { return branch }
        return "(detached) \(worktree.head.prefix(shortCommit))"
    }

    /// The tool of the last session seen in the worktree, else the tool that manages its folder.
    static func tool(_ worktree: FfiWorktree) -> AgentTool? {
        if let named = worktree.tool.flatMap(AgentTool.init(rawValue:)) { return named }
        if case .managed(let by) = worktree.status { return by == .codex ? .codex : .claudeCode }
        return nil
    }

    static func status(_ status: FfiWorktreeStatus) -> String {
        switch status {
        case .activeSession: "Active session"
        case .appOpen(let name): "\(name) is open"
        case .usedRecently(let days): days == 0 ? "Used today" : days == 1 ? "Used yesterday" : "Used \(days) days ago"
        case .uncommitted: "Uncommitted"
        case .unpushed: "Unpushed"
        case .detachedCommits: "Detached commits"
        case .managed(let by): by == .codex ? "Managed by Codex" : "Managed by Claude Code"
        case .otherVolume: "On another disk"
        case .lockedByGit: "Locked by git"
        case .notChecked: "Not checked"
        case .merged: "Merged"
        case .lastChange(let days): days == 0 ? "Last change today" : "Last change \(days)d"
        }
    }

    /// Why a locked row cannot be ticked, for its lock's hover (UG-W6).
    static func reason(_ status: FfiWorktreeStatus) -> String {
        switch status {
        case .activeSession: "A process or agent session is working in it"
        case .appOpen(let name): "\(name) runs from inside it"
        case .usedRecently: "It was used in the last 7 days"
        case .uncommitted: "It has changes that are not committed"
        case .unpushed: "Its branch has commits no other branch has"
        case .detachedCommits: "Its commit is on no branch"
        case .managed(let by): "\(by == .codex ? "Codex" : "Claude Code") removes its own worktrees"
        case .otherVolume: "It is not on the disk that holds your Trash"
        case .lockedByGit(let reason): reason.map { "Locked with git worktree lock: \($0)" } ?? "Locked with git worktree lock"
        case .notChecked(let reason): "Git could not check it: \(reason)"
        case .merged, .lastChange: ""
        }
    }

    static func abbreviated(_ path: String, home: String) -> String {
        guard !home.isEmpty, path == home || path.hasPrefix(home + "/") else { return path }
        return "~" + path.dropFirst(home.count)
    }
}

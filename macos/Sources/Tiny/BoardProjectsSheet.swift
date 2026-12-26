import Foundation
import TinyEngine

// What the board's Projects sheet says (spec 2026-12-13-widget-board, track B; D90 to D94, D104 to D106, D108, D111, D114 to D116, D124;
// render "TinySift — Projects Sheet"), from `ProjectsState` and its own words. Logic only: every figure is `ProjectsModel`'s, every
// sentence the Projects page's. The sheet cleans build output only through `ProjectsState.requestClean`, and moves worktrees, an action
// of its own, only through `ProjectsState.requestMove` (spec 2026-12-25-projects-worktree-safety).
//
// Public API
//   BoardProjectsSheet.make(projects:now:saved:)   the header's caption, the card, the chips and the footer
//   BoardProjectsSheet.shown(_:expanded:open:)     the project rows drawn before `Show N more`, and the ones behind it
//   BoardProjectsSheet.shownWorktrees(_:expanded:open:)   an open project's worktrees before their `Show N more`, and the ones behind it
//   BoardProjectsSheet.Result                      the result line: the run with Stop, then what it took with Empty Trash (D115)

@MainActor struct BoardProjectsSheet {
    static let title = AppState.Screen.projects.title

    /// `Home folder · scanned 3 days ago`: the scope and the age, never the figure (D106).
    let caption: String
    /// The card: what Clean could take, how many projects hold it, the selection's legend and share of the bar.
    let figure: String
    let counts: String
    let legend: String
    let share: Double
    let chips: [BoardToolChip]
    /// The footer: the selection's words (no size), the button's name with its size, whether it acts and why it waits.
    let footerWords: String
    let cleanTitle: String
    let canClean: Bool
    let help: String
    /// The other action: `Move 2 Worktrees…`; nil while no worktree is ticked.
    let moveTitle: String?
    let canMove: Bool
    let moveHelp: String
    /// Only worktrees are ticked: the move is the footer's one button.
    let onlyMoves: Bool
    /// The filter hides a tick: the footer offers `Show` and `Clear`.
    let hidesPicks: Bool

    static let nothingSelected = "Nothing selected"
    static let selectFirst = "Select the projects to clean first"
    static let reviewFirst = "Review what goes before anything does"
    static let cleaning = "Cleaning…"
    static let reviewMove = "Review the folders before anything moves"
    static let outputHeading = "Build folders"
    static let worktreesHeading = "Worktrees: whole folders with code, ticked one by one"
    static let noneSelected = "none selected"
    /// Ten project rows before `Show N more` (D108).
    static let rowLimit = 10
    /// Five worktrees of an open project before their own `Show N more` (D270).
    static let worktreeLimit = 5

    /// `saved` is the last finished scan kept across launches (the tile's own, `AppState.foundTotals`): it dates a sheet that holds no
    /// list this session.
    static func make(projects: ProjectsState, now: Date, saved: CleanLastScan? = nil) -> BoardProjectsSheet {
        let totals = projects.totals
        let whole = totals.pickedBytes.saturatingAdd(totals.staysBytes)
        let picked = totals.pickedBytes
        let anything = !projects.ticked.isEmpty || totals.pickedWorktrees > 0
        let onlyMoves = projects.ticked.isEmpty && totals.pickedWorktrees > 0
        let held = projects.cleanHeld, moveHeld = totals.pickedWorktrees > 0 ? projects.moveHeld : nil
        // What the line says when the footer's button cannot act: the held reason of the action it names.
        let wait = onlyMoves ? moveHeld : held ?? moveHeld
        let hiddenProjects = projects.hiddenPicks, hiddenWorktrees = projects.hiddenWorktreePicks
        let words: String
        if projects.keepsList {
            words = CleanCopy.waitForScan
        } else if hiddenProjects > 0 || hiddenWorktrees > 0 {
            var hidden: [String] = []
            if hiddenProjects > 0 { hidden.append(count(hiddenProjects, "project")) }
            if hiddenWorktrees > 0 { hidden.append(count(hiddenWorktrees, "worktree")) }
            words = "\(totals.pickedProjects + totals.pickedWorktrees) selected · \(hidden.joined(separator: ", ")) hidden by filter"
        } else if let wait, wait != ProjectsCleanCopy.nothingTicked, !projects.ticksLocked, projects.clean.pendingConfirmation == nil {
            // Not while its own confirmation is open or its preview is built: that wait is the sheet's own. It comes before `Nothing
            // selected`, since the header's Scan Again waits on the same hold and says why only here (D152).
            words = wait
        } else if !anything {
            words = nothingSelected
        } else {
            words = selectionWords(totals, listsWorktrees: projects.attached.values.contains { !$0.isEmpty })
        }
        let help: String = if projects.cleaning { CleanCopy.waitForClean } else if !anything { selectFirst } else { held ?? reviewFirst }
        let title = projects.cleaning ? cleaning : totals.pickedOutputBytes > 0 ? "Clean \(CleanFigure.sizeText(totals.pickedOutputBytes))…" : "Clean…"
        // On its own line: check-scene-text.py reads no copy from a text with quotes inside its interpolation.
        let worktrees = count(totals.pickedWorktrees, "Worktree")
        let parts = CleanFigure(bytes: whole)
        return BoardProjectsSheet(
            caption: [LookLargeFilesHubModel.homeScope, age(projects, now: now, saved: saved)].joined(separator: " · "),
            figure: whole == 0 ? CleanFigure.sizeText(0) : parts.value + "\u{00A0}" + parts.unit,
            counts: "in \(count(totals.cleanableProjects, "project"))",
            legend: picked > 0 ? "\(CleanFigure.sizeText(picked)) selected" : nothingSelected,
            share: whole == 0 ? 0 : min(Double(picked) / Double(whole), 1),
            chips: chips(totals, filter: projects.filter), footerWords: words, cleanTitle: title,
            canClean: held == nil && !projects.cleaning, help: help,
            moveTitle: totals.pickedWorktrees > 0 ? "Move \(worktrees)…" : nil,
            canMove: totals.pickedWorktrees > 0 && moveHeld == nil, moveHelp: moveHeld ?? reviewMove, onlyMoves: onlyMoves, hidesPicks: hiddenProjects > 0 || hiddenWorktrees > 0)
    }

    /// `2 projects · build folders only, 0 worktrees`: what each kind of tick takes, said even when no worktree is ticked. With only
    /// worktrees ticked, `2 worktrees selected`; where no worktree is listed, `3 of 6 projects selected`.
    static func selectionWords(_ totals: ProjectsModel.Totals, listsWorktrees: Bool) -> String {
        guard listsWorktrees else { return "\(totals.pickedProjects) of \(count(totals.cleanableProjects, "project")) selected" }
        let output = "\(count(totals.pickedProjects, "project")) · build folders only"
        guard totals.pickedWorktrees > 0 else { return "\(output), 0 worktrees" }
        let worktrees = "\(count(totals.pickedWorktrees, "worktree")) selected"
        return totals.pickedProjects == 0 ? worktrees : "\(output) · \(worktrees)"
    }

    private static func count(_ n: Int, _ one: String) -> String { "\(n) \(one)\(n == 1 ? "" : "s")" }

    /// The saved scan the tile shows: the kept total's date while it is fresh and found something; nil otherwise.
    static func savedScan(_ kept: CleanLastScan?, now: Date) -> CleanLastScan? {
        kept.flatMap { $0.bytes > 0 && $0.standing(at: now) != .stale ? $0 : nil }
    }

    static func age(_ projects: ProjectsState, now: Date, saved: CleanLastScan? = nil) -> String {
        switch projects.phase {
        case .idle: return savedScan(saved, now: now).map { "scanned \(CleanLastScan.age(of: $0.finishedAt, at: now))" } ?? "not scanned yet"
        case .scanning where !projects.keepsList: return "scanning…"
        case .failed: return "scan failed"
        case .ready, .scanning:
            if projects.cleaning { return "cleaning…" }
            return projects.scannedAt.map { "scanned \(CleanLastScan.age(of: $0, at: now))" } ?? "scanned"
        }
    }

    /// D93, D105: `All` with no count; `Sleeping` with its count, shown while a project sleeps (or it is the selected chip, so the way
    /// back shows).
    static func chips(_ totals: ProjectsModel.Totals, filter: ProjectsModel.Filter) -> [BoardToolChip] {
        var chips = [BoardToolChip(id: "all", title: "All", selected: filter == .all, spoken: "All projects")]
        if totals.sleepingProjects > 0 || filter == .sleeping {
            chips.append(BoardToolChip(id: "sleeping", title: "Sleeping", count: totals.sleepingProjects, selected: filter == .sleeping,
                                       spoken: "Sleeping, \(totals.sleepingProjects), \(ProjectsModel.Hub.filterNote)"))
        }
        return chips
    }

    static func filter(chip id: String) -> ProjectsModel.Filter { id == "sleeping" ? .sleeping : .all }

    /// The card read as one sentence for VoiceOver.
    var spoken: String { "\(figure) \(counts), \(legend)" }

    // MARK: Rows

    /// A project's state in gray words, no dot (D114): `Sleeping · 5 months ago`, `Active · Today`, `Not checked · Unknown`. A project
    /// with uncommitted changes reads `Uncommitted` alone, the page's own word for it.
    static func state(_ row: ProjectsModel.Row) -> String {
        row.when == "Uncommitted" ? row.when : "\(ProjectsModel.markName(row.mark)) · \(row.when)"
    }

    /// A project's caption. With worktrees it leaves the path out and says what the tick takes: `node_modules only`, or `.build`.
    static func reason(_ row: ProjectsModel.Row, open: Bool) -> String {
        guard !row.worktrees.isEmpty, !row.kinds.isEmpty else { return row.detail }
        return !open && takes(row) ? "\(row.kinds) only" : row.kinds
    }

    /// The caption's end, never cut: ` · 55 worktrees`. A closed row hides its worktrees, so once it or one of them is ticked it counts
    /// them: ` · 0 of 15 worktrees`. Nil without worktrees.
    static func worktreeTail(_ row: ProjectsModel.Row, open: Bool) -> String? {
        guard !row.worktrees.isEmpty else { return nil }
        let picked = row.worktrees.filter(\.ticked).count
        let all = count(row.worktrees.count, "worktree")
        return !open && (takes(row) || picked > 0) ? " · \(picked) of \(all)" : " · \(all)"
    }

    private static func takes(_ row: ProjectsModel.Row) -> Bool { row.tick == .on || row.tick == .mixed }

    /// What the row's tick takes; a partly ticked row says how much of it is ticked: `1.2 of 3.2 GB`.
    static func size(_ row: ProjectsModel.Row) -> String {
        guard row.tick == .mixed, row.tickedBytes > 0, row.tickedBytes < row.bytes else { return CleanFigure.sizeText(row.bytes) }
        let whole = CleanFigure(bytes: row.bytes)
        return "\(CleanFigure.part(CleanFigure(bytes: row.tickedBytes), of: whole)) of \(whole.text)"
    }

    static func size(_ worktree: ProjectsModel.WorktreeRow) -> String {
        worktree.bytes.map(CleanFigure.sizeText) ?? (worktree.unmeasurable ? "–" : "Measuring…")
    }

    /// A worktree's caption: its folder, as the page writes it.
    static func caption(_ worktree: ProjectsModel.WorktreeRow, home: String = NSHomeDirectory()) -> String {
        "\(ProjectsModel.abbreviate(worktree.id, home: home)) · worktree"
    }

    /// An open project says its activity only where that adds to the row's state words.
    static func activityNote(_ project: FfiProject, now: Date) -> String? {
        guard project.activitySource == .uncommitted || project.lastActivityAt == nil else { return nil }
        return ProjectsModel.lastActivity(project, now: now)
    }

    /// The first ten project rows, plus any later one that is open or holds a tick (a folder's or a worktree's: a tick is never behind
    /// the fold), in the list's order; `hidden` is what `Show N more` brings.
    static func shown(_ rows: [ProjectsModel.Row], expanded: Bool, open: String?) -> (shown: [ProjectsModel.Row], hidden: [ProjectsModel.Row]) {
        guard !expanded, rows.count > rowLimit else { return (rows, []) }
        var shown: [ProjectsModel.Row] = [], hidden: [ProjectsModel.Row] = []
        for (index, row) in rows.enumerated() {
            let keeps = index < rowLimit || row.id == open || row.tick == .on || row.tick == .mixed
                || row.worktrees.contains { $0.ticked || $0.id == open }
            if keeps { shown.append(row) } else { hidden.append(row) }
        }
        return (shown, hidden)
    }

    /// An open project's worktrees (D270): the five largest, plus a later one that is open or ticked, in the list's order; `hidden` is
    /// what `Show N more` brings, none of it ticked.
    static func shownWorktrees(_ worktrees: [ProjectsModel.WorktreeRow], expanded: Bool,
                               open: String?) -> (shown: [ProjectsModel.WorktreeRow], hidden: [ProjectsModel.WorktreeRow]) {
        guard !expanded, worktrees.count > worktreeLimit else { return (worktrees, []) }
        var shown: [ProjectsModel.WorktreeRow] = [], hidden: [ProjectsModel.WorktreeRow] = []
        for (index, worktree) in worktrees.enumerated() {
            if index < worktreeLimit || worktree.id == open || worktree.ticked { shown.append(worktree) } else { hidden.append(worktree) }
        }
        return (shown, hidden)
    }

    /// A worktree row's focus and scroll id. Core can list a locked linked worktree as a project too, under the same path, so the
    /// worktree's id carries a prefix and no two rows of the list share one (arrow keys walk `focusIDs`).
    nonisolated static func focusID(_ worktree: ProjectsModel.WorktreeRow) -> String { worktreePrefix + worktree.id }
    nonisolated static let worktreePrefix = "worktree:"

    /// The shown rows' ids in drawing order: each project, and under the open one the worktrees drawn in it.
    static func focusIDs(_ rows: [ProjectsModel.Row], open: String?, worktrees: [ProjectsModel.WorktreeRow]) -> [String] {
        rows.flatMap { row in [row.id] + (row.id == open ? worktrees.map(focusID) : []) }
    }

    static func moreTitle(_ hidden: [ProjectsModel.Row]) -> String {
        "Show \(hidden.count) more · \(CleanFigure.sizeText(hidden.reduce(UInt64(0)) { $0 + $1.bytes }))"
    }

    /// No size: a worktree can still be measuring, and a locked one is never taken.
    static func moreTitle(_ hidden: [ProjectsModel.WorktreeRow]) -> String { "Show \(hidden.count) more" }

    // MARK: The result line

    /// The result line (D92, D104, D115): while the Clean runs, its count with Stop; after it, what was removed for good and what went
    /// to the Trash, with Empty Trash where something did, and a refusal or a stop in the code's words. No Undo, so a × (D104) ends it;
    /// so does the next scan. Removed for good reads `<size> freed`, `up to` when core says it is an upper bound.
    struct Result: Equatable {
        enum Action: Equatable { case stop(enabled: Bool, help: String), emptyTrash, openAutomation, history }

        let mark: BoardToolMark
        let title: String
        let detail: String?
        let actions: [Action]
        /// The ended line carries a × (D104): it has no Undo. The running line has Stop instead.
        var dismissable = false

        @MainActor static func of(_ projects: ProjectsState, finder: PermissionObservation) -> Result? {
            if projects.cleaning {
                guard let notice = projects.runNotice else { return nil }
                return Result(mark: .running, title: notice.title, detail: nil, actions: [.stop(enabled: notice.canStop, help: notice.stopHelp ?? "")])
            }
            return ended(cleaned: projects.cleanedBytes ?? 0, trashed: projects.cleanedToTrash, problem: projects.problem,
                         followUp: projects.trashFollowUp, finder: finder, upperBound: projects.cleanedIsUpperBound,
                         worktrees: projects.movedWorktrees)
        }

        /// After a move of worktrees the line offers Clean History, never Empty Trash: emptying it is what loses them.
        ///
        /// An emptied Trash ends the Trash part of the line (as Large Files' does): what was removed for good stays.
        @MainActor static func ended(cleaned: UInt64, trashed moved: UInt64, problem: String?, followUp: ProjectsState.TrashFollowUp,
                          finder: PermissionObservation, upperBound: Bool = false, worktrees: Int = 0) -> Result? {
            if worktrees > 0 {
                let title = ["\(count(worktrees, "worktree")) moved to the Trash", moved > 0 ? CleanFigure.sizeText(moved) : nil]
                return Result(mark: problem == nil ? .symbol("trash") : .warning, title: title.compactMap { $0 }.joined(separator: " · "),
                              detail: problem, actions: AgentWorktreesSwitch.isOn ? [.history] : [], dismissable: true)
            }
            let freed = cleaned - min(moved, cleaned)
            let trashed = followUp == .emptied ? 0 : moved
            var parts: [String] = []
            if freed > 0 { parts.append("\(upperBound ? "up to " : "")\(CleanFigure.sizeText(freed)) \(BoardResult.freedWord)") }
            if trashed > 0 { parts.append("\(CleanFigure.sizeText(trashed)) \(BoardResult.movedWord)") }
            guard !parts.isEmpty else {
                return problem.map { Result(mark: .warning, title: $0, detail: nil, actions: [], dismissable: true) }
            }
            var actions: [Action] = []
            var detail = problem
            if trashed > 0 {
                switch followUp {
                case .emptied: break
                case .offered: actions = [.emptyTrash]
                case .refused:
                    // Back from System Settings with Finder allowed again, Empty Trash is offered again (as Large Files' line).
                    if case .observed = finder {
                        actions = [.emptyTrash]
                    } else {
                        actions = [.openAutomation]
                        detail = [problem, PermissionCopy.trashNotEmptied].compactMap { $0 }.joined(separator: " ")
                    }
                }
            }
            let mark: BoardToolMark = detail != nil ? .warning : .symbol(trashed > 0 ? "trash" : "checkmark")
            return Result(mark: mark, title: parts.joined(separator: " · "), detail: detail, actions: actions, dismissable: true)
        }
    }
}

extension ProjectsModel.WorktreeRow {
    /// `BoardProjectsSheet.focusID`, as a list's identity.
    var focusID: String { BoardProjectsSheet.focusID(self) }
}

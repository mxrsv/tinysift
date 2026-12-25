import Foundation
import TinyEngine

// What the board's Projects sheet says (spec 2026-12-13-widget-board, track B; D90 to D94, D104 to D106, D108, D111, D114 to D116, D124;
// render "TinySift — Projects Sheet"), from `ProjectsState` and its own words. Logic only: every figure is `ProjectsModel`'s, every
// sentence the Projects page's. The sheet cleans only through `ProjectsState.requestClean`.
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
    /// The filter hides a tick: the footer offers `Show` and `Clear`.
    let hidesPicks: Bool

    static let nothingSelected = "Nothing selected"
    static let selectFirst = "Select the projects to clean first"
    static let reviewFirst = "Review what goes before anything does"
    static let cleaning = "Cleaning…"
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
        let held = projects.cleanHeld
        let hiddenProjects = projects.hiddenPicks, hiddenWorktrees = projects.hiddenWorktreePicks
        let words: String
        if hiddenProjects > 0 || hiddenWorktrees > 0 {
            var hidden: [String] = []
            if hiddenProjects > 0 { hidden.append(count(hiddenProjects, "project")) }
            if hiddenWorktrees > 0 { hidden.append(count(hiddenWorktrees, "worktree")) }
            words = "\(totals.pickedProjects + totals.pickedWorktrees) selected · \(hidden.joined(separator: ", ")) hidden by filter"
        } else if let held, held != ProjectsCleanCopy.nothingTicked, !projects.cleaning, !projects.clean.previewLoading, projects.clean.pendingConfirmation == nil {
            // Not while its own confirmation is open or its preview is built: that wait is the sheet's own. It comes before `Nothing
            // selected`, since the header's Scan Again waits on the same hold and says why only here (D152).
            words = held
        } else if !anything {
            words = nothingSelected
        } else {
            words = selectionWords(totals)
        }
        let help: String = if projects.cleaning { CleanCopy.waitForClean } else if !anything { selectFirst } else { held ?? reviewFirst }
        let title = projects.cleaning ? cleaning : anything && picked > 0 ? "Clean \(CleanFigure.sizeText(picked))…" : "Clean…"
        let parts = CleanFigure(bytes: whole)
        return BoardProjectsSheet(
            caption: [LookLargeFilesHubModel.homeScope, age(projects, now: now, saved: saved)].joined(separator: " · "),
            figure: whole == 0 ? CleanFigure.sizeText(0) : parts.value + "\u{00A0}" + parts.unit,
            counts: "in \(count(totals.cleanableProjects, "project"))",
            legend: picked > 0 ? "\(CleanFigure.sizeText(picked)) selected" : nothingSelected,
            share: whole == 0 ? 0 : min(Double(picked) / Double(whole), 1),
            chips: chips(totals, filter: projects.filter), footerWords: words, cleanTitle: title,
            canClean: held == nil && !projects.cleaning, help: help, hidesPicks: hiddenProjects > 0 || hiddenWorktrees > 0)
    }

    /// `3 of 6 projects · 1 worktree selected`; with only worktrees ticked, `2 worktrees selected` (the page's count).
    static func selectionWords(_ totals: ProjectsModel.Totals) -> String {
        let projects = "\(totals.pickedProjects) of \(count(totals.cleanableProjects, "project"))"
        guard totals.pickedWorktrees > 0 else { return "\(projects) selected" }
        let worktrees = count(totals.pickedWorktrees, "worktree")
        return totals.pickedProjects == 0 ? "\(worktrees) selected" : "\(projects) · \(worktrees) selected"
    }

    private static func count(_ n: Int, _ one: String) -> String { "\(n) \(one)\(n == 1 ? "" : "s")" }

    /// The saved scan the tile shows: the kept total's date while it is fresh and found something; nil otherwise.
    static func savedScan(_ kept: CleanLastScan?, now: Date) -> CleanLastScan? {
        kept.flatMap { $0.bytes > 0 && $0.standing(at: now) != .stale ? $0 : nil }
    }

    static func age(_ projects: ProjectsState, now: Date, saved: CleanLastScan? = nil) -> String {
        switch projects.phase {
        case .idle: return savedScan(saved, now: now).map { "scanned \(CleanLastScan.age(of: $0.finishedAt, at: now))" } ?? "not scanned yet"
        case .scanning: return "scanning…"
        case .failed: return "scan failed"
        case .ready:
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

    /// The end of a project's caption, never cut: ` · 55 worktrees, 12 selected`. A closed row hides its worktrees, so it says how many
    /// of them Clean takes (D270). Nil without worktrees.
    static func worktreeTail(_ row: ProjectsModel.Row) -> String? {
        guard !row.worktrees.isEmpty else { return nil }
        let picked = row.worktrees.filter(\.ticked).count
        return " · \(count(row.worktrees.count, "worktree"))" + (picked > 0 ? ", \(picked) selected" : "")
    }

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

    /// An open project's worktrees (D270): the five largest, plus a later one that is open, in the list's order; `hidden` is what
    /// `Show N more` brings. A ticked one can be behind it: the line and the project's caption count those.
    static func shownWorktrees(_ worktrees: [ProjectsModel.WorktreeRow], expanded: Bool,
                               open: String?) -> (shown: [ProjectsModel.WorktreeRow], hidden: [ProjectsModel.WorktreeRow]) {
        guard !expanded, worktrees.count > worktreeLimit else { return (worktrees, []) }
        var shown: [ProjectsModel.WorktreeRow] = [], hidden: [ProjectsModel.WorktreeRow] = []
        for (index, worktree) in worktrees.enumerated() {
            if index < worktreeLimit || worktree.id == open { shown.append(worktree) } else { hidden.append(worktree) }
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
        enum Action: Equatable { case stop(enabled: Bool, help: String), emptyTrash, openAutomation }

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
                         followUp: projects.trashFollowUp, finder: finder, upperBound: projects.cleanedIsUpperBound)
        }

        /// An emptied Trash ends the Trash part of the line (as Large Files' does): what was removed for good stays.
        static func ended(cleaned: UInt64, trashed moved: UInt64, problem: String?, followUp: ProjectsState.TrashFollowUp,
                          finder: PermissionObservation, upperBound: Bool = false) -> Result? {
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

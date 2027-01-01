import SwiftUI
import TinyEngine

// The board's Projects sheet (spec 2026-12-13-widget-board, track B; D90 to D94, D104, D108, D111, D114 to D116, D124; render
// "TinySift — Projects Sheet"), drawn over the dimmed board on the shared tool-sheet blocks
// (`BoardToolSheet.swift`). `BoardProjectsSheet` (logic) says what it shows. Build output is cleaned only through
// `ProjectsState.requestClean` and worktrees move only through `ProjectsState.requestMove`, each with its own confirmation. Opening the sheet scans nothing (D94).
//
// Public API
//   BoardProjectsSheetView(projects:...)   the header, the card, the chips, the projects with their worktrees, the footer and the result line
//   BoardProjectsSheetHost(state:)         the sheet on the window's live state

struct BoardProjectsSheetView: View {
    struct Actions {
        var close: () -> Void = {}
        /// Back to the sheet `steps` back in the trail (D154).
        var trailBack: (Int) -> Void = { _ in }
        var clean: () -> Void = {}
        var move: () -> Void = {}
        /// Opens Clean History; nil where worktrees are off, which leaves nothing to look back for.
        var history: (() -> Void)?
        var emptyTrash: () -> Void = {}
        var openAutomation: () -> Void = {}
    }

    let projects: ProjectsState
    var now = Date()
    /// What the Finder Automation probe last read (R4).
    var finder: PermissionObservation = .checking
    /// Why a scan cannot start now because of work elsewhere (`AppState.boardRetryHeld`).
    var scanHeld: String?
    /// Why Empty Trash cannot start now.
    var emptyTrashHeld: String?
    /// The sheets this one was opened from (D154): the crumb under the header names them.
    var trail: [BoardCrumbStep] = []
    /// The last finished scan, kept across launches (what the tile shows).
    var saved: CleanLastScan?
    /// What an Empty Trash pressed here freed, while its line stands.
    var freed: BoardTrashFreedLine?
    /// The last list, kept across launches: shown while this session has none (`KeptList`).
    var kept: KeptList?
    /// Full Disk Access is on, so a kept row whose file is gone can be found out without a permission question.
    var checksFiles = false
    var actions = Actions()
    /// `Show N more` was opened.
    @State private var expanded = false
    /// The project whose worktrees' own `Show N more` was opened (D270); closing the project folds them again.
    @State private var worktreesExpanded: String?
    /// When this sheet last started a scan (`systemUptime`): Scan Again turns into Stop in its slot, so the second click of a double-click
    /// must not stop it, as on the Large Files sheet.
    @State private var startedAt: TimeInterval?
    @FocusState private var focus: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var listed: Bool { (projects.phase == .ready || projects.keepsList) && projects.totals.allProjects > 0 }
    /// The first scan has the body to itself, its Stop included (D335); a list, or one kept from before, keeps the header's Stop.
    private var scansInBody: Bool { ToolScanSwitch.isOn && projects.isScanning && !listed && shownKept == nil }
    private var shownKept: KeptList? { projects.phase == .ready ? nil : kept }
    private var banner: Bool { !listed && shownKept != nil && BoardKeptListView.hasBanner(scanning: projects.isScanning) }
    private var problem: String? { if case .failed(let message) = projects.phase { message } else { nil } }

    var body: some View {
        let sheet = BoardProjectsSheet.make(projects: projects, now: now, saved: saved)
        VStack(alignment: .leading, spacing: 0) {
            BoardToolHeader(title: BoardProjectsSheet.title, caption: banner ? LastScanLook.scope(of: sheet.caption) : sheet.caption, scanning: projects.isScanning, stopsInBody: scansInBody,
                            offersScan: !banner && (projects.phase != .idle || shownKept != nil), scanLeads: shownKept != nil, scanHeld: held, scanAgain: scan, stop: stopClicked,
                            close: actions.close, trail: trail, trailBack: actions.trailBack) {
                if let history = actions.history {
                    BoardSheetButton(title: CleanHistory.title, action: history).help("What Projects cleaned and moved")
                }
            }
            let result = BoardProjectsSheet.Result.of(projects, finder: finder)
            // At the foot of the summary card (D361), or under the header where the sheet shows no card, or a dimmed one.
            let inCard = listed && !projects.keepsList
            if !inCard { resultLines(result) }
            if listed, let rescan = projects.rescan { BoardToolRescan(rescan: rescan) }
            if listed {
                VStack(alignment: .leading, spacing: Theme.Space.s3) {
                    BoardToolSummary(figure: sheet.figure, counts: sheet.counts, legend: sheet.legend, share: sheet.share, spoken: sheet.spoken,
                                     results: inCard ? cardResults(result) : nil)
                    BoardToolChips(chips: sheet.chips, select: { projects.setFilter(BoardProjectsSheet.filter(chip: $0)) },
                                   note: ProjectsModel.Hub.filterNote)
                }
                .padding(.horizontal, BoardLayout.sheetInset)
                .padding(.bottom, Theme.Space.s3)
                .boardKept(projects.keepsList)
                list.boardKept(projects.keepsList)
                footer(sheet)
            } else if let shownKept {
                BoardKeptListView(list: shownKept, scanning: projects.isScanning, held: held, problem: problem, checksFiles: checksFiles,
                                  picture: .folder, now: now, scan: scan)
            } else {
                BoardSheetCentred {
                    if scansInBody { BoardToolScanView(scan: .projects(projects), stop: stopClicked) } else { message }
                }
            }
        }
        .animation(reduceMotion ? nil : Theme.Motion.base, value: projects.selectedProject?.root)
        .animation(reduceMotion ? nil : Theme.Motion.base, value: projects.openedWorktree)
    }

    private var held: String? {
        if projects.cleaning { return CleanCopy.waitForClean }
        return scanHeld
    }

    /// Starts a scan, noting when, for the double-click guard on Stop.
    private func scan() {
        guard projects.scan() != nil else { return }
        startedAt = ProcessInfo.processInfo.systemUptime
        guard !projects.keepsList else { return }
        expanded = false
        worktreesExpanded = nil
    }

    /// The Stop button's click: ignored when it is the second click of the double-click that started the scan.
    private func stopClicked() {
        let since = startedAt.map { ProcessInfo.processInfo.systemUptime - $0 }
        guard LookLargeFilesHubModel.takesStopClick(sinceStart: since, interval: NSEvent.doubleClickInterval) else { return }
        projects.cancel()
    }

    // MARK: Result line

    @ViewBuilder private func resultLines(_ result: BoardProjectsSheet.Result?) -> some View {
        if let freed { freed }
        if let result { resultLine(result) }
    }

    private func cardResults(_ result: BoardProjectsSheet.Result?) -> AnyView? {
        freed == nil && result == nil ? nil : AnyView(VStack(spacing: 0) { resultLines(result) })
    }

    private func resultLine(_ result: BoardProjectsSheet.Result) -> some View {
        BoardToolResult(mark: result.mark, title: result.title, detail: result.detail, actions: result.actions.map { action in
            switch action {
            case .stop(let enabled, let help): BoardToolResult.Action(title: "Stop", enabled: enabled, help: help, run: projects.stopClean)
            case .emptyTrash:
                BoardToolResult.Action(title: "Empty Trash…", enabled: emptyTrashHeld == nil, help: emptyTrashHeld ?? LargeFilesCopy.emptyTrashHelp,
                                       run: actions.emptyTrash)
            case .history: BoardToolResult.Action(title: CleanHistory.title, run: { actions.history?() })
            case .openAutomation: BoardToolResult.Action(title: PermissionCopy.openAutomationSettings, run: actions.openAutomation)
            }
        }, dismiss: result.dismissable ? { projects.dismissNotice() } : nil)
    }

    // MARK: List

    private var list: some View {
        let rows = projects.rows
        let open = projects.selectedProject?.root
        let split = BoardProjectsSheet.shown(rows, expanded: expanded, open: open)
        let worktrees = split.shown.first { $0.id == open }.map(worktreeSplit)
        let ids = BoardProjectsSheet.focusIDs(split.shown, open: open, worktrees: worktrees?.shown ?? [])
        let logos = Dictionary(projects.attached.values.joined().compactMap { item in item.row.tool.map { (item.row.id, $0) } },
                               uniquingKeysWith: { first, _ in first })
        return BoardToolList(ids: ids, rows: ids.count, lazy: true, focus: $focus, path: { _ in nil }, openRow: .some(open), content: {
            if rows.isEmpty {
                BoardToolMessage(title: ProjectsModel.Hub.noneSleeping) {
                    BoardSheetButton(title: "Show All") { projects.setFilter(.all) }
                }
            }
            // Lazy: a Mac can hold over a thousand projects once `Show N more` is opened.
            BoardRows(split.shown) { row in
                projectRow(row, logos: logos)
            }
            if !split.hidden.isEmpty {
                let picked = split.hidden.filter { $0.tick == .on || $0.tick == .mixed && $0.tickedBytes > 0 }.count
                BoardToolMoreLine(title: BoardProjectsSheet.moreTitle(split.hidden),
                                  selected: picked > 0 ? "\(picked) selected" : nil) { expanded = true }
                    .accessibilityHint("Shows the rest of the projects")
            }
        })
    }

    private func worktreeSplit(_ row: ProjectsModel.Row) -> (shown: [ProjectsModel.WorktreeRow], hidden: [ProjectsModel.WorktreeRow]) {
        BoardProjectsSheet.shownWorktrees(row.worktrees, expanded: worktreesExpanded == row.id, open: projects.openedWorktree)
    }

    private func columns(state: String, detailsLeading: CGFloat? = nil) -> BoardToolRowColumns {
        BoardToolRowColumns(state: state, sizeWidth: BoardLayout.sheetSizeColumn, detailsLeading: detailsLeading)
    }

    private func tile(_ side: CGFloat, @ViewBuilder _ content: () -> some View) -> some View {
        RoundedRectangle(cornerRadius: Theme.Radius.small, style: .continuous).fill(Theme.Look.Board.button)
            .frame(width: side, height: side)
            .overlay { content() }
    }

    // MARK: A project

    private func projectRow(_ row: ProjectsModel.Row, logos: [String: AgentTool]) -> some View {
        let open = projects.selectedProject?.root == row.id
        let project = projects.projects.first { $0.root == row.id }
        var tick: BoardToolTick?
        var rowActions: [BoardToolRowAction] = []
        if row.tick != .disabled {
            let mark: SmartCleanCard.Mark = row.tick == .on ? .on : row.tick == .mixed ? .mixed : .off
            tick = BoardToolTick(mark: mark, label: row.name, locked: projects.ticksLocked) { projects.toggle(row: row) }
            rowActions = [BoardToolRowAction(title: row.tick == .on ? "Leave out" : "Include") { projects.toggle(row: row) }]
        }
        let symbol = (project.map(ProjectsModel.eco) ?? .other).symbol
        return BoardToolRow(id: row.id, name: row.name, reason: BoardProjectsSheet.reason(row, open: open),
                            reasonTail: BoardProjectsSheet.worktreeTail(row, open: open), size: BoardProjectsSheet.size(row),
                            sizeQuiet: row.tick == .off || row.tick == .disabled, tick: tick, open: open,
                            detailsPadding: project.map { opensToFoldersAlone($0, row: row) } == true ? 0 : Theme.Space.s2,
                            columns: columns(state: BoardProjectsSheet.state(row),
                                             detailsLeading: BoardLayout.sheetRowInset + BoardLayout.sheetTick + BoardLayout.sheetRowSpace),
                            focus: $focus, onSpace: { projects.toggle(row: row) }, actions: rowActions,
                            disclose: {
                                // The open project's worktrees go with the change: a focused one hands the arrows to the clicked project.
                                if let id = focus, id.hasPrefix(BoardProjectsSheet.worktreePrefix) { focus = row.id }
                                projects.openWorktree(nil)
                                worktreesExpanded = nil
                                projects.select(open ? nil : row.id)
                            },
                            picture: {
                                tile(BoardLayout.sheetPicture) {
                                    Image(systemName: symbol).font(.icon(.micro, .value)).foregroundStyle(Theme.Look.Board.value)
                                }
                            },
                            hover: { EmptyView() },
                            details: { if let project { projectDetails(project, row: row, logos: logos) } })
            .id(row.id)
    }

    /// An open project (D91): what its activity adds, then each output folder with its own tick, what brings it back (or why no scan ticks it) and its
    /// size, then its agent worktrees (D270).
    private func projectDetails(_ project: FfiProject, row: ProjectsModel.Row, logos: [String: AgentTool]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s1) {
            if let note = BoardProjectsSheet.activityNote(project, now: now) {
                Text(note).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.label).fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, BoardLayout.sheetPicture + BoardLayout.sheetRowSpace)
            }
            if !row.worktrees.isEmpty, !project.outputs.isEmpty { sectionHeading(BoardProjectsSheet.outputHeading) }
            if !project.outputs.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(ProjectsModel.folders(project, ticked: projects.ticked)) { folder in folderLine(folder, in: project) }
                }
            }
            if !row.worktrees.isEmpty {
                sectionHeading(BoardProjectsSheet.worktreesHeading).padding(.top, Theme.Space.s2)
                worktreeList(row, logos: logos).padding(.top, Theme.Space.s1)
            }
        }
    }

    /// An open project with folder lines and nothing else, so no words need room above or below.
    private func opensToFoldersAlone(_ project: FfiProject, row: ProjectsModel.Row) -> Bool {
        row.worktrees.isEmpty && !project.outputs.isEmpty && BoardProjectsSheet.activityNote(project, now: now) == nil
    }

    /// Sets the folders a project's tick takes apart from the worktrees it never does.
    private func sectionHeading(_ text: String) -> some View {
        Text(text).font(.scaled(.caption, .value)).foregroundStyle(Theme.Look.Board.label).fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }

    /// The open project's worktrees: the largest, then `Show N more`, which holds no ticked one and says so.
    private func worktreeList(_ row: ProjectsModel.Row, logos: [String: AgentTool]) -> some View {
        let split = worktreeSplit(row)
        let opened = split.shown.first { $0.id == projects.openedWorktree }
        return BoardToolNestedRows(ids: split.shown.map(\.focusID), openRow: opened?.focusID) {
            // The arrows scroll to a row by its focus id.
            BoardRows(split.shown, id: \.focusID) { worktree in
                worktreeRow(worktree, tool: logos[worktree.id]).id(worktree.focusID)
            }
            if !split.hidden.isEmpty {
                BoardToolMoreLine(title: BoardProjectsSheet.moreTitle(split.hidden),
                                  selected: BoardProjectsSheet.noneSelected) { worktreesExpanded = row.id }
                    .accessibilityHint("Shows the rest of this project's worktrees")
            }
        }
        // A worktree row has its own inset inside the details': its tick stays in the folders' column under the project's symbol, and its
        // size ends where every size does.
        .padding(.leading, BoardLayout.sheetPicture / 2 - BoardLayout.sheetRowInset - BoardLayout.sheetTick / 2)
        .padding(.trailing, -BoardLayout.sheetRowInset)
    }

    private func folderLine(_ folder: ProjectsModel.Folder, in project: FfiProject) -> some View {
        let size = CleanFigure.sizeText(folder.bytes)
        let line = ProjectsModel.folderLine(folder, in: project)
        return HStack(spacing: BoardLayout.sheetRowSpace) {
            Group {
                if let id = folder.candidateID {
                    BoardToolTickView(tick: BoardToolTick(mark: folder.ticked ? .on : .off, label: "\(folder.kind), \(line), \(size)",
                                                          locked: projects.ticksLocked) { projects.toggle(folder: id) })
                } else {
                    Color.clear.frame(height: 1)
                }
            }
            .frame(width: BoardLayout.sheetPicture)
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                Text(verbatim: folder.kind).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.value)
                    .lineLimit(1).truncationMode(.middle).mayCutOff()
                Text(verbatim: line).font(.scaled(.caption)).foregroundStyle(folder.leftToYou ? Theme.Look.Board.value : Theme.Look.Board.caption)
                    .lineLimit(1).truncationMode(.middle).mayCutOff().help(line)
            }
            .accessibilityHidden(folder.candidateID != nil)
            Spacer(minLength: Theme.Space.s2)
            Text(verbatim: size).font(.scaled(.body, .value)).numerals().lineLimit(1).fixedSize()
                .foregroundStyle(folder.ticked ? Theme.Look.Board.value : Theme.Look.Board.caption)
                .accessibilityHidden(folder.candidateID != nil)
            // The row's chevron column, so the size ends where every size does.
            Color.clear.frame(width: BoardLayout.rowButton, height: 1)
        }
        .frame(minHeight: BoardLayout.sheetItemRow)
    }

    // MARK: A worktree

    private func worktreeRow(_ worktree: ProjectsModel.WorktreeRow, tool: AgentTool?) -> some View {
        let open = projects.openedWorktree == worktree.id
        var tick: BoardToolTick?
        var rowActions: [BoardToolRowAction] = []
        if !worktree.locked {
            tick = BoardToolTick(mark: worktree.ticked ? .on : .off, label: worktree.title, locked: projects.ticksLocked) {
                projects.toggle(worktree: worktree.id)
            }
            rowActions = [BoardToolRowAction(title: worktree.ticked ? "Leave out" : "Include") { projects.toggle(worktree: worktree.id) }]
        }
        let lock = worktree.locked ? worktree.lockReason : nil
        return BoardToolRow(id: BoardProjectsSheet.focusID(worktree), name: worktree.title, reason: BoardProjectsSheet.caption(worktree),
                            size: BoardProjectsSheet.size(worktree), sizeQuiet: !worktree.ticked,
                            sizing: worktree.bytes == nil && !worktree.unmeasurable, tick: tick, lockReason: lock, open: open,
                            // The facts' symbols hang before the name's edge, so their words start under the name as Large Files' do.
                            columns: columns(state: worktree.status, detailsLeading: Self.factsLeading),
                            focus: $focus,
                            onSpace: worktree.locked ? nil : { projects.toggle(worktree: worktree.id) }, actions: rowActions,
                            disclose: {
                                projects.openWorktree(open ? nil : worktree.id)
                            },
                            picture: {
                                tile(BoardLayout.sheetPicture) {
                                    if let tool {
                                        ToolLogo(tool: tool, size: BoardLayout.glyph)
                                    } else {
                                        Image(systemName: "arrow.triangle.branch").font(.icon(.micro, .value)).foregroundStyle(Theme.Look.Board.value)
                                    }
                                }
                            },
                            hover: { EmptyView() },
                            details: { worktreeDetails(worktree) })
    }

    /// Where an open worktree's facts start: their symbols before the name's edge, their words on it.
    private static var factsLeading: CGFloat { BoardToolRow<EmptyView, EmptyView, EmptyView>.textEdge - BoardLayout.glyph - Theme.Space.s2 }

    /// An open worktree: what moving it does (no restore promise), or why it cannot move; its status and its folder.
    private func worktreeDetails(_ worktree: ProjectsModel.WorktreeRow) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            if worktree.locked, let reason = worktree.lockReason {
                fact("lock", reason)
            } else {
                fact("trash", "Moves to the Trash")
                fact("arrow.clockwise", "Git forgets it")
            }
            fact("clock", worktree.status)
            fact("folder", ProjectsModel.abbreviate(worktree.id, home: NSHomeDirectory()), middle: true)
        }
    }

    private func fact(_ symbol: String, _ text: String, middle: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
            Image(systemName: symbol).font(.icon(.micro)).foregroundStyle(Theme.Look.Board.caption)
                .frame(width: BoardLayout.glyph).accessibilityHidden(true)
            Group {
                if middle {
                    Text(verbatim: text).lineLimit(1).truncationMode(.middle).mayCutOff().help(text)
                } else {
                    Text(verbatim: text).fixedSize(horizontal: false, vertical: true)
                }
            }
            .foregroundStyle(Theme.Look.Board.label)
        }
        .font(.scaled(.body))
        .accessibilityElement(children: .combine)
    }

    // MARK: Footer

    /// Clean, with Move Worktrees beside it once one is ticked; Move alone while only worktrees are.
    private func footer(_ sheet: BoardProjectsSheet) -> some View {
        let move = sheet.moveTitle ?? ""
        let second = sheet.moveTitle == nil || sheet.onlyMoves ? nil
            : BoardToolSecondAction(title: move, enabled: sheet.canMove, help: sheet.moveHelp, action: actions.move)
        return BoardToolFooter(words: sheet.footerWords, actionTitle: sheet.onlyMoves ? move : sheet.cleanTitle,
                               enabled: sheet.onlyMoves ? sheet.canMove : sheet.canClean, help: sheet.onlyMoves ? sheet.moveHelp : sheet.help,
                               second: second, nothingSelected: sheet.footerWords == BoardProjectsSheet.nothingSelected,
                               action: sheet.onlyMoves ? actions.move : actions.clean) {
            if sheet.hidesPicks {
                BoardSheetButton(title: "Show All") { projects.setFilter(.all) }.help("Show every project")
                BoardSheetButton(title: "Clear") { projects.clearHidden() }.disabled(projects.ticksLocked).help("Clear what this filter hides")
            }
        }
    }

    // MARK: No list

    /// Never scanned (what it looks at, read-only, with Start Scan: D94), scanning in words alone (D153) while `ToolScanSwitch` is off,
    /// failed, and nothing found, in the Projects page's words.
    @ViewBuilder private var message: some View {
        switch projects.phase {
        case .idle:
            BoardToolMessage(title: ProjectsModel.Hub.idleTitle, text: ProjectsModel.Hub.idleText,
                             quiet: "\(LookLargeFilesHubModel.homeScope) · \(LookLargeFilesHubModel.readOnly)", held: held) {
                startButton(ProjectsModel.Hub.startScan)
            }
        case .scanning:
            BoardToolMessage(title: ProjectsModel.Hub.scanningTitle, spinning: true) { EmptyView() }
        case .failed(let failure):
            BoardToolMessage(title: ProjectsModel.Hub.failedTitle, text: failure, held: held) { startButton(ProjectsModel.Hub.scanAgain) }
        case .ready:
            BoardToolMessage(title: ProjectsModel.Hub.emptyTitle, text: ProjectsModel.Hub.emptyText, held: held) { startButton(ProjectsModel.Hub.scanAgain) }
        }
    }

    private func startButton(_ title: String) -> some View {
        // ⌘R is the header's Scan Again once it shows; before the first scan this button takes it.
        BoardActionButton(title: title, action: scan).disabled(held != nil).help(held ?? "")
            .keyboardShortcut(projects.phase == .idle ? KeyboardShortcut("r", modifiers: .command) : nil)
    }
}

/// The sheet on the window's state. Opening it scans nothing (D94) and reads the agent worktree list while that list is on, as opening
/// the Projects page does. Clean is one confirmation and Move Worktrees another; Empty Trash is the Trash row's own preview and red confirmation.
struct BoardProjectsSheetHost: View {
    let state: AppState
    @Environment(\.permissions) private var permissions

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            BoardSheetFrame(close: close) {
                BoardProjectsSheetView(projects: state.projects, now: context.date,
                                       finder: permissions?.observation(.finderAutomation) ?? .checking,
                                       scanHeld: state.boardRetryHeld(.scan(.projects)), emptyTrashHeld: state.emptyTrashHeld,
                                       trail: state.boardCrumb(now: context.date),
                                       saved: state.foundTotals[AppState.Screen.projects.rawValue],
                                       freed: state.trashFreedLine(on: .projects),
                                       kept: state.keptList(.projects, now: context.date),
                                       checksFiles: permissions?.observation(.fullDiskAccess).isObserved == true,
                                       actions: actions)
                    .boardHold(state.boardHold(for: .projects))
            }
        }
        .scanEndsTrashFreed(state, scanning: state.projects.isScanning)
        .onAppear { _ = state.projects.openSheet() }
        // Behind another sheet or gone: a pressed Move opens no dialog there.
        .onChange(of: state.boardSheet?.kind) { _, kind in if kind != .projects { state.projects.sheetClosed() } }
        .onDisappear { state.projects.sheetClosed() }
        // R9: the Finder probe runs when a Clean moved something to the Trash, so a switched-off Finder shows before Empty Trash is pressed.
        .task(id: state.projects.cleanedToTrash) { if state.projects.cleanedToTrash > 0 { _ = permissions?.refresh([.finderAutomation]) } }
    }

    private func close() { state.boardSheet = nil }

    private var actions: BoardProjectsSheetView.Actions {
        let projects = state.projects
        return BoardProjectsSheetView.Actions(
            close: close,
            trailBack: { state.boardBack(steps: $0) },
            clean: {
                projects.requestClean { copy, decide in
                    ConfirmDialog.confirmMove(copy, unavailable: { decide(false) }, finish: decide)
                }
            },
            move: {
                projects.requestMove { copy, decide in
                    ConfirmDialog.confirmMove(copy, unavailable: { decide(false) }, finish: decide)
                }
            },
            history: AgentWorktreesSwitch.isOn ? { state.boardFollow(.cleanHistory) } : nil,
            emptyTrash: {
                state.emptyTrashAfterLargeFilesMove(on: .projects, refused: { projects.noteEmptyTrashRefused() }) { projects.trashEmptiedHere() }
            },
            openAutomation: { _ = permissions?.openSystemSettings(.finderAutomation) })
    }
}

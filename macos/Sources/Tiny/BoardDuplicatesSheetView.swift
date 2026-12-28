import SwiftUI
import TinyEngine

// The board's Duplicates sheet (spec 2026-12-13-widget-board, track B; D90 to D95, D104 to D113; render "TinySift — Duplicates Sheet"),
// drawn over the dimmed board on the shared tool-sheet blocks (`BoardToolSheet.swift`).
// `BoardDuplicatesSheet` (logic) says what it shows. Copies move only through `DuplicatesPageActions.requestMove`, the page's one flow.
// Opening the sheet scans nothing (D94).
//
// Public API
//   BoardDuplicatesSheetView(page:...)   the header, the card, the chips, Select all, the groups, the footer and the result line
//   BoardDuplicatesSheetHost(state:)     the sheet on the window's live state (the whole home's, or a folder's)

struct BoardDuplicatesSheetView: View {
    struct Actions {
        var close: () -> Void = {}
        /// Back to the sheet `steps` back in the trail (D154).
        var trailBack: (Int) -> Void = { _ in }
        var scanFolder: () -> Void = {}
        var wholeHome: () -> Void = {}
        var move: () -> Void = {}
        var share: () -> Void = {}
        var emptyTrash: () -> Void = {}
        var openAutomation: () -> Void = {}
        var reviewPermissions: (() -> Void)?
    }

    let page: DuplicatesState
    /// The folder a folder scan lists, as the page names it; nil on the whole home.
    var folder: String?
    var now = Date()
    /// What the Finder Automation probe last read.
    var finder: PermissionObservation = .checking
    /// Why a folder scan cannot start now (`AppState.duplicatesFolderHeldReason`).
    var folderHeld: String?
    /// The write on another feature that Scan and Move wait for, in words; nil when none runs.
    var heldBy: String?
    /// The sheets this one was opened from (D154): the crumb under the header names them.
    var trail: [BoardCrumbStep] = []
    /// The whole home's last finished scan, kept across launches (what the tile shows).
    var saved: CleanLastScan?
    /// What an Empty Trash pressed here freed, while its line stands.
    var freed: BoardTrashFreedLine?
    /// The last list, kept across launches: shown while this session has none (`KeptList`).
    var kept: KeptList?
    /// Full Disk Access is on, so a kept row whose file is gone can be found out without a permission question.
    var checksFiles = false
    var actions = Actions()
    /// The groups whose `Show N more` was opened.
    @State private var expanded: Set<String> = []
    /// The copy whose Keep was last pressed: it shows the wait while core answers for that keeper.
    @State private var keeping: String?
    /// When this sheet last started a scan (`systemUptime`): Scan Again turns into Stop in its slot, so the second click of a double-click
    /// must not stop it.
    @State private var startedAt: TimeInterval?
    @FocusState private var focus: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let sheet = BoardDuplicatesSheet.make(page: page, folder: folder, now: now, saved: saved, held: heldBy)
        VStack(alignment: .leading, spacing: 0) {
            BoardToolHeader(title: BoardDuplicatesSheet.title, caption: sheet.caption, scanning: page.isScanning,
                            offersScan: page.phase != .notScanned || shownKept != nil, scanLeads: shownKept != nil, scanHeld: scanHeld, scanAgain: scan, stop: stopClicked,
                            close: actions.close, trail: trail, trailBack: actions.trailBack) {
                BoardSheetButton(title: FolderScopeCopy.scanFolder, action: actions.scanFolder)
                    .disabled(folderHeld != nil).help(folderHeld ?? FolderScopeCopy.duplicatesPickHelp)
                if folder != nil {
                    BoardSheetButton(title: FolderScopeCopy.wholeHome, action: actions.wholeHome)
                        .disabled(page.holdsFolderPage).help(FolderScopeCopy.clearHelp)
                }
            }
            let result = BoardDuplicatesSheet.Result.of(page, finder: finder)
            if let freed { freed }
            if let shared = BoardDuplicatesSheet.Result.share(page) { resultLine(shared) }
            if let result { resultLine(result) }
            if let rescan = page.rescan { BoardToolRescan(rescan: rescan) }
            if !page.interruptedShares.isEmpty {
                BoardToolNotice(text: DuplicatesShareCopy.interrupted(page.interruptedShares)) {
                    if let left = DuplicatesShareCopy.shownFirst(page.interruptedShares) { BoardSheetButton(title: DuplicatesShareCopy.reveal) { Finder.reveal(left.leftPath) } }
                }
            }
            if let unread = BoardDuplicatesSheet.unread(page) {
                BoardToolNotice(text: unread) {
                    if let review = actions.reviewPermissions { BoardSheetButton(title: PermissionCopy.scanWarningAction, action: review) }
                }
            }
            if sheet.offersShare { segments(sheet.shareLine) }
            if BoardDuplicatesSheet.lists(page) {
                VStack(alignment: .leading, spacing: Theme.Space.s3) {
                    BoardToolSummary(lead: sheet.figureLead, figure: sheet.figure, counts: BoardDuplicatesSheet.counts, legend: sheet.legend,
                                     share: sheet.share, spoken: sheet.spoken)
                    BoardToolChips(chips: sheet.chips) { id in page.show(DuplicatesKind(rawValue: id)) }
                }
                .padding(.horizontal, BoardLayout.sheetInset)
                .padding(.bottom, Theme.Space.s3)
                .boardKept(page.keepsList)
                list.boardKept(page.keepsList)
                BoardToolFooter(words: sheet.footerWords, actionTitle: sheet.moveTitle, enabled: page.canMove, help: sheet.moveHelp,
                                action: page.action == .shareSpace ? actions.share : actions.move) { EmptyView() }
            } else if let shownKept {
                BoardKeptListView(list: shownKept, scanning: page.isScanning, held: scanHeld, problem: problem, checksFiles: checksFiles,
                                  picture: .file)
            } else {
                BoardSheetCentred { message }
            }
        }
        .animation(reduceMotion ? nil : Theme.Motion.base, value: page.detailsGroup)
    }

    /// `Move to Trash | Share Space` (approved mock 2026-12-25), and under it what Share Space does while it is picked.
    private func segments(_ line: String?) -> some View {
        VStack(alignment: .leading, spacing: Theme.Space.s2) {
            LookSegmented(items: DuplicatesAction.allCases.map {
                LookSegmented<DuplicatesAction>.Item(id: $0, title: $0.title, enabled: page.canChoose || $0 == page.action)
            }, picked: page.action, label: DuplicatesShareCopy.sections, compact: true, pickedFill: Theme.Look.Board.action) { page.choose($0) }
                .fixedSize()
            if let line {
                Text(line).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.label).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, BoardLayout.sheetInset)
        .padding(.bottom, Theme.Space.s3)
    }

    /// The whole home's only: a folder's sheet has no kept list.
    private var shownKept: KeptList? {
        guard folder == nil else { return nil }
        return switch page.phase {
        case .notScanned, .scanning, .failed: kept
        case .results, .empty, .confirming, .moving, .sharing, .done: nil
        }
    }
    private var problem: String? { if case .failed(let message) = page.phase { message } else { nil } }

    private var scanHeld: String? {
        if page.phase == .moving { return DuplicatesCopy.movingStatus }
        if page.phase == .sharing { return DuplicatesShareCopy.sharingStatus }
        guard page.scanBlocked || page.phase == .confirming else { return nil }
        return page.scanElsewhere().map(ActionCopy.waitsForScan) ?? heldBy ?? BoardDuplicatesSheet.waitForOperation
    }

    /// Starts a scan, noting when, for the double-click guard on Stop.
    private func scan() {
        if page.scan() != nil { startedAt = ProcessInfo.processInfo.systemUptime }
    }

    /// The Stop button's click: ignored when it is the second click of the double-click that started the scan.
    private func stopClicked() {
        let since = startedAt.map { ProcessInfo.processInfo.systemUptime - $0 }
        guard LookLargeFilesHubModel.takesStopClick(sinceStart: since, interval: NSEvent.doubleClickInterval) else { return }
        page.cancel()
    }

    private func resultLine(_ result: BoardDuplicatesSheet.Result) -> some View {
        BoardToolResult(mark: result.mark, title: result.title, detail: result.detail, markFollowsTitle: true, actions: result.actions.map { action in
            switch action {
            case .stop(let enabled):
                BoardToolResult.Action(title: DuplicatesCopy.stop, enabled: enabled, help: DuplicatesShareCopy.stopHelp,
                                       run: { if page.phase == .sharing { page.stopShare() } else { page.stopMove() } })
            case .done: BoardToolResult.Action(title: DuplicatesShareCopy.done, run: { page.dismissShare() })
            case .undo(let enabled):
                BoardToolResult.Action(title: DuplicatesCopy.undo, enabled: enabled, help: LargeFilesToast.undoLine, run: { page.undo() })
            case .emptyTrash(let enabled):
                BoardToolResult.Action(title: "Empty Trash…", enabled: enabled, help: LargeFilesCopy.emptyTrashHelp, run: actions.emptyTrash)
            case .openAutomation: BoardToolResult.Action(title: PermissionCopy.openAutomationSettings, run: actions.openAutomation)
            }
        }, dismiss: result.dismissable ? { page.dismissNotice() } : nil)
    }

    /// Select all over the groups the chip shows, on a group line's height (`BoardToolGroupHeader`), its box in the rows' tick
    /// column.
    private var selectAll: some View {
        let tick = page.selectAllTick
        let label = page.selectAllLabel
        return HStack(spacing: BoardLayout.sheetRowSpace) {
            LookTickBox(mark: LookDuplicatesChips.mark(tick), size: BoardLayout.sheetTick)
            Text(label).font(.scaled(.body, .value)).foregroundStyle(page.canEdit ? Theme.Look.Board.value : Theme.Look.Board.caption).lineLimit(1)
        }
        .padding(.horizontal, BoardLayout.sheetRowInset)
        .frame(minHeight: BoardLayout.sheetItemMore, alignment: .leading)
        .contentShape(Rectangle())
        .statsActivatable(cornerRadius: Theme.Look.Board.rowRadius) { page.toggleSelectAll() }
        .disabled(!page.canEdit)
        .help(page.canEdit ? "" : BoardDuplicatesSheet.lockedReason(page))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(tick == .on ? "ticked" : tick == .mixed ? "partly ticked" : "not ticked")
        .accessibilityAddTraits(.isButton)
    }

    // MARK: The groups

    private var list: some View {
        let groups = page.visibleGroups
        var ids: [String] = []
        for group in groups {
            ids.append(group.id)
            if page.detailsGroup == group.id {
                ids += BoardDuplicatesSheet.open(group, page: page, expanded: expanded.contains(group.id)).copies.map(\.id)
            }
        }
        let path: (String) -> String? = { id in
            if let group = page.group(id) { return group.keeperMember?.path }
            return page.detailsShown?.members.first { $0.id == id }?.path
        }
        return BoardToolList(ids: ids, rows: groups.count, lazy: true, focus: $focus, path: path, openRow: .some(page.detailsGroup), content: {
            // Select all heads the list as a tool sheet's group line does (Large Files' `Copies`), so it sits as near its rows.
            selectAll
            if groups.isEmpty {
                // The chip's kind has no group left (a move took them all).
                BoardToolMessage(title: DuplicatesCopy.noneFound) {
                    BoardSheetButton(title: "Show All") { page.show(nil) }
                }
            } else {
                BoardRows(groups) { group in row(group) }
                if page.sharedGroups > 0 {
                    Text(DuplicatesCopy.shared(page.sharedGroups)).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, BoardLayout.sheetRowInset).padding(.top, Theme.Space.s1)
                }
            }
        })
    }

    private func row(_ group: DuplicatesGroup) -> some View {
        let model = BoardDuplicatesSheet.row(group, page: page)
        let open = page.detailsGroup == group.id
        let keeper = group.keeperMember?.path ?? ""
        let tick = BoardToolTick(mark: LookDuplicatesChips.mark(group.tick), label: group.name, locked: !page.canEdit || group.tickable.isEmpty) {
            page.toggleGroup(group.id)
        }
        return BoardToolRow(id: group.id, name: group.name, reason: model.keeps, reasonTail: model.reason.isEmpty ? nil : model.reason, meta: model.files, warning: model.warning,
                            size: model.size, sizeWidth: Self.sizeColumn, sizeQuiet: !model.selected, tick: tick, open: open, insetsDetails: false,
                            focus: $focus,
                            quickLook: { QuickLookPanel.shared.show(keeper) },
                            actions: [BoardToolRowAction(title: BoardDuplicatesSheet.reveal) { Finder.reveal(keeper) }],
                            disclose: { if open { page.closeDetails() } else { page.openDetails(group.id) } },
                            picture: { ItemIcon(source: .file(keeper), size: BoardDuplicatesSheetView.icon) },
                            hover: { EmptyView() },
                            details: { details(group) })
            .id(group.id)
    }

    static var icon: CGSize { CGSize(width: BoardLayout.sheetPicture, height: BoardLayout.sheetPicture) }
    /// The group's size column, wide enough for `999.9 MB`: the count of files before it ends on one edge in every row.
    static let sizeColumn: CGFloat = 72

    // MARK: An open group

    /// An open group (D91, D112): what stays and why, that Undo puts the ticked copies back, how clones free their space, then one line
    /// per copy under the row's own columns.
    private func details(_ group: DuplicatesGroup) -> some View {
        let open = BoardDuplicatesSheet.open(group, page: page, expanded: expanded.contains(group.id))
        let edge = BoardToolRow<EmptyView, EmptyView, EmptyView>.textEdge
        return VStack(alignment: .leading, spacing: Theme.Space.s2) {
            VStack(alignment: .leading, spacing: Theme.Space.s1) {
                if let subtitle = open.subtitle {
                    Text(verbatim: subtitle).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption).numerals()
                        .fixedSize(horizontal: false, vertical: true)
                }
                ForEach(Array(open.facts.enumerated()), id: \.offset) { index, fact in
                    Text(fact).font(.scaled(.body)).foregroundStyle(index == 0 ? Theme.Look.Board.value : Theme.Look.Board.label)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.leading, edge).padding(.trailing, BoardLayout.sheetRowInset)
            VStack(alignment: .leading, spacing: 0) {
                Text(BoardDuplicatesSheet.keepColumn).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption)
                    .padding(.leading, edge).accessibilityHidden(true)
                ForEach(open.copies) { copy in
                    BoardDuplicatesCopyLine(copy: copy, editable: page.canEdit, waiting: page.isWorking && keeping == copy.id,
                                            lockedReason: BoardDuplicatesSheet.lockedReason(page), focus: $focus,
                                            tick: { page.toggleCopy(copy.id, in: group.id) },
                                            keep: {
                                                keeping = copy.id
                                                let check = page.makeKeeper(copy.id, in: group.id)
                                                // The wait belongs to this check alone: later work never shows it on this copy.
                                                Task {
                                                    await check?.value
                                                    keeping = nil
                                                }
                                            })
                }
            }
            if let more = open.more {
                BoardToolMoreLine(title: more) { expanded.insert(group.id) }
                    .accessibilityHint("Shows the rest of \(group.name)")
            }
        }
    }

    // MARK: No list

    private var message: some View {
        let model = BoardDuplicatesSheet.message(page, folder: folder)
        return BoardToolMessage(title: model.title, text: model.sentences.first, more: Array(model.sentences.dropFirst()), counts: model.counts,
                                spinning: page.isScanning, held: model.button == nil ? nil : scanHeld) {
            switch model.button {
            case .find:
                BoardActionButton(title: DuplicatesCopy.findTitle, action: scan).disabled(scanHeld != nil).help(scanHeld ?? "")
                    .keyboardShortcut(page.phase == .notScanned ? KeyboardShortcut("r", modifiers: .command) : nil)
            case .scanAgain:
                BoardActionButton(title: DuplicatesCopy.scanAgainHub, action: scan).disabled(scanHeld != nil).help(scanHeld ?? "")
                if let review = actions.reviewPermissions, !page.unreadableFolders.isEmpty {
                    BoardSheetButton(title: PermissionCopy.scanWarningAction, action: review)
                }
            case nil:
                EmptyView()
            }
        }
    }
}

/// One copy of an open group (D112): its tick under the group's symbol, its Keep radio at the name's edge, its path with its date and
/// note, and what it frees. Quick Look and Reveal in Finder for this copy show on hover or keyboard focus; Space is Quick Look.
private struct BoardDuplicatesCopyLine: View {
    let copy: BoardDuplicatesSheet.Copy
    let editable: Bool
    let waiting: Bool
    /// What the lock on the ticks says while the sheet cannot be edited.
    let lockedReason: String
    var focus: FocusState<String?>.Binding
    let tick: () -> Void
    let keep: () -> Void
    @State private var hovering = false
    @State private var focused = false

    /// The rows' 14 pt marks, each in its 22 pt hit column.
    private static var hit: CGFloat { DuplicatesMetrics.tickColumn }
    private static var radio: CGFloat { BoardLayout.sheetTick }

    var body: some View {
        HStack(spacing: BoardLayout.sheetRowSpace) {
            // Under the group's own tick: empty.
            Color.clear.frame(width: BoardLayout.sheetTick, height: 1).accessibilityHidden(true)
            tickBox.frame(width: BoardLayout.sheetPicture)
            HStack(spacing: Theme.Space.s2) {
                radioButton
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                    Text(verbatim: copy.shown).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.value)
                        .lineLimit(1).truncationMode(.middle).mayCutOff()
                    if !copy.caption.isEmpty {
                        Text(verbatim: copy.caption).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption)
                            .lineLimit(1).truncationMode(.tail).mayCutOff().help(copy.caption)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .statsActivatable(cornerRadius: Theme.Radius.small, focusTint: Theme.Look.Board.rowHover, focus: focus, id: copy.id,
                                  focusShown: { focused = $0 }, action: look)
                .help(copy.help)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel([copy.shown, copy.caption, copy.figure].compactMap { $0 }.joined(separator: ", "))
                .accessibilityAddTraits(.isButton)
                .accessibilityActions {
                    Button(BoardDuplicatesSheet.quickLook, action: look)
                    Button(BoardDuplicatesSheet.reveal) { Finder.reveal(copy.path) }
                }
            }
            if hovering || focused {
                BoardRowButton(title: BoardDuplicatesSheet.quickLook, action: look)
                BoardRowButton(title: BoardDuplicatesSheet.reveal) { Finder.reveal(copy.path) }
            }
            if let figure = copy.figure {
                Text(verbatim: figure).font(copy.isKeeper ? .scaled(.body) : .scaled(.body, .value)).numerals().lineLimit(1).fixedSize()
                    .foregroundStyle(copy.isKeeper || !copy.tickable ? Theme.Look.Board.caption : Theme.Look.Board.value)
                    .accessibilityHidden(true)
            }
            // The row's chevron column, so every size ends on one edge.
            Color.clear.frame(width: BoardLayout.rowButton, height: 1).accessibilityHidden(true)
        }
        .padding(.horizontal, BoardLayout.sheetRowInset)
        .frame(minHeight: BoardLayout.sheetItemRow)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .contextMenu {
            Button(BoardDuplicatesSheet.quickLook, action: look)
            Button(BoardDuplicatesSheet.reveal) { Finder.reveal(copy.path) }
        }
        .accessibilityElement(children: .contain)
    }

    private func look() { QuickLookPanel.shared.show(copy.path) }

    /// The copy that stays has no tick; a copy that frees nothing has one that cannot be pressed, with its note.
    @ViewBuilder private var tickBox: some View {
        if copy.isKeeper {
            Color.clear.frame(width: Self.hit, height: Self.hit).accessibilityHidden(true)
        } else {
            let enabled = editable && copy.tickable
            LookTickBox(mark: copy.ticked ? .on : .off, size: BoardLayout.sheetTick)
                .opacity(enabled ? 1 : Theme.Look.Board.dimmed)
                .frame(width: Self.hit, height: Self.hit)
                .contentShape(Rectangle())
                .statsActivatable(cornerRadius: Theme.Radius.small) { if enabled { tick() } }
                .disabled(!enabled)
                .help(copy.locked ?? (editable ? "" : lockedReason))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(copy.shown)
                .accessibilityValue(copy.ticked ? "ticked" : "not ticked")
                .accessibilityHint(copy.locked ?? "")
                .accessibilityAddTraits(.isButton)
        }
    }

    /// `Keep this copy`, drawn in white ink as the page's radio: picking it asks core for the group's figures with that keeper.
    private var radioButton: some View {
        Group {
            if waiting {
                ProgressView().progressViewStyle(.circular).controlSize(.mini)
            } else {
                ZStack {
                    Circle().strokeBorder(copy.isKeeper ? Theme.Look.Board.value : Theme.Look.Board.caption, lineWidth: LookTickBox.edge)
                    if copy.isKeeper { Circle().fill(Theme.Look.Board.value).padding(Theme.Space.s1) }
                }
                .frame(width: Self.radio, height: Self.radio)
            }
        }
        .frame(width: Self.hit, height: Self.hit)
        .contentShape(Rectangle())
        .statsActivatable(cornerRadius: Theme.Radius.small) { if editable, !copy.isKeeper { keep() } }
        .disabled(!editable || copy.isKeeper)
        .help(DuplicatesCopy.keepThis)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(DuplicatesCopy.keepThis), \(copy.shown)")
        .accessibilityValue(copy.isKeeper ? "On" : "Off")
        .accessibilityAddTraits(.isButton)
    }
}

/// The sheet on the window's state: the whole home's list, or the folder's while one is scanned. Opening it scans nothing (D94); Scan,
/// Move to Trash… and Undo are the page's own calls, Empty Trash the Trash row's own preview and red confirmation (D28, D95).
struct BoardDuplicatesSheetHost: View {
    let state: AppState
    @Environment(\.permissions) private var permissions

    var body: some View {
        let folder = state.duplicatesFolder
        let page = folder?.state ?? state.duplicates
        TimelineView(.periodic(from: .now, by: 60)) { context in
            BoardSheetFrame(close: close) {
                BoardDuplicatesSheetView(page: page, folder: folder?.display, now: context.date,
                                         finder: permissions?.observation(.finderAutomation) ?? .checking,
                                         folderHeld: state.duplicatesFolderHeldReason,
                                         heldBy: state.runningWrite(besides: .duplicates).map(RunningScan.waitFor),
                                         trail: state.boardCrumb(now: context.date),
                                         saved: BoardLargeFilesSheet.savedScan(state.foundTotals[AppState.Screen.duplicates.rawValue], now: context.date),
                                         freed: state.trashFreedLine(on: .duplicates),
                                         kept: state.keptList(.duplicates, now: context.date),
                                         checksFiles: permissions?.observation(.fullDiskAccess).isObserved == true,
                                         actions: actions(page))
                    .boardHold(state.boardHold(for: .duplicates))
                    // Each state draws its own sheet: opened groups and the list's focus never carry between the whole home and a folder.
                    .id(ObjectIdentifier(page))
            }
        }
        // Read again once a write that held it back ends.
        .task(id: "\(ObjectIdentifier(page).hashValue) \(page.scanBlocked)") { await page.readInterruptedShares() }
        .scanEndsTrashFreed(state, scanning: page.isScanning)
        // The Finder probe runs when a move's line appears, so a switched-off Finder shows before Empty Trash is pressed.
        .task(id: page.lastRun?.moveID) { if page.lastRun != nil { _ = permissions?.refresh([.finderAutomation]) } }
    }

    private func close() { state.boardSheet = nil }

    private func actions(_ page: DuplicatesState) -> BoardDuplicatesSheetView.Actions {
        BoardDuplicatesSheetView.Actions(
            close: close,
            trailBack: { state.boardBack(steps: $0) },
            scanFolder: { state.pickFolder(for: .duplicates) },
            wholeHome: { state.leaveDuplicatesFolder() },
            move: { DuplicatesPageActions.requestMove(page) },
            share: { DuplicatesPageActions.requestShare(page) },
            // Once the Trash is emptied there is nothing left to put back: the line and its Undo end.
            emptyTrash: {
                state.emptyTrashAfterLargeFilesMove(on: .duplicates, refused: { page.noteEmptyTrashRefused() }) { page.trashEmptiedHere() }
            },
            openAutomation: { _ = permissions?.openSystemSettings(.finderAutomation) },
            reviewPermissions: permissions.flatMap { permissions in
                page.unreadableFolders.isEmpty || !UnreadAccess(permissions.observation(.fullDiskAccess)).offersReview ? nil : { permissions.showGuide(.fullDiskAccess) }
            })
    }
}

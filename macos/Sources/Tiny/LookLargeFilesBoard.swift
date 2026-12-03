import SwiftUI
import TinyEngine

// The Large Files page: the toolbar (status, picked line, `Show`, `Clear`, ↻, `⋯`, `Move to Trash…`), the found column
// beside the details panel, and the notice after a move floating over the foot. A state with no list is the hub
// (`LookLargeFilesHub`), whose `Start Scan` is Idle's one filled button, so the toolbar offers none before a scan.
// The keyboard and Move to Trash… go through `LargeFilesPageActions`, Empty Trash through `AppState.emptyTrashAfterLargeFilesMove`;
// the filters only hide rows (`LargeFilesFilter`).
//
// Public API
//   LookLargeFilesBoard(state:)    the page

struct LookLargeFilesBoard: View {
    let state: AppState
    @Environment(\.permissions) private var permissions
    @Environment(\.fileModifiedAt) private var modifiedAt
    /// The groups whose `Show N more` was opened.
    @State private var expanded: Set<LargeFilesGroup> = []
    /// The found column's width with the details panel closed, for the chips' steady height.
    @State private var columnWidth: CGFloat = 0
    @FocusState private var listFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The folder the page lists (FS12), whose own state it draws; nil on the whole home.
    private var folder: LargeFilesFolder? { state.largeFilesFolder }
    private var files: LargeFilesState { folder?.files ?? state.largeFiles }
    /// The scan found something: the list, its filters and its one filled button.
    private var listed: Bool { files.phase == .found && !files.found.isEmpty }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            LookPageToolbar(title: AppState.Screen.largeFiles.title, menu: menu, primary: primary, scope: chip) {
                leading
            } controls: {
                controls
            }
            if listed { found } else { LookLargeFilesHub(files: files) }
        }
        // Each state draws its own page: opened groups and the list's focus never carry between the whole home and a folder.
        .id(ObjectIdentifier(files))
        .padding(.horizontal, LookFrame.side).padding(.bottom, LookFrame.bottom)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .lookSurface(.panel)
        .lookFloatingNotice { toast }
        .animation(reduceMotion ? nil : Theme.Motion.base, value: files.phase)
    }

    // MARK: Toolbar (LV-B1, LV-B4, LV-L4)

    /// The status, then while something is picked the picked line, `Show` when a filter hides picks, and `Clear` (mock `.picked`).
    /// With folders unread over a list (R2) a one-folder scan's name comes first, and the row
    /// gives way in steps where the toolbar is short of room: the name whole, the name cut short, no name, then the pill as its mark alone
    /// (its words in the tooltip and for VoiceOver), so the picked line, which says what Move to Trash takes, stays whole.
    private var leading: some View {
        ViewThatFits(in: .horizontal) {
            leadingRow(folder: .whole, pill: true)
            leadingRow(folder: .cut, pill: true)
            leadingRow(folder: .none, pill: true)
            leadingRow(folder: .none, pill: false)
        }
    }

    private enum FolderName { case whole, cut, none }

    private func leadingRow(folder shown: FolderName, pill: Bool) -> some View {
        HStack(spacing: Theme.Space.s2) {
            // On a folder the scope chip names it (folder-scope FS7): no `In <folder>` before the pill.
            let chipNamesFolder = folder != nil
            if listed, shown != .none, let name = LargeFilesPageStatus.folder(files, chipNamesFolder: chipNamesFolder) {
                Text(name).font(.scaled(.body)).foregroundStyle(Theme.Look.ink2).lineLimit(1).truncationMode(.tail).help(name)
                    .frame(maxWidth: shown == .cut ? Self.cutFolder : nil, alignment: .leading)
                    .fixedSize(horizontal: shown == .whole, vertical: false)
            }
            LookStatusLine(status: LargeFilesPageStatus.of(files, chipNamesFolder: chipNamesFolder), markOnly: !pill)
                .fixedSize(horizontal: listed && !files.unreadableFolders.isEmpty, vertical: false)
            if listed, let text = files.pickLine.text {
                Text(text).foregroundStyle(Theme.Look.ink2).numerals().truncationMode(.tail).help(files.pickLine.figureText)
                    .accessibilityLabel(files.pickLine.hidden == nil ? text : "\(text); \(files.pickLine.figureText)")
                Group {
                    if files.pickLine.hidden != nil {
                        LookButton(title: "Show", height: LookToolbarLayout.control) { files.showAll() }.help("Show every kind, at a size that shows every pick")
                    }
                    LookButton(title: "Clear", height: LookToolbarLayout.control) {
                        files.clearPicks()
                        listFocused = true
                    }
                    .disabled(files.isWorking)
                }
                .fixedSize()
            }
        }
    }

    /// The folder the page lists, with its way back to the whole home (folder-scope FS7, FS8); not while a move or an Undo runs.
    private var chip: LookScopeChip? {
        folder.map { folder in LookScopeChip(path: folder.path, clearEnabled: !folder.files.isWorking) { state.leaveLargeFilesFolder() } }
    }

    /// The folder name's room once cut short (the mock's worst header draws it at about this width).
    private static let cutFolder: CGFloat = 160

    /// `Scan Folder…` in every state (folder-scope FS6; it replaced `Scan Home`, which ✕ on the chip now does), the permissions guide
    /// where something could not be read, then the rescan.
    @ViewBuilder private var controls: some View {
        let held = state.largeFilesFolderHeldReason
        LookButton(title: FolderScopeCopy.scanFolder, leading: "folder", height: LookToolbarLayout.control) { state.pickFolder(for: .largeFiles) }
            .disabled(held != nil).help(held ?? FolderScopeCopy.largeFilesPickHelp)
        // R2: the guide left of the rescan, where it has something to do (R8).
        if listed, !files.unreadableFolders.isEmpty, let permissions, UnreadAccess(permissions.observation(.fullDiskAccess)).offersReview {
            ReviewPermissionsButton(permissions: permissions)
        }
        if listed {
            LookIconButton(symbol: "arrow.clockwise", label: "Scan again", boxed: true, height: LookToolbarLayout.control) { files.scan() }
                .disabled(files.scanBlocked).help(files.scanHeldReason ?? "Scan again")
                .background { Self.shortcut("Scan again", KeyboardShortcut("r", modifiers: .command), enabled: !files.scanBlocked) { files.scan() } }
        }
    }

    /// The page's `⋯` while there is a list: Scan Again. The size filter moved to the chip row's end (UR-L2).
    private var menu: [LookMenuItem] {
        guard listed else { return [] }
        return [LookMenuItem(title: "Scan Again", enabled: !files.scanBlocked) { files.scan() }]
    }

    /// UR-L2: the size filter for groups 3 and 4 (LV-L5, core's choices) as the chip at the row's end; its label is the current floor.
    private var sizeFilter: LookKindSizeFilter {
        LookKindSizeFilter(label: files.filter.floorLabel, short: files.filter.floorShort, items: files.sizes.choicesBytes.map { bytes in
            LookMenuItem(title: LargeFilesFigure(bytes: bytes, isExact: true).text, checked: files.filter.minBytes == bytes) { files.setSizeFilter(bytes) }
        })
    }

    /// `Move to Trash…` over a list, whose count and figure the picked line carries (every pick, shown or not). With no list there is
    /// none: Idle's `Start Scan` is in the hub's body (LV-B1's second exception, LV-L8).
    private var primary: LookToolbarPrimary? {
        guard listed else { return nil }
        let help = files.moveBlockedReason ?? (files.picked.isEmpty ? "Pick the files to move first" : files.pickLine.figureText)
        return LookToolbarPrimary(title: "Move to Trash…", symbol: "trash", enabled: files.canMove, help: help) {
            // After the dialog, Space must stay the list's Quick Look, not a second move.
            listFocused = true
            requestMove()
        }
    }

    // MARK: Found (mock `.ncol`: strip, chips, groups; the panel beside them)

    private var found: some View {
        let sections = files.sections
        return ScrollView {
            VStack(alignment: .leading, spacing: Theme.Space.gap) {
                VStack(alignment: .leading, spacing: Theme.Space.s2) {
                    // The figure is what Move to Trash could take at this size; a kind chip never changes it.
                    LookSummaryStrip(total: files.summary.figure, files: files.summary.files)
                    // With the panel open the chips drop their names; where they still wrap, the row keeps the height the taller
                    // state needs, so the list never moves when the panel opens or closes (FE-L1).
                    LookKindChips(chips: chips, shown: files.filter.kind, size: sizeFilter, compact: files.focusedFile != nil, widths: chipWidths) {
                        files.showKind($0)
                    }
                    // The size chip stands at the cards' right edge (mock `.lgchips`, `margin-left:auto`), so only the left side is inset.
                    .padding(.leading, Self.chipInset)
                }
                if sections.isEmpty {
                    emptyFilter
                } else {
                    ForEach(sections) { section in
                        LookLargeFilesSectionCard(section: section, state: files, expanded: $expanded, compact: files.focusedFile != nil) {
                            listFocused = true
                        }
                    }
                }
            }
            // The last row can scroll out from under the notice; the list itself never moves when it comes (LV-L4).
            .padding(.bottom, toastModel == nil ? 0 : LookFloatingNotice.clearance)
        }
        .scrollIndicators(.never)
        .detailPanel(isOpen: files.focusedFile != nil) { detailPanel }
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { columnWidth = $0 }
        .focusable().focusEffectDisabled().focused($listFocused)
        .onKeyPress(.downArrow) { LargeFilesPageActions.arrow(1, in: files) }
        .onKeyPress(.upArrow) { LargeFilesPageActions.arrow(-1, in: files) }
        .onKeyPress(.space) { LargeFilesPageActions.quickLook(files) }
        .onKeyPress(.escape) { LargeFilesPageActions.escape(files) }
        .onChange(of: files.focusedID) { _, _ in
            if let group = files.groupHiding(files.focusedID) { expanded.insert(group) }
            QuickLookPanel.shared.follow(files.focusedFile?.quickLookPath)
        }
    }

    private static let chipInset = Theme.Space.s5

    /// The chip row's width with the panel closed and open; nil before the column is measured.
    private var chipWidths: (closed: CGFloat, open: CGFloat)? {
        guard columnWidth > 0 else { return nil }
        let closed = columnWidth - Self.chipInset
        return (closed, closed - StatsDetailPanelLayout.pagePadding(isOpen: true))
    }

    /// The lens (LV-L5): one chip per kind with the rows it shows at this size; Virtual machines says when its rows are listed only.
    private var chips: [LookKindChips<LargeFilesLens>.Chip] {
        let all = files.found, filter = files.filter
        return LargeFilesLens.allCases.map { kind in
            let note = kind == .virtualMachine && LargeFilesFilter.machinesListedOnly(all, minBytes: filter.minBytes) ? LargeFilesLens.listedOnlyNote : nil
            return .init(kind: kind, symbol: kind.symbol, name: kind.name, fullName: kind.fullName, count: filter.count(of: kind, in: all), note: note)
        }
    }

    /// The filters hide every row (mock `emptyBox`): what is missing, and `Show all`.
    private var emptyFilter: some View {
        VStack(spacing: Theme.Space.s3) {
            Image(systemName: Self.symbol).font(.icon(.large)).foregroundStyle(Theme.Look.ink3).accessibilityHidden(true)
            Text("No \(files.filter.kind?.plural ?? "large files") at this size").font(.scaled(.lead, .title)).foregroundStyle(Theme.Look.ink)
                .multilineTextAlignment(.center)
            LookButton(title: "Show all", height: LookToolbarLayout.control) { files.showAll() }
        }
        .padding(Theme.Space.s6)
        .frame(maxWidth: .infinity)
        .lookCard()
    }

    // MARK: Details panel (DP1)

    @ViewBuilder private var detailPanel: some View {
        if let file = files.focusedFile {
            LookLargeFilesPanel(
                details: LargeFilesDetails(file: file, modified: modifiedAt(file.path)), picked: files.isPicked(file.id),
                busy: files.isWorking, moveBlocked: files.moveBlockedReason, close: { files.closeDetails() },
                quickLook: { QuickLookPanel.shared.show(file.quickLookPath) }, reveal: { Finder.reveal(file.path) },
                togglePick: { files.toggle(file.id) }, moveToTrash: { requestMove(only: file) },
                openOwner: { LargeFilesPageActions.openOwner(file) })
                .id(file.id)
        }
    }

    // MARK: The notice after a move (LV-L4, owner items 24 and 32)

    /// The notice's model, with what the Finder Automation probe last read (R4).
    private var toastModel: LargeFilesToast? {
        LargeFilesToast.of(files, finder: permissions?.observation(.finderAutomation) ?? .checking)
    }

    @ViewBuilder private var toast: some View {
        if let toast = toastModel {
            LookFloatingNotice(mark: Self.mark(toast.mark), title: toast.title, detail: toast.detail, actions: noticeActions(toast), wraps: true,
                               dismiss: files.isWorking ? nil : { files.dismissNotice() })
                // R9: the Finder probe runs when a move's notice appears, so a switched-off Finder shows before Empty Trash is pressed.
                .task(id: files.lastMove?.moved) { if files.lastMove != nil { permissions?.refresh([.finderAutomation]) } }
        }
    }

    private func noticeActions(_ toast: LargeFilesToast) -> [LookNoticeAction] {
        // UR-L1: while files move the notice's one action is Stop; the move's own notice brings Undo and Empty Trash.
        if files.moving != nil { return [LookNoticeAction(title: "Stop", enabled: !files.stopping) { files.stopMove() }] }
        var actions: [LookNoticeAction] = []
        if files.canUndo {
            actions.append(LookNoticeAction(title: "Undo") {
                files.undo()
                listFocused = true
            })
        }
        if let move = files.lastMove, move.moved > 0 {
            if toast.finderOff, let permissions {
                // R4: where Empty Trash was; coming back with access granted brings Empty Trash back (the probe runs on activation).
                actions.append(LookNoticeAction(title: PermissionCopy.openAutomationSettings) { permissions.openSystemSettings(.finderAutomation) })
            } else {
                actions.append(LookNoticeAction(title: "Empty Trash", enabled: !files.isWorking && files.moveBlockedReason == nil) {
                    state.emptyTrashAfterLargeFilesMove(refused: { files.noteEmptyTrashRefused() }) { files.dismissMove() }
                    listFocused = true
                })
            }
        }
        return actions
    }

    private static func mark(_ mark: LargeFilesToast.Mark) -> LookFloatingNotice.Mark {
        switch mark {
        case .running: .running
        case .ok: .ok
        case .info: .info
        case .warning: .warning
        }
    }

    private func requestMove(only file: FfiLargeFile? = nil) {
        LargeFilesPageActions.requestMove(files, only: file)
    }

    /// A control drawn by a block is not a SwiftUI `Button`: its shortcut is an unseen button behind it.
    private static func shortcut(_ title: String, _ key: KeyboardShortcut, enabled: Bool, action: @escaping () -> Void) -> some View {
        LookShortcutButton(title: title, key: key, enabled: enabled, action: action)
    }

    /// The page's symbol (mock `docsearch`), the sidebar's.
    private static var symbol: String { AppState.Screen.largeFiles.icon }
}

/// A shortcut's unseen button (a `LookButton` is not a SwiftUI `Button`): it waits while the search modal is over the window, as the
/// page under the modal does not act (`lookSearchShowing`).
struct LookShortcutButton: View {
    let title: String
    let key: KeyboardShortcut
    var enabled = true
    let action: () -> Void
    @Environment(\.lookSearchShowing) private var searching

    var body: some View {
        Button(title, action: action).keyboardShortcut(key).disabled(!enabled || searching)
            .opacity(0).accessibilityHidden(true).focusable(false)
    }
}

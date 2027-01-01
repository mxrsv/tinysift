import SwiftUI
import TinyEngine

// The board's Large Files sheet (spec 2026-12-13-widget-board, track B; D90 to D94, D104 to D111; render "TinySift — Large Files
// Sheet"), drawn over the dimmed board on the shared tool-sheet blocks (`BoardToolSheet.swift`).
// `BoardLargeFilesSheet` (logic) says what it shows. Files move only through `LargeFilesState.requestMove`, the page's one flow: the
// ticks are the only selection, so one button never acts on a different set than the ticks (D107). Opening the sheet scans nothing (D94).
//
// Public API
//   BoardLargeFilesSheetView(files:...)   the header, the card, the chips, the five groups, the footer and the result line
//   BoardLargeFilesSheetHost(state:)      the sheet on the window's live state (the whole home's, or a folder's)

struct BoardLargeFilesSheetView: View {
    struct Actions {
        var close: () -> Void = {}
        /// Back to the sheet `steps` back in the trail (D154).
        var trailBack: (Int) -> Void = { _ in }
        var scanFolder: () -> Void = {}
        var wholeHome: () -> Void = {}
        var move: () -> Void = {}
        var emptyTrash: () -> Void = {}
        var openAutomation: () -> Void = {}
        var reviewPermissions: (() -> Void)?
        var scanWithoutAccess: () -> Void = {}
        var allowAccess: () -> Void = {}
    }

    let files: LargeFilesState
    /// The folder a folder scan lists, as the page names it; nil on the whole home.
    var folder: String?
    var now = Date()
    /// What the Finder Automation probe last read (R4).
    var finder: PermissionObservation = .checking
    /// The first scan asks about Full Disk Access (R7): never-scanned shows the pair in place of Scan.
    var asksAccess = false
    /// Why a folder scan cannot start now (`AppState.largeFilesFolderHeldReason`).
    var folderHeld: String?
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
    @State private var expanded: Set<LargeFilesGroup> = []
    /// When this sheet last started a scan (`systemUptime`): Scan Again turns into Stop in its slot, so the second click of a double-click
    /// must not stop it (`LookLargeFilesHubModel.takesStopClick`, as the page does).
    @State private var startedAt: TimeInterval?
    /// `See what and why` is open in the list's place.
    @State var showsLeftOut = false
    @FocusState private var focus: String?
    @Environment(\.fileModifiedAt) private var modifiedAt
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// A group lists ten files before `Show N more` (D108), not the page's five.
    static var sectionLimit: Int { BoardLargeFilesSheet.sectionLimit }

    private var listed: Bool { (files.phase == .found || files.keepsList) && !files.found.isEmpty }
    /// The first scan has the body to itself, its Stop included (D335); a list, or one kept from before, keeps the header's Stop.
    private var scansInBody: Bool { ToolScanSwitch.isOn && files.isScanning && !listed && shownKept == nil }
    /// Never a folder's sheet, and never in the place of the first scan's Full Disk Access question.
    private var shownKept: KeptList? { files.phase == .found || folder != nil || (asksAccess && files.phase == .idle) ? nil : kept }
    private var banner: Bool { !listed && shownKept != nil && BoardKeptListView.hasBanner(scanning: files.isScanning) }
    private var problem: String? { if case .failed(let message) = files.phase { message } else { nil } }

    var body: some View {
        let sheet = BoardLargeFilesSheet.make(files: files, folder: folder, now: now, saved: saved)
        if showsLeftOut, files.phase == .found || files.keepsList {
            BoardLargeFilesLeftOutView(leftOut: sheet.leftOut, folderHeld: folderHeld, back: { showsLeftOut = false }, scanFolder: actions.scanFolder,
                                       close: actions.close)
        } else {
            page(sheet)
        }
    }

    private func page(_ sheet: BoardLargeFilesSheet) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            BoardToolHeader(title: BoardLargeFilesSheet.title, caption: banner ? LastScanLook.scope(of: sheet.caption) : sheet.caption, scanning: files.isScanning, stopsInBody: scansInBody,
                            offersScan: !banner && (files.phase != .idle || shownKept != nil), scanLeads: shownKept != nil, scanHeld: scanHeld, scanAgain: scan, stop: stopClicked,
                            close: actions.close, trail: trail, trailBack: actions.trailBack) {
                BoardSheetButton(title: FolderScopeCopy.scanFolder, action: actions.scanFolder)
                    .disabled(folderHeld != nil).help(folderHeld ?? FolderScopeCopy.largeFilesPickHelp)
                if folder != nil {
                    BoardSheetButton(title: FolderScopeCopy.wholeHome, action: actions.wholeHome)
                        .disabled(files.isWorking).help(FolderScopeCopy.clearHelp)
                }
            }
            let result = BoardLargeFilesSheet.Result.of(files, finder: finder)
            // At the foot of the summary card (D361), or under the header where the sheet shows no card, or a dimmed one.
            let inCard = listed && !files.keepsList
            if !inCard { resultLines(result) }
            if let rescan = files.rescan { BoardToolRescan(rescan: rescan) }
            if listed, !files.unreadableFolders.isEmpty { unreadNotice }
            if listed {
                VStack(alignment: .leading, spacing: Theme.Space.s3) {
                    BoardToolSummary(lead: sheet.figureLead, figure: sheet.figure, counts: sheet.counts, legend: sheet.legend, share: sheet.share,
                                     spoken: sheet.spoken, results: inCard ? cardResults(result) : nil)
                    BoardToolChips(chips: sheet.chips, select: selectKind, pinned: filterMenus(sheet))
                }
                .padding(.horizontal, BoardLayout.sheetInset)
                .padding(.bottom, Theme.Space.s3)
                .boardKept(files.keepsList)
                list.boardKept(files.keepsList)
                footer(sheet)
            } else if let shownKept {
                BoardKeptListView(list: shownKept, scanning: files.isScanning, held: scanHeld, problem: problem, checksFiles: checksFiles,
                                  picture: .file, now: now, scan: scan)
            } else {
                BoardSheetCentred {
                    if scansInBody { BoardToolScanView(scan: .largeFiles(files), stop: stopClicked) } else { body(files) }
                    if files.phase == .found { leftOutLine }
                }
            }
        }
        .animation(reduceMotion ? nil : Theme.Motion.base, value: files.detailsID)
        .onChange(of: files.found.count) { _, _ in
            // A move or an Undo changed the list: a group that fits its ten again has nothing left to open.
            expanded = expanded.filter { group in files.sections.first { $0.group == group }.map { !$0.hidden(limit: Self.sectionLimit).isEmpty } ?? false }
        }
    }

    private var scanHeld: String? {
        guard files.scanBlocked else { return nil }
        return files.scanHeldReason ?? BoardLargeFilesSheet.waitForOperation
    }

    /// Starts a scan, noting when, for the double-click guard on Stop.
    private func scan() {
        if files.scan() != nil { startedAt = ProcessInfo.processInfo.systemUptime }
    }

    /// The Stop button's click: ignored when it is the second click of the double-click that started the scan.
    private func stopClicked() {
        let since = startedAt.map { ProcessInfo.processInfo.systemUptime - $0 }
        guard LookLargeFilesHubModel.takesStopClick(sinceStart: since, interval: NSEvent.doubleClickInterval) else { return }
        files.cancel()
    }

    // MARK: Chips

    private func selectKind(_ id: String) { files.showKind(LargeFilesLens(rawValue: id)) }

    private func filterMenus(_ sheet: BoardLargeFilesSheet) -> [BoardToolChipMenu] {
        [BoardToolChipMenu(label: sheet.ageLabel, accessibility: "Age, \(sheet.ageLabel)", items: ageItems),
         BoardToolChipMenu(label: sheet.sizeLabel, accessibility: "Size, \(sheet.sizeLabel)", items: sizeItems)]
    }

    private var ageItems: [BoardToolMenuItem] {
        LargeFilesAge.allCases.map { age in
            BoardToolMenuItem(id: age.rawValue, title: age.label, checked: files.filter.age == age) { files.setAgeFilter(age) }
        }
    }

    private var sizeItems: [BoardToolMenuItem] {
        files.sizes.choicesBytes.map { bytes in
            BoardToolMenuItem(id: "\(bytes)", title: LargeFilesFigure(bytes: bytes, isExact: true).text, checked: files.filter.minBytes == bytes) {
                files.setSizeFilter(bytes)
            }
        }
    }

    // MARK: Result line and notices

    @ViewBuilder private func resultLines(_ result: BoardLargeFilesSheet.Result?) -> some View {
        if let freed { freed }
        if let result { resultLine(result) }
    }

    private func cardResults(_ result: BoardLargeFilesSheet.Result?) -> AnyView? {
        freed == nil && result == nil ? nil : AnyView(VStack(spacing: 0) { resultLines(result) })
    }

    private func resultLine(_ result: BoardLargeFilesSheet.Result) -> some View {
        BoardToolResult(mark: result.mark, title: result.title, detail: result.detail, actions: result.actions.map { action in
            switch action {
            case .stop(let enabled): BoardToolResult.Action(title: "Stop", enabled: enabled, help: "Stop before the next file", run: files.stopMove)
            case .undo: BoardToolResult.Action(title: "Undo", help: result.undoHelp, run: { files.undo() })
            case .emptyTrash(let enabled):
                BoardToolResult.Action(title: "Empty Trash…", enabled: enabled, help: LargeFilesCopy.emptyTrashHelp, run: actions.emptyTrash)
            case .openAutomation: BoardToolResult.Action(title: PermissionCopy.openAutomationSettings, run: actions.openAutomation)
            }
        }, dismiss: result.dismissable ? { files.dismissNotice() } : nil)
    }

    private var unreadNotice: some View {
        BoardToolNotice(text: "\(LargeFilesCopy.unreadTitle). \(LookLargeFilesHubModel.unreadable(files.unreadableFolders))") {
            if let review = actions.reviewPermissions { BoardSheetButton(title: PermissionCopy.scanWarningAction, action: review) }
        }
    }

    // MARK: List

    private var list: some View {
        let sections = files.sections
        let ids = sections.flatMap { $0.shown(expanded: expanded.contains($0.group), limit: Self.sectionLimit).map(\.id) }
        let path: (String) -> String? = { id in files.found.first { $0.id == id }?.quickLookPath }
        return BoardToolList(ids: ids, rows: ids.count + sections.count, focus: $focus, path: path, openRow: .some(files.detailsID), content: {
            if sections.isEmpty {
                emptyFilter
            } else {
                ForEach(sections) { section in sectionView(section) }
            }
            leftOutLine
        })
    }

    private func sectionView(_ section: LargeFilesSection) -> some View {
        let group = section.group
        let open = expanded.contains(group)
        let hidden = section.hidden(limit: Self.sectionLimit)
        return VStack(alignment: .leading, spacing: 0) {
            groupHeader(section)
            BoardRows(section.shown(expanded: open, limit: Self.sectionLimit), id: \.id) { file in row(file) }
            if !open, !hidden.isEmpty {
                let picked = hidden.filter { files.isPicked($0.id) }.count
                BoardToolMoreLine(title: "Show \(hidden.count) more · \(LargeFilesFigure(files: hidden).text)",
                                  selected: picked > 0 ? "\(picked) selected" : nil,
                                  pictureWidth: BoardLayout.sheetFilePicture.width) { expanded.insert(group) }
                    .accessibilityHint("Shows the rest of \(group.title)")
            }
        }
    }

    private func groupHeader(_ section: LargeFilesSection) -> some View {
        let group = section.group
        let count = section.pickedFiles.count
        var tick: BoardToolTick?
        if group.canPickAll {
            tick = BoardToolTick(mark: count == 0 ? .off : section.allPicked ? .on : .mixed,
                                 label: section.allPicked ? "Clear \(group.title)" : "Select all of \(group.title)", locked: files.ticksLocked) {
                files.togglePickAll(group)
            }
        }
        return BoardToolGroupHeader(name: group.title, note: note(of: section),
                                    selected: group.canPick && count > 0 ? "\(section.pickedTotal.text) selected" : nil,
                                    figure: group.canPick ? section.total.text : nil, tick: tick)
    }

    /// The group's own line where it has one (Other large files names the size filter it follows, group 5 why it has no tick).
    private func note(of section: LargeFilesSection) -> String? {
        switch section.group {
        case .otherLarge: BoardLargeFilesSheet.otherLargeNote(files)
        default: section.group.detail.isEmpty ? nil : section.group.detail
        }
    }

    /// The list's last line of a scan: some places are never searched, and why is one click away.
    private var leftOutLine: some View {
        HStack(spacing: Theme.Space.s1) {
            Text(LargeFilesLeftOut.line).foregroundStyle(Theme.Look.Board.caption)
            Text(LargeFilesLeftOut.link).font(.scaled(.body, .value)).foregroundStyle(Theme.Look.Board.value)
                .padding(.vertical, Theme.Space.s1).padding(.horizontal, Theme.Space.s1)
                .contentShape(Rectangle())
                .statsActivatable(cornerRadius: Theme.Radius.small) { showsLeftOut = true }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(LargeFilesLeftOut.link)
                .accessibilityAddTraits(.isButton)
        }
        .font(.scaled(.body))
        .padding(.top, Theme.Space.s2)
    }

    /// The filters hide every row (the page's `emptyFilter`): what is missing, and `Show all`.
    private var emptyFilter: some View {
        BoardToolMessage(title: files.filter.emptyTitle) {
            BoardSheetButton(title: "Show All") { files.showAll() }
        }
    }

    // MARK: A row

    private func row(_ file: FfiLargeFile) -> some View {
        let picked = files.isPicked(file.id)
        let figure = LargeFilesFigure(files: [file])
        let open = files.detailsID == file.id
        let owner = file.isElsewhere ? LargeFilesElsewhereCopy.openTitle(file) : nil
        let rowActions = owner.map { [BoardToolRowAction(title: $0) { LargeFilesPageActions.openOwner(file) }] } ?? []
        var tick: BoardToolTick?
        if !file.isElsewhere {
            tick = BoardToolTick(mark: picked ? .on : .off, label: file.title, locked: files.ticksLocked) { files.toggle(file.id) }
        }
        return BoardToolRow(id: file.id, name: file.title, reason: reason(file), size: figure.text, sizeSpoken: figure.spoken,
                            sizeQuiet: !picked, tick: tick, open: open, pictureWidth: BoardLayout.sheetFilePicture.width,
                            detailsInset: BoardToolRow<EmptyView, EmptyView, EmptyView>.textEdge(pictureWidth: BoardLayout.sheetFilePicture.width),
                            focus: $focus,
                            quickLook: { QuickLookPanel.shared.show(file.quickLookPath) }, reveal: { Finder.reveal(file.path) },
                            actions: rowActions,
                            disclose: { if open { files.closeDetails() } else { files.openDetails(file.id) } },
                            picture: { BoardLargeFilesPicture(file: file) },
                            hover: {
                                // Group 5's app on hover or keyboard focus, as the page's row offers it.
                                if let owner {
                                    BoardRowButton(title: owner, symbol: LookLargeFilesCopy.openSymbol) { LargeFilesPageActions.openOwner(file) }
                                }
                            },
                            details: { details(file) })
            .id(file.id)
    }

    /// The reason, then a copy's video length, which the row has no other room for.
    private func reason(_ file: FfiLargeFile) -> String {
        guard let length = file.slotIcon.caption, file.slotIcon.layout == .timed else { return file.displayReason }
        return "\(file.displayReason) · \(length)"
    }

    /// An open row (D91, D107): what it is, what removing it does, where it is and what it takes on disk, then the app that owns
    /// it. Quick Look and Show in Finder stand on the row. It has no Move to Trash of its own: a file moves by its tick and the footer's button.
    private func details(_ file: FfiLargeFile) -> some View {
        let details = LargeFilesDetails(file: file, modified: modifiedAt(file.path), now: now)
        return VStack(alignment: .leading, spacing: Theme.Space.s2) {
            Text(details.whatItIs).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.value).fixedSize(horizontal: false, vertical: true)
            if !details.ifRemoved.isEmpty {
                Text(details.ifRemoved).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.label).fixedSize(horizontal: false, vertical: true)
            }
            VStack(alignment: .leading, spacing: Theme.Space.s1) {
                if let goes = details.goes, let stays = details.stays {
                    fact("Goes", goes, mono: true)
                    fact("Stays", stays, mono: true)
                }
                if let onDisk = details.onDisk { fact("On disk", onDisk) }
                if let from = details.from { fact("From", from) }
                if let age = details.age { fact(LargeFilesDetails.ageLabel, age) }
                fact("Where", details.folder, cutsHead: true)
                if file.isElsewhere, file.appRunning, let app = file.appName { fact("Status", "\(app) is running") }
            }
            if let title = details.openTitle {
                BoardRowButton(title: title, symbol: LookLargeFilesCopy.openSymbol) { LargeFilesPageActions.openOwner(file) }
                    .padding(.top, Theme.Space.s1)
            }
        }
    }

    private func fact(_ label: String, _ value: String, mono: Bool = false, cutsHead: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
            Text(label).foregroundStyle(Theme.Look.Board.caption).frame(width: Theme.LookSize.modalFactLabel, alignment: .leading)
            Group {
                if mono {
                    Text(verbatim: value).font(.scaled(.caption, design: .monospaced)).lineLimit(1).truncationMode(.middle).mayCutOff()
                } else if cutsHead {
                    Text(verbatim: value).lineLimit(1).truncationMode(.head).mayCutOff()
                } else {
                    Text(verbatim: value).fixedSize(horizontal: false, vertical: true)
                }
            }
            .foregroundStyle(Theme.Look.Board.label)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.scaled(.body))
        .accessibilityElement(children: .combine)
    }

    // MARK: Footer

    private func footer(_ sheet: BoardLargeFilesSheet) -> some View {
        BoardToolFooter(words: sheet.footerWords, actionTitle: sheet.moveTitle, enabled: files.canMove,
                        help: sheet.moveHeld ?? (files.pickedFiles.isEmpty ? "Select the files to move first" : "Review what moves before anything does"),
                        nothingSelected: sheet.footerWords == BoardLargeFilesSheet.nothingSelected, action: actions.move) {
            if sheet.hiddenPicks != nil {
                BoardSheetButton(title: "Show All") { files.showAll() }.help("Show every kind and age, at a size that shows every selected file")
            }
            if sheet.selectedCount > 0 {
                BoardSheetButton(title: "Clear") { files.clearPicks() }.disabled(files.ticksLocked)
            }
        }
    }

    // MARK: No list

    /// Never scanned (what it looks at, read-only, with Scan: D94), scanning with its count, stopped, failed, busy, nothing found and
    /// unreadable folders, in the words of the page's hub (`LookLargeFilesHubModel`).
    private func body(_ files: LargeFilesState) -> some View {
        let model = LookLargeFilesHubModel.of(files, reviewsPermissions: actions.reviewPermissions != nil, asksAccess: asksAccess)
        let idle = files.phase == .idle
        return BoardToolMessage(
            title: model.title,
            text: model.sentence ?? (idle ? "\(LookLargeFilesHubModel.footLabel): \(LookLargeFilesHubModel.footValue())." : nil),
            count: model.figure.flatMap { $0.shown ? ($0.value, $0.label) : nil }, spinning: files.isScanning && model.figure?.shown != true,
            quiet: model.quiet?.text, held: model.actions.contains(where: \.scans) ? files.scanHeldReason : nil) {
            ForEach(model.actions.filter { $0 != .stop }, id: \.self) { action in messageButton(action, model: model) }
        }
    }

    @ViewBuilder private func messageButton(_ action: LookLargeFilesHubModel.Action, model: LookLargeFilesHubModel) -> some View {
        let held = action.scans ? files.scanHeldReason : nil
        switch action {
        case .start:
            // ⌘R is the header's Scan Again once it shows; before the first scan this button takes it.
            BoardActionButton(title: "Scan", action: scan).disabled(!model.enabled(action)).help(held ?? "")
                .keyboardShortcut(files.phase == .idle ? KeyboardShortcut("r", modifiers: .command) : nil)
        case .scanAgain:
            BoardActionButton(title: action.title, action: scan).disabled(!model.enabled(action)).help(held ?? "")
        case .scanWithoutAccess:
            BoardSheetButton(title: action.title, action: actions.scanWithoutAccess).disabled(!model.enabled(action)).help(held ?? PermissionCopy.scanWithoutItHint)
        case .allowAccess:
            BoardActionButton(title: action.title, action: actions.allowAccess)
        case .reviewPermissions:
            BoardSheetButton(title: action.title) { actions.reviewPermissions?() }
        case .stop:
            EmptyView()
        }
    }
}

/// `Left out of this list`: each place the scan never looks in, with the reason, in the sheet's own frame. Back returns to the list as it was.
struct BoardLargeFilesLeftOutView: View {
    let leftOut: LargeFilesLeftOut
    var folderHeld: String?
    let back: () -> Void
    let scanFolder: () -> Void
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            BoardSheetHeading(title: LargeFilesLeftOut.title) {
                Text(LargeFilesLeftOut.lead).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.caption).fixedSize(horizontal: false, vertical: true)
            } buttons: {
                BoardSheetButton(title: "Back to List", action: back)
                BoardSheetButton(symbol: "xmark", label: "Close", action: close).keyboardShortcut(.cancelAction).help("Close")
            }
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: Theme.Space.s4, verticalSpacing: Theme.Space.s3) {
                ForEach(leftOut.places) { place in
                    GridRow {
                        Text(place.name).font(.scaled(.body, .value)).foregroundStyle(Theme.Look.Board.value).fixedSize()
                        Text(verbatim: place.why).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.label)
                            .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .accessibilityElement(children: .combine)
                    Rectangle().fill(Theme.Look.Board.sheetRim).frame(height: 1).accessibilityHidden(true)
                }
            }
            .padding(.horizontal, BoardLayout.sheetInset).padding(.top, Theme.Space.s2)
            Spacer(minLength: Theme.Space.s4)
            BoardToolFooter(words: folderHeld ?? LargeFilesLeftOut.elsewhere, actionTitle: FolderScopeCopy.scanFolder, enabled: folderHeld == nil,
                            help: folderHeld ?? FolderScopeCopy.largeFilesPickHelp, action: scanFolder) { EmptyView() }
        }
    }
}

/// A file's picture (D90, D333): a photo, a video or a PDF as itself, an installer's app, the system's icon for the rest, and for group 5
/// the owning app at the picture's corner (`LookRecognitionSlot.picture(of:)`).
struct BoardLargeFilesPicture: View {
    let file: FfiLargeFile

    var body: some View {
        switch LookRecognitionSlot.picture(of: file.slotIcon) {
        case .frame(let source, _), .app(let source), .system(let source): FilePictureView(source: source)
        case .marked(let source, let owner):
            FilePictureView(source: source, owner: owner)
        case .kit: ListIconView(icon: file.slotIcon)
        case .none: EmptyView()
        }
    }

    /// What the row loads, for a scene to load first.
    static func sources(of file: FfiLargeFile) -> [ItemIconSource] {
        switch LookRecognitionSlot.picture(of: file.slotIcon) {
        case .frame(let source, _), .app(let source), .system(let source), .marked(let source, _): [source]
        case .kit, .none: []
        }
    }
}

/// The sheet on the window's state: the whole home's list, or the folder's while one is scanned (FS12). Opening it scans nothing (D94);
/// Scan, Move to Trash…, Undo and Empty Trash are the page's own calls.
struct BoardLargeFilesSheetHost: View {
    let state: AppState
    @Environment(\.permissions) private var permissions

    var body: some View {
        let folder = state.largeFilesFolder
        let files = folder?.files ?? state.largeFiles
        TimelineView(.periodic(from: .now, by: 60)) { context in
            BoardSheetFrame(close: close) {
                BoardLargeFilesSheetView(files: files, folder: folder?.display, now: context.date,
                                         finder: permissions?.observation(.finderAutomation) ?? .checking,
                                         asksAccess: permissions?.asksBeforeScan == true && files.root == nil,
                                         folderHeld: state.largeFilesFolderHeldReason, trail: state.boardCrumb(now: context.date),
                                         saved: state.foundTotals[AppState.Screen.largeFiles.rawValue],
                                         freed: state.trashFreedLine(on: .largeFiles),
                                         kept: state.keptList(.largeFiles, now: context.date),
                                         checksFiles: permissions?.observation(.fullDiskAccess).isObserved == true,
                                         actions: actions(files))
                    .boardHold(state.boardHold(for: .largeFiles, ask: ask(files)))
                    // Each state draws its own sheet: opened groups and the list's focus never carry between the whole home and a folder.
                    .id(ObjectIdentifier(files))
            }
        }
        .scanEndsTrashFreed(state, scanning: files.isScanning)
        // R9: the Finder probe runs when a move's line appears, so a switched-off Finder shows before Empty Trash is pressed.
        .task(id: files.lastMove?.moved) { if files.lastMove != nil { _ = permissions?.refresh([.finderAutomation]) } }
    }

    private func close() { state.boardSheet = nil }

    /// The first scan's Full Disk Access question (R7), asked before a held scan is queued: its answer queues it.
    private func ask(_ files: LargeFilesState) -> ScanAccessAsk? {
        guard files.root == nil else { return nil }
        return ScanAccessAsk.of(permissions, pending: .largeFilesHome) { state.queueScan(.largeFiles) }
    }

    private func actions(_ files: LargeFilesState) -> BoardLargeFilesSheetView.Actions {
        BoardLargeFilesSheetView.Actions(
            close: close,
            trailBack: { state.boardBack(steps: $0) },
            scanFolder: { state.pickFolder(for: .largeFiles) },
            wholeHome: { state.leaveLargeFilesFolder() },
            move: { LargeFilesPageActions.requestMove(files) },
            emptyTrash: {
                state.emptyTrashAfterLargeFilesMove(on: .largeFiles, refused: { files.noteEmptyTrashRefused() }) { files.trashEmptiedHere() }
            },
            openAutomation: { _ = permissions?.openSystemSettings(.finderAutomation) },
            reviewPermissions: permissions.flatMap { permissions in
                files.unreadableFolders.isEmpty || !UnreadAccess(permissions.observation(.fullDiskAccess)).offersReview ? nil : { permissions.showGuide(.fullDiskAccess) }
            },
            scanWithoutAccess: {
                permissions?.scanWithoutAccess()
                files.scan()
            },
            allowAccess: { permissions?.allowAccess(thenScan: .largeFilesHome) })
    }
}

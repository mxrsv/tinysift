import AppKit
import SwiftUI
import TinyEngine

// The board's Applications sheet (spec 2026-12-13-widget-board, track B; D97, D207 to D217; render "TinySift — Applications Sheet"), drawn
// over the dimmed board on the shared tool-sheet blocks (`BoardToolSheet.swift`). `BoardApplicationsSheet`
// (logic) holds its state and every press. The list has no summary card, no tick and no footer (D208, D209); the uninstall review, the
// update review and the uninstall report take its place in the same frame (D97, D213; `BoardApplicationsReviews.swift`).
//
// Public API
//   BoardApplicationsSheetView(sheet:...)   the face the sheet shows now: the list, a review or the report
//   BoardApplicationsSheetHost(state:)      the sheet on the window's live state

struct BoardApplicationsSheetView: View {
    let sheet: BoardApplicationsSheet
    /// Bundle paths of the apps running now.
    var running: Set<String> = []
    /// The running app's group for a bundle path in the last process list: what a row's Quit and the review's banner quit.
    var group: @MainActor (String) -> AppGroup? = { _ in nil }
    var stopMeasurement: () -> Void = {}
    var close: () -> Void = {}
    /// The sheets this one was opened from (D154): the crumb under the header names them.
    var trail: [BoardCrumbStep] = []
    var trailBack: (Int) -> Void = { _ in }
    /// Opens the Full Disk Access guide for the Leftovers list; nil where it has nothing to do.
    var reviewAccess: (() -> Void)?
    var emptyTrash: () -> Void = {}
    /// Why Empty Trash cannot start now.
    var emptyTrashHeld: String?
    var openAutomation: () -> Void = {}
    /// What an Empty Trash pressed here freed, while its line stands.
    var freed: BoardTrashFreedLine?
    /// The job the Leftovers scan waits for (`AppState.leftoversHold`).
    var leftoversHold: BoardHold?
    /// A scene's row drawn as under the pointer (a bundle path); the running app never sets it.
    var pointed: String?

    var body: some View {
        switch sheet.face {
        case .list:
            if let leftovers = sheet.shownLeftovers { leftoversList(leftovers) } else { list }
        case .review: BoardUninstallReview(sheet: sheet, group: group, close: close)
        case .updates: BoardUpdateReview(sheet: sheet, running: running, close: close)
        case .report:
            if let payoff = sheet.uninstall.payoff, let report = payoff.report {
                BoardUninstallReport(sheet: sheet, payoff: payoff, report: report, close: close)
            }
        }
    }

    private var list: some View {
        let rows = sheet.rows(running: running)
        return VStack(alignment: .leading, spacing: 0) {
            // `Installed 41` already counts the apps (D365).
            BoardToolHeader(title: BoardApplicationsSheet.title,
                            caption: sheet.offersLeftovers ? "" : BoardApplicationsSheet.caption(listing: sheet.uninstall.listing, sizing: sheet.uninstall.sizing),
                            offersScan: false, scanAgain: {}, stop: {}, close: close, trail: trail, trailBack: trailBack) {
                LookMenuButton(items: menu, label: "More", boxed: true, height: BoardLayout.sheetButton).help("More")
            }
            if let freed { freed }
            if let line = sheet.line { resultLine(line) }
            bar { if showsTable { filter } }
            content(rows)
        }
    }

    @ViewBuilder private func leftoversList(_ leftovers: LeftoversState) -> some View {
        switch leftovers.phase {
        case .moving, .moved: BoardLeftoversRunView(leftovers: leftovers, close: close)
        default: leftoversScan(leftovers)
        }
    }

    private func leftoversScan(_ leftovers: LeftoversState) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            BoardToolHeader(title: BoardApplicationsSheet.title, caption: "", scanning: leftovers.isScanning,
                            scanHeld: leftovers.scanHeld, scanAgain: { leftovers.scan() }, stop: { leftovers.stop() }, close: close,
                            trail: trail, trailBack: trailBack) { EmptyView() }
            if let freed { freed }
            if let line = sheet.line { resultLine(line) }
            bar {
                let isEmpty = leftovers.found.map { $0.apps.isEmpty && $0.unsure.isEmpty } ?? false
                Text("\(Text(LeftoversCopy.idleRule).foregroundStyle(Theme.Look.Board.value))\(LeftoversCopy.caption(empty: isEmpty))")
                    .font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption)
                    .fixedSize(horizontal: false, vertical: true)
            }
            BoardLeftoversView(leftovers: leftovers, reviewAccess: reviewAccess)
                .boardHold(leftoversHold)
        }
    }

    /// The one line under the header (D365): `Installed 128` and `Leftovers 4`, while the sheet has a Leftovers list, and at its end what
    /// the picked list needs.
    @ViewBuilder private func bar<Trailing: View>(@ViewBuilder _ trailing: () -> Trailing) -> some View {
        if sheet.offersLeftovers || showsTable {
            HStack(spacing: Theme.Space.s3) {
                if sheet.offersLeftovers {
                    LookSegmented(items: BoardApplicationsSheet.Segment.allCases.map {
                        LookSegmented<BoardApplicationsSheet.Segment>.Item(id: $0, title: $0 == .installed ? "Installed" : "Leftovers",
                                                                           count: sheet.count($0).map { "\($0)" })
                    }, picked: sheet.segment, label: "Applications sections", compact: true) { sheet.segment = $0 }
                        .fixedSize()
                }
                Spacer(minLength: Theme.Space.s3)
                trailing()
            }
            .frame(minHeight: Theme.LookSize.segmentTrackCompact)
            .padding(.horizontal, BoardLayout.sheetInset).padding(.bottom, Theme.Space.s3)
        }
    }

    /// The list of apps is in, so the filter and `Update All (N)…` have something to act on.
    private var showsTable: Bool {
        switch sheet.uninstall.listing {
        case .failed, .loading: sheet.sizing
        case .loaded(let apps): !apps.isEmpty
        case .idle, .waiting: false
        }
    }

    /// `⋯`: the page's own menu, `Refresh Apps` and `Check for Updates`.
    private var menu: [LookMenuItem] {
        let uninstall = sheet.uninstall, cask = sheet.cask
        let settled = switch uninstall.listing {
        case .loaded, .failed: uninstall.sizing == nil
        case .idle, .loading, .waiting: false
        }
        return [LookMenuItem(title: "Refresh Apps", enabled: settled && !uninstall.isOpen) { uninstall.list() },
                LookMenuItem(title: "Check for Updates", enabled: !cask.isOpen && !cask.refreshing
                    && !cask.isExecuting && sheet.releases?.holds != true) {
                    cask.loadOutdated()
                    sheet.checkReleases(again: true)
                }]
    }

    private func resultLine(_ line: BoardApplicationsSheet.Line) -> some View {
        let details = BoardToolResult.Action(title: "Show Details", help: "Every item of this run and what happened to it", run: { sheet.showDetails() })
        var actions: [BoardToolResult.Action] = []
        switch line.action {
        case nil: break
        case .stopMeasurement?: actions = [.init(title: "Stop", run: stopMeasurement)]
        case .stopUpdate(let enabled)?:
            actions = [.init(title: enabled ? "Stop" : "Stopping…", enabled: enabled, run: { sheet.stopUpdates() })]
        case .done?: actions = [.init(title: "Done", run: { sheet.finishUpdates() })]
        case .showDetails?: actions = [details]
        case .copyCommand(let command)?:
            actions = [.init(title: "Copy Command", help: command, run: { SmartCleanManual.copy(command, to: .general) })]
        case .retryHomebrew(let enabled)?:
            actions = [.init(title: "Try Again", enabled: enabled, run: { sheet.uninstall.retryHomebrew() }), details]
        }
        switch line.trash {
        case nil: break
        case .empty?:
            actions.append(.init(title: BoardResult.emptyTrash, enabled: emptyTrashHeld == nil,
                                 help: emptyTrashHeld ?? LargeFilesCopy.emptyTrashHelp, run: emptyTrash))
        case .openAutomation?: actions.append(.init(title: PermissionCopy.openAutomationSettings, run: openAutomation))
        }
        return BoardToolResult(mark: line.mark, title: line.updated.map(CaskCopy.updatedSpoken) ?? line.title, detail: line.detail, actions: actions,
                               dismiss: line.dismiss.map { what in { sheet.dismiss(what) } })
    }

    @ViewBuilder private func content(_ rows: [AppsTableRow]) -> some View {
        let uninstall = sheet.uninstall
        switch uninstall.listing {
        case .failed(let message) where !sheet.sizing:
            messageBody(title: "Couldn’t read your apps", text: message) {
                BoardActionButton(title: "Try Again") { uninstall.list() }
            }
        case .loaded(let apps) where apps.isEmpty:
            messageBody(title: "No apps found in /Applications.") { EmptyView() }
        case .waiting(let operation):
            messageBody(title: UninstallCopy.listWaiting(operation), spinning: true) { EmptyView() }
        case .idle, .loading where !sheet.sizing:
            messageBody(title: "Reading your apps…", spinning: true) { EmptyView() }
        default:
            checkLine
            BoardApplicationsColumnTitles(sheet: sheet)
            BoardToolList(ids: rows.map(\.app.path), rows: rows.count, lazy: true, focus: $focus, path: { _ in nil },
                          rowID: BoardApplicationsSheet.rowID(of:), reveal: sheet.revealing ? sheet.shownApp : nil,
                          onRevealed: { sheet.revealed() }, content: {
                if rows.isEmpty, !sheet.query.isEmpty {
                    BoardToolMessage(title: AppsTableCopy.noMatch(sheet.query)) { EmptyView() }
                } else {
                    // By path, the id the list scrolls to: a row not built yet is found by its `ForEach` id only.
                    BoardRows(rows, id: \.app.path) { row in
                        BoardApplicationsRow(sheet: sheet, row: row, group: group(row.app.path), focus: $focus,
                                             pointed: pointed == row.app.path || sheet.shownApp == row.app.path)
                            .id(row.app.path)
                    }
                }
            })
            .onChange(of: focus) { _, id in sheet.focused(id) }
            // Every size is in and the list has had its turn to follow the row: a later relist moves nothing for Search.
            .task(id: sheet.sizing) {
                guard !sheet.sizing else { return }
                try? await Task.sleep(for: .milliseconds(500))
                if !Task.isCancelled { sheet.revealed() }
            }
        }
    }

    @FocusState private var focus: String?

    private func messageBody<Actions: View>(title: String, text: String? = nil, spinning: Bool = false,
                                         @ViewBuilder actions: () -> Actions) -> some View {
        let buttons = actions()
        return BoardSheetCentred { BoardToolMessage(title: title, text: text, spinning: spinning) { buttons } }
    }

    /// The filter and `Update All (N)…` beside it (D207).
    @ViewBuilder private var filter: some View {
        @Bindable var sheet = sheet
        let control = sheet.updateAllControl
        LookFilterField(text: $sheet.query, prompt: LookInstalled.filterPrompt)
        BoardSheetButton(title: AppsTableCopy.updateAll(sheet.updateCount)) { sheet.updateAllPressed() }
            .disabled(!control.enabled)
            .help(control.help)
            .pressWhileDisabled(control.waits ? { sheet.waitPressed = true } : nil, help: control.help)
    }

    /// The update check failed: one line with what recovers it, in the page's words.
    @ViewBuilder private var checkLine: some View {
        let cask = sheet.cask
        if let releases = sheet.releases, releases.offline {
            BoardToolNotice(text: AppReleasesCopy.offline) {
                BoardSheetButton(title: "Try Again") { sheet.checkReleases(again: true) }.disabled(releases.checking)
            }
        }
        if case .failed(let message) = cask.outdated {
            BoardToolNotice(text: "\(AppsTableCopy.checkFailed). \(message)") {
                BoardSheetButton(title: "Try Again") { cask.loadOutdated() }.disabled(cask.refreshing)
            }
        }
    }
}

// MARK: Columns

/// One place for the columns' widths, so the titles and every row line up: Name takes the rest; Kind, Last Used, Size and Update are
/// fixed, so sizes end on one edge and nothing shifts on hover.
private struct BoardApplicationsColumns<Name: View, Kind: View, Last: View, Size: View, Update: View>: View {
    /// The row's actions stand over Kind and Last Used (D365).
    var covered = false
    @ViewBuilder let name: Name
    @ViewBuilder let kind: Kind
    @ViewBuilder let last: Last
    @ViewBuilder let size: Size
    @ViewBuilder let update: Update

    var body: some View {
        HStack(spacing: Theme.Space.s2) {
            name.frame(maxWidth: .infinity, alignment: .leading)
            kind.frame(width: BoardLayout.appsKind, alignment: .leading).opacity(covered ? 0 : 1)
            last.frame(width: BoardLayout.appsLastUsed, alignment: .leading).opacity(covered ? 0 : 1)
            size.frame(width: BoardLayout.appsSize, alignment: .trailing)
            // The column keeps its width in a row with nothing to update.
            Color.clear.frame(width: BoardLayout.appsUpdate, height: BoardLayout.rowButton).overlay(alignment: .trailing) { update }
        }
    }
}

/// The column titles: a click sorts by one, and only the sorted column shows its arrow. While sizes arrive the rows keep name order, so
/// no arrow shows and a click does nothing.
private struct BoardApplicationsColumnTitles: View {
    let sheet: BoardApplicationsSheet

    var body: some View {
        BoardApplicationsColumns {
            title("Name", .name).padding(.leading, BoardLayout.sheetPicture + BoardLayout.sheetRowSpace)
        } kind: {
            title("Kind", .kind)
        } last: {
            title("Last Used", .lastUsed)
        } size: {
            title("Size", .size)
        } update: {
            EmptyView()
        }
        .padding(.horizontal, BoardLayout.sheetInset + BoardLayout.sheetRowInset)
        .padding(.bottom, Theme.Space.s1)
    }

    private func title(_ text: String, _ column: AppsTableSort.Column) -> some View {
        let on = !sheet.sizing && sheet.sort.column == column
        // The word alone takes the column, so `Size` ends on its figures' right edge; the sorted column's arrow hangs `s1` after it, in
        // the gap to the next column.
        return Text(text).foregroundStyle(on ? Theme.Look.Board.value : Theme.Look.Board.caption).lineLimit(1).fixedSize()
            .overlay(alignment: .trailing) {
                if on {
                    Image(systemName: sheet.sort.ascending ? "chevron.up" : "chevron.down").font(.icon(.micro, .value))
                        .foregroundStyle(Theme.Look.Board.label).accessibilityHidden(true)
                        .padding(.leading, Theme.Space.s1).fixedSize().frame(width: 0, alignment: .leading)
                }
            }
            .font(.scaled(.caption, .value))
            .statsActivatable(cornerRadius: Theme.Radius.small) { if !sheet.sizing { sheet.sort = sheet.sort.picking(column) } }
            .help(sheet.sizing ? "Sorting waits until every size is in" : "Sort by \(text)")
            .accessibilityPress { if !sheet.sizing { sheet.sort = sheet.sort.picking(column) } }
            .accessibilityLabel("Sort by \(text)")
            .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

// MARK: A row

/// One app (D208, D211, D214, D365): its icon, its name with a green dot while it runs, Kind, Last Used, Size and its update in columns.
/// Under the pointer or with keyboard focus the reason it cannot be uninstalled follows the name and its actions take the place of Kind
/// and Last Used; they are in its context menu and its accessibility actions too.
private struct BoardApplicationsRow: View {
    let sheet: BoardApplicationsSheet
    let row: AppsTableRow
    let group: AppGroup?
    var focus: FocusState<String?>.Binding
    let pointed: Bool
    @State private var hovering = false

    /// The row's own focus id is its bundle path; each action's is the path and its name, so the actions stay while Tab is on one.
    private var id: String { row.app.path }
    private func actionID(_ name: String) -> String { "\(id)#\(name)" }
    private var focused: Bool {
        guard let focused = focus.wrappedValue else { return false }
        return focused == id || focused.hasPrefix(id + "#")
    }
    private var active: Bool { hovering || pointed || focused }
    private var isThisApp: Bool { LookInstalled.isThisApp(path: row.app.path, group: group) }
    private var quitTarget: AppGroup? { row.running && !isThisApp ? group : nil }

    var body: some View {
        let caption = BoardApplicationsSheet.caption(of: row, active: active)
        let acts = active || sheet.quitting == row.app.path
        HStack(spacing: BoardLayout.sheetRowSpace) {
            ItemIcon(source: .app(URL(fileURLWithPath: row.app.path)), size: CGSize(width: BoardLayout.sheetPicture, height: BoardLayout.sheetPicture))
                .frame(width: BoardLayout.sheetPicture, height: BoardLayout.sheetPicture)
                .accessibilityHidden(true)
            BoardApplicationsColumns(covered: acts) {
                HStack(spacing: Theme.Space.s2) {
                    // The reason comes and goes with the pointer: it takes only what the name leaves, so the name never moves.
                    Text(verbatim: row.app.name).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.value)
                        .lineLimit(1).truncationMode(.middle).mayCutOff()
                        .help([row.app.name, whenUsed].compactMap { $0 }.joined(separator: "\n")).layoutPriority(1)
                    if row.running { BoardRunningMark() }
                    if let caption {
                        Text(verbatim: caption).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1).mayCutOff()
                            .help(caption)
                    }
                }
            } kind: {
                Text(AppsTableModel.kindTitle(row.kind)).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1).mayCutOff()
            } last: {
                lastUsed
            } size: {
                size
            } update: {
                if let update = row.update {
                    updatePill(updating: sheet.isUpdating(update), control: sheet.rowUpdateControl(row, update)) { sheet.updatePressed(row, update) }
                } else if let release = row.release {
                    updatePill(updating: sheet.isUpdating(release), control: sheet.rowUpdateControl(release)) { sheet.updatePressed(release) }
                }
            }
        }
        .contentShape(Rectangle())
        // Before the row's own action, or SwiftUI hands that action to `Update` too and VoiceOver's press never reaches the button.
        .accessibilityElement(children: .contain)
        // A click or Return puts the focus on the row, which shows its actions; the row itself opens nothing.
        .statsActivatable(cornerRadius: Theme.Look.Board.rowRadius, focusTint: Theme.Look.Board.rowHover, focus: focus, id: id) {
            focus.wrappedValue = id
        }
        // It holds a button, so it is not one itself: VoiceOver may take a button for a leaf.
        .accessibilityRemoveTraits(.isButton)
        .accessibilityLabel(spoken)
        .accessibilityActions { menuItems }
        // Beside the row's own press, not inside it: over Kind and Last Used, before Size and Update.
        .overlay(alignment: .trailing) {
            actions(shown: acts)
                .padding(.trailing, BoardLayout.appsSize + BoardLayout.appsUpdate + 2 * Theme.Space.s2)
        }
        .padding(.horizontal, BoardLayout.sheetRowInset)
        .frame(minHeight: BoardLayout.sheetRow)
        .boardRowFace(hovering || pointed ? Theme.Look.Board.rowHover : Theme.Look.Board.row)
        .onHover { hovering = $0 }
        .contextMenu { menuItems }
    }

    private var spoken: String {
        var parts = [row.app.name]
        if row.running { parts.append("Running") }
        if let reason = BoardApplicationsSheet.caption(of: row, active: true) { parts.append(reason) }
        if row.lastUsed != nil, let whenUsed { parts.append(whenUsed) }
        if !row.loading, !row.unread { parts.append(ResourceFormat.fileBytes(row.size ?? 0)) }
        return parts.joined(separator: ", ")
    }

    private var whenUsed: String? { AppsTableCopy.lastUsed(row.lastUsed, loading: row.loading) }

    @ViewBuilder private func updatePill(updating: Bool, control: AppsTableControl, press: @escaping () -> Void) -> some View {
        if updating {
            HStack(spacing: Theme.Space.s1) {
                ProgressView().controlSize(.mini)
                Text("Updating…").font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.label)
            }
            .fixedSize()
        } else {
            BoardRowButton(title: "Update", ink: Theme.Look.actionText, action: press)
                .fixedSize()
                .disabled(!control.enabled)
                .opacity(control.enabled ? 1 : Theme.Look.Board.dimmed)
                .help(control.help)
                .pressWhileDisabled(control.waits ? { sheet.waitPressed = true } : nil, help: control.help)
        }
    }

    @ViewBuilder private var lastUsed: some View {
        if let date = row.lastUsed {
            // How long ago; the date is in the name's tooltip, since the actions stand here under the pointer (D365).
            Text(AppsTableModel.lastUsedTitle(date, now: .now)).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption)
                .numerals().lineLimit(1).fixedSize()
        } else if row.loading {
            ProgressView().controlSize(.mini).accessibilityLabel("Calculating")
        } else {
            Text("—").font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption)
        }
    }

    @ViewBuilder private var size: some View {
        if row.loading {
            ProgressView().controlSize(.mini).accessibilityLabel("Calculating")
        } else if row.unread {
            Text("—").font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption).help("The size could not be read")
        } else {
            Text(ResourceFormat.fileBytes(row.size ?? 0)).font(.scaled(.body, .value)).foregroundStyle(Theme.Look.Board.value)
                .numerals().lineLimit(1).fixedSize()
        }
    }

    /// The actions start where Kind does, so they stand in one place on every row.
    private func actions(shown: Bool) -> some View {
        let control = sheet.uninstallControl(row)
        let inFlight = sheet.quitting == row.app.path
        return HStack(spacing: Theme.Space.s1) {
            if row.running {
                if let quitTarget {
                    BoardApplicationsRowAction(symbol: "power", label: AppQuitLabel.spoken(for: row.app.name), focus: focus, id: actionID("quit")) {
                        quit(quitTarget)
                    }
                } else {
                    Color.clear.frame(width: BoardLayout.rowButton, height: 1)
                }
            } else {
                BoardApplicationsRowAction(symbol: "arrow.up.forward.app", label: "Open \(row.app.name)", focus: focus, id: actionID("open"), action: open)
            }
            BoardApplicationsRowAction(finder: true, label: BoardFinderButton.title, focus: focus, id: actionID("reveal"), action: reveal)
            // An app that can never be uninstalled has no button, only its reason after the name; a wait keeps the button, gray.
            if row.app.blockedReason == nil {
                BoardApplicationsRowAction(title: inFlight ? "Quitting…" : "Uninstall…", label: "Uninstall \(row.app.name)",
                                           ink: Theme.Look.Board.danger, enabled: control.enabled, help: control.help, focus: focus,
                                           id: actionID("uninstall")) {
                    sheet.uninstallPressed(row)
                }
            }
        }
        .frame(width: BoardLayout.appsKind + Theme.Space.s2 + BoardLayout.appsLastUsed, alignment: .leading)
        .opacity(shown ? 1 : 0)
    }

    @ViewBuilder private var menuItems: some View {
        if let quitTarget {
            Button(AppQuitLabel.spoken(for: row.app.name)) { quit(quitTarget) }
        } else if !row.running {
            Button("Open \(row.app.name)", action: open)
        }
        Button("Show in Finder", action: reveal)
        Button("Copy Path") { Finder.copy(row.app.path) }
        if row.app.blockedReason == nil {
            Divider()
            Button("Uninstall…") { sheet.uninstallPressed(row) }
        }
    }

    private func quit(_ group: AppGroup) {
        let actions = sheet.actions
        Task { _ = await AppQuitControl.quit(group, actions: actions) }
    }

    private func open() {
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: row.app.path), configuration: NSWorkspace.OpenConfiguration())
    }

    private func reveal() { Finder.reveal(row.app.path) }
}

/// One action of a row: a round 20 pt symbol or a 20 pt capsule with its words. It takes focus through `statsActivatable` under an id of
/// its row, so the row's actions stay drawn while the keyboard is on one. Off, it is gray, a press on a wait is still heard (the sheet
/// names the wait), and its tooltip says why.
struct BoardApplicationsRowAction: View {
    var symbol: String?
    var title: String?
    /// Show in Finder: Finder's own icon, with no circle until the pointer is on it (`BoardFinderButton`).
    var finder = false
    let label: String
    /// The words' or symbol's colour while the action is on.
    var ink = Theme.Look.Board.value
    var enabled = true
    var help: String?
    var focus: FocusState<String?>.Binding
    let id: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Group {
            if finder {
                Image(nsImage: BoardFinderButton.image).resizable().interpolation(.high)
                    .frame(width: BoardLayout.rowButton, height: BoardLayout.rowButton)
            } else if let symbol {
                Image(systemName: symbol).font(.icon(.micro, .value)).frame(width: BoardLayout.rowButton, height: BoardLayout.rowButton)
            } else if let title {
                Text(title).font(.scaled(.caption, .value)).lineLimit(1).fixedSize()
                    .padding(.horizontal, BoardLayout.sheetRowSpace).frame(height: BoardLayout.rowButton)
            }
        }
        .foregroundStyle(enabled ? ink : Theme.Look.Board.caption)
        .background(hovering && enabled ? Theme.Look.Board.buttonHover : finder ? .clear : Theme.Look.Board.button, in: Capsule())
        .statsActivatable(cornerRadius: BoardLayout.rowButton / 2, focus: focus, id: id, action: action)
        .onHover { hovering = $0 }
        .help(help ?? label)
        .accessibilityPress(action)
        .accessibilityLabel(label)
        .accessibilityAddTraits(.isButton)
        .accessibilityHint(enabled ? "" : help ?? "")
    }
}

// MARK: Host

/// The sheet on the window's state. The list loads on its own, as the page's does (D94); opening the sheet uninstalls, updates and quits
/// nothing. A review open when the sheet leaves the screen is closed with it.
struct BoardApplicationsSheetHost: View {
    let state: AppState
    @State private var sheet: BoardApplicationsSheet

    init(state: AppState) {
        self.state = state
        let sheet = BoardApplicationsSheet(
            uninstall: state.uninstall, cask: state.cask, actions: state.actions, leftovers: state.leftovers, releases: state.releases,
            measuring: { state.breakdown.holdsSlot },
            resolveQuit: { path, name in await state.resolveUninstallQuit(path: path, name: name) })
        if state.boardAppsOnLeftovers, sheet.offersLeftovers { sheet.segment = .leftovers }
        _sheet = State(initialValue: sheet)
    }

    var body: some View {
        let uninstall = state.uninstall, cask = state.cask
        TimelineView(.periodic(from: .now, by: 60)) { context in
            BoardSheetFrame(close: close) {
                BoardApplicationsSheetView(sheet: sheet, running: state.runningBundlePaths,
                                           group: { path in state.groups.first { $0.bundlePath == path } },
                                           stopMeasurement: { state.breakdown.cancel() }, close: close,
                                           trail: state.boardCrumb(now: context.date), trailBack: { state.boardBack(steps: $0) },
                                           reviewAccess: UnreadAccess(state.permissions.observation(.fullDiskAccess)).offersReview
                                               ? { state.permissions.showGuide(.fullDiskAccess) } : nil,
                                           emptyTrash: {
                                               state.emptyTrashAfterLargeFilesMove(on: .applications,
                                                                                   refused: { uninstall.noteEmptyTrashRefused() }) {
                                                   uninstall.trashEmptiedHere()
                                               }
                                           },
                                           emptyTrashHeld: state.emptyTrashHeld,
                                           openAutomation: { _ = state.permissions.openSystemSettings(.finderAutomation) },
                                           freed: state.trashFreedLine(on: .applications),
                                           leftoversHold: state.leftoversHold)
            }
        }
        .scanEndsTrashFreed(state, scanning: state.leftovers.isScanning)
        .task(id: uninstall.isWaitingToList) { uninstall.loadAutomatically() }
        .task { cask.loadOutdatedIfNeeded() }
        .onChange(of: sheet.namesAreIn, initial: true) { _, ready in if ready { sheet.checkReleases() } }
        // The Finder probe runs when a result with Empty Trash appears, so a switched-off Finder shows before it is pressed.
        .task(id: uninstall.payoff?.id) { if uninstall.payoff != nil { _ = state.permissions.refresh([.finderAutomation]) } }
        // `initial`: a run that finished while no sheet drew it ends in the list and its result line (D97).
        .onChange(of: uninstall.phase, initial: true) { _, phase in if phase == .finished { uninstall.close() } }
        .onChange(of: sheet.wait == nil) { _, free in if free { sheet.waitPressed = false } }
        .onAppear {
            sheet.finder = { state.permissions.observation(.finderAutomation) }
            sheet.isShown = { state.boardSheet?.kind == .applications }
            sheet.leave = { state.boardBack() }
            sheet.finishRun = { AppsFlows.finish(cask: cask, uninstall: uninstall) }
            sheet.updateAfterRun = { AppsFlows.updateAfterRun($0, cask: cask, uninstall: uninstall) }
        }
        // The disk sheet's Uninstall… waits in the sheet for the app names and for what holds it (D300).
        .onChange(of: state.boardUninstallAsk, initial: true) { _, ask in
            guard let ask else { return }
            state.boardUninstallAsk = nil
            sheet.ask(ask)
        }
        .onChange(of: sheet.canAnswer, initial: true) { _, ready in if ready { sheet.answer(running: state.runningBundlePaths) } }
        // Search's `Update…` (D340) waits as an uninstall's ask does.
        .onChange(of: state.boardUpdateAsk, initial: true) { _, ask in
            guard let ask else { return }
            state.boardUpdateAsk = nil
            sheet.ask(ask)
        }
        // Settings took the window: no review opens behind it.
        .onChange(of: state.settingsShowing) { _, showing in if showing { sheet.dismiss(.ask) } }
        .onChange(of: sheet.canAnswerUpdate, initial: true) { _, ready in if ready { sheet.answerUpdate(running: state.runningBundlePaths) } }
        // Search's `Show in Applications` (D284).
        .onChange(of: state.boardAppShown, initial: true) { _, path in
            guard let path else { return }
            state.boardAppShown = nil
            sheet.show(path)
        }
        .onDisappear {
            _ = sheet.close()
            state.boardAppsOnLeftovers = false
            state.leftovers.leave()
        }
    }

    private func close() {
        guard sheet.close() else { return }
        state.boardSheet = nil
    }
}

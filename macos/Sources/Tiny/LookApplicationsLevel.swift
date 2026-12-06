import AppKit
import SwiftUI
import TinyEngine

// The installed-app table inside Storage. Names and kinds arrive before sizes.

// MARK: Level

struct LookApplicationsLevel: View {
    let state: AppState
    /// The picked app's bundle path: a path outlives the app ids of one listing, so a relist keeps the pick.
    @State private var picked: String?
    @State private var sort = AppsTableSort()
    @State private var query = ""
    /// Compact window: the filter is a magnifier button until it is opened.
    @State private var filterOpen = false
    @State private var compact = false
    /// The bundle path of the app the first press is quitting (A5); its button reads `Quitting…`.
    @State private var quitting: String?
    /// After a failed quit, the next press for this app can open its review.
    @State private var failedQuits: Set<String> = []
    /// A press on a button held by other work ("Buttons stay put"): the toast names the wait while it lasts.
    @State private var waitPressed = false
    @State private var reportOpen = false
    @Environment(\.lookFilterSeed) private var filterSeed
    /// A scene's picked row and pressed wait; the running app never sets it.
    @Environment(\.appsLevelStart) private var start

    init(state: AppState) { self.state = state }

    var body: some View {
        let uninstall = state.uninstall, cask = state.cask
        let sizing = uninstall.sizing != nil
        let rows = AppsTableModel.rows(listed: uninstall.sizing ?? uninstall.apps, sizing: sizing, kinds: uninstall.kinds,
                                       details: uninstall.details, failed: uninstall.detailsFailed, running: state.runningBundlePaths,
                                       updates: homebrewOn ? cask.updates : [])
        let shown = AppsTableModel.ordered(rows, sort: sort, query: query, sizing: sizing)
        // A filter that hides the picked row drops the pick: the buttons never act on a row nobody sees.
        let pick = shown.first { $0.app.path == picked }
        VStack(alignment: .leading, spacing: 0) {
            toolbar(pick)
            content(shown, sizing: sizing)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, LookFrame.side).padding(.bottom, LookFrame.bottom)
        .onGeometryChange(for: Bool.self, of: { $0.size.width < Self.compactWidth }) { compact = $0 }
        .lookSurface(.panel)
        .lookFloatingNotice { notice }
        .modifier(UninstallReviewHost(uninstall: uninstall) { path in state.groups.first { $0.bundlePath == path } })
        .modifier(CaskReviewHost(cask: cask))
        .sheet(isPresented: $reportOpen) {
            if let payoff = uninstall.payoff, let report = payoff.report {
                UninstallReportView(payoff: payoff, report: report) { reportOpen = false }
            }
        }
        .task { cask.loadOutdatedIfNeeded() }
        .onAppear {
            if query.isEmpty { query = filterSeed }
            if let start {
                picked = start.pick
                waitPressed = start.waitPressed
            }
        }
        .onChange(of: wait) { _, now in if now == nil { waitPressed = false } }
        .onChange(of: query) { if pick == nil { picked = nil } }
    }

    /// Below this the toolbar's filter collapses to a magnifier and the table drops Last Used (mock `size=compact`).
    static let compactWidth = Theme.LookSize.appsTableWide

    // MARK: Toolbar

    /// Mock `.tb`: Storage's `‹` and crumb, then the filter, `Uninstall…`, `Update All (N)…` and `⋯` (Inferred: toolbar order).
    private func toolbar(_ pick: AppsTableRow?) -> some View {
        StorageLevelToolbar(state: state, menu: menu) {
            filter
            uninstallButton(pick)
            updateAllButton
        }
    }

    @ViewBuilder private var filter: some View {
        if compact && !filterOpen && query.isEmpty {
            LookIconButton(symbol: "magnifyingglass", label: LookInstalled.filterPrompt, boxed: true, height: LookToolbarLayout.control) {
                filterOpen = true
            }
            .help(LookInstalled.filterPrompt)
        } else {
            LookFilterField(text: $query, prompt: LookInstalled.filterPrompt)
        }
    }

    private func uninstallButton(_ pick: AppsTableRow?) -> some View {
        let uninstall = state.uninstall
        let control = AppsTableModel.uninstall(picked: pick, busy: uninstallBusy, wait: wait,
                                               quitFailed: failedQuits.contains(pick?.app.path ?? ""))
        let inFlight = quitting != nil && quitting == pick?.app.path
        return LookButton(title: inFlight ? "Quitting…" : "Uninstall…", leading: inFlight ? nil : "trash", height: LookToolbarLayout.control,
                          ink: control.enabled && !inFlight ? Theme.Look.critical : nil) {
            if let pick { uninstallTapped(pick) }
        }
        .overlay(alignment: .leading) {
            if inFlight { ProgressView().controlSize(.mini).padding(.leading, Theme.Space.s3).accessibilityHidden(true) }
        }
        .disabled(!control.enabled || inFlight)
        .help(control.help)
        .pressWhileDisabled(control.waits ? { waitPressed = true } : nil, help: control.help)
    }

    private var updateAllButton: some View {
        let cask = state.cask
        let updates = homebrewOn ? cask.updates : []
        let failed = if case .failed = cask.outdated { true } else { false }
        let checking = cask.outdated == .loading || cask.outdated == .idle
        let control = AppsTableModel.updateAll(count: updates.count, homebrewMissing: !homebrewOn, checkFailed: failed, checking: checking,
                                               busy: updateBusy, wait: wait)
        // A quiet button: the level has no filled button (A7).
        return LookButton(title: AppsTableCopy.updateAll(updates.count), leading: "arrow.clockwise", height: LookToolbarLayout.control) {
            updateAll(updates.map(\.id))
        }
        .disabled(!control.enabled)
        .help(control.help)
        .pressWhileDisabled(control.waits ? { waitPressed = true } : nil, help: control.help)
    }

    /// `⋯`: today's page menu, `Refresh Apps` and `Check for Updates` (Inferred: action audit).
    private var menu: [LookMenuItem] {
        let uninstall = state.uninstall, cask = state.cask
        let settled = switch uninstall.listing {
        case .loaded, .failed: uninstall.sizing == nil
        case .idle, .loading, .waiting: false
        }
        return [LookMenuItem(title: "Refresh Apps", enabled: settled && !uninstall.isOpen) { uninstall.list() },
                LookMenuItem(title: "Check for Updates", enabled: homebrewOn && !cask.isOpen && !cask.refreshing && !cask.isExecuting) {
                    cask.loadOutdated()
                }]
    }

    // MARK: Table

    @ViewBuilder private func content(_ shown: [AppsTableRow], sizing: Bool) -> some View {
        let uninstall = state.uninstall
        switch uninstall.listing {
        case .failed(let message) where !sizing:
            AppsTableCard(compact: compact, sort: $sort, sizing: false) {
                AppsTableNote(title: "Couldn’t read your apps", text: message, spinner: false) {
                    LookButton(title: "Try Again", height: LookToolbarLayout.control) { uninstall.list() }
                }
            }
        case .loaded(let apps) where apps.isEmpty:
            LookAppsHero(kind: .none)
        case .waiting(let operation):
            AppsTableCard(compact: compact, sort: $sort, sizing: false) {
                AppsTableNote(title: UninstallCopy.listWaiting(operation), spinner: true) { EmptyView() }
            }
        case .idle, .loading where !sizing:
            // Before the names are in (well under a second): the table's frame with a spinner, never a false "no match".
            AppsTableCard(compact: compact, sort: $sort, sizing: true) {
                AppsTableNote(title: "Reading your apps…", spinner: true) { EmptyView() }
            }
        default:
            AppsTableCard(compact: compact, sort: $sort, sizing: sizing) {
                if shown.isEmpty, !query.isEmpty {
                    AppsTableNote(title: AppsTableCopy.noMatch(query), spinner: false) { EmptyView() }
                } else {
                    AppsTableRows(rows: shown, compact: compact, picked: picked, quitting: quitting, state: state,
                                  rowUpdate: { row, update in rowUpdate(row, update) },
                                  pick: { picked = $0 }, uninstall: { row in
                                      picked = row.app.path
                                      uninstallPressed(row)
                                  })
                }
            } foot: {
                foot
            }
        }
    }

    /// Homebrew missing or the update check failed: a quiet line at the table's foot (Inferred: action audit).
    @ViewBuilder private var foot: some View {
        let cask = state.cask
        if cask.homebrew == .missing {
            AppsTableFoot(text: "Install Homebrew to see and run app updates here.") {
                LookButton(title: CaskCopy.openBrewSite, height: Theme.LookSize.smallControl, font: .caption, bare: true) {
                    NSWorkspace.shared.open(URL(string: "https://brew.sh")!)
                }
                .help("Open brew.sh in your browser")
                LookButton(title: "Check Again", height: Theme.LookSize.smallControl, font: .caption, bare: true) { cask.loadOutdated() }
                    .disabled(cask.outdated == .loading)
            }
        } else if case .failed(let message) = cask.outdated {
            AppsTableFoot(text: "\(AppsTableCopy.checkFailed). \(message)") {
                LookButton(title: "Try Again", height: Theme.LookSize.smallControl, font: .caption, bare: true) { cask.loadOutdated() }
                    .disabled(cask.refreshing)
            }
        }
    }

    // MARK: Notices

    /// One notice at a time over the table's foot, never over the window's own action toast: a wait pressed (with Stop for the disk
    /// measurement), an update running or finished (moved from the old card, spec Behaviour), or the last uninstall's payoff.
    @ViewBuilder private var notice: some View {
        let uninstall = state.uninstall, cask = state.cask
        if state.actions.banner != nil {
            EmptyView()
        } else if waitPressed, let wait {
            LookFloatingNotice(mark: .running, title: "\(wait.text).",
                               actions: wait == .measurement ? [LookNoticeAction(title: "Stop") { state.breakdown.cancel() }] : [],
                               dismiss: { waitPressed = false })
        } else if case .updates? = cask.subject, let stage = cask.stage {
            let queue = (cask.updatePreview?.updates ?? []).filter { cask.selection.contains($0.id) }
            let current = queue.firstIndex { $0.id == cask.currentToken }
            let name = current.map { queue[$0].name } ?? "apps"
            LookFloatingNotice(mark: .running, title: "Updating \(name)…",
                               detail: current.map { "\($0 + 1) of \(queue.count)" + (stage == .downloading ? " · downloading" : "") },
                               actions: [LookNoticeAction(title: cask.stopping ? "Stopping…" : "Stop", enabled: !cask.stopping) { cask.cancel() }])
        } else if case .updates? = cask.subject, let report = cask.report {
            let failed = report.failed.count
            LookFloatingNotice(mark: failed > 0 ? .warning : .ok,
                               title: failed > 0 ? "\(failed) \(failed == 1 ? "update" : "updates") failed" : CaskCopy.updatedSpoken(report.done.count),
                               detail: report.failed.first.map { "\($0.problem) \($0.recovery)" },
                               actions: [LookNoticeAction(title: "Done") { AppsFlows.finish(cask: cask, uninstall: uninstall) }], wraps: failed > 0)
        } else if let payoff = uninstall.payoff {
            if let figures = payoff.figures, payoff.report != nil {
                LookFloatingNotice(mark: figures.notMoved.count > 0 ? .warning : .ok, title: UninstallCopy.payoffCaption(payoff.appName, figures: figures),
                                   detail: "\(CleanCopy.bytes(figures.movedBytes)) moved to the Trash",
                                   actions: [LookNoticeAction(title: "Show Details", help: "Every item of this run and what happened to it") {
                                       reportOpen = true
                                   }],
                                   dismiss: { uninstall.dismissPayoff() })
            } else {
                LookFloatingNotice(mark: .unknown, title: UninstallCopy.payoffCaption(payoff.appName, figures: nil), detail: payoff.unknownDetail,
                                   wraps: true, dismiss: { uninstall.dismissPayoff() })
            }
        }
    }

    // MARK: Actions

    /// What holds every write the level starts: the disk measurement first (its toast offers Stop), then any other scan or write.
    private var wait: AppsTableWait? {
        if state.breakdown.holdsSlot { return .measurement }
        if let scan = state.uninstall.scanElsewhere() { return .other(scan) }
        return nil
    }

    private var homebrewOn: Bool { state.cask.homebrew != .missing }

    /// A review or run holds the update buttons; a finished run waiting for Done does not (its press closes the result first).
    private var updateBusy: Bool {
        let cask = state.cask
        return cask.holdsReview || cask.actions.isRunning || cask.refreshing || state.uninstall.isOpen
    }

    /// What holds `Uninstall…`: a review or action open, an update running, or a list read in flight (core drops a preview when it lists).
    private var uninstallBusy: Bool {
        let uninstall = state.uninstall
        return quitting != nil || uninstall.isOpen || uninstall.isReplacingListing || uninstall.actions.isRunning
            || state.actions.pending != nil || state.cask.isExecuting
    }

    /// `Update All (N)…`: after a finished run it closes the result as Done does, then opens the review of what is still outdated.
    private func updateAll(_ tokens: [String]) {
        let cask = state.cask
        guard cask.report != nil else {
            cask.openUpdate(tokens)
            return
        }
        let reload = AppsFlows.finish(cask: cask, uninstall: state.uninstall)
        Task {
            await reload?.value
            if cask.openUpdate(cask.updates.map(\.id)) == nil, let reason = cask.waitReason {
                cask.actions.post(ActionNotice(tone: .info, text: reason))
            }
        }
    }

    private func rowUpdate(_ row: AppsTableRow, _ update: CaskUpdate) -> AppsTableRowUpdate {
        let cask = state.cask
        if cask.isExecuting, cask.currentToken == update.id { return .running }
        let control = AppsTableModel.rowUpdate(update, name: row.app.name, busy: updateBusy, wait: wait)
        return .button(control) {
            if control.enabled {
                if cask.report != nil { AppsFlows.updateAfterRun(update.id, cask: cask, uninstall: state.uninstall) } else { cask.openUpdate([update.id]) }
            } else if control.waits {
                waitPressed = true
            }
        }
    }

    /// The context menu's `Uninstall…`: the same press as the toolbar's, on that row.
    private func uninstallPressed(_ row: AppsTableRow) {
        let control = AppsTableModel.uninstall(picked: row, busy: uninstallBusy, wait: wait,
                                               quitFailed: failedQuits.contains(row.app.path))
        if control.enabled { uninstallTapped(row) } else if control.waits { waitPressed = true }
    }

    /// A live app gets one quit attempt. After a failure, its next press opens the ordinary review.
    private func uninstallTapped(_ row: AppsTableRow) {
        let app = row.app
        let target = URL(fileURLWithPath: app.path).standardizedFileURL.path
        let live = NSWorkspace.shared.runningApplications.contains { !$0.isTerminated && $0.bundleURL?.standardizedFileURL.path == target }
        if !live || failedQuits.contains(app.path) {
            if state.uninstall.openReview(app) == nil {
                state.actions.post(ActionNotice(tone: .warning, text: UninstallCopy.reviewAfterQuitUnavailable(app.name)))
            } else {
                failedQuits.remove(app.path)
            }
            return
        }
        quitting = app.path
        Task {
            defer { quitting = nil }
            let resolution = await state.resolveUninstallQuit(path: target, name: app.name)
            if wait != nil { waitPressed = true; return }
            let result = await AppQuitControl.quitWithoutAsking(resolution, actions: state.actions)
            switch result {
            case .gone:
                state.actions.post(ActionNotice(tone: .success, text: AppsTableCopy.quitDone(app.name)))
            case .stillOpen:
                failedQuits.insert(app.path)
                state.actions.post(ActionNotice(tone: .warning, text: AppsTableCopy.quitRefused(app.name)))
            case .refused, .unconfirmed:
                failedQuits.insert(app.path)
            case .declined, .blocked:
                break
            }
        }
    }
}

// MARK: Card

/// The card: column titles over the rows, which scroll inside it, and an optional quiet foot line.
private struct AppsTableCard<Body: View, Foot: View>: View {
    let compact: Bool
    @Binding var sort: AppsTableSort
    let sizing: Bool
    @ViewBuilder let rows: Body
    @ViewBuilder var foot: Foot

    init(compact: Bool, sort: Binding<AppsTableSort>, sizing: Bool, @ViewBuilder rows: () -> Body, @ViewBuilder foot: () -> Foot = { EmptyView() }) {
        self.compact = compact
        _sort = sort
        self.sizing = sizing
        self.rows = rows()
        self.foot = foot()
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            rows.frame(maxWidth: .infinity, maxHeight: .infinity)
            foot
        }
        .lookCard()
    }

    private var header: some View {
        AppsTableColumns(compact: compact) {
            title("Name", .name)
        } kind: {
            title("Kind", .kind)
        } last: {
            title("Last Used", .lastUsed)
        } size: {
            title("Size", .size)
        } actions: {
            Color.clear
        }
        .font(.scaled(.caption, .text))
        .padding(.horizontal, Theme.Space.s4)
        .frame(height: LookTableLayout.headerHeight)
        .overlay(alignment: .bottom) { Rectangle().fill(Theme.Look.hairline).frame(height: 1) }
    }

    /// A column title: a click sorts by it; only the sorted column shows its arrow. While sizes arrive the rows keep name order, so no
    /// arrow shows and a click does nothing: the order would change unseen.
    private func title(_ text: String, _ column: AppsTableSort.Column) -> some View {
        let on = !sizing && sort.column == column
        return HStack(spacing: Theme.Space.s1) {
            Text(text).foregroundStyle(on ? Theme.Look.ink : Theme.Look.ink3).fontWeight(on ? .semibold : nil)
            if on {
                Image(systemName: sort.ascending ? "chevron.up" : "chevron.down").font(.icon(.micro, weight: .semibold)).foregroundStyle(Theme.Look.ink2)
            }
        }
        .statsActivatable(cornerRadius: Theme.Radius.small) { if !sizing { sort = sort.picking(column) } }
        .help(sizing ? "Sorting waits until every size is in" : "Sort by \(text)")
        .accessibilityLabel("Sort by \(text)").accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The five columns in one place, so the header and every row line up: Name takes the rest; Kind, Last Used (hidden when compact),
/// Size (right-aligned) and the hover icons' reserved slot are fixed (A14, A15).
private struct AppsTableColumns<Name: View, Kind: View, Last: View, Size: View, Actions: View>: View {
    let compact: Bool
    @ViewBuilder let name: Name
    @ViewBuilder let kind: Kind
    @ViewBuilder let last: Last
    @ViewBuilder let size: Size
    @ViewBuilder let actions: Actions

    var body: some View {
        HStack(spacing: LookTableLayout.columnGap) {
            name.frame(maxWidth: .infinity, alignment: .leading)
            kind.frame(width: compact ? Theme.LookSize.appsTableKindNarrow : Theme.LookSize.appsTableKind, alignment: .leading)
            if !compact { last.frame(width: Theme.LookSize.appsTableLast, alignment: .leading) }
            size.frame(width: Theme.LookSize.appsTableSize, alignment: .trailing)
            actions.frame(width: Theme.LookSize.appsTableActions, alignment: .trailing)
        }
    }
}

// MARK: Rows

/// What a row's `Update` shows: the button, or the spinner and `Updating…` while its update runs.
enum AppsTableRowUpdate {
    case button(AppsTableControl, () -> Void)
    case running
}

private struct AppsTableRows: View {
    let rows: [AppsTableRow]
    let compact: Bool
    let picked: String?
    let quitting: String?
    let state: AppState
    let rowUpdate: (AppsTableRow, CaskUpdate) -> AppsTableRowUpdate
    let pick: (String) -> Void
    let uninstall: (AppsTableRow) -> Void

    @FocusState private var focusedRow: String?
    @State private var scrollTarget: String?

    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                AppsTableRowView(row: row, compact: compact, picked: row.app.path == picked, striped: !index.isMultiple(of: 2),
                                 update: row.update.map { rowUpdate(row, $0) }, state: state, focus: $focusedRow,
                                 pick: { pick(row.app.path) }, uninstall: { uninstall(row) })
                    .id(row.app.path)
            }
        }
        .padding(.horizontal, Theme.Space.s2).padding(.vertical, Theme.Space.s1)
        .padding(.bottom, LookFloatingNotice.clearance)
        .lookTableScroll(rows: rows.count, target: scrollTarget)
        .onMoveCommand { direction in
            guard direction == .up || direction == .down,
                  let next = LookKeyboard.row(from: focusedRow ?? picked, in: rows.map(\.app.path), down: direction == .down) else { return }
            pick(next)
            scrollTarget = next
            focusedRow = next
        }
    }
}

private struct AppsTableRowView: View {
    let row: AppsTableRow
    let compact: Bool
    let picked: Bool
    let striped: Bool
    let update: AppsTableRowUpdate?
    let state: AppState
    let focus: FocusState<String?>.Binding
    let pick: () -> Void
    let uninstall: () -> Void
    @State private var hovering = false

    var body: some View {
        AppsTableColumns(compact: compact) {
            nameCell
        } kind: {
            Text(AppsTableModel.kindTitle(row.kind)).foregroundStyle(picked ? Theme.Look.ink2 : Theme.Look.ink3).lineLimit(1)
        } last: {
            lastUsed
        } size: {
            size
        } actions: {
            // The slot stays reserved, so nothing shifts when the icons show (A14).
            icons.opacity(hovering ? 1 : 0).allowsHitTesting(hovering).accessibilityHidden(!hovering)
        }
        .font(.scaled(.base, .value))
        .padding(.horizontal, Theme.Space.s2)
        .frame(height: Theme.LookSize.tableRow)
        .background {
            let shape = RoundedRectangle(cornerRadius: Theme.Radius.listRow)
            if picked {
                LookPickFill()
            } else if hovering {
                shape.fill(Theme.Look.hover)
            } else if striped {
                shape.fill(Theme.Look.stripe)
            }
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .statsActivatable(cornerRadius: Theme.Radius.listRow, focus: focus, id: row.app.path, action: pick)
        .contextMenu { menu }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(row.app.name)
        .accessibilityAddTraits(picked ? [.isButton, .isSelected] : .isButton)
    }

    private var nameCell: some View {
        HStack(spacing: Theme.Space.s2) {
            ItemIcon(source: .app(URL(fileURLWithPath: row.app.path)), size: CGSize(width: LookTableLayout.logo, height: LookTableLayout.logo), rowMark: true)
            Text(row.app.name).font(.scaled(.base, .text)).foregroundStyle(Theme.Look.ink).lineLimit(1).truncationMode(.tail)
                .help(row.app.name)
            if row.running { LookRunningDot() }
            Spacer(minLength: 0)
            switch update {
            case .button(let control, let action)?:
                // The button keeps its width; the name gives way (layout does not move).
                LookButton(title: "Update", leading: "arrow.clockwise", height: Theme.LookSize.smallControl, font: .caption, action: action)
                    .fixedSize()
                    .disabled(!control.enabled)
                    .help(control.help)
                    .pressWhileDisabled(control.waits ? action : nil, help: control.help)
            case .running?:
                HStack(spacing: Theme.Space.s1) {
                    ProgressView().controlSize(.mini)
                    Text("Updating…").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink2)
                }
                .fixedSize()
            case nil:
                EmptyView()
            }
        }
    }

    @ViewBuilder private var lastUsed: some View {
        if let date = row.lastUsed {
            // The locale's short date, two-digit year (`2/12/26`, A6), never `N days ago`.
            Text(date.formatted(.dateTime.day().month(.defaultDigits).year(.twoDigits))).foregroundStyle(picked ? Theme.Look.ink2 : Theme.Look.ink3).numerals().lineLimit(1)
        } else if row.loading {
            // Last Used loads with the sizes (Spotlight is slow): a spinner until then.
            ProgressView().controlSize(.mini).accessibilityLabel("Calculating")
        } else {
            Text("—").foregroundStyle(Theme.Look.ink3).help("macOS has no last-used date for this app")
        }
    }

    @ViewBuilder private var size: some View {
        if row.loading {
            HStack(spacing: Theme.Space.s1) {
                ProgressView().controlSize(.mini)
                Text("Calculating…").foregroundStyle(Theme.Look.ink3).lineLimit(1)
            }
        } else if row.unread {
            Text("—").foregroundStyle(Theme.Look.ink3).help("The size could not be read")
        } else {
            Text(ResourceFormat.fileBytes(row.size ?? 0)).foregroundStyle(picked ? Theme.Look.ink : Theme.Look.ink).numerals().lineLimit(1)
        }
    }

    // MARK: Row actions (A14)

    private var group: AppGroup? { state.groups.first { $0.bundlePath == row.app.path } }
    private var isThisApp: Bool { LookInstalled.isThisApp(path: row.app.path, group: group) }

    /// On hover, in the slot reserved so nothing shifts: Quit… (today's confirmation) for a running app or Open, then Reveal in Finder.
    private var icons: some View {
        HStack(spacing: 0) {
            if row.running {
                if !isThisApp, let group {
                    // UR-X1: `Quit <app>`, no `…`; the shared control asks (DESIGN.md Quit rule).
                    LookIconButton(symbol: "power", label: AppQuitLabel.spoken(for: row.app.name), height: Theme.LookSize.smallControl) {
                        Task { _ = await AppQuitControl.quit(group, actions: state.actions) }
                    }
                    .help(AppQuitLabel.spoken(for: row.app.name))
                }
            } else {
                LookIconButton(symbol: "arrow.up.forward.app", label: "Open \(row.app.name)", height: Theme.LookSize.smallControl) { open() }
                    .help("Open \(row.app.name)")
            }
            LookIconButton(symbol: "folder", label: "Reveal \(row.app.name) in Finder", height: Theme.LookSize.smallControl) { reveal() }
                .help("Reveal in Finder")
        }
    }

    @ViewBuilder private var menu: some View {
        if row.running {
            if !isThisApp, let group {
                Button(AppQuitLabel.spoken(for: row.app.name)) { Task { _ = await AppQuitControl.quit(group, actions: state.actions) } }
            }
        } else {
            Button("Open \(row.app.name)") { open() }
        }
        Button("Reveal in Finder") { reveal() }
        Button("Copy Path") {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(row.app.path, forType: .string)
        }
        Divider()
        Button("Uninstall…", action: uninstall).disabled(row.app.blockedReason != nil)
    }

    private func open() {
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: row.app.path), configuration: NSWorkspace.OpenConfiguration())
    }

    private func reveal() { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: row.app.path)]) }
}

// MARK: Notes

/// What stands where the rows go: the list waits for another operation, could not be read, or the filter matches nothing.
private struct AppsTableNote<Action: View>: View {
    let title: String
    var text: String?
    let spinner: Bool
    @ViewBuilder let action: Action

    var body: some View {
        VStack(spacing: Theme.Space.s2) {
            if spinner { ProgressView().controlSize(.small) }
            Text(title).font(.scaled(.label, .title)).foregroundStyle(Theme.Look.ink)
            if let text { Text(text).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3) }
            action.padding(.top, Theme.Space.s1)
        }
        .multilineTextAlignment(.center)
        .padding(Theme.Space.s5).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// A quiet line at the table's foot with its actions (Homebrew missing, the update check failed).
private struct AppsTableFoot<Actions: View>: View {
    let text: String
    @ViewBuilder let actions: Actions

    var body: some View {
        HStack(spacing: Theme.Space.s2) {
            Text(text).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1).truncationMode(.tail).help(text)
            Spacer(minLength: Theme.Space.s2)
            actions
        }
        .padding(.horizontal, Theme.Space.s4)
        .frame(height: LookTableLayout.headerHeight)
        .overlay(alignment: .top) { Rectangle().fill(Theme.Look.hairline).frame(height: 1) }
    }
}

// MARK: Scene start

/// Where a scene opens the level: its picked row (a bundle path) and a press on a button held by a wait. The running app never sets it.
struct AppsLevelStart: Equatable {
    var pick: String?
    var waitPressed = false
}

private struct AppsLevelStartKey: EnvironmentKey { static let defaultValue: AppsLevelStart? = nil }

extension EnvironmentValues {
    var appsLevelStart: AppsLevelStart? {
        get { self[AppsLevelStartKey.self] }
        set { self[AppsLevelStartKey.self] = newValue }
    }
}

// MARK: Disabled press

extension View {
    /// "Buttons stay put": a press on a disabled control whose reason is a wait on other work runs `action` (the toast that names the
    /// wait); with no action the control explains itself by tooltip only. The press area keeps the control's tooltip.
    @ViewBuilder func pressWhileDisabled(_ action: (() -> Void)?, help: String) -> some View {
        if let action {
            overlay {
                Color.clear.contentShape(Rectangle()).onTapGesture(perform: action).help(help)
                    .accessibilityHidden(true)
            }
        } else {
            self
        }
    }
}

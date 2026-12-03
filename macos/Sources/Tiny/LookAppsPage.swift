import AppKit
import SwiftUI
import TinyEngine

/// The new Applications page (section 3.5), the screen's page: the
/// header with the `Installed` and `Updates` tabs and the page menu; a main column of the summary card over the list, beside the detail
/// card of the picked row at 1.95 : 1 (NL-U13). Nothing runs from the page: Uninstall… opens the uninstall review and Update… the
/// Homebrew review, the app's existing sheets (NL-F70, NL-F73). A list that is loading, failed or empty, Homebrew missing and an update
/// running show the app's existing states inside a new-look card (NL-F86).
struct LookAppsPage: View {
    let state: AppState
    @State private var tab: LookAppsTab
    /// The picked installed app and update; nil follows the first row (DS65).
    @State private var picked: String?
    /// The Apps table's sort, so the detail card's default is the row the table shows first.
    @State private var tableSort = LookTableSort.main
    @State private var pickedUpdate: String?
    /// What the Installed table's filter field holds (UR-A1); the pick survives a query that hides its row.
    @State private var query = ""
    @Environment(\.lookFilterSeed) private var filterSeed
    @Environment(\.lookAppsStart) private var start

    init(state: AppState) {
        self.state = state
        // A page shown again while an update runs opens on the tab that shows it, as the Apps screen does.
        if case .updates? = state.cask.subject { _tab = State(initialValue: .updates) } else { _tab = State(initialValue: .installed) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            LookPageToolbar(title: AppState.Screen.apps.title, status: status, menu: menu, primary: primary) {
                LookSegmented(items: tabs, picked: tab, label: "Applications views", height: LookToolbarLayout.control,
                              minWidth: Theme.LookSize.pageTab) { tab = $0 }
            }
            Group {
                switch tab {
                case .installed: installed
                case .updates: updates
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .padding(.horizontal, LookFrame.side).padding(.bottom, LookFrame.bottom)
        .lookSurface(.panel)
        .modifier(UninstallReviewHost(uninstall: state.uninstall) { path in state.groups.first { $0.bundlePath == path } })
        .modifier(CaskReviewHost(cask: state.cask))
        .task(id: tab) { if tab == .updates { state.cask.loadOutdatedIfNeeded() } }
        .onAppear {
            if query.isEmpty { query = filterSeed }
            guard let start else { return }
            tab = start.tab
            if start.tab == .installed { picked = start.pick } else { pickedUpdate = start.pick }
        }
    }

    // MARK: Header

    private var tabs: [LookSegmented<LookAppsTab>.Item] {
        let updates: Int? = if case .loaded(let items) = state.cask.outdated { items.count } else { nil }
        return [LookSegmented<LookAppsTab>.Item(id: .installed, title: "Installed", count: installedCount.map(String.init)),
                LookSegmented<LookAppsTab>.Item(id: .updates, title: "Updates", count: updates.map(String.init))]
    }

    /// The toolbar's status (LV-B4, owner batch item 37): none on Installed; on Updates the count, up to date, or Homebrew missing.
    private var status: LookPageStatus? {
        let count: Int? = if case .loaded(let items) = state.cask.outdated { items.count } else { nil }
        return LookAppsStatus.of(tab: tab, homebrewMissing: state.cask.homebrew == .missing, updates: count)
    }

    /// The page's one filled button, `Update All…`, on Updates while the list has apps (LV-B1). It opens the same review the summary
    /// card's button opened; while an update runs or waits it is off and says why.
    private var primary: LookToolbarPrimary? {
        let cask = state.cask
        guard tab == .updates, cask.homebrew != .missing, updatesActivity == nil, case .loaded(let items) = cask.outdated, !items.isEmpty else { return nil }
        let busy = cask.actions.isRunning || cask.waitReason != nil
        return LookToolbarPrimary(title: CaskCopy.updateAll, symbol: "arrow.clockwise", enabled: !busy,
                                  help: cask.waitReason ?? "Review every update before anything is replaced") { cask.openUpdate(items.map(\.id)) }
    }

    /// Under the loading arc while core's gate is held elsewhere.
    private var waitingLine: String? {
        if case .waiting(let operation) = state.uninstall.listing { UninstallCopy.listWaiting(operation) } else { nil }
    }

    private var installedCount: Int? { if case .loaded(let apps) = state.uninstall.listing { apps.count } else { nil } }

    /// `[I 10]`: the page menu's one item, the app's existing Refresh for the tab that shows.
    private var menu: [LookMenuItem] {
        let uninstall = state.uninstall, cask = state.cask
        switch tab {
        case .installed:
            let listed = switch uninstall.listing {
            case .loaded, .failed: true
            case .idle, .loading, .waiting: false
            }
            return [LookMenuItem(title: "Refresh", enabled: listed && !uninstall.isOpen) { uninstall.list() }]
        case .updates:
            return [LookMenuItem(title: "Refresh", enabled: cask.homebrew != .missing && !cask.isOpen && !cask.refreshing) { cask.loadOutdated() }]
        }
    }

    // MARK: Installed

    @ViewBuilder private var installed: some View {
        let uninstall = state.uninstall
        switch uninstall.listing {
        case .idle, .loading, .waiting:
            LookStateCard { AppsLoadingStage(waiting: waitingLine) }
        case .failed(let message):
            LookAppsHero(kind: .readFailed(message) { uninstall.list() })
        case .loaded(let apps) where apps.isEmpty:
            LookAppsHero(kind: .none)
        case .loaded(let apps):
            installedColumns(LookInstalled(apps: apps, running: state.runningBundlePaths))
        }
    }

    private func installedColumns(_ model: LookInstalled) -> some View {
        // With nothing picked the card follows the table's first row, after the filter (UR-A1).
        let app = model.picked(picked, shown: tableSort.apply(to: LookTableFilter.matching(model.rows, query: query)))
        return LookColumns(shares: [Self.mainShare, 1], spacing: LookFrame.columns) {
            VStack(spacing: LookFrame.gap) {
                if let payoff = state.uninstall.payoff {
                    // The last uninstall's result stays until its Done, as on the Apps screen.
                    LookUninstallPayoffCard(payoff: payoff) { state.uninstall.dismissPayoff() }
                } else {
                    LookInstalledSummary(model: model)
                }
                LookTable(title: "Apps", tabs: [], tab: nil,
                          columns: LookTableColumns(name: "App", main: "Size", last: "Last used", figureWidth: Theme.LookSize.appsSize,
                                                    lastWidth: Theme.LookSize.appsLast, fixedMain: true, barColor: Theme.Look.neutralMark),
                          rows: model.rows, maxRows: model.rows.count, selected: app?.appId,
                          // Mock `.ar2.rw`: the name over its second line, rows 40.
                          rowHeight: Theme.LookSize.stackedRow, scrolls: true,
                          stacked: true,
                          // The column titles sort (item 22), and search is the sidebar field and ⌘F (item 4).
                          sorts: nil, pickTab: { _ in }, search: nil,
                          // UR-A1: every app scrolls in the card; the filter stands at the end of the name row.
                          filter: LookTableFilterOptions(text: $query, prompt: LookInstalled.filterPrompt, placement: .trailing),
                          pick: { picked = $0.id }, select: { picked = $0.id }, sortState: $tableSort,
                          // The summary above already says `in N apps` and the total (mock `.more`, no foot with a hairline).
                          footer: { })
            }
            if let app { LookAppDetailCard(state: state, app: app) }
        }
    }

    /// NL-U13: the main column beside the detail card.
    static let mainShare: CGFloat = 1.95

    // MARK: Updates

    @ViewBuilder private var updates: some View {
        let cask = state.cask
        if cask.homebrew == .missing {
            LookAppsHero(kind: .homebrewMissing(checking: cask.outdated == .loading) { cask.loadOutdated() })
        } else if let activity = updatesActivity {
            // An update running or just finished: the app's own progress and result, until its Done. Once it has finished, a row's
            // `Update…` and a failed row's `Try Again` work again: the result closes as Done closes it, then that app's review opens.
            LookStateCard {
                UpdatesView(updates: cask.updates, activity: activity,
                            busy: cask.isExecuting || cask.actions.isRunning || cask.waitReason != nil, waitReason: cask.waitReason,
                            icon: AppsFlows.icon(cask), stop: { cask.cancel() }, stopping: cask.stopping,
                            update: { AppsFlows.updateAfterRun($0.id, cask: cask, uninstall: state.uninstall) }, updateAll: {},
                            dismiss: { AppsFlows.finish(cask: cask, uninstall: state.uninstall) })
                    .padding(Theme.Space.s4)
            }
        } else {
            switch cask.outdated {
            case .idle, .loading:
                LookAppsHero(kind: .updatesLoading)
            case .failed(let message):
                LookAppsHero(kind: .updatesFailed(message) { cask.loadOutdated() })
            case .loaded(let items) where items.isEmpty:
                LookAppsHero(kind: .upToDate)
            case .loaded(let items):
                updatesColumns(LookUpdates(updates: items))
            }
        }
    }

    /// The run the Apps screen's Updates tab shows: the apps that were ticked, in the review's order, and the one Homebrew is on.
    private var updatesActivity: UpdatesActivity? {
        let cask = state.cask
        guard case .updates? = cask.subject else { return nil }
        if let stage = cask.stage {
            let queue = (cask.updatePreview?.updates ?? []).map(\.id).filter(cask.selection.contains)
            return .working(queue: queue, stage: stage, current: cask.currentToken)
        }
        return cask.report.map { .finished($0) }
    }

    private func updatesColumns(_ model: LookUpdates) -> some View {
        let cask = state.cask
        let update = model.picked(pickedUpdate)
        let busy = cask.actions.isRunning || cask.waitReason != nil
        return LookColumns(shares: [Self.mainShare, 1], spacing: LookFrame.columns) {
            VStack(spacing: LookFrame.gap) {
                LookUpdatesSummary(model: model)
                LookTable(title: "Outdated", tabs: [], tab: nil,
                          columns: LookTableColumns(name: "App", main: "Version", last: "", sortsLast: false, figureWidth: Theme.LookSize.updateVersions,
                                                    hasBar: false, lastWidth: Theme.LookSize.chevron, fixedMain: true),
                          rows: model.rows, maxRows: model.rows.count, selected: update?.id,
                          rowHeight: Theme.LookSize.stackedRow, scrolls: true, stacked: true,
                          sorts: [], pickTab: { _ in }, search: nil,
                          pick: { pickedUpdate = $0.id }, select: { pickedUpdate = $0.id }, footer: { LookTableFooter(text: LookUpdates.footer) })
            }
            if let update { LookUpdateDetailCard(state: state, update: update, busy: busy) }
        }
    }
}

/// Where a scene opens the page: its tab and picked row. The running app never sets it.
struct LookAppsStart: Equatable {
    var tab = LookAppsTab.installed
    var pick: String?
}

private struct LookAppsStartKey: EnvironmentKey { static let defaultValue: LookAppsStart? = nil }

extension EnvironmentValues {
    var lookAppsStart: LookAppsStart? {
        get { self[LookAppsStartKey.self] }
        set { self[LookAppsStartKey.self] = newValue }
    }
}

/// One card holding one of the app's existing states (NL-F86): loading, failed, Homebrew missing, an update running.
struct LookStateCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content.frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(Theme.Space.s3)
            .lookCard()
            // A stage's light reaches past its tile; the card keeps it inside.
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.group))
    }
}

/// NL-F40: `Installed apps`, the total `in N apps` with `N running` part of its line, and the four largest apps and the rest as a
/// stacked bar with its legend; each part its own hue, the rest `well` (DS67).
private struct LookInstalledSummary: View {
    let model: LookInstalled
    @State private var lit: String?

    var body: some View {
        let segments = model.parts.map { part in
            LookStackedBar.Segment(name: part.name, value: ResourceFormat.fileBytes(part.bytes),
                                   share: model.totalBytes > 0 ? Double(part.bytes) / Double(model.totalBytes) : 0,
                                   color: part.hue.map { Theme.Look.part($0, of: .storage) }
                                    ?? Theme.Look.idle)
        }
        // Mock diff S9, mock `.sum`: in the open, the figure at the hero step, `4 running` part of its line.
        let figure = StorageText.split(ResourceFormat.fileBytes(model.totalBytes))
        LookOpenSummary(symbol: "plus.app", caption: "Installed apps", number: figure.number, unit: figure.unit,
                        line: [model.appsLine, model.runningCount > 0 ? "\(model.runningCount) running" : nil].compactMap { $0 }.joined(separator: " · ")) {
            LookStackedBar(segments: segments, lit: $lit, gap: LookSteppedBar.gap, minimum: LookSteppedBar.minimum)
        } legend: {
            LookLegend(items: segments.map { LookLegend.Item(name: $0.name, value: $0.value, color: $0.color) }, packed: true, summary: true, lit: $lit)
        }
    }
}

/// NL-F44: `Updates` and `N available · M ready now` in the open; `Update All…` is the toolbar's filled button (LV-B1, NL-U05), so
/// the summary holds the count only.
private struct LookUpdatesSummary: View {
    let model: LookUpdates

    var body: some View {
        // Mock diff S9, mock `.sum` with no bar: the count in the open.
        LookOpenSummary(symbol: "arrow.clockwise", caption: "Updates", number: "\(model.updates.count)", unit: "",
                        line: model.countLineWithAttention, hasBar: false) { EmptyView() } legend: { EmptyView() }
    }
}

/// NL-F42, NL-F43, NL-F70 to NL-F72: the picked app's facts, `About this app`, and its actions pinned at the foot.
private struct LookAppDetailCard: View {
    let state: AppState
    let app: FfiInstalledApp

    /// The head's icon: 36 in the compact panel (mock `.ins .hd2 .til`).
    static var logo: CGFloat { Theme.LookSize.detailTile }

    var body: some View {
        let uninstall = state.uninstall
        let blurb = app.bundleId.flatMap { id in state.cask.apps.first { !$0.bundleId.isEmpty && $0.bundleId == id }?.blurb }
        let detail = LookAppDetail(app: app, running: state.runningBundlePaths.contains(app.path), bundle: LookBundleCache.facts(app), blurb: blurb)
        let canReview = detail.blocked == nil && !uninstall.isOpen && !uninstall.isListing && !uninstall.actions.isRunning
            && uninstall.scanElsewhere() == nil
        LookDetailCard(compact: true) {
            LookDetailHeader(name: detail.name) {
                StatsRowIconView(icon: .item(.app(bundlePath: app.path)), size: Self.logo)
            } below: {
                Text(detail.size).font(.scaled(.label)).foregroundStyle(Theme.Look.ink2)
                if detail.running { LookRunningChip() }
            }
            LookFacts {
                LookFact(label: "Last used") { Text(detail.lastUsed) }
                if let source = detail.source { LookFact(label: "Install source") { Text(source.title) } }
                if let version = detail.version { LookFact(label: "Version") { Text(version) } }
                LookPathFact(path: detail.path)
            }
            if let about = detail.about { LookDetailText(title: "About this app", text: about) }
        } actions: {
            LookAppActions.reveal(detail.path)
            let group = state.groups.first { $0.bundlePath == app.path }
            if LookInstalled.isThisApp(path: app.path, group: group) {
                // TinySift itself: Quit could only refuse, and Open would open what is open; nothing stands in that place.
                EmptyView()
            } else if detail.running {
                // UR-A3: a running app offers Quit where `Open` stands for one that is not; the shared control asks and refuses (UR-X1).
                AppQuitButton(name: detail.name, group: group, actions: state.actions)
            } else {
                LookButton(title: "Open", leading: "arrow.up.right.square", height: Theme.LookSize.cardButton, fills: true, font: .body) {
                    LookAppActions.open(detail.path)
                }
            }
            // Installed only shows, so the page has no filled button (LV-B1); the mock's Uninstall… is quiet.
            LookButton(title: "Uninstall…", kind: .quiet, leading: "trash",
                       height: Theme.LookSize.cardButton, fills: true, font: .body) {
                uninstallTapped(running: detail.running)
            }
            .disabled(!canReview || (detail.running && state.actions.pending != nil))
            .help(uninstall.scanElsewhere() ?? "Review \(detail.name) and the files it leaves behind")
            if let blocked = detail.blocked {
                // Mock `.ins p`, index.html:404: the note reads from the left edge.
                Text(blocked).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .id(app.appId)
    }

    /// Uninstall… on a running app asks to quit it first, through the one Quit path (UR-X1) worded for uninstalling; once the quit has
    /// ended the review opens for the app that was asked about, even if another row was picked meanwhile. Cancel opens nothing. An app
    /// TinySift cannot quit as one app opens its review straight away, where the running banner says why.
    private func uninstallTapped(running: Bool) {
        let uninstall = state.uninstall, asked = app
        guard running, let group = state.groups.first(where: { $0.bundlePath == asked.path }) else {
            uninstall.openReview(asked)
            return
        }
        Task {
            switch await AppQuitControl.quit(group, actions: state.actions, ask: ActionCopy.requestBeforeUninstall(app:)) {
            case .declined, .blocked: return
            case .gone, .stillOpen, .refused, .unconfirmed:
                // The list may have been read again meanwhile, so the app is found by its id; a review that cannot open says so.
                if let listed = uninstall.apps.first(where: { $0.appId == asked.appId }), uninstall.openReview(listed) != nil { return }
                state.actions.post(ActionNotice(tone: .warning, text: UninstallCopy.reviewAfterQuitUnavailable(asked.name)))
            }
        }
    }
}

/// NL-F44, NL-F73: the picked update's versions, its source and path, the note when it is running or refused, and its actions.
private struct LookUpdateDetailCard: View {
    let state: AppState
    let update: CaskUpdate
    let busy: Bool

    var body: some View {
        let installed = update.appPath.flatMap { path in state.uninstall.apps.first { $0.path == path } }
        let note = LookUpdates.refusal(update) ?? (update.isRunning ? CaskCopy.runningNote([update.name]) : nil)
        LookDetailCard(compact: true) {
            LookDetailHeader(name: update.name) {
                StatsRowIconView(icon: .item(update.appPath.map { .app(bundlePath: $0) } ?? .symbol("app")), size: LookAppDetailCard.logo)
            } below: {
                if let installed { Text(ResourceFormat.fileBytes(installed.sizeBytes)).font(.scaled(.label)).foregroundStyle(Theme.Look.ink2) }
                if update.isRunning { LookRunningChip() }
            }
            LookFacts {
                LookFact(label: "Installed") { Text(update.from) }
                LookFact(label: "Available") { Text(update.to) }
                LookFact(label: "Source") { Text(LookAppSource.homebrew.title) }
                if let path = update.appPath { LookPathFact(path: path) }
            }
            if let note { LookDetailText(text: note, tone: Theme.Look.warning) }
        } actions: {
            if let path = update.appPath {
                LookAppActions.reveal(path)
            }
            if update.isRunning {
                // `[I 45]`: Quit asks through the app's Quit confirmation, as a row's Quit does (UR-X1: the shared control).
                AppQuitButton(name: update.name, group: group, actions: state.actions)
            } else if let path = update.appPath {
                LookButton(title: "Open", leading: "arrow.up.right.square", height: Theme.LookSize.cardButton, fills: true, font: .body) {
                    LookAppActions.open(path)
                }
            }
            LookButton(title: CaskCopy.update, leading: "arrow.clockwise", height: Theme.LookSize.cardButton, fills: true, font: .body) {
                state.cask.openUpdate([update.id])
            }
            .disabled(busy || update.refusal != nil).help(state.cask.waitReason ?? "Review the \(update.name) update")
        }
        .id(update.id)
    }

    /// The running app's group in the last process list, for its Quit.
    private var group: AppGroup? { update.appPath.flatMap { path in state.groups.first { $0.bundlePath == path } } }
}

/// `App path` with its copy button (NL-F72, NL-F84): the path shortens in the middle; the tooltip and Copy take the whole path.
private struct LookPathFact: View {
    let path: String

    var body: some View {
        LookFact(label: "App path") {
            // Mock `.pth .pv`, index.html:632, `mt(v, 26)`: one line beside its label, the middle cut, quiet; the whole path
            // is the tooltip and Copy's.
            Text(path).foregroundStyle(Theme.Look.ink2).lineLimit(1).truncationMode(.middle).help(path)
        } accessory: {
            LookIconButton(symbol: "doc.on.doc", label: "Copy path") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(path, forType: .string)
            }
        }
    }
}

/// The detail cards' Finder actions (NL-F72): `Reveal in Finder` selects the bundle, `Open` launches it.
@MainActor private enum LookAppActions {
    static func reveal(_ path: String) -> some View {
        LookButton(title: "Reveal in Finder", leading: "folder", height: Theme.LookSize.cardButton, fills: true, font: .body) {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
        }
    }

    static func open(_ path: String) {
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: NSWorkspace.OpenConfiguration())
    }
}

/// What each listed bundle says about itself, read once per bundle and size (an update changes the size, so its new version is read).
@MainActor private enum LookBundleCache {
    private static var facts: [String: LookBundleFacts] = [:]

    static func facts(_ app: FfiInstalledApp) -> LookBundleFacts {
        let key = "\(app.path)#\(app.sizeBytes)"
        if let known = facts[key] { return known }
        let read = LookBundleFacts.read(path: app.path)
        facts[key] = read
        return read
    }
}

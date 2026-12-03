import AppKit
import SwiftUI
import TinyEngine

/// What the page draws, with the model its state needs: built from `CleanState` by `SmartCleanRefreshScreen`, from fixtures by a scene.
enum SmartCleanRefreshDrawn {
    case idle
    /// `startedAt`: when the scan began (`CleanState.scanStartedAt`, `Elapsed`, SC-F20; core records no start). `finished`: every place is
    /// checked and the page holds the hero, its ring full, before Results (SC-F23).
    case scanning(startedAt: Date, finished: Bool = false)
    case results(SmartCleanRefreshResults)
    /// The table as it stood when the run began, and what the run needs that the meter does not hold (read then too). `leaving`: once
    /// the report is in, the groups the run emptied, collapsing out of the table before Done (SC-F62).
    case cleaning(SmartCleanRefreshResults, plan: SmartCleanRefreshRunPlan?, leaving: Set<String> = [])
    case done(SmartCleanRefreshDone)

    var state: SmartCleanRefreshState {
        switch self {
        case .idle: .idle
        case .scanning: .scanning
        case .results: .results
        case .cleaning: .cleaning
        case .done: .done
        }
    }

    /// The groups the table shows, for the Review panel; none while the hero is up.
    var cards: [SmartCleanCard] {
        switch self {
        case .idle, .scanning: []
        case .results(let results), .cleaning(let results, _, _): results.layout.cards
        case .done(let done): done.table.layout.cards
        }
    }

    /// The table is on screen and a row can open Review: Results and Done (SC-F30, SC-U71).
    var opensReview: Bool { state == .results || state == .done }

    /// The table as it stands, for `Selected to clean`; none while the hero is up or a run goes.
    var table: SmartCleanRefreshResults? {
        switch self {
        case .idle, .scanning, .cleaning: nil
        case .results(let results): results
        case .done(let done): done.table
        }
    }

    /// `began`: the table when the run began (the router keeps it); the table as it is now when there is none.
    @MainActor static func make(_ state: SmartCleanRefreshState, clean: CleanState, scanStartedAt: Date, plan: SmartCleanRefreshRunPlan?,
                                began: SmartCleanRefreshResults? = nil, appName: OpenAppName = .system) -> Self {
        switch state {
        case .idle: .idle
        case .scanning: .scanning(startedAt: scanStartedAt)
        case .results: .results(SmartCleanRefreshResults.make(clean: clean, appName: appName))
        case .cleaning: .cleaning(began ?? SmartCleanRefreshResults.make(clean: clean, appName: appName), plan: plan)
        case .done: SmartCleanRefreshDone.make(clean: clean, appName: appName).map(Self.done)
                ?? .results(SmartCleanRefreshResults.make(clean: clean, appName: appName))
        }
    }
}

/// Smart Clean's page. The router:
/// it reads `CleanState` (with what core does not record: when the scan started, which run Smart Clean's Clean started and which run the
/// report is from), keeps the run's plan, hosts the Review panel in the new look (one group, or `Selected to clean`, SC-U40, SC-F40), and
/// hands `SmartCleanRefreshPage` one state to draw. The page never runs a cleanup itself (CS4), it hands the scope to `CleanCardsOperations`.
struct SmartCleanRefreshScreen: View {
    static let subtitle = "Find and remove unnecessary files to free up storage."

    let clean: CleanState
    var refreshDisk: () -> Void = {}
    /// The startup disk as Storage read it (look v2's `Free now` and Done's before/after); nil without a reading.
    var disk: CleanDiskReading?
    /// The card whose Review panel was asked for; `SmartCleanReviewFlow.shown` decides whether it shows now.
    var reviewCard: String?
    var review: (String) -> Void = { _ in }
    var closeReview: () -> Void = {}
    /// A group's own page, opened by its click in place of Review (B7): the app moves to that screen.
    var openPage: (AppState.Screen) -> Void = { _ in }
    var cleanRoundButton: (CleanRemoval) -> Void = { _ in }
    /// The folder `clean` is about; nil on the whole home.
    var folder: SmartCleanFolderView?
    /// `Scan Folder…` (FS6) and why it is off now; nil where the page has none (today's look, scenes without it).
    var pickFolder: (() -> Void)?
    var pickFolderBlocked: String?
    /// Done's Empty Trash on a folder: the Trash is no folder's, so it runs on the whole home's Clean (`AppState`), never on `clean`,
    /// whose scans find build output only. Nil runs today's on `clean`.
    var emptyTrashElsewhere: (() -> Void)?

    /// Read when Smart Clean's own run turns the page to Cleaning, while its ticks are still there (they clear when its report arrives).
    @State private var runPlan: SmartCleanRefreshRunPlan?
    /// The table when the run began: drawn while the run goes, and the groups it emptied leave from it at the end (SC-F62).
    @State private var runTable: SmartCleanRefreshResults?
    /// The run's report is in: the page stays on the run while the band settles and the emptied groups collapse, then turns to Done
    /// (SC-F62, `SmartCleanRefreshRunEnd`). Never with Reduce Motion (SC-M06).
    @State private var ending = false
    /// The state that rises in as it appears (SC-M05): Results after the hero's scan, Done after the run; nil otherwise.
    @State private var entering: SmartCleanRefreshState?
    /// The hero's scan just checked its last place: the hero stays, its ring full, for `finishHold` before Results (SC-F23).
    @State private var finishing = false
    static let finishHold = Duration.seconds(1)
    /// `Selected to clean`, frozen when `Review Selected…` opened it (SC-F40); the group's panel is `reviewCard`, `CleanFlowScreen`'s.
    @State private var selectedToClean: SmartCleanSelectedToClean?
    @Environment(\.permissions) private var permissions
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.playsEntryMotion) private var playsEntryMotion

    init(clean: CleanState, refreshDisk: @escaping () -> Void = {}, disk: CleanDiskReading? = nil,
         reviewCard: String? = nil, review: @escaping (String) -> Void = { _ in }, closeReview: @escaping () -> Void = {},
         openPage: @escaping (AppState.Screen) -> Void = { _ in },
         cleanRoundButton: @escaping (CleanRemoval) -> Void = { _ in },
         folder: SmartCleanFolderView? = nil, pickFolder: (() -> Void)? = nil, pickFolderBlocked: String? = nil,
         emptyTrashElsewhere: (() -> Void)? = nil) {
        self.clean = clean
        self.refreshDisk = refreshDisk
        self.disk = disk
        self.reviewCard = reviewCard
        self.review = review
        self.closeReview = closeReview
        self.openPage = openPage
        self.cleanRoundButton = cleanRoundButton
        self.folder = folder
        self.pickFolder = pickFolder
        self.pickFolderBlocked = pickFolderBlocked
        self.emptyTrashElsewhere = emptyTrashElsewhere
    }

    var body: some View {
        let status = SmartCleanStatus.of(clean)
        // Cleaning and Done speak for Smart Clean's own run only: a run started elsewhere is Results, ticks locked, and a run that threw
        // shows its error over Results, never the Done of the run before it.
        let live = SmartCleanRefreshState.of(clean, status: status, ranHere: SmartCleanRefreshState.ranHere(clean))
        let state: SmartCleanRefreshState = finishing ? .scanning : ending ? .cleaning : live
        let startedAt = clean.scanStartedAt ?? .now
        let drawn: SmartCleanRefreshDrawn = finishing ? .scanning(startedAt: startedAt, finished: true)
            : ending ? runEnd : .make(state, clean: clean, scanStartedAt: startedAt, plan: runPlan, began: runTable)
        let shown = column.shown(table: drawn.opensReview, phase: clean.phase, cards: drawn.cards)
        SmartCleanRefreshPage(drawn: drawn, clean: clean, status: status, scanBlockedReason: Self.scanBlockedReason(clean), actions: actions,
                              tracker: Self.tracker(clean), meter: { [clean] in clean.runMeter },
                              manual: [.results, .cleaning, .done].contains(state) ? SmartCleanManual.lines(clean: clean) : [], reviewing: shown,
                              notices: SmartCleanRefreshPageRules.showsNotices(state: state, clean: clean),
                              reviewSelected: { if let table = drawn.table { change { $0.reviewSelected(table) } } },
                              reviewSelectedBoard: { groups in change { $0.reviewSelected(board: groups) } },
                              entering: entering, emptyTrash: emptyTrash,
                              perform: { [clean, permissions] in
                                  CleanFailureActionRunner(permissions: permissions, scanAgain: { SmartCleanRefreshPageRules.scan(clean) })($0)
                              }, disk: disk, folder: folder, pickFolder: pickFolder, pickFolderBlocked: pickFolderBlocked) {
            SmartCleanRefreshReviewPanel(shown: shown, table: drawn.table, clean: clean) { change { $0.close() } }
        }
        // A run started, the table left the screen or every group it shows left the table: the panel stays closed afterwards (RP13).
        .onChange(of: shown) { _, now in if now == nil, reviewCard != nil || selectedToClean != nil { change { $0.close() } } }
        // Confirming Smart Clean's Clean closes the panel (RP13), whichever it shows; `CleanFlowScreen`'s hook closes only the group's.
        .onChange(of: clean.smartCleanRun) { _, run in if run != nil { change { $0.close() } } }
        .onAppear {
            refreshDisk()
            // Coming back mid-run: the plan, read now, misses what the run already removed.
            if live == .cleaning { began() }
        }
        // A scan that ends holds the hero, its ring full; a Stop (or a failure, which sets `error`) leaves at once: to Idle, or to the
        // results that stood before a rescan (SR-19, SC-F22). Only Smart Clean's own run turning to Done holds on the run (SC-F62); a run
        // that threw shows its error over Results at once.
        .onChange(of: live) { (old: SmartCleanRefreshState, new: SmartCleanRefreshState) in
            entering = nil
            finishing = old == .scanning && new == .results && clean.error == nil
            if new == .cleaning, old != .cleaning { began() }
            ending = old == .cleaning && new == .done && moves
            if new != .cleaning, !ending { ended() }
        }
        .task(id: finishing) {
            guard finishing else { return }
            try? await Task.sleep(for: Self.finishHold)
            guard !Task.isCancelled else { return }
            finishing = false
            entering = moves ? .results : nil
        }
        .task(id: ending) {
            guard ending else { return }
            let leaving = !SmartCleanRefreshRunEnd.leaving(began: runTable ?? .make(clean: clean), now: .make(clean: clean)).isEmpty
            try? await Task.sleep(for: .seconds(SmartCleanRefreshRunEnd.hold(meter: clean.runMeter, leaving: leaving, at: .now)))
            guard !Task.isCancelled else { return }
            ending = false
            entering = .done
            ended()
        }
        .onChange(of: clean.phase) { old, new in
            let running: [CleanState.Phase] = [.scanning, .executing]
            if running.contains(old), !running.contains(new) { refreshDisk() }
        }
    }

    /// Entrances and the run's end play only where motion does (SC-M06; scenes draw still).
    private var moves: Bool { playsEntryMotion && !reduceMotion }

    /// Smart Clean's own run turned the page to Cleaning: what it needs that the meter does not hold, and the table it started from.
    private func began() {
        // The board's run counts to the board's Clean figure (R8); today's list to its band's.
        runPlan = SmartCleanBoardSwitch.isOn && folder == nil ? SmartCleanRefreshRunPlan(board: clean) : SmartCleanRefreshRunPlan(clean: clean)
        runTable = SmartCleanRefreshResults.make(clean: clean)
    }

    /// The run is over and drawn no more: a later run never starts from this one's plan or table.
    private func ended() {
        runPlan = nil
        runTable = nil
    }

    /// The run's end in place: the table it began with, the groups it emptied collapsing (SC-F62).
    private var runEnd: SmartCleanRefreshDrawn {
        let now = SmartCleanRefreshResults.make(clean: clean)
        let began = runTable ?? now
        return .cleaning(began, plan: runPlan, leaving: SmartCleanRefreshRunEnd.leaving(began: began, now: now))
    }

    /// Done's Empty Trash (SC-F71, FG3): the Trash row scanned again, then its own preview and red confirmation;
    /// the run is marked as Smart Clean's, so Done then speaks for it.
    private func emptyTrash() {
        if let emptyTrashElsewhere { return emptyTrashElsewhere() }
        SmartCleanRefreshConfirmation.emptyTrash(clean: clean, permissions: permissions, close: { change { $0.close() } })
            .emptyTrash()
    }

    /// What the right column shows: the group `CleanFlowScreen` holds, or `Selected to clean`.
    private var column: SmartCleanReviewColumn { SmartCleanReviewColumn(card: reviewCard, selected: selectedToClean) }

    /// A click on the column (`Review Selected…`, a row, ✕): the page keeps `Selected to clean`, `CleanFlowScreen` the group.
    private func change(_ click: (inout SmartCleanReviewColumn) -> Void) {
        var next = column
        click(&next)
        selectedToClean = next.selected
        guard next.card != reviewCard else { return }
        if let card = next.card { review(card) } else { closeReview() }
    }

    private var actions: SmartCleanActions {
        SmartCleanActions(scan: { [clean] in SmartCleanRefreshPageRules.scan(clean) }, stop: { [clean] in SmartCleanRefreshPageRules.stop(clean) },
                          review: { id in change { $0.review(id) } }, openPage: openPage, cleanRoundButton: cleanRoundButton, toggle: { clean.toggle(card: $0.id) },
                          open: { NSWorkspace.shared.open($0) }, copy: { SmartCleanManual.copy($0, to: .general) })
    }

    /// Why a scan cannot start now: core's gate is held by a write on another screen or a Kept-rule write, which end on no signal this page
    /// hears, so a queued press could wait for ever. Another feature's scan does not hold it up (PR8).
    @MainActor static func scanBlockedReason(_ clean: CleanState) -> String? {
        guard clean.phase != .scanning, clean.phase != .executing else { return nil }
        if clean.protection.isWriting { return "A Kept rule is being saved" }
        return clean.writeElsewhere() ? "Another operation is running" : nil
    }

    /// Core's scan as `CleanState` folds it. `scanTracker` is not observed; reading `progress` first makes the view that calls this redraw
    /// on each update, so a progress tick redraws what shows it, not this page.
    @MainActor static func tracker(_ clean: CleanState) -> () -> SmartCleanScanTracker {
        {
            _ = clean.progress
            return clean.scanTracker
        }
    }
}

/// The page from plain values (SC-U01 to SC-U04): the header; a main column and a right column, 2.47 : 1 with the new look's gap, the
/// right one the Review panel at 400 pt while it is open; one view per state. Dark whatever the Appearance setting says (NL-U66).
struct SmartCleanRefreshPage<Panel: View>: View {
    let drawn: SmartCleanRefreshDrawn
    let clean: CleanState
    let status: SmartCleanStatus
    /// Set while core's gate is held by something this page cannot queue behind; the scan controls turn off and say why.
    var scanBlockedReason: String?
    let actions: SmartCleanActions
    /// Core's scan so far, read by the views that show it (`SmartCleanRefreshScreen.tracker`).
    let tracker: () -> SmartCleanScanTracker
    /// The run under way, read by the cleaning view alone, so a progress tick redraws only it.
    let meter: () -> CleanRunMeter?
    /// Clean by hand (MN1) beside the table.
    var manual: [SmartCleanManualLine] = []
    /// What the Review panel shows while it is open (one group, or `Selected to clean`); the right column is then `panel`.
    var reviewing: SmartCleanReviewing?
    /// The notices under the header (`SmartCleanRefreshPageRules.showsNotices`): a run from elsewhere, or a failed scan, preview or run.
    var notices = false
    /// The table's `Review Selected…` (SC-F40), on Results and Done.
    var reviewSelected: () -> Void = {}
    /// The board's `Review Selected…` (R7): the ticked board groups.
    var reviewSelectedBoard: ([String]) -> Void = { _ in }
    /// The state that rises in as it appears (SC-M05).
    var entering: SmartCleanRefreshState?
    /// Done's lines: Empty Trash (SC-F71) and a cause's action (HC4).
    var emptyTrash: () -> Void = {}
    var perform: (CleanFailureGroup.Action) -> Void = { _ in }
    /// The startup disk, for `Free now` and Done's before/after (`LookSmartCleanPage`).
    var disk: CleanDiskReading?
    /// Look v2 only (`LookSmartCleanPage`): the folder `clean` is about, and `Scan Folder…` (folder-scope FS6 to FS9).
    var folder: SmartCleanFolderView?
    var pickFolder: (() -> Void)?
    var pickFolderBlocked: String?
    @ViewBuilder var panel: Panel
    /// UR-M1: the `Always keep this path?` dialog a Review panel row opens. It draws over the page, as Settings hosts it.
    @State private var protectionPanel = ProtectionPanel.none
    @FocusState private var protectionFocus: ProtectionFocus?
    /// How often that dialog has closed: the Review panel takes keyboard focus back each time (`keepDialogClosures`).
    @State private var keepDialogClosures = 0

    /// The main column's share of the two (the owner's images, SC-U03); the right column takes one.
    static var mainShare: CGFloat { 2.47 }

    var body: some View {
        content
            .environment(\.openKeepPath) { protectionPanel = .keep(candidateID: $0) }
            .environment(\.keepDialogClosures, keepDialogClosures)
            // The dialog draws over the Review panel, so it sits inside the watcher: a click in it (Cancel, Always Keep, the scrim) is
            // not outside the panel, whose own keyboard focus the closing dialog gives back.
            .detailPanelClicks(isOpen: reviewing != nil)
            .onChange(of: protectionPanel) { _, now in
                // After the page is enabled again (`ProtectionPanelHost`), or the focus request lands on a disabled panel.
                if now == .none { Task { @MainActor in keepDialogClosures += 1 } }
            }
            .protectionPanels(clean: clean, panel: $protectionPanel, focus: $protectionFocus)
    }
}

extension SmartCleanRefreshPage {
    /// Smart Clean's board draws Results, Cleaning and Done behind its development switch;
    /// Idle and Scanning, and a folder's page, stay today's (D3, R11).
    var drawsBoard: Bool {
        SmartCleanBoardSwitch.isOn && folder == nil && [.results, .cleaning, .done].contains(drawn.state)
    }

    @ViewBuilder fileprivate var content: some View {
        if drawsBoard { LookSmartCleanBoard(page: self) } else { LookSmartCleanPage(page: self) }
    }
}

/// The Review column's panel on the new page: the built panel on one group, or `Selected to clean`, both in the new look (SC-U40, SC-F40).
/// Shared by the routed page and its scenes.
struct SmartCleanRefreshReviewPanel: View {
    let shown: SmartCleanReviewing?
    let table: SmartCleanRefreshResults?
    let clean: CleanState
    let close: () -> Void

    var body: some View {
        switch shown {
        case .group(let id)? where SmartCleanBoard.card(ofReview: id) != nil:
            CleanReviewPanel(clean: clean, cardID: id, board: SmartCleanBoard.card(ofReview: id).map { .card($0) }, close: close)
                .environment(\.cleanReviewStyle, .look)
        case .selected(let list)? where list.boardGroupIDs != nil:
            CleanReviewPanel(clean: clean, cardID: "board:selected", board: .selected(list.boardGroupIDs ?? []), close: close)
                .environment(\.cleanReviewStyle, .look)
        case .group(let id)?:
            CleanReviewPanel(clean: clean, cardID: id, close: close).environment(\.cleanReviewStyle, .look)
        case .selected(let list)?:
            if let table { SmartCleanRefreshSelectedPanel(list: list, results: table, clean: clean, close: close) }
        case nil:
            EmptyView()
        }
    }
}

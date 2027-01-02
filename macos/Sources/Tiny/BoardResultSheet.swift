import AppKit
import SwiftUI

// The board's Smart Clean Result sheet (spec 2026-12-13-widget-board, track A; D39, D70 to D77, D83 to D85; renders "Sift — Result Sheet —
// Stayed" and "— All clean"), drawn over the dimmed board. `BoardResult` (logic) says what it shows; this
// file draws it and wires its actions. It hugs its content (D75) and has no ticks: what is left goes back to the Review sheet (D71).
//
// Public API
//   BoardResultSheetView(result:trail:blocked:star:lowSpace:opening:actions:)   the header, the run's figures, Free now and Done's facts, Stayed,
//                                                        the low space offer or the GitHub invite, and Left to clean
//   BoardResultSheetHost(state:)                         the sheet on the window's live state

struct BoardResultSheetView: View {
    struct Actions {
        var close: () -> Void = {}
        var emptyTrash: () -> Void = {}
        /// Put Back…: the list of what the run moved, in this one's place.
        var putBack: () -> Void = {}
        /// A Stayed row's action (`CleanFailureActionRunner`), Scan Again included.
        var perform: (CleanFailureGroup.Action) -> Void = { _ in }
        var scanAgain: () -> Void = {}
        var review: () -> Void = {}
        /// Free now's Show Disk: the Startup disk sheet in this one's place (D155).
        var showDisk: () -> Void = {}
        /// Back to the sheet `steps` back in the trail (D154).
        var trailBack: (Int) -> Void = { _ in }
        /// The Full Disk Access guide, from the unread line.
        var allowAccess: () -> Void = {}
        /// The low space offer: Turn On, ✕, and what its answer offers next.
        var lowSpaceTurnOn: () -> Void = {}
        var lowSpaceDismiss: () -> Void = {}
        var lowSpaceChange: () -> Void = {}
        var openNotificationSettings: () -> Void = {}
    }

    let result: BoardResult
    /// The sheets this one was opened from (D154): the crumb under the header names them.
    var trail: [BoardCrumbStep] = []
    /// Why Empty Trash and Scan Again wait (another scan or a write runs); nil when they can act.
    var blocked: String?
    /// The one-time GitHub invite's model; nil draws none (checks and scenes that do not show it).
    var star: GitHubStar?
    /// The low space offer or its answer; while it stands the GitHub invite waits for a later result.
    var lowSpace: LowSpaceInviteRow?
    /// What macOS says of Full Disk Access now, for the unread line.
    var access = UnreadAccess.unknown
    /// The run the sheet reports; its freed figure counts up the first time it shows (D299).
    var run: UUID?
    var actions = Actions()
    /// Causes whose command was copied: their action now reads Scan Again, as Done's does.
    @State private var copied: Set<CleanFailureGroup.Kind> = []
    /// Causes whose paths are open inside their row (D156); a scene opens one through `opening`.
    @State private var opened: Set<CleanFailureGroup.Kind>
    /// The freed figure's count runs since then; nil once it has ended, and when it does not play.
    @State private var countStart: Date?
    @Environment(\.playsEntryMotion) private var playsEntryMotion
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Whether a Stayed path is still there: one gone since the run says `Gone` and offers no Show in Finder. Scenes pass their own.
    var exists: (String) -> Bool = { Finder.existing($0) != nil }

    init(result: BoardResult, trail: [BoardCrumbStep] = [], blocked: String? = nil, star: GitHubStar? = nil,
         lowSpace: LowSpaceInviteRow? = nil, access: UnreadAccess = .unknown, run: UUID? = nil,
         opening: Set<CleanFailureGroup.Kind> = [], exists: @escaping (String) -> Bool = { Finder.existing($0) != nil },
         actions: Actions = Actions()) {
        self.result = result
        self.exists = exists
        self.trail = trail
        self.blocked = blocked
        self.star = star
        self.lowSpace = lowSpace
        self.access = access
        self.run = run
        self.actions = actions
        _opened = State(initialValue: opening)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            // The one crumb line, under the header of a sheet with no summary (D158).
            if !trail.isEmpty {
                BoardSheetCrumb(steps: BoardSheetCrumb.trail(trail, back: actions.trailBack), back: { actions.trailBack(1) })
                    .padding(.horizontal, BoardLayout.sheetInset).padding(.bottom, Theme.Space.s3)
            }
            // Closed rows fit (a run leaves at most eight causes); a Stayed row opened on its paths can pass D75's 85%, and then the
            // parts between the header and Left to clean scroll, the header fixed (agent's line, "Polish round, group B").
            ViewThatFits(in: .vertical) {
                parts
                parts.lookTableScroll(rows: scrollRows, barInInset: true)
            }
            // Over Left to clean, whose figure is a floor for the same reason; last on the sheet when nothing is left.
            BoardUnreadNotice(names: result.unread, access: access, allow: actions.allowAccess)
                .padding(.bottom, result.left == nil ? Theme.Space.s3 : 0)
            if let left = result.left { leftRow(left) }
        }
        .accessibilityElement(children: .contain)
        .onAppear(perform: startCount)
        .task(id: countStart) { await endCount() }
    }

    // MARK: Header

    private var header: some View {
        BoardSheetHeading(title: result.title) {
            Text(result.subtitle).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1)
        } buttons: {
            BoardSheetButton(symbol: "xmark", label: "Close", action: actions.close)
                .keyboardShortcut(.cancelAction)
                .help("Close")
        }
    }

    // MARK: Parts

    /// The lines the parts hold when they scroll: each cause's row and the paths it shows open.
    private var scrollRows: Int {
        result.stayed.reduce(0) { $0 + 1 + (opened.contains($1.id) ? $1.shown(expanded: false).count : 0) }
    }

    private var parts: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s3) {
            if payoff {
                BoardResultPayoff(result: result, startedAt: countStart, showDisk: actions.showDisk)
            } else {
                figures
            }
            if showsFreeLine || !result.notes.isEmpty || result.putBackLine != nil || (result.offersPutBack && result.trashStep == nil) { facts }
            if let step = result.trashStep { trashStep(step) }
            if !result.stayed.isEmpty { stayed }
            if let lowSpace {
                BoardLowSpaceInvite(row: lowSpace, actions: actions)
            } else if result.asksStar, let star {
                BoardStarInvite(model: star)
            }
        }
        .padding(.horizontal, BoardLayout.sheetInset)
        .padding(.bottom, BoardLayout.sheetInset)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// A run that freed something leads with it, large (D297). One that only moved or left things keeps the figures' row.
    private var payoff: Bool { result.leadIsCleanable }

    /// The bar says the free space itself.
    private var showsFreeLine: Bool { result.freeLine != nil && !(payoff && result.disk != nil) }

    /// The run's figures on one baseline, the lead first and larger (D72, D76): green only when it is what was freed.
    private var figures: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s4) {
            ForEach(Array(result.figures.enumerated()), id: \.element.id) { index, figure in
                if index > 0 {
                    Rectangle().fill(Theme.Look.Board.sheetRim).frame(width: 1, height: BoardLayout.resultDivider)
                        .alignmentGuide(.firstTextBaseline) { $0[.bottom] }
                        .accessibilityHidden(true)
                }
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                    Text(figure.text).font(.scaled(index == 0 ? .figure : .title, .title))
                        .foregroundStyle(index == 0 && result.leadIsCleanable ? Theme.Look.Board.cleanable : Theme.Look.Board.value)
                    Text(figure.word).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption)
                }
                .numerals().lineLimit(1).fixedSize()
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(result.spokenFigures)
    }

    /// What moved to the Trash still takes its space: the one step that frees it (spec 2026-12-24-empty-trash-step).
    private func trashStep(_ text: String) -> some View {
        HStack(spacing: Theme.Space.s4) {
            VStack(alignment: .leading, spacing: Theme.Space.s1) {
                Text(result.trashOlder?.title ?? BoardResult.stepTitle)
                    .font(.scaled(.body, .value)).foregroundStyle(Theme.Look.Board.value).fixedSize(horizontal: false, vertical: true)
                stepWords(text).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption).numerals()
                    .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: Theme.Space.s3)
            if result.offersPutBack { putBackButton }
            if result.trashOlder == nil {
                BoardActionButton(title: BoardResult.emptyTrash, action: actions.emptyTrash)
                    .disabled(blocked != nil).help(blocked ?? "Empty the Trash, after a confirmation")
            } else {
                // Quiet: emptying takes more than this run put there, and the confirmation says what.
                BoardSheetButton(title: BoardResult.reviewTrash, action: actions.emptyTrash)
                    .disabled(blocked != nil).help(blocked ?? "See what the Trash holds, then empty it or not")
            }
        }
        .padding(.horizontal, BoardLayout.sheetRowInset)
        .padding(.vertical, BoardLayout.sheetCard)
        .background(Theme.Look.Board.row, in: RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius))
        .accessibilityElement(children: .contain)
    }

    private var putBackButton: some View {
        BoardSheetButton(title: BoardResult.putBack, action: actions.putBack).help("See what this clean moved, and put it back")
    }

    private func stepWords(_ text: String) -> Text {
        guard let older = result.trashOlder else { return Text(text) }
        return Text("\(older.fromClean), \(Text(older.fromBefore).foregroundStyle(Theme.Look.Board.warning))")
    }

    /// Free now, then Done's facts in its words: why core stopped the run, a removal a tool finishes later, macOS holding space.
    private var facts: some View {
        VStack(alignment: .leading, spacing: Theme.Space.s1) {
            if showsFreeLine, let free = result.freeLine {
                // A caption in plain digits (build line (9)), then Show Disk in Empty Trash's face (D155, build line (8)).
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s3) {
                    Text(free).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption).fixedSize(horizontal: false, vertical: true)
                    BoardSheetButton(title: BoardResult.showDisk, action: actions.showDisk).help("Open the Disk sheet")
                }
            }
            if let line = result.putBackLine {
                Text(line).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption).fixedSize(horizontal: false, vertical: true)
            }
            if result.offersPutBack, result.trashStep == nil {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s3) {
                    Text(BoardResult.putBackHint).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption)
                        .fixedSize(horizontal: false, vertical: true)
                    putBackButton
                }
            }
            ForEach(result.notes, id: \.self) { note in
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                    if note.warns {
                        Image(systemName: Severity.warning.symbol).font(.icon(.micro)).foregroundStyle(Theme.Look.Board.warning)
                            .accessibilityHidden(true)
                    }
                    Text(note.text).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.label).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// One row per cause, always open (D73): the app's sentence, which wraps and is never cut (the administrator's "deletes it for good"
    /// must stay readable), its one action, and the disclosure that lists its paths inside the row (D156).
    private var stayed: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(BoardResult.stayedTitle).font(.scaled(.caption, .value)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1)
                .padding(.leading, BoardLayout.sheetRowInset).padding(.bottom, Theme.Space.s1)
                .accessibilityAddTraits(.isHeader)
            BoardRows(result.stayed) { row in
                BoardStayedRowView(row: row, open: opened.contains(row.id), exists: exists, disclose: { toggle(row.id) }) {
                    if let action = row.action {
                        let title = copied.contains(row.id) ? CleanFailureGroup.Action.scanAgain.title : action.title
                        let scans = copied.contains(row.id) || action == .scanAgain
                        if case .reveal = action {
                            BoardFinderButton { act(row, action) }
                        } else {
                            BoardRowButton(title: title) { act(row, action) }
                                .disabled(scans && blocked != nil).opacity(scans && blocked != nil ? Theme.Look.Board.dimmed : 1).help(scans ? blocked ?? "" : "")
                                // A disabled button takes no click: this one stops it before the row, which would open.
                                .background { Color.clear.contentShape(Rectangle()).onTapGesture {}.accessibilityHidden(true) }
                        }
                    }
                }
            }
        }
    }

    private func startCount() {
        guard payoff, BoardResultCount.takes(run), playsEntryMotion, !reduceMotion else { return }
        countStart = .now
    }

    private func endCount() async {
        guard countStart != nil else { return }
        try? await Task.sleep(for: .seconds(BoardResultCount.waits + BoardResultCount.lasts))
        if !Task.isCancelled { countStart = nil }
    }

    private func toggle(_ id: CleanFailureGroup.Kind) {
        withAnimation(BoardMotion.base(reduceMotion)) {
            if opened.contains(id) { opened.remove(id) } else { opened.insert(id) }
        }
    }

    private func act(_ row: BoardResult.Stayed, _ action: CleanFailureGroup.Action) {
        if copied.contains(row.id) {
            copied.remove(row.id)
            return actions.scanAgain()
        }
        if case .copyCommand = action { copied.insert(row.id) }
        actions.perform(action)
    }

    // MARK: Left to clean

    /// One line with what the scan still lists and Review, which opens the Review sheet: ticks live there only (D71).
    private func leftRow(_ left: BoardResult.Left) -> some View {
        HStack(spacing: Theme.Space.s4) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                Text(BoardResult.leftTitle).font(.scaled(.body, .value)).foregroundStyle(Theme.Look.Board.value)
                Text(left.line).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption).numerals()
            }
            .lineLimit(1)
            .accessibilityElement(children: .combine)
            Spacer(minLength: Theme.Space.s4)
            BoardActionButton(title: BoardResult.review, action: actions.review)
        }
        .padding(.horizontal, BoardLayout.sheetInset)
        .padding(.vertical, BoardLayout.sheetCard)
        .overlay(alignment: .top) { Rectangle().fill(Theme.Look.Board.sheetRim).frame(height: 1) }
    }
}

/// The one-time offer to tell when the disk runs low, in the GitHub invite's row; once answered it says what was turned on, or that macOS
/// shows no notification, with the way to change it.
struct BoardLowSpaceInvite: View {
    let row: LowSpaceInviteRow
    let actions: BoardResultSheetView.Actions

    var body: some View {
        HStack(spacing: Theme.Space.s3) {
            Image(systemName: symbol).font(.icon(.small)).foregroundStyle(row == .turnedOff ? Theme.Look.Board.warning : Theme.Look.Board.value)
                .accessibilityHidden(true)
            Text(row.text).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.value).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Theme.Space.s3)
            switch row {
            case .ask:
                BoardSheetButton(title: LowSpaceInviteRow.turnOn, action: actions.lowSpaceTurnOn)
                    .help("Scans when space runs low, then tells you what you can clean")
                BoardSheetButton(symbol: "xmark", label: "Don’t ask again", size: BoardLayout.rowButton, action: actions.lowSpaceDismiss)
                    .help("Don’t ask again")
            case .on:
                BoardSheetButton(title: LowSpaceInviteRow.change, action: actions.lowSpaceChange).help("Open Settings › Clean")
            case .turnedOff:
                BoardSheetButton(title: PermissionCopy.openSettings, action: actions.openNotificationSettings)
            }
        }
        .padding(.horizontal, BoardLayout.sheetRowInset)
        .padding(.vertical, Theme.Space.s2)
        .background(Theme.Look.Board.row, in: RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius))
        .accessibilityElement(children: .contain)
    }

    private var symbol: String {
        switch row {
        case .ask: "bell"
        case .on: "bell.fill"
        case .turnedOff: Severity.warning.symbol
        }
    }
}

/// The one-time invite to star the repository, in the board's look: Smart Clean's Done asks it under the same rule and words
/// (`GitHubStarInvite`); the star is white, as the board keeps colour for data.
struct BoardStarInvite: View {
    @ObservedObject var model: GitHubStar
    /// This sheet's own Star click keeps its line on screen for the thanks; the next result asks nothing.
    @State private var answeredHere = false

    var body: some View {
        if !model.asked || answeredHere {
            HStack(spacing: Theme.Space.s3) {
                Image(systemName: model.state == .starred ? "star.fill" : "star").font(.icon(.small)).foregroundStyle(Theme.Look.Board.value)
                    .accessibilityHidden(true)
                Text(model.state == .starred ? "Starred. Thank you." : GitHubStar.invite)
                    .font(.scaled(.body)).foregroundStyle(Theme.Look.Board.value).lineLimit(1)
                Spacer(minLength: Theme.Space.s3)
                if model.state != .starred {
                    BoardSheetButton(title: model.state == .starring ? "Starring…" : "Star") { answeredHere = true; model.star() }
                        .disabled(model.state == .starring)
                        .help(GitHubStar.starHelp(tool: model.tool != nil))
                    if model.state == .idle {
                        BoardSheetButton(symbol: "xmark", label: "Don’t ask again", size: BoardLayout.rowButton) { model.dismiss() }
                            .help("Don’t ask again")
                    }
                }
            }
            .padding(.horizontal, BoardLayout.sheetRowInset)
            .padding(.vertical, Theme.Space.s2)
            .background(Theme.Look.Board.row, in: RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius))
            .accessibilityElement(children: .contain)
        }
    }
}

/// The sheet on the window's state: Smart Clean's last run while its report stands. When the next scan drops the report, the sheet closes.
struct BoardResultSheetHost: View {
    let state: AppState
    @Environment(\.alertMonitor) private var alerts
    /// Another app was in front, Finder with its Trash window perhaps: what the Trash held before the run is read again.
    @State private var returns = 0

    private struct TrashReading: Equatable {
        let run: UUID?
        let returns: Int
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { context in
            if let result = state.boardResult(now: context.date) {
                BoardSheetFrame(close: close, hugsContent: true) {
                    BoardResultSheetView(result: result, trail: state.boardCrumb(now: context.date),
                                         blocked: state.clean.scanBlockedReason, star: .shared,
                                         lowSpace: state.lowSpaceInvite.row(for: result, run: state.clean.reportRun, settings: state.settings,
                                                                            permission: alerts?.permission),
                                         access: UnreadAccess(state.permissions.observation(.fullDiskAccess)), run: state.clean.reportRun,
                                         actions: actions)
                }
            } else {
                Color.clear.onAppear { state.boardDrop(.result) }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            returns += 1
            // Back from System Settings, perhaps with notifications allowed.
            Task { await alerts?.refreshPermission() }
        }
        .task(id: TrashReading(run: state.clean.reportRun, returns: returns)) {
            await state.readPutBack()
            await state.readOlderTrash()
        }
        .task { await alerts?.refreshPermission() }
    }

    private func close() { state.boardSheet = nil }

    private var actions: BoardResultSheetView.Actions {
        let state = state, alerts = alerts
        let scanAgain: @MainActor @Sendable () -> Void = {
            // The board's own scan, as the Review sheet's Scan Again: this sheet closes and that one shows the scan.
            state.boardSheet = nil
            state.boardScanSmartClean()
        }
        let lowSpace = BoardResultSheetView.Actions.lowSpace(state, alerts: alerts)
        return BoardResultSheetView.Actions(
            close: close,
            emptyTrash: { state.boardEmptyTrash() },
            putBack: { state.openPutBack() },
            perform: { action in
                if action == .scanAgain { return scanAgain() }
                CleanFailureActionRunner(permissions: state.permissions, scanAgain: scanAgain)(action)
            },
            scanAgain: scanAgain,
            // Review and Show Disk open their sheet in this one's place, which waits behind it for Back (D154, D155).
            review: { state.boardFollow(.review(.top)) },
            showDisk: { state.boardFollow(.disk) },
            trailBack: { state.boardBack(steps: $0) },
            allowAccess: { state.permissions.showGuide(.fullDiskAccess) },
            lowSpaceTurnOn: lowSpace.lowSpaceTurnOn,
            lowSpaceDismiss: lowSpace.lowSpaceDismiss,
            lowSpaceChange: lowSpace.lowSpaceChange,
            openNotificationSettings: lowSpace.openNotificationSettings
        )
    }
}

extension BoardResultSheetView.Actions {
    /// What the low space offer does, here and on the welcome's last card.
    @MainActor static func lowSpace(_ state: AppState, alerts: AlertMonitor?) -> Self {
        var actions = Self()
        actions.lowSpaceTurnOn = {
            state.lowSpaceInvite.turnOn(run: state.clean.reportRun, settings: state.settings)
            // macOS shows its own question here, on this press only.
            Task { await alerts?.setLowSpaceAction(.ask) }
        }
        actions.lowSpaceDismiss = { state.lowSpaceInvite.dismiss() }
        actions.lowSpaceChange = {
            SettingsRoute.shared.row = LowSpaceCopy.title
            state.showSettings(.clean)
        }
        actions.openNotificationSettings = { alerts?.openSystemSettings() }
        return actions
    }
}

/// One Stayed cause (D156): the warning, the app's sentence, its one action and the disclosure; open, a 1 pt rule and the cause's paths
/// largest first, each a 28 pt line with its name, its folder and its size, Show in Finder on hover or keyboard focus, no tick; after the
/// ten largest, `Show N more · <size>` and then `Show fewer`.
private struct BoardStayedRowView<Action: View>: View {
    let row: BoardResult.Stayed
    let open: Bool
    let exists: (String) -> Bool
    let disclose: () -> Void
    @ViewBuilder let action: () -> Action
    @State private var expanded = false
    @State private var hovering = false
    @FocusState private var focused: Int?

    /// Where a path's name starts: under the sentence, after the warning's column and its gap.
    static var lead: CGFloat { BoardLayout.sheetRowInset + BoardLayout.glyph + BoardLayout.sheetRowSpace }
    /// Where a path's size ends: before the disclosure and its gap.
    static var trail: CGFloat { BoardLayout.sheetRowInset + BoardLayout.rowButton + BoardLayout.sheetRowSpace }

    var body: some View {
        // Each part paints the row's 5% itself, so a hovered path replaces it with `rowHover` rather than stacking on it (D160 build
        // line (6)); the row's corners clip them all.
        VStack(alignment: .leading, spacing: 0) {
            line.background(hovering && !row.items.isEmpty ? Theme.Look.Board.rowHover : Theme.Look.Board.row, in: Rectangle())
                .boardRowOpens(row.items.isEmpty ? nil : disclose)
                .onHover { hovering = $0 }
            if open, !row.items.isEmpty {
                Rectangle().fill(Theme.Look.Board.sheetRim).frame(height: 1).accessibilityHidden(true)
                Theme.Look.Board.row.frame(height: Theme.Space.s1).accessibilityHidden(true)
                ForEach(row.shown(expanded: expanded)) { item in
                    BoardStayedItemRow(item: item, gone: !exists(item.path), focus: $focused)
                }
                moreLine.frame(maxWidth: .infinity, alignment: .leading).background(Theme.Look.Board.row, in: Rectangle())
                Theme.Look.Board.row.frame(height: Theme.Space.s1).accessibilityHidden(true)
            }
        }
        .boardRowClip()
        .accessibilityElement(children: .contain)
    }

    private var line: some View {
        HStack(spacing: BoardLayout.sheetRowSpace) {
            Image(systemName: Severity.warning.symbol).font(.icon(.micro)).foregroundStyle(Theme.Look.Board.warning)
                .frame(width: BoardLayout.glyph).accessibilityHidden(true)
            // A whole sentence in plain digits: only figures take rounded numerals (build line (9)).
            Text(row.sentence).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.value).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Theme.Space.s3)
            action()
            if row.items.isEmpty {
                Color.clear.frame(width: BoardLayout.rowButton, height: 1)
            } else {
                // A button with the cause's state for VoiceOver, never a drawn glyph alone (track A build line (3)).
                BoardSheetButton(symbol: open ? "chevron.down" : "chevron.right", label: BoardResult.discloseLabel(open: open),
                                 size: BoardLayout.rowButton, filled: false, action: disclose)
                    .help(BoardResult.discloseLabel(open: open))
                    .accessibilityValue(open ? "expanded" : "collapsed")
            }
        }
        .padding(.horizontal, BoardLayout.sheetRowInset)
        // A sheet row's 32 pt around its 20 pt action; a sentence that wraps grows it with 4 pt above and below.
        .padding(.vertical, Theme.Space.s1)
        .frame(minHeight: BoardLayout.sheetRow)
    }

    @ViewBuilder private var moreLine: some View {
        if let more = row.more {
            let title = expanded ? BoardReviewItems.lessTitle : more
            HStack(spacing: Theme.Space.s1) {
                Text(title).font(.scaled(.body, .value))
                Image(systemName: expanded ? "chevron.up" : "chevron.down").font(.icon(.micro, .value)).accessibilityHidden(true)
            }
            .foregroundStyle(Theme.Look.Board.value)
            .padding(.vertical, Theme.Space.s1 / 2).padding(.horizontal, Theme.Space.s1)
            .contentShape(Rectangle())
            .statsActivatable(cornerRadius: Theme.Radius.small) { expanded.toggle() }
            .padding(.leading, Self.lead - Theme.Space.s1)
            .frame(minHeight: BoardLayout.sheetItemMore, alignment: .leading)
            .accessibilityPress { expanded.toggle() }
            .accessibilityLabel(title)
            .accessibilityAddTraits(.isButton)
        }
    }
}

/// One path a cause left: its name cut at its end, its folder cut in the middle as one caption line, its size; Show in Finder on hover or
/// keyboard focus, and as a VoiceOver action. Read-only: no tick and no Quick Look of a path that may be gone.
private struct BoardStayedItemRow: View {
    let item: BoardResult.StayedItem
    /// Gone since the run: its caption says so and it offers no Show in Finder (agent's line, "Polish round, group B").
    let gone: Bool
    var focus: FocusState<Int?>.Binding
    @State private var hovering = false

    private var focused: Bool { focus.wrappedValue == item.id }

    var body: some View {
        HStack(spacing: BoardLayout.sheetRowSpace) {
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                Text(verbatim: item.name).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.value).lineLimit(1).mayCutOff().help(item.name)
                Text(verbatim: caption).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1)
                    .truncationMode(.middle).mayCutOff().help(caption)
            }
            Spacer(minLength: Theme.Space.s2)
            if hovering || focused, !gone {
                BoardFinderButton(action: reveal).accessibilityHidden(true)
            }
            if let size = item.size {
                Text(verbatim: size).font(.scaled(.body, .value)).foregroundStyle(Theme.Look.Board.value).numerals().lineLimit(1).fixedSize()
            }
        }
        .padding(.leading, BoardStayedRowView<EmptyView>.lead).padding(.trailing, BoardStayedRowView<EmptyView>.trail)
        .frame(minHeight: BoardLayout.sheetItemRow)
        .background(hovering && !focused ? Theme.Look.Board.rowHover : Theme.Look.Board.row, in: Rectangle())
        .onHover { hovering = $0 }
        .statsActivatable(cornerRadius: 0, focusTint: Theme.Look.Board.rowHover, focus: focus, id: item.id) {
            focus.wrappedValue = item.id
        }
        .accessibilityPress { focus.wrappedValue = item.id }
        .accessibilityLabel([item.name, caption, item.size].compactMap { $0 }.joined(separator: ", "))
        .modifier(BoardRevealAction(title: CleanFailureGroup.Action.reveal(item.path).title, shown: !gone, reveal: reveal))
    }

    /// `Gone · ~/Library/Caches` for a path gone since the run, else its folder.
    private var caption: String { gone ? "\(BoardResult.gone) · \(item.folder)" : item.folder }

    private func reveal() { if let path = Finder.existing(item.path) { Finder.reveal(path) } }
}

/// Show in Finder as a VoiceOver action and in the context menu, only for a path that is still there.
private struct BoardRevealAction: ViewModifier {
    let title: String
    let shown: Bool
    let reveal: () -> Void

    func body(content: Content) -> some View {
        if shown {
            content.accessibilityAction(named: title, reveal).contextMenu { Button(title, action: reveal) }
        } else {
            content
        }
    }
}

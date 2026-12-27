import AppKit
import SwiftUI

// The board's Smart Clean Review sheet (spec 2026-12-13-widget-board, D29, D30, D54, D55; render "Sift — Review Sheet"), drawn over the
// dimmed board. `BoardReview` (logic) says what it shows; this file draws it and wires its one Clean.
//
// Public API
//   BoardReviewSheetView(review:focus:actions:)   the header, the held line, Select all, the groups (one open
//                                                 with its items, D80), what TinySift cannot remove, and the footer's split and Clean
//   BoardReviewSummaryView, BoardReviewGapRow …   its figure, warning row, grid and locked rows (D254 to D257; their own file)
//   BoardReviewSheetHost(state:focus:)            the sheet on the window's live state: ticks are the selection, Clean confirms first

struct BoardReviewSheetView: View {
    struct Actions {
        var close: () -> Void = {}
        var scanAgain: () -> Void = {}
        var stop: () -> Void = {}
        var tick: (String) -> Void = { _ in }
        /// Select all's click: every group ticked, or all cleared when every one is on (B12).
        var tickAll: () -> Void = {}
        /// One item's tick inside an open group (D80), as the Review panel's.
        var tickItem: (BoardReviewItems.Item) -> Void = { _ in }
        var tickPart: (BoardReviewItems.Part) -> Void = { _ in }
        var clean: () -> Void = {}
        var manual: (SmartCleanManualLine) -> Void = { _ in }
        /// Opens the Result sheet of Smart Clean's last run again (D84).
        var showResult: () -> Void = {}
        /// Back to the sheet `steps` back in the trail (D154).
        var trailBack: (Int) -> Void = { _ in }
        /// `×` on the folder scope chip (D103, FS8): returns to the whole Mac with no scan.
        var leaveFolder: () -> Void = {}
        /// Empty Trash from a folder Clean's result line (routed to the whole home, never the folder state).
        var emptyTrash: () -> Void = {}
        /// A held app's button: Quit, Stop or Scan, or Cancel while it works.
        var held: (SmartCleanHeldCaches.Line) -> Void = { _ in }
        var cancelHeld: () -> Void = {}
        var sandboxed: (SandboxedAppsLine) -> Void = { _ in }
        /// The Full Disk Access guide, from the unread line.
        var allowAccess: () -> Void = {}
        /// The header's `Auto:` menu: a step picked, and Settings › Clean.
        var pickSchedule: (ScanSchedule) -> Void = { _ in }
        var scheduleSettings: () -> Void = {}
    }

    let review: BoardReview
    var focus: BoardReviewFocus = .top
    /// The sheets this one was opened from (D154): the crumb under the header names them.
    var trail: [BoardCrumbStep] = []
    /// `Last clean: 17.1 GB freed · 1.1 GB stayed` while the last run's report stands (D84); nil otherwise.
    var lastClean: String?
    /// True while a folder Clean, preview or confirmation holds the folder chip's `×` off (FS8).
    var folderLocked = false
    /// What macOS says of Full Disk Access now, for the unread line.
    var access = UnreadAccess.unknown
    /// How often TinySift scans by itself, for the header's button; nil hides it (a folder's Smart Clean has no schedule).
    var schedule: ScanSchedule?
    /// The items of a group, read only for the one open row (D80); nil for a group the Review panel does not know.
    var items: (String) -> BoardReviewItems? = { _ in nil }
    /// The selection, for the items' ticks.
    var ticked: Set<String> = []
    var actions = Actions()
    @State private var target: String?
    /// The list keeps the group being checked in view until the person scrolls it themselves (D280).
    @State private var follows = true
    /// The one group open at a time (D80): a link to a group opens the sheet with it open (D79).
    @State private var open: String?
    /// `Show N more` pressed on the open group (D81); opening another group starts at its ten again.
    @State private var expanded = false
    /// The open apps under a list with nothing else in it are shown.
    @State private var showsOpenApps = false
    /// The warning row shows its groups (D255).
    @State private var gapOpen: Bool
    /// The line held under the pointer while the list above it shrinks (`BoardReviewPlaces`); nil once the scroll is set.
    @State private var pin: String?
    /// The group whose items open once the group above it has closed and its row is held in place.
    @State private var pendingOpen: String?
    /// The open group whose items fade out, in place, before it closes for a group below it.
    @State private var fading: String?
    /// Where each line sits in the list's viewport, read without redrawing.
    @State private var places = BoardReviewPlaces()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.boardHold) private var hold

    init(review: BoardReview, focus: BoardReviewFocus = .top, trail: [BoardCrumbStep] = [], lastClean: String? = nil,
         folderLocked: Bool = false, access: UnreadAccess = .unknown, schedule: ScanSchedule? = nil,
         items: @escaping (String) -> BoardReviewItems? = { _ in nil }, ticked: Set<String> = [],
         expanded: Bool = false, gapOpen: Bool = false, actions: Actions = Actions(), ask: ScanAccessAsk? = nil) {
        self.review = review
        self.focus = focus
        self.trail = trail
        self.lastClean = lastClean
        self.folderLocked = folderLocked
        self.access = access
        self.schedule = schedule
        self.items = items
        self.ticked = ticked
        self.actions = actions
        self.ask = ask
        _open = State(initialValue: review.opened(by: focus))
        _expanded = State(initialValue: expanded)
        _gapOpen = State(initialValue: gapOpen)
    }

    /// The first scan's Full Disk Access question, in the body's place while it stands.
    var ask: ScanAccessAsk?

    /// The body stands alone: the question, never scanned, or the first scan.
    private var alone: Bool { ask != nil || review.standsAlone }

    /// D254 to D257, until they are on for release.
    private var summarized: Bool { SmartCleanSummarySwitch.isOn }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            // The one crumb line, under the header of a sheet with no summary (D158), beside the folder scope chip when scoped (D103).
            if !trail.isEmpty || review.folder != nil {
                HStack(spacing: Theme.Space.s3) {
                    if !trail.isEmpty {
                        BoardSheetCrumb(steps: BoardSheetCrumb.trail(trail, back: actions.trailBack), back: { actions.trailBack(1) })
                    }
                    if !trail.isEmpty, review.folder != nil { Spacer(minLength: Theme.Space.s2) }
                    if let folder = review.folder { scopeChip(folder) }
                }
                .padding(.horizontal, BoardLayout.sheetInset).padding(.bottom, Theme.Space.s3)
            }
            // A run's outcome with its Empty Trash and a failure stay in view: Clean must never seem to do nothing.
            if let folderResult = review.folderResult { folderResultLine(folderResult) }
            if let notice = review.notice { noticeLine(notice) }
            if let rescan = review.rescan { SmartCleanRescanLine(line: rescan, share: review.scanShare) }
            // The figure and the warnings scroll away with the list, as the Startup disk sheet's summary does, so no number of them squeezes
            // it (D267). A body with no rows has nothing to scroll.
            if centred {
                aboveList
                BoardSheetCentred { content }
                    .padding(.horizontal, BoardLayout.sheetInset)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    aboveList
                    VStack(alignment: .leading, spacing: 0) { content }
                        .padding(.horizontal, BoardLayout.sheetInset)
                }
                .padding(.bottom, Theme.Space.s4)
                .lookTableScroll(rows: review.rows.count + review.manual.count + review.empty.count + (review.scanList?.rows.count ?? 0),
                                 target: target, anchor: review.scanList == nil ? .top : nil)
                // A finished scan's groups are another list: it starts at its top, with the figure in view.
                .id(review.scanList != nil)
                .onReceive(NotificationCenter.default.publisher(for: NSScrollView.didLiveScrollNotification)) { _ in follows = false }
            }
            if !alone { footer }
        }
        // The list lays out first, then scrolls to where the sheet was opened (More: the groups after the board's four, D29).
        .task(id: focus) {
            target = review.scanList == nil ? review.row(for: focus) : review.scanList?.currentID
            if let id = review.opened(by: focus), id != open { disclose(id) }
        }
        .onChange(of: review.scanList?.currentID) { _, id in
            if follows, let id { target = id }
        }
        .onChange(of: review.scanList != nil) { _, listed in
            follows = listed
            if !listed { target = nil }
        }
    }

    /// The figure and what the sheet has to say, over the list.
    @ViewBuilder private var aboveList: some View {
        if summarized, let summary = review.summary {
            BoardReviewSummaryView(summary: summary)
                .padding(.horizontal, BoardLayout.sheetInset).padding(.bottom, Theme.Space.s3)
                .opacity(review.rescan == nil ? 1 : Theme.Look.Board.dimmedFigure)
        }
        if let lastClean { lastCleanLine(lastClean) }
        if summarized, let gap = review.gap {
            BoardReviewGapRow(gap: gap, access: access, locked: review.locked, open: gapOpens, disclose: discloseGap,
                              allow: actions.allowAccess, scanAgain: actions.scanAgain)
                .padding(.horizontal, BoardLayout.sheetInset).padding(.bottom, gapOpens ? 0 : BoardLayout.sheetRowGap)
        }
        if !summarized {
            BoardUnreadNotice(names: review.unread, access: access, allow: actions.allowAccess)
            if let held = review.heldLine { heldLine(held) }
        }
    }

    /// D103: `~/Projects ×`, whose × returns the Review sheet to the whole Mac without scanning.
    private func scopeChip(_ folder: String) -> some View {
        HStack(spacing: Theme.Space.s1) {
            Image(systemName: "folder").font(.icon(.micro)).foregroundStyle(Theme.Look.Board.caption).accessibilityHidden(true)
            Text(verbatim: folder).font(.scaled(.body, .value)).foregroundStyle(Theme.Look.Board.value)
                .lineLimit(1).truncationMode(.middle).mayCutOff()
            Button(action: actions.leaveFolder) {
                Image(systemName: "xmark").font(.icon(.micro, .value))
                    .foregroundStyle(folderLocked ? Theme.Look.Board.caption : Theme.Look.Board.label)
                    .frame(width: Theme.Space.s4, height: Theme.Space.s4)
            }
            .buttonStyle(.handPlain)
            .disabled(folderLocked)
            .help(FolderScopeCopy.clearHelp)
            .accessibilityLabel("Leave \(folder)")
        }
        .padding(.leading, Theme.Space.s3).padding(.trailing, Theme.Space.s2)
        .frame(height: BoardLayout.sheetChip)
        .background(Theme.Look.Board.button, in: Capsule())
    }

    private func folderResultLine(_ result: BoardReview.FolderResult) -> some View {
        let buttons = result.offersEmptyTrash ? [BoardToolResult.Action(title: "Empty Trash…", run: actions.emptyTrash)] : []
        return BoardToolResult(mark: result.warning ? .warning : .symbol("checkmark"), title: result.title, detail: result.detail,
                               actions: buttons)
    }

    // MARK: Header

    private var header: some View {
        BoardSheetHeading(title: BoardReview.title) {
            // A caption, not a figure: SF Pro, never rounded numerals (build line (9)).
            let scanned = summarized ? review.caption : review.releasedCaption
            if let caption = !alone ? scanned : ask == nil ? review.aloneCaption : review.body == .never ? BoardTools.notScannedYet : scanned {
                Text(WaitingCopy.caption(caption, queued: hold?.queued == true && !waitsInBody)).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1)
            }
        } buttons: {
            if let schedule, !alone {
                BoardScheduleButton(schedule: schedule, pick: actions.pickSchedule, settings: actions.scheduleSettings)
            }
            if alone {
                EmptyView()
            } else if review.scanning {
                BoardSheetButton(title: BoardReview.stop, action: actions.stop).help("Stop the scan")
            } else if review.body != .never && review.body != .kept {
                // A kept scan's Scan Again is its footer's one button.
                BoardScanAgainButton(title: BoardReview.scanAgain, held: review.locked, help: "Scan every place again", scan: actions.scanAgain)
            }
            BoardSheetButton(symbol: "xmark", label: "Close", action: actions.close)
                .keyboardShortcut(.cancelAction)
                .help("Close")
        }
    }

    /// The held line stays (spec "Running and busy"): `Quit Slack to scan Chat & Streaming.`, its Quit when every app is one, Scan Again.
    private func heldLine(_ text: String) -> some View {
        HStack(spacing: Theme.Space.s2) {
            Image(systemName: Severity.warning.symbol).font(.icon(.micro)).foregroundStyle(Theme.Look.Board.warning)
                .accessibilityHidden(true)
            Text(text).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.label).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Theme.Space.s2)
            SmartCleanHeldQuitButton(processes: review.heldProcesses, names: review.heldApps, blockedReason: review.locked,
                                     rescan: actions.scanAgain)
            BoardSheetButton(title: SmartCleanManual.scanAgainTitle, action: actions.scanAgain).disabled(review.locked != nil)
        }
        .padding(.horizontal, BoardLayout.sheetInset)
        .padding(.bottom, Theme.Space.s3)
    }

    /// The last run's figures with the way back to its Result sheet, so a sheet closed by Esc loses none of Stayed's actions (D84).
    private func lastCleanLine(_ text: String) -> some View {
        HStack(spacing: Theme.Space.s2) {
            Text(text).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.label).numerals().fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: Theme.Space.s2)
            BoardSheetButton(title: BoardResult.showResult, action: actions.showResult)
        }
        .padding(.horizontal, BoardLayout.sheetInset)
        .padding(.bottom, Theme.Space.s3)
        .accessibilityElement(children: .contain)
    }

    /// Why the last scan, preview or Clean failed, in the app's words, as Smart Clean's page says it.
    private func noticeLine(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
            Image(systemName: Severity.warning.symbol).font(.icon(.micro)).foregroundStyle(Theme.Look.Board.warning)
                .accessibilityHidden(true)
            Text(text).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.label).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, BoardLayout.sheetInset)
        .padding(.bottom, Theme.Space.s3)
        .accessibilityElement(children: .combine)
    }

    // MARK: List

    /// Nothing to scroll: a scan, a sheet never scanned, or a scan that found nothing and leaves no line to list.
    private var centred: Bool {
        if alone { return true }
        // A warning row that opens keeps the list's scroll while closed too, so its chevron keeps its place and its focus.
        if summarized, review.gap?.heldOnly == false { return false }
        switch review.body {
        case .scanning: return review.scanList == nil
        case .never: return true
        case .nothing: return review.listedApps.isEmpty && review.manual.isEmpty && review.empty.isEmpty && review.emptySections.isEmpty
        case .groups, .kept: return false
        }
    }

    @ViewBuilder private var content: some View {
        if gapOpens, let gap = review.gap {
            BoardReviewGapGroups(groups: gap.groups, locked: review.locked, scanAgain: actions.scanAgain)
                .padding(.bottom, BoardLayout.sheetRowGap)
        }
        if alone { aloneBody } else { listBody }
    }

    /// The broom, one title, one line and what to press, in the middle of the sheet: the question, `Scan this Mac`, or the scan with Stop.
    @ViewBuilder private var aloneBody: some View {
        VStack(spacing: Theme.Space.s2) {
            BroomGlyph(icon: .large).foregroundStyle(Theme.Look.Board.value).accessibilityHidden(true)
                .padding(.bottom, Theme.Space.s2)
            if let ask {
                aloneWords(PermissionKind.fullDiskAccess.title, PermissionCopy.sheetScanAsk)
                HStack(spacing: Theme.Space.s2) {
                    BoardSheetButton(title: PermissionCopy.scanWithoutIt, action: ask.scanWithout)
                        .disabled(review.locked != nil)
                        .help(review.locked ?? "")
                        .accessibilityHint(review.locked ?? PermissionCopy.scanWithoutItHint)
                    BoardActionButton(title: PermissionCopy.allowFullDisk, action: ask.allow)
                }
                .padding(.top, Theme.Space.s3)
            } else if review.body == .scanning {
                aloneWords(review.scanTitle, review.scan?.count ?? CleanStageCopy.scanningCaption)
                BoardBar(share: review.scanShare).frame(width: BoardLayout.sheetScanBar).padding(.top, Theme.Space.s3)
                    .accessibilityHidden(true)
                BoardSheetButton(title: BoardReview.stop, action: actions.stop).help("Stop the scan").padding(.top, Theme.Space.s3)
            } else {
                aloneWords(CleanStageCopy.idleTitle, SmartCleanPlaces.idleLine)
                BoardActionButton(title: CleanStageCopy.idleTitle, action: actions.scanAgain).disabled(review.locked != nil)
                    .help(review.locked ?? "")
                    .padding(.top, Theme.Space.s3)
            }
            // This body has no footer to say why a button is off (D152).
            if review.body != .scanning, let locked = review.locked {
                Text(locked).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private func aloneWords(_ title: String, _ line: String) -> some View {
        Text(title).font(.scaled(.title, .title)).foregroundStyle(Theme.Look.Board.value).lineLimit(1).mayCutOff()
            .accessibilityAddTraits(.isHeader)
        Text(line).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.label).numerals().multilineTextAlignment(.center)
    }

    @ViewBuilder private var listBody: some View {
        switch review.body {
        case .groups, .kept:
            groups.opacity(review.rescan == nil ? 1 : Theme.Look.Board.dimmedFigure)
            openApps.opacity(review.rescan == nil ? 1 : Theme.Look.Board.dimmedFigure)
            leftovers.opacity(review.rescan == nil ? 1 : Theme.Look.Board.dimmedFigure)
        case .scanning:
            if let list = review.scanList {
                SmartCleanScanListView(list: list, line: review.scan, share: review.scanShare)
            } else {
                scanningBody
            }
        case .nothing:
            if summarized, review.gap != nil {
                message(BoardReviewGap.nothingInTheRest)
            } else {
                message(review.folder != nil ? FolderScopeCopy.emptyTitle : BoardClean.nothing)
            }
            openApps
            leftovers
        case .never:
            message(review.subtitle)
        }
    }

    private var groups: some View {
        ScrollViewReader { proxy in
            groupRows
                // In the same update as the change that shrinks the list above it: the line goes back to where it was on screen.
                .onChange(of: pin) { _, id in
                    guard let id else { return }
                    if let anchor = places.anchor(for: id) { proxy.scrollTo(id, anchor: anchor) }
                    pin = nil
                }
        }
    }

    private var groupRows: some View {
        VStack(alignment: .leading, spacing: BoardLayout.sheetRowGap) {
            if let check = review.allCheck { selectAll(check) }
            if let sections = review.sections {
                if let ready = sections.ready { foundSection(ready, openApps: nil) }
                if let rest = sections.rest { foundSection(rest, openApps: sections.openApps) }
            } else {
                ForEach(review.rows) { groupRow($0) }
            }
        }
    }

    /// `Ready to clean` or `Also found, not selected` with its total, over its groups.
    @ViewBuilder private func foundSection(_ section: FoundMoreSections.Section, openApps: FoundMoreSections.OpenApps?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s3) {
            sectionLabel(section.title)
            Spacer(minLength: Theme.Space.s3)
            Text(section.total).font(.scaled(.caption, .value)).foregroundStyle(Theme.Look.Board.caption).numerals().lineLimit(1)
                .padding(.trailing, BoardLayout.sheetRowInset + BoardLayout.rowButton + Theme.Space.s3)
        }
        .accessibilityElement(children: .combine)
        ForEach(section.lines) { line in
            switch line {
            case .group(let id):
                if let row = review.rows.first(where: { $0.id == id }) { groupRow(row) }
            case .openApps:
                if let openApps { openAppsRow(openApps) }
            }
        }
    }

    /// What open apps hold back, in one quiet line with no box; its Show lists them, each with what can be done about it.
    private func openAppsRow(_ apps: FoundMoreSections.OpenApps) -> some View {
        // A Quit or Stop under way keeps its row, with its Cancel.
        let shown = showsOpenApps || review.adding != nil
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Theme.Space.s3) {
                Color.clear.frame(width: LookTickBox.side, height: 1).accessibilityHidden(true)
                Image(systemName: FoundMoreSections.OpenApps.symbol).font(.icon(.small, .value)).foregroundStyle(Theme.Look.Board.value)
                    .frame(width: BoardLayout.glyph, height: BoardLayout.glyph).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(FoundMoreSections.OpenApps.title).font(.scaled(.label, .value)).foregroundStyle(Theme.Look.Board.value).lineLimit(1)
                    // The apps' names may be any length.
                    Text(apps.about).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1).mayCutOff().help(apps.about)
                }
                Spacer(minLength: Theme.Space.s3)
                Text(apps.figure).font(.scaled(.label, .value)).foregroundStyle(Theme.Look.Board.caption).numerals().lineLimit(1).fixedSize()
                BoardRowButton(title: shown ? "Hide" : "Show") { showsOpenApps.toggle() }.disabled(review.adding != nil)
                    .accessibilityLabel(shown ? "Hide the open apps" : "Show the open apps")
            }
            .padding(.horizontal, BoardLayout.sheetRowInset).frame(minHeight: BoardLayout.sheetRow)
            if shown {
                ForEach(review.openApps) { app in
                    Rectangle().fill(Theme.Look.Board.sheetRim).frame(height: 1).accessibilityHidden(true)
                        .padding(.horizontal, BoardLayout.sheetRowInset)
                    SmartCleanHeldLineView(line: app.line, locked: review.locked ?? review.adding) { actions.held(app.line) }
                }
            }
        }
        .background(Theme.Look.Board.row, in: RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius))
        .accessibilityElement(children: .contain)
    }

    private func groupRow(_ row: BoardReview.Row) -> some View {
        // Only the open group's items are built: the model walks every candidate of the group.
        let opened = open == row.id ? items(row.id) : nil
        return BoardReviewRowView(row: row, locked: review.locked, adding: review.adding,
                                  sandboxed: actions.sandboxed, open: opened != nil, faded: fading == row.id, places: places,
                                  tick: { if row.opensToTick { disclose(row.id) } else { actions.tick(row.id) } },
                                  disclose: row.discloses ? { disclose(row.id) } : nil) {
            if let opened {
                BoardReviewItemsList(items: opened, ticked: ticked, locked: review.locked, expanded: $expanded, tick: actions.tickItem,
                                     tickPart: actions.tickPart, places: places, motion: motion,
                                     showFewer: { pin = BoardReviewPlaces.moreID(row.id) })
            }
        }
        .id(row.id)
    }

    /// Select all (B12, 0.16.4's tick-all) heading the groups, drawn as the Duplicates sheet's: its box in the rows' tick column, a click
    /// or Space ticks every group as its own box does, or clears them all when that is done (`BoardReview.tickAll`). Locked as the rows' ticks are
    /// (`SmartCleanRefreshTick`), not disabled as the Duplicates line is: it keeps its focus and says why in its tooltip and hint.
    private func selectAll(_ check: ListCheck) -> some View {
        let locked = review.locked
        return HStack(spacing: Theme.Space.s3) {
            LookTickBox(mark: check.tickMark).opacity(locked != nil ? SmartCleanRefreshTableLayout.lockedOpacity : 1)
            Text(BoardReview.selectAll).font(.scaled(.body, .value))
                .foregroundStyle(locked == nil ? Theme.Look.Board.value : Theme.Look.Board.caption).lineLimit(1)
        }
        .padding(.horizontal, BoardLayout.sheetRowInset)
        .padding(.top, Theme.Space.s2)
        .frame(minHeight: BoardLayout.sheetItemMore, alignment: .leading)
        .contentShape(Rectangle())
        .statsActivatable(cornerRadius: Theme.Look.Board.rowRadius) { if locked == nil { actions.tickAll() } }
        .help(locked ?? "")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(BoardReview.selectAllSpoken)
        .accessibilityValue(check.spoken)
        .accessibilityHint(locked ?? "")
        .accessibilityAddTraits(.isButton)
    }

    /// One group open at a time (D80): opening another closes the one open, and a group opens at its ten largest again (D81).
    /// Opening or closing a group: its items slide open below its line, or away, within `base`; at once under Reduce Motion.
    private func disclose(_ id: String) {
        let before = open
        pendingOpen = nil
        fading = nil
        // A group open above the one opening takes its items with it as it closes, which would slide the list up under the pointer.
        // Its items fade out in place within `quick`, nothing moving; then it closes at once with the clicked line held where it is on
        // screen, and only the new items open, below the line: the clicked line never moves (owner, 2026-12-17).
        if before != id, let before, let above = review.rows.firstIndex(where: { $0.id == before }),
           let here = review.rows.firstIndex(where: { $0.id == id }), above < here {
            pendingOpen = id
            // Under Reduce Motion the fade and its wait go (DESIGN.md: at once); the close, the held line and the open stay.
            let fades = !reduceMotion
            if fades { withAnimation(Theme.Motion.quick) { fading = before } }
            Task { @MainActor in
                if fades { try? await Task.sleep(for: .milliseconds(200)) }
                guard pendingOpen == id, open == before else { return }
                var still = Transaction()
                still.disablesAnimations = true
                withTransaction(still) {
                    expanded = false
                    open = nil
                    fading = nil
                    pin = BoardReviewPlaces.lineID(id)
                }
                // A frame later, so the close and the held scroll are drawn before the items start to open.
                try? await Task.sleep(for: .milliseconds(30))
                guard pendingOpen == id, open == nil else { return }
                pendingOpen = nil
                withAnimation(motion) { open = id }
            }
            return
        }
        withAnimation(motion) {
            expanded = false
            open = before == id ? nil : id
        }
    }

    /// The warning row shows its groups now.
    private var gapOpens: Bool { summarized && gapOpen && review.gap?.heldOnly == false }

    /// The warning row's groups open under it, at the head of the list; the row stays under the pointer.
    private func discloseGap() {
        withAnimation(motion) { gapOpen.toggle() }
    }

    /// The items' motion: `base`, none under Reduce Motion.
    private var motion: Animation? { reduceMotion ? nil : Theme.Motion.base }

    /// What open apps hold, when nothing else was found: the confirmation's one line, its Show listing them.
    @ViewBuilder private var openApps: some View {
        if !review.listedApps.isEmpty {
            // A Quit or Stop under way keeps its row, with its Cancel.
            let shown = showsOpenApps || review.adding != nil
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: Theme.Space.s3) {
                    Text(SmartCleanHeldCaches.skipped(review.listedApps) ?? review.adding ?? "").font(.scaled(.body))
                        .foregroundStyle(Theme.Look.Board.label).numerals()
                    Spacer(minLength: Theme.Space.s3)
                    BoardRowButton(title: shown ? "Hide" : "Show") { showsOpenApps.toggle() }.disabled(review.adding != nil)
                        .accessibilityLabel(shown ? "Hide the open apps" : "Show the open apps")
                }
                .padding(.horizontal, BoardLayout.sheetRowInset).frame(minHeight: BoardLayout.sheetItemRow)
                if shown {
                    ForEach(review.listedApps) { app in
                        Rectangle().fill(Theme.Look.Board.sheetRim).frame(height: 1).accessibilityHidden(true)
                            .padding(.horizontal, BoardLayout.sheetRowInset)
                        SmartCleanHeldLineView(line: app.line, locked: review.locked ?? review.adding) { actions.held(app.line) }
                    }
                }
            }
            .background(Theme.Look.Board.row, in: RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius))
            .padding(.top, BoardLayout.sheetRowGap)
        }
    }

    /// What TinySift cannot remove (report-only, beside the groups), then the groups a scan found nothing to clean in.
    @ViewBuilder private var leftovers: some View {
        // Each section keeps the rows' gap above its label.
        if !review.manual.isEmpty {
            VStack(alignment: .leading, spacing: BoardLayout.sheetRowGap) {
                sectionLabel(SmartCleanManual.title)
                ForEach(review.manual) { line in
                    if summarized {
                        BoardReviewLockedRow(line: line, action: { actions.manual(line) })
                    } else {
                        BoardReviewManualRow(line: line, action: { actions.manual(line) })
                    }
                }
            }
            .padding(.top, BoardLayout.sheetRowGap)
        }
        if summarized {
            ForEach(review.emptySections) { section in
                VStack(alignment: .leading, spacing: 0) {
                    // A scan that found nothing says so over the grid already.
                    if review.body != .nothing || section.reason != .nothing { sectionLabel(section.title) }
                    BoardReviewEmptyGrid(groups: section.groups)
                }
                .padding(.top, BoardLayout.sheetRowGap)
            }
        } else if !review.empty.isEmpty {
            VStack(alignment: .leading, spacing: BoardLayout.sheetRowGap) {
                sectionLabel(BoardReview.nothingToClean)
                ForEach(review.empty) { row in
                    BoardReviewEmptyRow(row: row)
                }
            }
            .padding(.top, BoardLayout.sheetRowGap)
        }
    }

    /// A quiet label over a section of the list.
    private func sectionLabel(_ text: String) -> some View {
        Text(text).font(.scaled(.caption, .value)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1)
            .padding(.top, Theme.Space.s4).padding(.bottom, Theme.Space.s1).padding(.leading, BoardLayout.sheetRowInset)
            .accessibilityAddTraits(.isHeader)
    }

    private func message(_ text: String) -> some View {
        Text(text).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.label)
            .frame(maxWidth: .infinity)
            .padding(.vertical, Theme.Space.s6)
    }

    /// The scan as Smart Clean's tile draws it (D153): its words and count, then its white bar of places checked, in place of a spinner.
    private var scanningBody: some View {
        VStack(spacing: Theme.Space.s2) {
            Text(review.scanWords).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.label).lineLimit(1).mayCutOff()
            BoardBar(share: review.scanShare).frame(width: BoardLayout.sheetScanBar)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, Theme.Space.s6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(review.scanWords)
    }

    // MARK: Footer

    /// The sheet has no list and its scan waits: `BoardSheetCentred` draws the waiting body.
    private var waitsInBody: Bool { centred && hold?.waits == true }

    /// The job the footer's button waits for; nil while that button can act.
    private var footerHold: BoardHold? {
        guard let hold else { return nil }
        return switch review.body {
        // With nothing selected the job is not what holds Clean, unless Scan Again waits for it too.
        case .groups where review.footerWords == BoardReview.nothingSelected && !hold.holdsScan: nil
        case .groups: !review.canClean || review.cleanHeld != nil ? hold : nil
        case .kept: hold.waits ? hold : nil
        case .never, .scanning, .nothing: nil
        }
    }

    /// The selection's parts in the confirmation's words (D55), then Clean, which opens the confirmation and never cleans by itself.
    private var footer: some View {
        let held = footerHold
        return HStack(spacing: Theme.Space.s4) {
            if review.adding != nil, held?.job == nil { ProgressView().controlSize(.small).accessibilityHidden(true) }
            // A held control's reason in words, in the split's place (D152); its tooltip stays.
            // Plain digits: the words are a sentence (`Wait for Large Files to finish.`) as often as a split (build line (9)).
            // A job elsewhere takes the words' place, with its count and the way to it.
            if let job = held?.job {
                BoardHeldLine(job: job)
            } else if !waitsInBody {
                Text(summarized ? review.countWords : review.footerWords).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.label)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: Theme.Space.s4)
            if review.adding != nil {
                BoardSheetButton(title: "Cancel", action: actions.cancelHeld).help("Stop waiting for the app")
            }
            if let held { BoardHeldButton(hold: held) }
            switch review.body {
            // The waiting body holds the job, the way to it and the scan's button.
            case .never where waitsInBody:
                EmptyView()
            case .kept where held != nil:
                if let held { BoardHeldScanButton(hold: held) }
            case .groups:
                BoardActionButton(title: review.cleanTitle, action: actions.clean)
                    .disabled(!review.canClean || review.cleanHeld != nil)
                    .help(review.cleanHeld ?? (review.canClean ? "Review what Clean takes before anything moves" : "Select a group to clean it"))
            case .kept:
                BoardActionButton(title: BoardReview.scanAgain, action: actions.scanAgain).disabled(review.locked != nil)
                    .keyboardShortcut("r", modifiers: .command)
            case .never:
                // A first scan that failed, or the sheet reached before any scan: the tile's own start, which asks for Full Disk Access
                // where it must.
                BoardActionButton(title: review.folder != nil ? FolderScopeCopy.idleTitle : CleanStageCopy.idleTitle,
                                  action: actions.scanAgain).disabled(review.locked != nil)
            case .scanning where review.scanList != nil:
                BoardActionButton(title: review.cleanTitle, action: {}).disabled(true).help(CleanCopy.waitForScan)
            case .scanning, .nothing:
                EmptyView()
            }
        }
        // No button while a scan runs or nothing was found: the footer keeps a button's height, so its rim does not move.
        .frame(minHeight: BoardLayout.sheetButton)
        .padding(.horizontal, BoardLayout.sheetInset)
        .padding(.vertical, Theme.Space.s4)
        .overlay(alignment: .top) { Rectangle().fill(Theme.Look.Board.sheetRim).frame(height: 1) }
    }
}

/// Smart Clean's line for folders its scan could not read (release 0.17 T3), on the Review and Result sheets: which groups, and
/// `Allow Full Disk Access` while macOS does not grant it. Nothing when the scan read everything.
struct BoardUnreadNotice: View {
    let names: [String]
    let access: UnreadAccess
    let allow: () -> Void

    var body: some View {
        if let text = SmartCleanUnread.text(names, access: access) {
            BoardToolNotice(text: text) {
                if access.offersReview { BoardSheetButton(title: PermissionCopy.allowFullDisk, action: allow).help(PermissionCopy.reviewHelp) }
            }
        }
    }
}

/// One group (render "Sift — Review Sheet"): its tick, symbol, name and safety pill, its figure (`7.3 of 12.1 GB` when
/// partly ticked), and the button that opens its items inside the row (D80; render "TinySift — Review Sheet — App Caches"). A kept scan's
/// row has no tick and nothing to open.
private struct BoardReviewRowView<Items: View>: View {
    let row: BoardReview.Row
    let locked: String?
    /// An app closes for Clean: this row's button waits.
    let adding: String?
    let sandboxed: (SandboxedAppsLine) -> Void
    let open: Bool
    /// Its items fade out in place before the group closes for one below it.
    let faded: Bool
    let places: BoardReviewPlaces
    let tick: () -> Void
    /// Opens or closes the items; nil when the row has none to show.
    let disclose: (() -> Void)?
    @ViewBuilder let items: () -> Items

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            line.boardReviewPlace(BoardReviewPlaces.lineID(row.id), in: places)
            ForEach(row.locked) { cache in
                Rectangle().fill(Theme.Look.Board.sheetRim).frame(height: 1).accessibilityHidden(true)
                    .padding(.leading, BoardLayout.sheetRowInset + LookTickBox.side + Theme.Space.s3).padding(.trailing, BoardLayout.sheetRowInset)
                SmartCleanLockedLineView(line: cache)
            }
            if let sandboxed = row.sandboxed {
                Rectangle().fill(Theme.Look.Board.sheetRim).frame(height: 1).accessibilityHidden(true)
                    .padding(.leading, BoardLayout.sheetRowInset + LookTickBox.side + Theme.Space.s3).padding(.trailing, BoardLayout.sheetRowInset)
                SandboxedAppsLineView(line: sandboxed, locked: locked ?? adding) { self.sandboxed(sandboxed) }
            }
            if open {
                VStack(alignment: .leading, spacing: 0) {
                    Rectangle().fill(Theme.Look.Board.sheetRim).frame(height: 1).accessibilityHidden(true)
                    items()
                }
                .opacity(faded ? 0 : 1)
                .transition(.opacity)
            }
        }
        .clipped()
        .background(Theme.Look.Board.row, in: RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius))
        .accessibilityElement(children: .contain)
        .accessibilityLabel([row.name, row.pill].joined(separator: ", "))
    }

    private var line: some View {
        HStack(spacing: Theme.Space.s3) {
            if let check = row.check {
                SmartCleanRefreshTick(check: check, label: "Clean \(row.name)", locked: locked != nil || row.heldOnly,
                                      lockedReason: row.heldOnly && locked == nil ? row.heldOnlyReason : CleanReviewPanelModel.lockedReason,
                                      hint: row.opensToTick ? Self.discloseLabel(open: open, name: row.name) : "", action: tick)
            }
            Image(systemName: row.symbol).font(.icon(.small, .value)).foregroundStyle(Theme.Look.Board.value)
                .frame(width: BoardLayout.glyph, height: BoardLayout.glyph).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Theme.Space.s2) {
                    Text(row.name).font(.scaled(.label, .value)).foregroundStyle(Theme.Look.Board.value).lineLimit(1).layoutPriority(1)
                    Text(row.pill).font(.scaled(.caption)).foregroundStyle(row.pillWarns ? Theme.Look.Board.danger : Theme.Look.Board.caption)
                        .lineLimit(1)
                }
                if let inUse = row.inUse {
                    Text(inUse).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.warning).lineLimit(1).mayCutOff()
                } else if let about = row.about {
                    Text(about).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1).mayCutOff().help(about)
                }
            }
            Spacer(minLength: Theme.Space.s3)
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s1) {
                Text(row.figure).font(.scaled(.label, .value))
                    .foregroundStyle(row.quiet ? Theme.Look.Board.caption : Theme.Look.Board.value)
                if let of = row.of { Text(of).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.caption) }
            }
            .numerals().lineLimit(1).fixedSize()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel([row.figureSpoken, row.of].compactMap { $0 }.joined(separator: " "))
            if let disclose {
                // A button with the group's name and its state for VoiceOver, never a drawn glyph alone (build line (3)).
                BoardSheetButton(symbol: open ? "chevron.down" : "chevron.right", label: Self.discloseLabel(open: open, name: row.name),
                                 size: BoardLayout.rowButton, action: disclose)
                    .help(Self.discloseLabel(open: open, name: row.name))
                    .accessibilityValue(open ? "expanded" : "collapsed")
            } else {
                // Keeps the figures' right edge where the items' sizes end.
                Color.clear.frame(width: BoardLayout.rowButton, height: 1)
            }
        }
        .padding(.horizontal, BoardLayout.sheetRowInset)
        .frame(minHeight: BoardLayout.sheetRow)
    }

    /// `Show items in App Caches` closed, `Hide items in App Caches` open.
    static func discloseLabel(open: Bool, name: String) -> String { "\(open ? "Hide" : "Show") items in \(name)" }
}

/// What TinySift found and cannot remove: a size, no tick, its one action (`Get Xcode…`, `Copy Command`).
private struct BoardReviewManualRow: View {
    let line: SmartCleanManualLine
    let action: () -> Void

    var body: some View {
        HStack(spacing: Theme.Space.s3) {
            // The groups' tick and symbol columns, empty: the words start where the groups' names do.
            Color.clear.frame(width: LookTickBox.side + Theme.Space.s3 + BoardLayout.glyph, height: 1)
            VStack(alignment: .leading, spacing: 2) {
                Text(line.lead).font(.scaled(.label, .value)).foregroundStyle(Theme.Look.Board.value).numerals().lineLimit(1)
                Text(line.sentence).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: Theme.Space.s3)
            BoardSheetButton(title: line.actionTitle, action: action)
        }
        .padding(.horizontal, BoardLayout.sheetRowInset)
        .padding(.vertical, Theme.Space.s2)
        .frame(minHeight: BoardLayout.sheetRow)
        .background(Theme.Look.Board.row, in: RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(line.spoken)
    }
}

/// A group the scan found nothing to clean in: its name and why, dimmed.
private struct BoardReviewEmptyRow: View {
    let row: SmartCleanEmptyRow

    var body: some View {
        HStack(spacing: Theme.Space.s3) {
            // The groups' columns: the tick's room, the symbol under theirs, and the chevron's room, so the reason ends where the figures do.
            Color.clear.frame(width: LookTickBox.side, height: 1)
            Image(systemName: SmartCleanGroupSymbol.of(row.id)).font(.icon(.small)).foregroundStyle(Theme.Look.Board.caption)
                .frame(width: BoardLayout.glyph, height: BoardLayout.glyph).accessibilityHidden(true)
            Text(row.name).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.label).lineLimit(1)
            Spacer(minLength: Theme.Space.s3)
            Text(row.reason).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1)
            Color.clear.frame(width: BoardLayout.rowButton, height: 1)
        }
        .padding(.horizontal, BoardLayout.sheetRowInset)
        .frame(minHeight: BoardLayout.sheetRow)
        .accessibilityElement(children: .combine)
    }
}

/// The sheet on the window's state: the whole home's `CleanState`, or a folder's while `smartCleanFolder` is active (D103). Its ticks
/// are the selection, Clean through the app's one confirmation. A whole-home confirmed run closes the sheet and shows on Smart Clean's
/// tile; its Result sheet opens by itself when it ends (D70). A folder Clean stays in place so the Smart Clean tile keeps the whole Mac's
/// result (D103).
struct BoardReviewSheetHost: View {
    let state: AppState
    let focus: BoardReviewFocus
    /// The open group's Review panel model, kept between renders while that group stays open and the scan, Kept rules and what a
    /// run removed stay the same (building it walks every candidate).
    @State private var panels = CleanReviewPanelCache()
    /// UR-M1: the `Always keep this path?` dialog an item's `Always keep…` opens, over the board as Smart Clean's page hosts it.
    @State private var protectionPanel = ProtectionPanel.none
    @FocusState private var protectionFocus: ProtectionFocus?
    @Environment(\.alertMonitor) private var alerts
    /// How often that dialog has closed: the item that opened it takes the keys back each time (`keepDialogClosures`).
    @State private var keepDialogClosures = 0
    /// Stop stands where Scan Again was: a double-click on Scan Again must not stop the scan it started.
    @State private var stopGuard = StopClickGuard()
    /// The held line at work (`SmartCleanHeldCaches`): it goes on, and shows again, when the sheet is closed and opened.
    private var heldFlow: SmartCleanHeldFlow { state.heldFlow }

    var body: some View {
        let folder = state.smartCleanFolder
        let activeClean = folder?.clean ?? state.clean
        TimelineView(.periodic(from: .now, by: 60)) { context in
            let review = BoardReview.make(clean: activeClean, busy: state.actions.isRunning, now: context.date,
                                          folder: folder?.display,
                                          heldLine: { heldFlow.line($0, running: state.groups) }, adding: folder == nil ? heldFlow.adding : nil,
                                          containersReadable: UnreadAccess(state.permissions.observation(.fullDiskAccess)) == .observed,
                                          queues: folder == nil && state.scanJob(for: .clean) != nil)
            let heldTools = review.openApps.map(\.line).filter { $0.action != .quit }.map(\.id)
            BoardSheetFrame(close: close) {
                BoardReviewSheetView(review: review, focus: folder == nil ? focus : .top, trail: state.boardCrumb(now: context.date),
                                     lastClean: folder == nil ? state.boardResult(now: context.date)?.lastClean : nil,
                                     folderLocked: folder?.clean.holdsFolderPage == true,
                                     access: UnreadAccess(state.permissions.observation(.fullDiskAccess)),
                                     schedule: folder == nil ? state.settings.scanSchedule : nil, items: { items($0, in: activeClean) },
                                     ticked: activeClean.selection, actions: actions(folder: folder, clean: activeClean),
                                     ask: folder == nil ? ask : nil)
                    .boardHold(state.boardHold(for: .clean, ask: folder == nil ? ask : nil))
                    // Each state draws its own sheet: opened groups and scroll never carry between a folder and the whole Mac.
                    .id(ObjectIdentifier(activeClean))
            }
            // The gap row's Quit asks about the apps running now, through the app's one confirmation (UR-M3).
            .environment(\.smartCleanHeldQuit, SmartCleanHeldQuit(groups: { state.groups }, actions: state.actions))
            .environment(\.openKeepPath) { protectionPanel = .keep(candidateID: $0) }
            .environment(\.keepDialogClosures, keepDialogClosures)
            .onChange(of: protectionPanel) { _, now in
                // After the sheet is enabled again (`ProtectionPanelHost`), or the focus request lands on a disabled list.
                if now == .none { Task { @MainActor in keepDialogClosures += 1 } }
            }
            .protectionPanels(clean: activeClean, panel: $protectionPanel, focus: $protectionFocus)
            // A build starts and ends while the sheet is open, and an app may close by itself, so each line is read again.
            .task(id: heldTools) {
                while !heldTools.isEmpty, !Task.isCancelled {
                    await heldFlow.readTools(heldTools) { await activeClean.toolState($0) }
                    try? await Task.sleep(for: .seconds(10))
                }
            }
        }
    }

    /// A group's items from the panel's model, kept until the scan, the Kept rules or what a run removed changes.
    private func items(_ cardID: String, in clean: CleanState) -> BoardReviewItems? {
        guard let panel = panels.model(for: clean, cardID: cardID) else { return nil }
        return BoardReviewItems(clean: clean, cardID: cardID, panel: panel)
    }

    private func close() { state.boardSheet = nil }

    /// The first scan's question while it stands in this sheet: `Scan Without It` scans here or, while a job holds the scan, leaves
    /// it to start by itself; `Allow Full Disk Access` keeps the scan.
    private var ask: ScanAccessAsk? {
        guard state.boardAsksInSheet else { return nil }
        return ScanAccessAsk.of(state.permissions, pending: .boardSmartClean, scan: { state.boardScanAnswered() })
    }

    private func actions(folder: SmartCleanFolder?, clean: CleanState) -> BoardReviewSheetView.Actions {
        BoardReviewSheetView.Actions(
            close: close,
            scanAgain: {
                if folder != nil {
                    if clean.scan() != nil { stopGuard.started() }
                } else {
                    // The board's own scan, shown here (`boardScanSmartClean`: it leaves a folder's Smart Clean first and waits for one still
                    // stopping). While the first scan's Full Disk Access question stands, it is asked here.
                    if state.boardScanSmartClean() != nil { stopGuard.started() }
                }
            },
            stop: {
                guard stopGuard.takesStop(interval: NSEvent.doubleClickInterval) else { return }
                SmartCleanRefreshPageRules.stop(clean)
            },
            tick: { SmartCleanRefreshResults.perform(.tick(cardID: $0), in: clean, openReview: { _ in }) },
            tickAll: { BoardReview.tickAll(in: clean) },
            tickItem: { BoardReviewItems.toggle($0, in: clean) },
            tickPart: { BoardReviewItems.toggle($0, in: clean) },
            clean: { state.boardRequestClean() },
            manual: { line in
                switch line.action {
                case .getXcode: NSWorkspace.shared.open(SmartCleanManual.xcodeStoreURL)
                case .copyCommand(let command): SmartCleanManual.copy(command, to: .general)
                }
            },
            // The run's Result sheet in this one's place, which waits behind it for Back (D154).
            showResult: { state.boardFollow(.result) },
            trailBack: { state.boardBack(steps: $0) },
            leaveFolder: { state.leaveSmartCleanFolder() },
            emptyTrash: { state.boardEmptyTrash() },
            held: { state.boardCloseHeld($0, in: clean) },
            cancelHeld: { state.boardCancelHeld(in: clean) },
            sandboxed: { line in
                switch line {
                case .allowAccess: state.permissions.showGuide(.fullDiskAccess)
                // Only what that scan left out: every other result and tick stays.
                case .scan:
                    if clean.scan(categoryIDs: SandboxAndWebCaches.containerIDs) == nil { state.actions.post(BoardNotYet.cannotScan) }
                }
            },
            allowAccess: { state.permissions.showGuide(.fullDiskAccess) },
            pickSchedule: { schedule in
                if let alerts {
                    Task { await alerts.setScanSchedule(schedule) }
                } else {
                    state.settings.scanSchedule = schedule
                }
            },
            scheduleSettings: { state.showSettings(.clean) }
        )
    }
}

/// Where each line of the Review list that a click can shrink the list above sits in the list's viewport: a group's line and its
/// `Show N more`. Read on every layout and scroll into a plain box, so reading it redraws nothing; a change that shrinks the list above
/// a clicked line scrolls the line back to where it was on screen (owner, 2026-12-17).
@MainActor final class BoardReviewPlaces {
    struct Place: Equatable, Sendable {
        /// The line's top, from the viewport's top.
        var y: CGFloat
        var height: CGFloat
        var viewport: CGFloat
    }

    private var places: [String: Place] = [:]

    static func lineID(_ group: String) -> String { "\(group)#line" }
    static func moreID(_ group: String) -> String { "\(group)#more" }

    func record(_ id: String, _ place: Place) { places[id] = place }
    func place(_ id: String) -> Place? { places[id] }

    /// The anchor that puts `id`'s top back where it was read: `scrollTo` lines up the same unit point of the line and of the viewport, so
    /// a top at `y` is the point `y / (viewport - height)` of both. Nil when the line was never read or is taller than the viewport.
    func anchor(for id: String) -> UnitPoint? {
        guard let place = places[id], place.viewport > place.height else { return nil }
        return UnitPoint(x: 0.5, y: min(max(place.y / (place.viewport - place.height), 0), 1))
    }
}

extension View {
    /// A line the list can hold in place: its scroll ID, and where it sits in the viewport, kept in `places`.
    func boardReviewPlace(_ id: String, in places: BoardReviewPlaces) -> some View {
        self.id(id).onGeometryChange(for: BoardReviewPlaces.Place.self) { geometry in
            BoardReviewPlaces.Place(y: geometry.frame(in: .scrollView).minY, height: geometry.size.height,
                                    viewport: geometry.bounds(of: .scrollView)?.height ?? 0)
        } action: { place in
            places.record(id, place)
        }
    }
}

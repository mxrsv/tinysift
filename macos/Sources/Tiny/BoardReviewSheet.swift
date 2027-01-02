import AppKit
import SwiftUI

// The board's Smart Clean Review sheet (spec 2026-12-13-widget-board, D29, D30, D54, D55; render "Sift — Review Sheet"), drawn over the
// dimmed board. `BoardReview` (logic) says what it shows; this file draws it and wires its one Clean.
//
// Public API
//   BoardReviewSheetView(review:focus:actions:)   the header, the held line, the groups (one open with its items, D80), what TinySift
//                                                 cannot remove, and the footer's tick box for every group, its count and Clean
//   BoardReviewSummaryView, BoardReviewGapRow …   its figure, warning row, grid and locked rows (D254 to D257; their own file)
//   BoardReviewSheetHost(state:focus:)            the sheet on the window's live state: ticks are the selection, Clean confirms first

struct BoardReviewSheetView: View {
    struct Actions {
        var close: () -> Void = {}
        var scanAgain: () -> Void = {}
        var stop: () -> Void = {}
        var tick: (String, _ open: Bool) -> Void = { _, _ in }
        /// Select all's click: every group ticked, or all cleared when every one is on (B12).
        var tickAll: () -> Void = {}
        /// One item's tick inside an open group (D80), as the Review panel's.
        var tickItem: (BoardReviewItems.Item) -> Void = { _ in }
        var tickPart: (BoardReviewItems.Part) -> Void = { _ in }
        var clean: () -> Void = {}
        /// The footer's Select after a clean: ticks what comes back by itself (D302).
        var select: (SmartCleanNextStep) -> Void = { _ in }
        var manual: (SmartCleanManualLine) -> Void = { _ in }
        /// Opens the Result sheet of Smart Clean's last run again (D84).
        var showResult: () -> Void = {}
        /// The Projects sheet over this one, which waits behind it for Back.
        var showProjects: () -> Void = {}
        /// Put Back…: the list of what past cleans left in the Trash.
        var pastPutBack: () -> Void = {}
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
        /// A group's menu: `Leave Out of Smart Clean`.
        var leaveOut: (BoardReview.Row) -> Void = { _ in }
        /// Add on the goal's line: ticks what it names (D371).
        var addForGoal: (Set<String>) -> Void = { _ in }
    }

    let review: BoardReview
    var focus: BoardReviewFocus = .top
    /// The sheets this one was opened from (D154): the crumb under the header names them.
    var trail: [BoardCrumbStep] = []
    /// What the last clean did, at the head of the sheet in place of the found figure while its report stands (D302); nil otherwise.
    var cleaned: BoardReviewCleaned?
    /// How far the ticks get to the free space asked for in Search (D371); nil when none was.
    var goal: SpaceGoalStrip?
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
    /// What past cleans left in the Trash, with its Put Back…; nil when nothing can go back.
    var pastCleans: PastCleans?
    var actions = Actions()
    @State private var target: String?
    /// The list keeps the group being checked or cleaned in view until the person scrolls it themselves (D280, D315).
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

    init(review: BoardReview, focus: BoardReviewFocus = .top, trail: [BoardCrumbStep] = [],
         cleaned: BoardReviewCleaned? = nil, pastCleans: PastCleans? = nil, goal: SpaceGoalStrip? = nil, folderLocked: Bool = false, access: UnreadAccess = .unknown, schedule: ScanSchedule? = nil,
         items: @escaping (String) -> BoardReviewItems? = { _ in nil }, ticked: Set<String> = [],
         expanded: Bool = false, gapOpen: Bool = false, actions: Actions = Actions(), ask: ScanAccessAsk? = nil) {
        self.review = review
        self.focus = focus
        self.trail = trail
        self.cleaned = cleaned
        self.pastCleans = pastCleans
        self.goal = goal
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

    /// The clean's figure leads what it left, or an empty list. A scan started by hand drops it; Empty Trash's own scan,
    /// and one that waited for the clean to end, do not.
    private var led: BoardReviewCleaned? { review.body == .groups || review.body == .nothing ? cleaned : nil }

    /// The goal stands over a list with live ticks only: a scan, a clean and its result say their own.
    private var shownGoal: SpaceGoalStrip? { review.body == .groups && !past && led == nil && review.adding == nil ? goal : nil }

    /// `Reaches 36.4 GB of 40 GB free`, what would cover the rest, and Add, which only ticks.
    private func goalLine(_ goal: SpaceGoalStrip) -> some View {
        HStack(spacing: Theme.Space.s3) {
            Image(systemName: goal.mark == .reached ? "checkmark.circle.fill" : "target").font(.icon(.medium))
                .foregroundStyle(goal.mark == .reached ? Theme.Look.Board.cleanable : Theme.Look.Board.value).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(goal.title).font(.scaled(.body, .value)).foregroundStyle(Theme.Look.Board.value).numerals()
                Text(goal.line).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).numerals()
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
            Spacer(minLength: Theme.Space.s3)
            if let add = goal.add, let button = goal.button {
                BoardSheetButton(title: button) { actions.addForGoal(add) }.disabled(review.locked != nil).help(review.locked ?? goal.line)
            }
        }
        .padding(.horizontal, BoardLayout.sheetRowInset).padding(.vertical, Theme.Space.s2)
        .background(Theme.Look.Board.row, in: RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius))
        .padding(.horizontal, BoardLayout.sheetInset).padding(.bottom, Theme.Space.s3)
    }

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
            if !alone, let age = review.lastScanAge {
                BoardLastScanBanner(age: age, held: review.locked) {
                    // A job in the way is said in the footer, with the button that waits for it.
                    if review.footerHold(hold) == nil {
                        BoardScanAgainButton(title: BoardReview.scanAgain, held: review.locked, leads: true, scan: actions.scanAgain)
                    }
                }
                .padding(.horizontal, BoardLayout.sheetInset).padding(.bottom, Theme.Space.s3)
            }
            if let shownGoal { goalLine(shownGoal) }
            if let rescan = review.rescan { SmartCleanRescanLine(line: rescan, share: review.scanShare) }
            // The figure and the warnings scroll away with the list, as the Startup disk sheet's summary does, so no number of them squeezes
            // it (D267). A body with no rows has nothing to scroll.
            if centred {
                aboveList
                BoardSheetCentred(givesWay: review.nextStep == nil) { content }
                    .padding(.horizontal, BoardLayout.sheetInset)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    aboveList
                    VStack(alignment: .leading, spacing: 0) { content }
                        .padding(.horizontal, BoardLayout.sheetInset)
                }
                .padding(.bottom, Theme.Space.s4)
                .lookTableScroll(rows: review.rows.count + review.manual.count + review.emptySections.count + review.workRows,
                                 target: target, anchor: review.workList == nil ? .top : nil, barInInset: true)
                // A finished scan's groups are another list: it starts at its top, with the figure in view.
                .id(review.workList)
                .onReceive(NotificationCenter.default.publisher(for: NSScrollView.didLiveScrollNotification)) { _ in follows = false }
            }
            if !alone, review.lastScanAge == nil || review.footerHold(hold) != nil { footer }
        }
        // The list lays out first, then scrolls to where the sheet was opened (More: the groups after the board's four, D29).
        .task(id: focus) {
            target = review.workList == nil ? review.row(for: focus) : review.workID
            if let id = review.opened(by: focus), id != open { disclose(id) }
        }
        .onChange(of: review.workID) { _, id in
            if follows, let id { target = id }
        }
        .onChange(of: review.workList) { _, list in
            follows = list != nil
            if list == nil { target = nil }
        }
    }

    /// The list is of an earlier scan: one runs over it, or none ran since this launch (D353).
    private var past: Bool { review.rescan != nil || review.lastScanAge != nil }

    /// The figure and what the sheet has to say, over the list.
    @ViewBuilder private var aboveList: some View {
        if let led {
            BoardReviewCleanedView(cleaned: led, left: review.leftToClean, showResult: actions.showResult)
                .padding(.horizontal, BoardLayout.sheetInset).padding(.bottom, Theme.Space.s2)
        } else if let summary = review.summary {
            BoardReviewSummaryView(summary: summary)
                .padding(.horizontal, BoardLayout.sheetInset).padding(.bottom, Theme.Space.s2)
                .opacity(past ? Theme.Look.Board.dimmedFigure : 1)
        }
        if let pastCleans { pastCleansLine(pastCleans) }
        if let gap = review.gap {
            BoardReviewGapRow(gap: gap, access: access, open: gapOpens, disclose: discloseGap, allow: actions.allowAccess)
                .padding(.horizontal, BoardLayout.sheetInset).padding(.bottom, gapOpens ? 0 : BoardLayout.sheetBlockGap)
        }
    }

    /// `In the Trash from past cleans`: what TinySift can still put back, days later too (spec 2026-12-25-smart-clean-put-back).
    private func pastCleansLine(_ past: PastCleans) -> some View {
        HStack(spacing: Theme.Space.s3) {
            VStack(alignment: .leading, spacing: BoardLayout.sheetRowLine) {
                Text(PastCleans.title).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.value).fixedSize(horizontal: false, vertical: true)
                Text(past.detail).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).numerals().lineLimit(1)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: Theme.Space.s2)
            BoardSheetButton(title: BoardResult.putBack, action: actions.pastPutBack).help("See what past cleans moved, and put it back")
        }
        .padding(.horizontal, BoardLayout.sheetRowInset)
        .padding(.vertical, Theme.Space.s2)
        .frame(minHeight: BoardLayout.sheetRow)
        .background(Theme.Look.Board.row, in: RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius))
        .padding(.horizontal, BoardLayout.sheetInset)
        .padding(.bottom, BoardLayout.sheetBlockGap)
        .accessibilityElement(children: .contain)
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
            let scanned = review.scanning || review.stopped ? review.caption : led?.caption ?? review.caption
            if let caption = !alone ? scanned : ask == nil ? review.aloneCaption : review.body == .never ? BoardTools.notScannedYet : scanned {
                Text(WaitingCopy.caption(caption, queued: hold?.queued == true && !waitsInBody)).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1)
            }
        } buttons: {
            if let schedule, !alone, review.runList == nil {
                BoardScheduleButton(schedule: schedule, pick: actions.pickSchedule, settings: actions.scheduleSettings)
            }
            if alone {
                EmptyView()
            } else if let run = review.runList {
                BoardSheetButton(title: BoardReview.stop, action: actions.stop).disabled(run.stopHeld).help(run.stopHeld ? run.line : "Stop cleaning")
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
        if review.gap != nil { return false }
        switch review.body {
        case .scanning: return review.scanList == nil
        case .never: return true
        case .nothing: return review.listedApps.isEmpty && review.manual.isEmpty && review.emptySections.isEmpty
        case .groups, .kept, .cleaning: return false
        }
    }

    @ViewBuilder private var content: some View {
        if gapOpens, let gap = review.gap {
            BoardReviewGapGroups(groups: gap.groups)
                .padding(.bottom, BoardLayout.sheetBlockGap)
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
                aloneWords(CleanStageCopy.idleTitle, SmartCleanPlaces.idleLine(review.places))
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
            groups.opacity(!past ? 1 : Theme.Look.Board.dimmedFigure)
            openApps.opacity(!past ? 1 : Theme.Look.Board.dimmedFigure)
            leftovers.opacity(!past ? 1 : Theme.Look.Board.dimmedFigure)
            groupsOff
        case .scanning:
            if let list = review.scanList {
                SmartCleanScanListView(list: list, line: review.scan, share: review.scanShare)
            } else {
                scanningBody
            }
        case .cleaning:
            if let list = review.runList { SmartCleanRunListView(list: list) }
        case .nothing:
            message(review.nothingWords)
            openApps
            leftovers
            groupsOff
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
        VStack(alignment: .leading, spacing: 0) {
            if let sections = review.sections {
                // The line over the list says what is ready.
                if let ready = sections.ready { foundSection(ready, total: nil, openApps: nil) }
                if let rest = sections.rest { foundSection(rest, total: rest.total, openApps: sections.openApps) }
            } else {
                BoardRows(review.rows) { groupRow($0) }
            }
        }
    }

    /// `Ready to clean`, or `Also found, not selected` with its total, over its groups.
    @ViewBuilder private func foundSection(_ section: FoundMoreSections.Section, total: String?, openApps: FoundMoreSections.OpenApps?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s3) {
            sectionLabel(section.title)
            Spacer(minLength: Theme.Space.s3)
            if let total {
                Text(total).font(.scaled(.caption, .value)).foregroundStyle(Theme.Look.Board.caption).numerals().lineLimit(1)
                    .padding(.trailing, BoardLayout.sheetRowInset + BoardLayout.rowButton + BoardLayout.sheetRowSpace)
            }
        }
        .accessibilityElement(children: .combine)
        BoardRows(section.lines) { line in
            switch line {
            case .group(let id):
                if let row = review.rows.first(where: { $0.id == id }) { groupRow(row) }
            case .openApps:
                if let openApps { openAppsRow(openApps) }
            case .xcodeBuild:
                if let build = review.sections?.xcodeBuild { xcodeBuildRow(build) }
            }
        }
    }

    /// What open apps hold back, in one quiet line with no box; its Show lists them, each with what can be done about it.
    private func openAppsRow(_ apps: FoundMoreSections.OpenApps) -> some View {
        // A Quit or Stop under way keeps its row, with its Cancel.
        let shown = showsOpenApps || review.adding != nil
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: BoardLayout.sheetRowSpace) {
                Color.clear.frame(width: BoardLayout.sheetTick, height: 1).accessibilityHidden(true)
                Image(systemName: FoundMoreSections.OpenApps.symbol).font(.icon(.small, .value)).foregroundStyle(Theme.Look.Board.value)
                    .frame(width: BoardLayout.glyph, height: BoardLayout.glyph).accessibilityHidden(true)
                HStack(alignment: .firstTextBaseline, spacing: BoardLayout.sheetRowSpace) {
                    Text(FoundMoreSections.OpenApps.title).font(.scaled(.body, .value)).foregroundStyle(Theme.Look.Board.value).lineLimit(1)
                        .frame(width: BoardReviewColumns.name(ticks: true), alignment: .leading)
                    // The apps' names may be any length.
                    Text(apps.about).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1).mayCutOff().help(apps.about)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                // Before the figure, which keeps its column: the button is wider than a group's chevron.
                BoardRowButton(title: shown ? "Hide" : "Show") { showsOpenApps.toggle() }.disabled(review.adding != nil)
                    .accessibilityLabel(shown ? "Hide the open apps" : "Show the open apps")
                Text(apps.figure).font(.scaled(.body, .value)).foregroundStyle(Theme.Look.Board.caption).numerals().lineLimit(1).fixedSize()
                Color.clear.frame(width: BoardLayout.rowButton, height: 1).accessibilityHidden(true)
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
        .boardRowFace()
        .accessibilityElement(children: .contain)
    }

    /// Xcode's build files, in one quiet line with no box; its Show opens Projects, which cleans them.
    private func xcodeBuildRow(_ build: FoundMoreSections.XcodeBuild) -> some View {
        HStack(spacing: BoardLayout.sheetRowSpace) {
            Color.clear.frame(width: BoardLayout.sheetTick, height: 1).accessibilityHidden(true)
            Image(systemName: FoundMoreSections.XcodeBuild.symbol).font(.icon(.small, .value)).foregroundStyle(Theme.Look.Board.value)
                .frame(width: BoardLayout.glyph, height: BoardLayout.glyph).accessibilityHidden(true)
            HStack(alignment: .firstTextBaseline, spacing: BoardLayout.sheetRowSpace) {
                Text(FoundMoreSections.XcodeBuild.title).font(.scaled(.body, .value)).foregroundStyle(Theme.Look.Board.value).lineLimit(1)
                    .frame(width: BoardReviewColumns.name(ticks: true), alignment: .leading)
                Text(build.about).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            BoardRowButton(title: "Show") { actions.showProjects() }.accessibilityLabel("Show Xcode build files in Projects")
            if let figure = build.figure {
                Text(figure).font(.scaled(.body, .value)).foregroundStyle(Theme.Look.Board.caption).numerals().lineLimit(1).fixedSize()
            }
            Color.clear.frame(width: BoardLayout.rowButton, height: 1).accessibilityHidden(true)
        }
        .padding(.horizontal, BoardLayout.sheetRowInset).frame(minHeight: BoardLayout.sheetRow)
        .boardRowFace()
        .accessibilityElement(children: .contain)
    }

    private func groupRow(_ row: BoardReview.Row) -> some View {
        // Only the open group's items are built: the model walks every candidate of the group.
        let opened = open == row.id ? items(row.id) : nil
        return BoardReviewRowView(row: row, lit: shownGoal?.lit.contains(row.id) == true, locked: review.locked, adding: review.adding,
                                  sandboxed: actions.sandboxed, open: opened != nil, faded: fading == row.id, places: places,
                                  tick: { pressBox(row, open: opened != nil) },
                                  disclose: row.discloses ? { disclose(row.id) } : nil,
                                  leaveOut: review.canLeaveOut.contains(row.id) ? { actions.leaveOut(row) } : nil) {
            if let opened {
                BoardReviewItemsList(items: opened, ticked: ticked, locked: review.locked, expanded: $expanded, tick: actions.tickItem,
                                     tickPart: actions.tickPart, places: places, motion: motion,
                                     showFewer: { pin = BoardReviewPlaces.moreID(row.id) })
            }
        }
        .id(row.id)
    }

    /// A group's box. What it ticks only while open is for good, so a double click or a held key that opened the group does not tick it too, and
    /// the items after the ten largest are listed with it.
    private func pressBox(_ row: BoardReview.Row, open: Bool) {
        switch row.boxPress(open: open, repeated: StatsClick.isRepeat) {
        case .ignore: return
        case .disclose: disclose(row.id)
        case .tick: actions.tick(row.id, open)
        case .tickListingAll:
            if !expanded { withAnimation(motion) { expanded = true } }
            actions.tick(row.id, open)
        }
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
    private var gapOpens: Bool { gapOpen && review.gap != nil }

    /// The warning row's groups open under it, at the head of the list; the row stays under the pointer.
    private func discloseGap() {
        withAnimation(motion) { gapOpen.toggle() }
    }

    /// The items' motion: `base`, none under Reduce Motion.
    private var motion: Animation? { reduceMotion ? nil : Theme.Motion.base }

    /// The groups turned off are not in this list, so it says so, with the way to them.
    @ViewBuilder private var groupsOff: some View {
        if let line = SmartCleanGroups.offLine(review.groupsOff) {
            HStack(spacing: Theme.Space.s3) {
                Text(line).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.label).numerals()
                Spacer(minLength: Theme.Space.s3)
                BoardRowButton(title: "Settings", action: actions.scheduleSettings)
                    .accessibilityLabel("Choose \(SmartCleanGroups.title) in Settings")
            }
            .padding(.horizontal, BoardLayout.sheetRowInset).frame(minHeight: BoardLayout.sheetItemRow)
            .background(Theme.Look.Board.row, in: RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius))
            .padding(.top, BoardLayout.sheetBlockGap)
        }
    }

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
            .padding(.top, BoardLayout.sheetBlockGap)
        }
    }

    /// What TinySift cannot remove (report-only, beside the groups), then the groups a scan found nothing to clean in.
    @ViewBuilder private var leftovers: some View {
        if !review.manual.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                sectionLabel(SmartCleanManual.title)
                BoardRows(review.manual) { line in
                    BoardReviewLockedRow(line: line, action: { actions.manual(line) })
                }
            }
        }
        ForEach(review.emptySections) { section in
            VStack(alignment: .leading, spacing: 0) {
                // A scan that found nothing says so over the grid already.
                if review.body != .nothing || section.reason != .nothing { sectionLabel(section.title) }
                BoardReviewEmptyGrid(groups: section.groups)
            }
        }
    }

    /// A quiet label over a section of the list.
    private func sectionLabel(_ text: String) -> some View {
        Text(text).font(.scaled(.caption, .value)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1)
            .padding(.top, Theme.Space.s3).padding(.bottom, Theme.Space.s1).padding(.leading, BoardLayout.sheetRowInset)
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
    private var waitsInBody: Bool { centred && review.nextStep == nil && hold?.waits == true }

    /// Select all (B12; D367) before the footer's count, which says what it is over: a click or Space ticks every group as its own box does, or
    /// clears them all when that is done (`BoardReview.tickAll`). Locked as the rows' ticks are (`SmartCleanRefreshTick`), not disabled: it
    /// keeps its focus and says why in its tooltip and hint.
    private func tickAll(_ check: ListCheck) -> some View {
        SmartCleanRefreshTick(check: check, label: BoardReview.selectAll, locked: review.locked != nil,
                              lockedReason: review.locked ?? CleanReviewPanelModel.lockedReason, hint: BoardReview.selectAllHint, action: actions.tickAll)
    }

    /// Every group's tick box, how many are ticked, then Clean, which opens the confirmation and never cleans by itself.
    private var footer: some View {
        let held = review.footerHold(hold)
        return HStack(spacing: Theme.Space.s4) {
            if review.adding != nil, held?.job == nil { ProgressView().controlSize(.small).accessibilityHidden(true) }
            // A held control's reason in words, in the split's place (D152); its tooltip stays.
            // Plain digits: the words are a sentence (`Wait for Large Files to finish.`) as often as a split (build line (9)).
            // A job elsewhere takes the words' place, with its count and the way to it; the tick box stays, as the groups' own do.
            if held?.job != nil || !waitsInBody {
                HStack(spacing: BoardLayout.sheetRowSpace) {
                    if let check = review.allCheck { tickAll(check) }
                    if let job = held?.job {
                        BoardHeldLine(job: job)
                    } else {
                        Text(review.nextStep?.words ?? review.countWords).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.label).numerals()
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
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
            case .groups where review.nextStep != nil, .nothing where review.nextStep != nil:
                if let step = review.nextStep {
                    BoardActionButton(title: step.title) { if step.selects { actions.select(step) } else { actions.close() } }
                        .help(step.selects ? "Tick these items. Nothing is cleaned yet" : "Close")
                }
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
            case .scanning, .nothing, .cleaning:
                EmptyView()
            }
        }
        // No button while a scan runs or nothing was found: the footer keeps a button's height, so its rim does not move.
        .frame(minHeight: BoardLayout.sheetButton)
        .padding(.horizontal, BoardLayout.sheetInset)
        .padding(.vertical, BoardLayout.sheetCard)
        .overlay(alignment: .top) { Rectangle().fill(Theme.Look.Board.sheetRim).frame(height: 1) }
    }
}

/// Smart Clean's line for folders its scan could not read (release 0.17 T3), on the Result sheet: which groups, and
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
    /// The goal's line names it (D371).
    let lit: Bool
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
    /// The row's menu turns its group off in Smart Clean; nil where it cannot.
    let leaveOut: (() -> Void)?
    @ViewBuilder let items: () -> Items
    @State private var hovering = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            line.boardRowOpens(disclose).onHover { hovering = $0 }.boardReviewPlace(BoardReviewPlaces.lineID(row.id), in: places)
                .contentShape(Rectangle())
                .contextMenu { if let leaveOut { Button(SmartCleanGroups.leaveOut, action: leaveOut) } }
                .accessibilityActions { if let leaveOut { Button(SmartCleanGroups.leaveOut, action: leaveOut) } }
            ForEach(row.locked) { cache in
                Rectangle().fill(Theme.Look.Board.sheetRim).frame(height: 1).accessibilityHidden(true)
                    .padding(.leading, BoardLayout.sheetRowInset + BoardLayout.sheetTick + BoardLayout.sheetRowSpace).padding(.trailing, BoardLayout.sheetRowInset)
                SmartCleanLockedLineView(line: cache)
            }
            if let sandboxed = row.sandboxed {
                Rectangle().fill(Theme.Look.Board.sheetRim).frame(height: 1).accessibilityHidden(true)
                    .padding(.leading, BoardLayout.sheetRowInset + BoardLayout.sheetTick + BoardLayout.sheetRowSpace).padding(.trailing, BoardLayout.sheetRowInset)
                SandboxedAppsLineView(line: sandboxed, locked: locked ?? adding) { self.sandboxed(sandboxed) }
            }
            // No line between a group and its items: they stand a step in, under the same columns (D367).
            if open {
                items().opacity(faded ? 0 : 1).transition(.opacity)
            }
        }
        .clipped()
        .boardRowFace(lit || hovering && disclose != nil ? Theme.Look.Board.rowHover : Theme.Look.Board.row)
        .accessibilityElement(children: .contain)
        .accessibilityLabel([row.name, row.pill].joined(separator: ", "))
    }

    private var line: some View {
        HStack(spacing: BoardLayout.sheetRowSpace) {
            if let check = row.check {
                SmartCleanRefreshTick(check: check, label: "Clean \(row.name)", locked: locked != nil || row.heldOnly,
                                      lockedReason: row.heldOnly && locked == nil ? row.heldOnlyReason : CleanReviewPanelModel.lockedReason,
                                      hint: boxHint, action: tick)
            }
            Image(systemName: row.symbol).font(.icon(.small, .value)).foregroundStyle(Theme.Look.Board.value)
                .frame(width: BoardLayout.glyph, height: BoardLayout.glyph).accessibilityHidden(true)
            HStack(alignment: .firstTextBaseline, spacing: BoardLayout.sheetRowSpace) {
                Text(row.name).font(.scaled(.body, .value)).foregroundStyle(Theme.Look.Board.value).lineLimit(1)
                    .frame(width: BoardReviewColumns.name(ticks: row.check != nil), alignment: .leading)
                note.font(.scaled(.caption)).lineLimit(1).mayCutOff().frame(maxWidth: .infinity, alignment: .leading)
            }
            .help([row.note, row.inUse, row.saysAbout ? nil : row.about].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
            HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s1) {
                Text(row.figure).font(.scaled(.body, .value))
                    .foregroundStyle(row.quiet ? Theme.Look.Board.caption : Theme.Look.Board.value)
                if let of = row.of { Text(of).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption) }
            }
            .numerals().lineLimit(1).fixedSize()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel([row.figureSpoken, row.of].compactMap { $0 }.joined(separator: " "))
            if let disclose {
                // A button with the group's name and its state for VoiceOver, never a drawn glyph alone (build line (3)).
                BoardSheetButton(symbol: open ? "chevron.down" : "chevron.right", label: Self.discloseLabel(open: open, name: row.name),
                                 size: BoardLayout.rowButton, filled: false, action: disclose)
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

    /// The pill, where its items go and what the group is, or what an app holds of it in the warning orange. A pill that warns is red.
    private var note: Text {
        let pill = Text(row.pill).foregroundStyle(row.pillWarns ? Theme.Look.Board.danger : Theme.Look.Board.caption)
        let rest = Text(verbatim: String(row.note.dropFirst(row.pill.count))).foregroundStyle(Theme.Look.Board.caption)
        guard let inUse = row.inUse else { return Text("\(pill)\(rest)") }
        let held = Text(verbatim: row.note.isEmpty ? inUse : " · \(inUse)").foregroundStyle(Theme.Look.Board.warning)
        return Text("\(pill)\(rest)\(held)")
    }

    private var boxHint: String {
        if row.boxTicksListed(open: open) { return BoardReview.Row.ticksListedHint }
        return row.boxDiscloses(open: open) ? Self.discloseLabel(open: open, name: row.name) : ""
    }

    /// `Show items in App Caches` closed, `Hide items in App Caches` open.
    static func discloseLabel(open: Bool, name: String) -> String { "\(open ? "Hide" : "Show") items in \(name)" }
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
    @Environment(\.windowVisible) private var windowVisible
    /// How often that dialog has closed: the item that opened it takes the keys back each time (`keepDialogClosures`).
    @State private var keepDialogClosures = 0
    /// Stop stands where Scan Again was: a double-click on Scan Again must not stop the scan it started.
    @State private var stopGuard = StopClickGuard()
    /// Clean stands where Select was: a double-click on Select must not press it.
    @State private var selectGuard = StopClickGuard()
    /// The held line at work (`SmartCleanHeldCaches`): it goes on, and shows again, when the sheet is closed and opened.
    private var heldFlow: SmartCleanHeldFlow { state.heldFlow }

    var body: some View {
        let folder = state.smartCleanFolder
        let activeClean = folder?.clean ?? state.clean
        // A running Clean's figure is paced by the clock, so the sheet reads it as often as the tile does.
        let paced = folder == nil && state.boardCleanList(now: Date()) != nil
        TimelineView(.periodic(from: .now, by: WindowClock.step(paced ? 0.25 : 60, visible: windowVisible))) { context in
            let result = folder == nil ? state.boardResult(now: context.date) : nil
            // `Date()`, not the timeline's: each of core's updates draws it again between two of its dates.
            let running = folder == nil ? state.boardCleanList(now: Date()) : nil
            let review = running.map(BoardReview.running) ?? BoardReview.make(clean: activeClean, busy: state.actions.isRunning, now: context.date,
                                          folder: folder?.display,
                                          heldLine: state.heldLines(), adding: folder == nil ? heldFlow.adding : nil,
                                          containersReadable: UnreadAccess(state.permissions.observation(.fullDiskAccess)) == .observed,
                                          queues: folder == nil && state.scanJob(for: .clean) != nil,
                                          xcodeBuild: state.xcodeBuildLine())
            let heldTools = review.openApps.map(\.line).filter { $0.action != .quit }.map(\.id)
            BoardSheetFrame(close: close) {
                BoardReviewSheetView(review: review, focus: folder == nil ? focus : .top, trail: state.boardCrumb(now: context.date),
                                     cleaned: BoardReviewCleaned(result),
                                     pastCleans: folder == nil ? state.pastCleans : nil,
                                     goal: goalTarget.flatMap { state.spaceGoalStrip(target: $0, more: goalMore) },
                                     folderLocked: folder?.clean.holdsFolderPage == true,
                                     access: UnreadAccess(state.permissions.observation(.fullDiskAccess)),
                                     schedule: folder == nil ? state.settings.scanSchedule : nil, items: { items($0, in: activeClean) },
                                     ticked: activeClean.selection, actions: actions(folder: folder, clean: activeClean),
                                     ask: folder == nil ? ask : nil)
                    .boardHold(state.boardHold(for: .clean, ask: folder == nil ? ask : nil))
                    // Each state draws its own sheet: opened groups and scroll never carry between a folder and the whole Mac.
                    .id(ObjectIdentifier(activeClean))
            }
            .environment(\.openKeepPath) { protectionPanel = .keep(candidateID: $0) }
            .environment(\.keepDialogClosures, keepDialogClosures)
            .onChange(of: protectionPanel) { _, now in
                // After the sheet is enabled again (`ProtectionPanelHost`), or the focus request lands on a disabled list.
                if now == .none { Task { @MainActor in keepDialogClosures += 1 } }
            }
            .task(id: goalTarget.map { SpaceGoalState.key([.free($0)], free: state.diskNow?.free, clean: state.clean) }) {
                if let goalTarget { await state.spaceGoal.ask([.free(goalTarget)], free: state.diskNow?.free, clean: state.clean) }
            }
            .protectionPanels(clean: activeClean, panel: $protectionPanel, focus: $protectionFocus)
            // The Trash changes in Finder too, so it is looked at when the sheet opens, after a run and when TinySift is in front again.
            .task(id: state.clean.reportRun) { await state.readPastCleans() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
                Task { await state.readPastCleans() }
            }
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

    /// The free space asked for in Search, while the sheet is the one it opened (D371).
    private var goalTarget: UInt64? {
        guard case .goal(let target, _) = focus else { return nil }
        return target
    }

    private var goalMore: UInt64? { if case .goal(_, let more) = focus { more } else { nil } }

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
                guard folder == nil, clean.phase == .executing else { return SmartCleanRefreshPageRules.stop(clean) }
                state.boardStopSmartClean()
                if clean.runStopping { AccessibilityNotification.Announcement(PageCleanRunNotice.stopping).post() }
            },
            tick: { SmartCleanRefreshResults.perform(.tick(cardID: $0, listed: $1), in: clean, openReview: { _ in }) },
            tickAll: { BoardReview.tickAll(in: clean) },
            tickItem: { BoardReviewItems.toggle($0, in: clean) },
            tickPart: { BoardReviewItems.toggle($0, in: clean) },
            clean: {
                guard selectGuard.takesStop(interval: NSEvent.doubleClickInterval) else { return }
                state.boardRequestClean()
            },
            select: { step in
                step.select(in: clean)
                selectGuard.started()
            },
            manual: { line in
                switch line.action {
                case .getXcode: NSWorkspace.shared.open(SmartCleanManual.xcodeStoreURL)
                case .copyCommand(let command): SmartCleanManual.copy(command, to: .general)
                }
            },
            // The run's Result sheet in this one's place, which waits behind it for Back (D154).
            showResult: { state.boardFollow(.result) },
            showProjects: { state.boardFollow(.projects) },
            pastPutBack: { state.openPastPutBack() },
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
            scheduleSettings: { state.showSettings(.clean) },
            leaveOut: { row in
                guard state.setSmartCleanGroup(row.id, on: false) else { return }
                state.actions.post(ActionNotice(tone: .info, text: SmartCleanGroups.leftOut(row.name)))
            },
            addForGoal: { state.addForSpaceGoal($0) }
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

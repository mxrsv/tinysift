import AppKit
import SwiftUI
import TinyEngine

// Smart Clean's board. Drawn by `SmartCleanRefreshPage` on Results, Cleaning and Done while `SmartCleanBoardSwitch` is on;
// Idle and Scanning stay the hub. It runs no cleanup of its own: Clean hands `SmartCleanBoard.Layout.selection` to
// `cleanRoundButton` (ConfirmDialog, FFI consent); a card's `Select` calls `CleanState.toggle(board:)`.
//
// The frame (D15, D16): the toolbar (title, status, then `Not cleaned`, the Scan automatically calendar menu, ↻, Review Selected… and
// Clean, or the run's progress and Stop), then only the cards in fixed slots (row 1 Caches 4 of 6 columns + Developer data 2, row 2
// Your files + Trash 3 + 3; a card alone in its row spans it; 2 columns with a panel open, 1 when the board is narrower still). Done
// says its result in the status; what a run or a scan left is in the `Not cleaned` panel.

enum LookSmartCleanBoardLayout {
    /// The card's large symbol (mock `mark(key, 34)`).
    static let symbol: CGFloat = 34
    /// The soft light behind it (mock `.wash`): its side, and how far it reaches past the card's top trailing corner.
    static let light: CGFloat = 260
    static let lightOffset = CGSize(width: 70, height: -90)
    /// The card's name keeps clear of the symbol (mock `.top` padding-right).
    static let symbolRoom: CGFloat = 56
    /// A ranked row (mock `.rk`): 20 tall; in a wide card the name has at most 180 and the bar runs to the size column; in a 2- or
    /// 3-column card the bar is 64 wide; the size column is 92 (100 where the bars are hidden).
    static let rankRow: CGFloat = 20
    static let nameColumn: CGFloat = 180
    static let barColumn: CGFloat = 64
    static let sizeColumn: CGFloat = 92
    /// A file row (mock `.fr`): 22 tall, a 20 pt Finder icon.
    static let fileRow: CGFloat = 22
    static let fileIcon: CGFloat = 20
    /// Up to 5 rows, 3 in a compact board (the 1024 pt window, or a panel open: D10).
    static let rows = 5
    static let compactRows = 3
    /// The board's width below which cards take two columns (a panel open), one column, and the compact rows without bars.
    static let twoColumnsBelow: CGFloat = 700
    static let oneColumnBelow: CGFloat = 460
    static let compactBelow: CGFloat = 860
    /// A ticked card's outline (mock `.card.picked`).
    static let outline: CGFloat = 1.5
    /// The name's row (mock `.top`): 20 tall, so dropping the tick (D17) moves nothing under it.
    static let nameRow: CGFloat = 20
    /// `Select` (mock `.sel`): 104 wide in every state; its ring 12, its disc 14.
    static let select: CGFloat = 104
    static let selectRing: CGFloat = 12
    static let selectDisc: CGFloat = 14
    /// The run's progress in the toolbar (mock `.runbar.sm`): 220 wide at the toolbar's control height.
    static let runWidth: CGFloat = 220
    /// The cards' area fades over its last 32 pt while a card is cut (R3).
    static let fade: CGFloat = 32
    /// The Details panel's app icon (mock `.pr.app`).
    static let appIcon: CGFloat = 28
}

struct LookSmartCleanBoard<Panel: View>: View {
    let page: SmartCleanRefreshPage<Panel>
    @State private var detailsOpen = false
    /// The cards' height, against the area's, for the edge fade (R3).
    @State private var cardsHeight: CGFloat = 0
    /// What each row of cards grows by so the board fills the page's height (owner, 2026-12-02: no empty band under the last row).
    @State private var rowStretch: CGFloat = 0
    /// The page's width: below `toolbarNarrowBelow` the toolbar's labels shorten so Clean is never pushed past its edge.
    @State private var pageWidth: CGFloat = .infinity
    @Environment(\.reviewHome) private var home
    @Environment(\.lookSearchShowing) private var searching
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.smartCleanBoardOpensDetails) private var opensDetails
    @Environment(\.permissions) private var permissions

    static var reviewSelectedTitle: String { SmartCleanRefreshTable.reviewSelectedTitle }
    static var shortReviewSelectedTitle: String { "Review…" }
    static var cleanTitle: String { SmartCleanBoardActionRow.cleanTitle }
    static var nothingTicked: String { SmartCleanBoardActionRow.nothingTicked }
    static var notCleanedTitle: String { "Not cleaned" }
    /// Below this page width `Review Selected…` reads `Review…` and `Not cleaned` keeps only its mark (AC7's worst case at 1024 pt).
    static var toolbarNarrowBelow: CGFloat { 900 }
    static var details: String { "Details" }

    var body: some View {
        let layout = SmartCleanBoard.make(clean: page.clean, basis: page.clean.cachedHeadroomBasis)
        let showsDetails = detailsOpen && page.reviewing == nil && hasNotCleaned
        let notice = self.notice(layout)
        VStack(alignment: .leading, spacing: 0) {
            LookPageToolbar(title: SmartCleanPlaces.title, status: status(layout)) { controls(layout) }
            GeometryReader { proxy in
                let open = page.reviewing != nil || showsDetails
                let side = open ? StatsDetailPanelLayout.width + LookFrame.columns : 0
                let width = max(0, proxy.size.width - side)
                HStack(alignment: .top, spacing: open ? LookFrame.columns : 0) {
                    board(layout, width: width, height: proxy.size.height, notice: notice).frame(width: width, height: proxy.size.height)
                    if open {
                        Group {
                            if page.reviewing != nil { page.panel } else { detailsPanel }
                        }
                        .frame(width: StatsDetailPanelLayout.width, height: proxy.size.height, alignment: .top)
                        .transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
                    }
                }
                .animation(reduceMotion ? nil : Theme.Motion.base, value: open)
            }
        }
        .padding(.horizontal, LookFrame.side).padding(.bottom, LookFrame.bottom)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { pageWidth = $0 }
        .lookSurface(.panel)
        .lookAppearance()
        // One panel at a time (R12): a card's Review replaces `Not cleaned`.
        .onChange(of: page.reviewing) { _, now in if now != nil { detailsOpen = false } }
        .animation(reduceMotion ? nil : Theme.Motion.base, value: notice?.title)
        .onAppear { if opensDetails { detailsOpen = true } }
    }

    // MARK: Toolbar

    private func status(_ layout: SmartCleanBoard.Layout) -> LookPageStatus {
        // Done says its result here (D16): the freed figure, the free space, what moved to the Trash; the band is gone.
        if case .done(let done) = page.drawn {
            let free = page.disk.map { "\(CleanCopy.bytes(UInt64(max(0, $0.free)))) free now" }
            // A stopped run says so first, in the warning tone, so it never reads as a finished one.
            let stopped = done.stopped ? LookSmartCleanStatus.stopped : nil
            let text = [stopped, "Freed \(done.freedText)", free, trashLine(done)?.text].compactMap { $0 }.joined(separator: " · ")
            return LookPageStatus(done.stopped ? .warning : .ok, text)
        }
        // What TinySift cannot remove sits behind the toolbar's `Not cleaned` (D16), so the status never counts it.
        return LookSmartCleanStatus.make(state: page.drawn.state, waiting: page.status.isWaiting, rows: layout.cards.count, byHand: 0,
                                         stopped: false, failed: page.clean.error != nil, scanStopped: page.clean.stoppedScanSaid,
                                         unread: unreadNames, access: access)
    }

    /// The groups the last scan could not read in full, on Results only, as today's page (R1).
    private var unreadNames: [String] {
        guard page.drawn.state == .results else { return [] }
        return SmartCleanUnread.names(categories: page.clean.categories, rowOrder: page.drawn.table?.rows.map(\.id) ?? [])
    }

    /// What Full Disk Access reads (R8); unknown without the guides (scenes that draw none).
    private var access: UnreadAccess { permissions.map { UnreadAccess($0.observation(.fullDiskAccess)) } ?? .unknown }

    /// `Not cleaned` (R12, D16), the calendar menu on every board state (R13, D8), ↻ on Results and Done, then Review Selected… and
    /// Clean, or the run's progress and Stop (R8, D15).
    @ViewBuilder private func controls(_ layout: SmartCleanBoard.Layout) -> some View {
        if hasNotCleaned { notCleanedButton }
        LookSmartCleanScheduleButton(lastScan: page.clean.lastScan, scanning: page.clean.phase == .scanning)
        if let permissions, !unreadNames.isEmpty, access.offersReview { ReviewPermissionsButton(permissions: permissions) }
        if page.drawn.state != .cleaning {
            let blocked = page.scanBlockedReason
            LookIconButton(symbol: "arrow.clockwise", label: LookSmartCleanPage<Panel>.scanAgain, boxed: true, height: LookToolbarLayout.control) {
                if blocked == nil { page.actions.scan() }
            }
            .disabled(blocked != nil).help(blocked ?? LookSmartCleanPage<Panel>.scanAgain)
            .background {
                Button(LookSmartCleanPage<Panel>.scanAgain, action: page.actions.scan).keyboardShortcut("r", modifiers: .command)
                    .disabled(blocked != nil || searching).opacity(0).accessibilityHidden(true)
            }
        }
        if case .done(let done) = page.drawn, trashLine(done) != nil {
            LookButton(title: SmartCleanRefreshDoneLine.emptyTrashTitle, height: LookToolbarLayout.control, action: page.emptyTrash).fixedSize()
                .disabled(page.scanBlockedReason != nil).help(page.scanBlockedReason ?? trashLine(done)?.text ?? "")
        }
        actions(layout)
    }

    // MARK: Actions (R7, R8, D15)

    @ViewBuilder private func actions(_ layout: SmartCleanBoard.Layout) -> some View {
        switch page.drawn {
        case .cleaning(_, let plan, _):
            LookSmartCleanBoardRun(plan: plan, meter: page.meter, stop: page.actions.stop)
        case .results, .done:
            // Done keeps Clean and Review Selected… live for what is ticked now (SR-2, owner item 23).
            let groups = SmartCleanBoard.tickedGroups(clean: page.clean, basis: page.clean.cachedHeadroomBasis)
            let row = SmartCleanBoardActionRow.make(layout: layout, tickedGroups: groups, inert: page.status.inertReason ?? page.status.cleanHeldBy)
            LookSmartCleanBoardAction(title: narrowToolbar ? Self.shortReviewSelectedTitle : Self.reviewSelectedTitle, filled: false, enabled: row.reviewEnabled,
                                      help: row.reviewHelp ?? Self.reviewSelectedTitle) {
                [page] in page.reviewSelectedBoard(groups)
            }
            .keepsDetailPanelOpen()
            // The prune lives in Clean's tooltip, never a line under it (owner, 2026-12-02); the figure's `+` still says there is more.
            let help = [row.cleanHelp, row.cleanEnabled ? layout.pruneLine : nil].compactMap { $0 }.joined(separator: "\n")
            LookSmartCleanBoardAction(title: row.cleanTitle, filled: true, broom: true, enabled: row.cleanEnabled, help: help.isEmpty ? nil : help) {
                [actions = page.actions] in actions.cleanRoundButton(layout.selection)
            }
        case .idle, .scanning:
            EmptyView()
        }
    }

    // MARK: Board

    private var table: SmartCleanRefreshResults? {
        switch page.drawn {
        case .results(let results), .cleaning(let results, _, _): results
        case .done(let done): done.table
        case .idle, .scanning: nil
        }
    }

    private func board(_ layout: SmartCleanBoard.Layout, width: CGFloat, height: CGFloat, notice: LookFloatingNotice?) -> some View {
        let inUse = self.inUse
        // Only the cards under the toolbar (D16). A cut card shows it (R3): the area fades over its last points, and the cards keep that
        // much room under the last one so it scrolls out of the fade.
        let cut = cardsHeight > height + 1
        return Group {
            if layout.cards.isEmpty {
                empty.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical) {
                    cardsView(layout, width: width, inUse: inUse)
                        .padding(.bottom, Theme.Space.s1 + (notice == nil ? 0 : LookFloatingNotice.clearance))
                        .padding(.bottom, cut ? LookSmartCleanBoardLayout.fade : 0)
                        .background { GeometryReader { Color.clear.preference(key: LookSmartCleanCardsHeight.self, value: $0.size.height) } }
                }
                .scrollIndicators(.visible)
                .onPreferenceChange(LookSmartCleanCardsHeight.self) { measured in
                    cardsHeight = measured
                    restretch(layout, width: width, height: height, measured: measured, stretchedAs: rowStretch)
                }
                // A taller or shorter window leaves the cards' height alone, so the preference never fires: the height reruns it.
                .onChange(of: height) { _, now in restretch(layout, width: width, height: now, measured: cardsHeight, stretchedAs: rowStretch) }
                .mask {
                    // A mask reads only alpha: an opaque token over its own fade to nothing.
                    VStack(spacing: 0) {
                        Rectangle()
                        LinearGradient(colors: [Theme.Look.page, Theme.Look.page.opacity(0)], startPoint: .top, endPoint: .bottom)
                            .frame(height: cut ? LookSmartCleanBoardLayout.fade : 0)
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .lookFloatingNotice { if let notice { notice } }
    }

    // MARK: Notice

    /// Today's page's notices (`SmartCleanBoardNotice`), on the shared floating notice block.
    private func notice(_ layout: SmartCleanBoard.Layout) -> LookFloatingNotice? {
        let emptiesTrash = !layout.selection.candidateIDs.isDisjoint(with: CleanCopy.trashRows(page.clean.categories))
        let finder = permissions?.observation(.finderAutomation)
        switch SmartCleanBoardNotice.of(clean: page.clean, state: page.drawn.state, emptiesTrash: emptiesTrash, finder: finder) {
        case nil:
            return nil
        case .running(let text, let stoppable)?:
            return LookFloatingNotice(mark: .running, title: text,
                                      actions: stoppable ? [LookNoticeAction(title: LookSmartCleanPage<Panel>.stop, action: page.actions.stop)] : [],
                                      announces: false)
        case .failed(let message, let rescan, let quiet)?:
            return LookFloatingNotice(mark: quiet ? .info : .warning, title: message, actions: rescan
                ? [LookNoticeAction(title: LookSmartCleanPage<Panel>.scanAgain, enabled: page.scanBlockedReason == nil, action: page.actions.scan)] : [])
        case .finderConsent(let blocked)?:
            let text = PermissionCopy.finderConsent(blocked: blocked, removesForGood: true, emptiesTrash: true)
            return LookFloatingNotice(mark: .info, title: text, actions: blocked
                ? [LookNoticeAction(title: PermissionCopy.openAutomationSettings) { permissions?.openSystemSettings(.finderAutomation) }] : [],
                                      wraps: true)
        }
    }

    @ViewBuilder private func cardsView(_ layout: SmartCleanBoard.Layout, width: CGFloat, inUse: [(card: SmartCleanBoard.CardID, line: String)])
        -> some View
    {
        let unread = page.drawn.state == .results ? SmartCleanBoard.unread(categories: page.clean.categories) : [:]
        if case .cleaning(_, let plan, _) = page.drawn, plan != nil {
            TimelineView(LookSmartCleanRunSchedule(running: true)) { _ in
                grid(layout, width: width, current: current(layout), inUse: inUse, unread: unread)
            }
        } else {
            grid(layout, width: width, current: nil, inUse: inUse, unread: unread)
        }
    }

    /// The card that holds the item core is acting on (R8).
    private func current(_ layout: SmartCleanBoard.Layout) -> SmartCleanBoard.CardID? {
        guard let id = page.meter()?.currentID else { return nil }
        return layout.cards.first { $0.pool.contains(id) }?.id
    }

    /// Fixed slots (mock `ROWS`): a card with nothing found leaves its slot, its mate takes the row; an empty row is not drawn.
    private func grid(_ layout: SmartCleanBoard.Layout, width: CGFloat, current: SmartCleanBoard.CardID?,
                      inUse: [(card: SmartCleanBoard.CardID, line: String)], unread: [SmartCleanBoard.CardID: [String]]) -> some View {
        let byID = Dictionary(uniqueKeysWithValues: layout.cards.map { ($0.id, $0) })
        let rows = self.rows(layout)
        let gap = LookFrame.gap
        let columns = width < LookSmartCleanBoardLayout.oneColumnBelow ? 1 : width < LookSmartCleanBoardLayout.twoColumnsBelow ? 2 : 6
        let compact = width < LookSmartCleanBoardLayout.compactBelow
        return VStack(spacing: gap) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                if columns == 1 {
                    ForEach(row, id: \.0) { id, _ in
                        cardView(byID[id]!, width: width, wide: false, compact: true, narrow: true, current: current, inUse: inUse, unread: unread[id])
                    }
                } else {
                    HStack(alignment: .top, spacing: gap) {
                        ForEach(row, id: \.0) { id, span in
                            let share = row.count == 1 ? columns : columns == 2 ? 1 : span
                            let cardWidth = (width - gap * CGFloat(columns - 1)) / CGFloat(columns) * CGFloat(share) + gap * CGFloat(share - 1)
                            // A 2-of-6 card is narrow too (owner, 2026-12-01: "Recent proj…" cut while its bar took the room).
                            cardView(byID[id]!, width: cardWidth, wide: columns == 6 && share >= 4, compact: compact, narrow: columns == 2,
                                     slim: columns == 6 && share <= 2, stretch: rowStretch,
                                     current: current, inUse: inUse, unread: unread[id])
                                .frame(width: cardWidth)
                                .frame(maxHeight: .infinity, alignment: .top)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    /// Each row's share of the page's spare height. The cards' own height is what was measured less what they were stretched by, so
    /// the stretch never feeds itself.
    private func restretch(_ layout: SmartCleanBoard.Layout, width: CGFloat, height: CGFloat, measured: CGFloat, stretchedAs: CGFloat) {
        let rows = CGFloat(stretchedRows(layout, width: width))
        let natural = measured - stretchedAs * rows
        let stretch = rows > 0 ? max(0, ((height - natural) / rows).rounded(.down)) : 0
        if abs(stretch - rowStretch) >= 1 { rowStretch = stretch }
    }

    /// The rows drawn: a card with nothing found leaves its slot, its mate takes the row; an empty row is not drawn.
    private func rows(_ layout: SmartCleanBoard.Layout) -> [[(SmartCleanBoard.CardID, Int)]] {
        let found = Set(layout.cards.map(\.id))
        let slots: [[(SmartCleanBoard.CardID, Int)]] = [[(.caches, 4), (.developer, 2)], [(.yourFiles, 3), (.trash, 3)]]
        return slots.map { $0.filter { found.contains($0.0) } }.filter { !$0.isEmpty }
    }

    /// The rows that stretch to fill the page: only side-by-side rows; one column scrolls at its own height.
    private func stretchedRows(_ layout: SmartCleanBoard.Layout, width: CGFloat) -> Int {
        width < LookSmartCleanBoardLayout.oneColumnBelow ? 0 : rows(layout).count
    }

    private func cardView(_ card: SmartCleanBoardCard, width: CGFloat, wide: Bool, compact: Bool, narrow: Bool, slim: Bool = false, stretch: CGFloat = 0,
                          current: SmartCleanBoard.CardID?, inUse: [(card: SmartCleanBoard.CardID, line: String)], unread: [String]?) -> some View {
        let lock = CleanReviewPanelModel.lockReason(page.clean)
        let running = page.drawn.state == .cleaning
        let reviewID = SmartCleanBoard.reviewID(card.id)
        return LookSmartCleanBoardCard(
            card: card, form: form(card), line: line(card, current: current, inUse: inUse),
            unread: unread.map { LookSmartCleanBoardCard.Unread(line: SmartCleanBoard.unreadLine($0),
                                                                help: PermissionCopy.unreadPart($0, blamesAccess: access.blamesAccess)) },
            allowAccess: unread != nil && access.offersReview ? permissions.map { permissions in { permissions.showGuide(.fullDiskAccess) } } : nil,
            wide: wide, bars: !(compact || narrow || slim), narrow: compact || narrow || slim,
            rows: compact || narrow ? LookSmartCleanBoardLayout.compactRows : LookSmartCleanBoardLayout.rows,
            reviewing: page.reviewing?.groupID == reviewID,
            lockReason: lock, reviewEnabled: lock == nil && !running, selectEnabled: lock == nil && !running, stretch: stretch,
            toggle: { [clean = page.clean] in clean.toggle(board: card.id) },
            review: {
                detailsOpen = false
                page.actions.review(reviewID)
            })
            .keepsDetailPanelOpen()
    }

    /// The card's quiet line under its lead: `Cleaning…` on the run's current card, what a run left (`In use by Xcode`), or the prune.
    private func line(_ card: SmartCleanBoardCard, current: SmartCleanBoard.CardID?, inUse: [(card: SmartCleanBoard.CardID, line: String)]) -> String? {
        if current == card.id { return LookSmartCleanStatus.cleaning }
        if let left = inUse.first(where: { $0.card == card.id })?.line { return left }
        guard card.pruneBytes > 0 else { return nil }
        let prunes = card.groups.filter { $0.pruneBytes > 0 }
        return prunes.map { "+ \($0.name) up to \(CleanCopy.bytes($0.pruneBytes))" }.joined(separator: " · ")
    }

    private func form(_ card: SmartCleanBoardCard) -> LookSmartCleanBoardCard.Form {
        switch card.id {
        case .caches: .ranked(tail: .more)
        case .developer: .ranked(tail: .line)
        case .yourFiles: .files(card.groups.map { LookBoardFileRow(id: $0.id, name: $0.name, icon: Self.icon(ofGroup: $0.id), bytes: $0.bytes) })
        case .trash: .files(trashRows(card))
        }
    }

    /// The Trash's largest items (RP10), as its Review panel lists them; the Trash itself when they cannot be read.
    private func trashRows(_ card: SmartCleanBoardCard) -> [LookBoardFileRow] {
        let model = CleanReviewPanelModel(clean: page.clean, cardID: SmartCleanRefreshResults.trashCardID, home: home)
        let items = model?.trash?.largest ?? []
        guard !items.isEmpty else { return [LookBoardFileRow(id: "trash", name: card.name, icon: .folder("Trash"), bytes: card.bytes)] }
        return items.map { item in
            LookBoardFileRow(id: item.path, name: item.name, icon: .path(item.path), size: item.size)
        }
    }

    /// A group's Finder icon by the kind of file it holds, read from a name alone (`LookItemIcons`), so nothing on disk is touched.
    static func icon(ofGroup id: String) -> LookBoardFileRow.Icon {
        switch id {
        case "downloads": .folder("Downloads")
        case "installers": .file("Install.dmg")
        case "transcripts": .file("transcript.jsonl")
        case "mail": .file("attachment.eml")
        case "screenshots": .file("Screenshot.png")
        case "offline", "gatekeeper": .folder(id)
        default: .file(id)
        }
    }

    // MARK: Not cleaned (R12, D9)

    /// What the last run left because it was in use, per board card (R10): on Done only.
    private var inUse: [(card: SmartCleanBoard.CardID, line: String)] {
        guard case .done = page.drawn else { return [] }
        return SmartCleanBoard.inUse(clean: page.clean)
    }

    /// Done's prune lines: the latest run's only (D12).
    private var prunes: [String] {
        guard let outcomes = page.clean.runOutcomes else { return [] }
        return SmartCleanBoard.pruneLines(pruned: outcomes.prunedBytes, latest: outcomes.latestIDs, categories: page.clean.categories)
    }

    /// Every app the scan found open, by its Dock name, with the groups it kept from the scan; the same on Results and Done (HC35).
    private var skipped: [(app: String, names: [String])] {
        guard table != nil else { return [] }
        let appName = OpenAppName.system
        return SmartCleanBoard.skipped(categories: page.clean.categories).map { (appName($0.app), $0.names) }
    }

    private var notCleaned: String {
        let manualBytes = page.manual.reduce(UInt64(0)) { $0 + $1.bytes }
        let apps = skipped.count
        return [manualBytes > 0 ? "Can't remove \(CleanCopy.bytes(manualBytes))" : nil,
                apps > 0 ? "Skipped \(apps) open \(apps == 1 ? "app" : "apps")" : nil].compactMap { $0 }.joined(separator: " · ")
    }

    /// Done's line for what moved to the Trash, with its Empty Trash: said in the status and on the toolbar (D16).
    private func trashLine(_ done: SmartCleanRefreshDone) -> SmartCleanRefreshDoneLine? {
        done.lines.first { $0.action == .emptyTrash }
    }

    /// What Done leaves for the panel (R10, D16): each card's in-use part with Show, today's cause lines with their action, why core
    /// stopped, and one line per prune.
    private var left: [LookSmartCleanLeftLine] {
        guard case .done(let done) = page.drawn else { return [] }
        let held = inUse.map { item in
            LookSmartCleanLeftLine(id: "in-use-\(item.card.rawValue)", text: "\(SmartCleanBoard.card(item.card).name): \(item.line)", warning: true,
                                   action: "Show") { [page] in page.actions.review(SmartCleanBoard.reviewID(item.card)) }
        }
        let causes = done.lines.filter { $0.action != .emptyTrash }.map { line in
            LookSmartCleanLeftLine(id: line.id, text: line.text, warning: line.warning, action: line.action?.title) { [page] in
                if case .cause(let action)? = line.action { page.perform(action) }
            }
        }
        let stop = done.stopLine.map { [LookSmartCleanLeftLine(id: "stop", text: $0, warning: true, action: nil) {}] } ?? []
        let pruned = prunes.map { LookSmartCleanLeftLine(id: "prune-\($0)", text: $0, warning: false, action: nil) {} }
        return held + causes + stop + pruned
    }

    private var hasNotCleaned: Bool { !notCleaned.isEmpty || !left.isEmpty }

    /// `Not cleaned` on the toolbar (R12, D16): the info mark, the orange triangle when a run left something; its tooltip says the line.
    private var notCleanedButton: some View {
        let warns = left.contains(where: \.warning)
        let help = [left.isEmpty ? nil : "\(left.count) \(left.count == 1 ? "line" : "lines") from this clean", notCleaned.isEmpty ? nil : notCleaned]
            .compactMap { $0 }.joined(separator: " · ")
        return LookButton(title: narrowToolbar ? "" : Self.notCleanedTitle, leading: warns ? "exclamationmark.triangle.fill" : "info.circle",
                          leadingTint: warns ? Theme.Look.warning : Theme.Look.ink2, height: LookToolbarLayout.control) { detailsOpen.toggle() }
            .fixedSize().keepsDetailPanelOpen().help(help.isEmpty ? Self.notCleanedTitle : help).accessibilityLabel(Self.notCleanedTitle)
    }

    private var narrowToolbar: Bool { pageWidth < Self.toolbarNarrowBelow }

    private var detailsPanel: some View {
        LookSmartCleanNotCleanedPanel(left: left, skipped: skipped, manual: page.manual,
                                      scanBlockedReason: SmartCleanBoard.scanAgainBlocked(running: page.drawn.state == .cleaning || page.clean.phase == .executing,
                                                                                          scanBlockedReason: page.scanBlockedReason),
                                      actions: page.actions) {
            detailsOpen = false
        }
    }

    // MARK: Empty (R10, HC34)

    private var empty: some View {
        VStack(spacing: Theme.Space.s2) {
            Image(systemName: "checkmark.circle.fill").font(.icon(.large)).foregroundStyle(Theme.Look.ok).accessibilityHidden(true)
            Text(LookSmartCleanStatus.nothing).font(.scaled(.heading, .title)).lineLimit(1)
            let last = ScanScheduleLines.last(lastScan: page.clean.lastScan, lastRunAt: nil)?.what
            Text([last, "\(SmartCleanPlaces.placeCount) places checked"].compactMap { $0 }.joined(separator: " · "))
                .font(.scaled(.label)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
        }
        .accessibilityElement(children: .combine)
    }
}

/// The cards' drawn height, read for the edge fade (R3).
private struct LookSmartCleanCardsHeight: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// A plain key, not `@Entry`: the command-line toolchain has no SwiftUI macro plugin.
private struct SmartCleanBoardOpensDetailsKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// A scene draws the board with `Not cleaned` open (`LookSmartCleanBoardSnapshot`); false in the app.
    var smartCleanBoardOpensDetails: Bool {
        get { self[SmartCleanBoardOpensDetailsKey.self] }
        set { self[SmartCleanBoardOpensDetailsKey.self] = newValue }
    }
}

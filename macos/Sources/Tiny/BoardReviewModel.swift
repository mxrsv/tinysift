import Foundation
import TinyEngine

// The board's Smart Clean Review sheet (spec 2026-12-13-widget-board, build step 4; D28 to D30, D54, D55). Logic only: what the sheet
// lists and says, from the same results the Smart Clean page reads (`SmartCleanRefreshResults`), and the one Clean it runs, through
// `CleanCardsOperations.requestClean` (fresh preview, `ConfirmDialog`, run). The sheet adds an entry point, never a route: the ticks are
// `CleanState.selection`, the figures `CleanHeadroomBasis`, the dialog `CleanCardsConfirmation`.
//
// Public API
//   BoardReviewFocus                    where the sheet opens: its top, or one group
//   BoardReview.make(clean:busy:now:)   the sheet on a live `CleanState`
//   BoardReview.allCheck / tickAll(in:) Select all over the groups (0.16.4's tick-all): its state and its click, the rows' own rule
//   BoardReview.Row                     one group: tick (nil when there is nothing to tick), symbol, name, pill, figure, `of`; its items
//                                       open inside it (`BoardReviewItems`, D80)
//   BoardReviewClean                    the scope Clean confirms and the operations that ask for it (D28: Trash alone reads "the Trash")

/// Where the Review sheet opens (D29): the Smart Clean tile's arrow at the top, a link to one group at its own row.
enum BoardReviewFocus: Equatable, Sendable {
    case top
    case group(String)
    /// At the top, with the free space asked for in Search over the list (D371).
    case goal(UInt64, more: UInt64? = nil)
}

struct BoardReview: Equatable {
    /// One group, largest first as CLEAN orders them (`BoardClean.ordered`).
    struct Row: Equatable, Identifiable {
        let id: String
        let name: String
        let symbol: String
        /// The catalogue's safety pill (`CleanCatalog.Card.pill`), in small gray text; red when it cannot be undone (D30).
        let pill: String
        let pillWarns: Bool
        /// What the group's figure counts, with its mark: the ticked part when partly ticked, the whole otherwise (`SmartCleanResultRow.figure`).
        let figure: String
        let figureSpoken: String
        /// "of 12.1 GB" when partly ticked.
        let of: String?
        /// Nil on a kept scan's row: the figures are from before this launch, and nothing can be ticked until a scan.
        let check: ListCheck?
        /// Partly held back by an open app: `14 MB in use by Slack`.
        let inUse: String?
        /// All it holds asks for a tick of its own (`CleanHeadroomBasis.ownTicks`) and nothing is ticked: its box opens the row.
        var opensToTick = false
        /// Once open, its box ticks the unavailable simulators in it too (`cardClick(listed:)`), all of them listed by then.
        var ticksOnceOpen = false
        /// What the group is, the catalogue's sentence; nil while an app in use takes its line.
        var about: String?
        /// `about` stands in the row; false for a group a scan ticks something of, whose name and pill say enough: it is the row's tooltip (D367).
        var saysAbout = true
        /// Where Clean sends all of its items, for a group that lists apps (`CleanRoute.shared`); nil when they part ways.
        var route: CleanRoute?
        /// The last scan left sandboxed apps out of it.
        var sandboxed: SandboxedAppsLine?
        /// What the scan measured in it and does not offer (`SmartCleanLockedCaches`), under its line.
        var locked: [SmartCleanLockedCaches.Line] = []
        /// Everything of it is left out or locked: its box is off and there is nothing to open.
        var heldOnly = false

        /// The quiet words beside its name, in their own column: `Rebuilds itself · deleted for good`. A sentence that names the Trash is not
        /// said twice. `inUse` follows them in the warning orange.
        var note: String {
            let sentence = inUse == nil && saysAbout ? about : nil
            let way = sentence?.contains("Trash") == true ? nil : route?.groupWords
            return [pill, way, sentence].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        }

        /// A press on its box opens or closes the row and ticks nothing.
        func boxDiscloses(open: Bool) -> Bool { opensToTick && !boxTicksListed(open: open) }
        /// A press on its box ticks every unavailable simulator in it, which only an open row may: a repeat of the press that opened or
        /// cleared it must not.
        func boxTicksListed(open: Bool) -> Bool { open && ticksOnceOpen && check == .off }
        enum BoxPress: Equatable { case disclose, tick, tickListingAll, ignore }
        /// What a press on its box does. `repeated`: the second of a double click or a held key (`StatsClick.isRepeat`).
        func boxPress(open: Bool, repeated: Bool) -> BoxPress {
            if boxTicksListed(open: open) { return repeated ? .ignore : .tickListingAll }
            return boxDiscloses(open: open) ? .disclose : .tick
        }
        static let ticksListedHint = "Ticks the unavailable simulators too"

        /// Nothing of it is ticked: its figure is gray.
        var quiet: Bool { check == .off || check == nil }
        /// Its items open inside the row (D80); a kept scan's row has none to show.
        var discloses: Bool { check != nil && !heldOnly }
        /// Why its box is off when `heldOnly`.
        var heldOnlyReason: String {
            sandboxed != nil ? SandboxedAppsLine.onlyReason : SmartCleanLockedCaches.lockedOnlyReason
        }
    }

    enum Body: Equatable {
        /// The groups, ticks live.
        case groups
        /// The last scan's groups, kept across a relaunch for 7 days: figures only, no ticks, Scan Again to clean (D17).
        case kept
        /// The first scan runs; nothing found yet.
        case scanning
        /// Smart Clean's own Clean runs: its groups and where each stands (D315).
        case cleaning
        /// A scan found nothing to clean (D37).
        case nothing
        /// Never scanned (or the last scan is older than 7 days): the tile scans instead of opening this sheet; it says so if reached.
        case never
    }

    static let title = "Smart Clean"
    static let keptNote = "These figures are from the last scan. Scan again to choose what to clean."
    static let nothingSelected = "Nothing selected"
    static let scanAgain = "Scan Again"
    static let stop = "Stop"
    /// The header's words for a scan the person stopped, before the scan's age: said plainly, never as a warning (D267).
    static let scanStopped = "Scan stopped"
    /// The footer's tick box (release 0.17 B12; D367): it ticks every group, or clears them all when every one is on.
    static let selectAll = "Select all groups"
    static let selectAllHint = "Ticks every group, or clears them all"

    /// The result banner after a folder Smart Clean run (D103): shown inside the Review sheet without touching the Smart Clean tile.
    struct FolderResult: Equatable {
        let title: String
        let detail: String?
        let warning: Bool
        let offersEmptyTrash: Bool

        @MainActor static func make(clean: CleanState, appName: OpenAppName = .system) -> FolderResult? {
            guard clean.phase != .executing, let done = SmartCleanRefreshDone.make(clean: clean, appName: appName) else { return nil }
            let lead = done.freedBytes > 0 ? "\(done.title) · \(done.freedLine)" : done.title
            let detail = done.lines.map(\.text).joined(separator: " ")
            let offersEmptyTrash = done.lines.contains { $0.action == .emptyTrash }
            return FolderResult(title: lead, detail: detail.isEmpty ? nil : detail, warning: done.leftSome || done.stopped,
                                offersEmptyTrash: offersEmptyTrash)
        }
    }

    let body: Body
    /// "23.4 GB selected of 39.92 GB found · scanned 2 days ago".
    let subtitle: String
    var rows: [Row]
    /// The folder being scanned when scoped to a folder (`~/Projects`, D103); nil on the whole Mac.
    var folder: String?
    /// The result of a folder Smart Clean run; nil on the whole Mac or before a run.
    var folderResult: FolderResult?
    /// What TinySift found and cannot remove (report-only): a size, no tick, one action (D30; Kept → where: "beside the report-only
    /// groups").
    var manual: [SmartCleanManualLine] = []
    /// What open apps hold back that a Clean would take (`SmartCleanHeldCaches.apps`): Clean's confirmation says so, and the list only as `listedApps`.
    var openApps: [SmartCleanHeldCaches.OpenApp] = []
    /// The selection's parts in the confirmation's words (`CleanCopy.splitLine`, D55); nil when nothing is ticked.
    var footer: String?
    /// "Clean 23.4 GB…", the round button's figure (`SmartCleanBand.cleanTitle`); its "…" opens the confirmation.
    var cleanTitle: String = "Clean"
    var canClean = false
    /// Why Clean is off now (`CleanCardsOperations.blocker`); nil when it can act or nothing is ticked.
    var cleanHeld: String?
    /// The footer's one button while a finished clean's result stands and nothing is ticked, one that left no group included (D302); nil otherwise.
    var nextStep: SmartCleanNextStep?
    /// A listed group's size counts as left whatever is ticked: projects in use alone count only their ticks.
    /// What open apps hold counts too, where the found figure does (`FoundMore.heldBytes`).
    var countsLeft = false
    /// What is left, for the head after a clean; nil when the listed sizes are no part of the figure.
    var leftToClean: String? { allCheck != nil || countsLeft ? summary?.found : nil }
    /// Why the last scan, preview or Clean failed (`CleanState.error`), as Smart Clean's page shows it in its notices; nil when none, and
    /// for a scan the person stopped (`stopped`).
    var notice: String?
    /// The person stopped the last scan: the header says so, with no warning line (`CleanState.stoppedScanSaid`).
    var stopped = false
    /// Why a tick does nothing now (a scan or a clean runs, `CleanReviewPanelModel.lockReason`).
    var locked: String?
    /// Select all's box: on when all it takes is ticked, off when no group has anything ticked, mixed otherwise
    /// (`SmartCleanRefreshResults.allCheck`); nil when it takes nothing (a kept scan, no groups, only projects in use or `ownTicks`).
    /// Locked by `locked`, as the rows' ticks are.
    var allCheck: ListCheck?
    /// A scan runs: the header's Scan Again reads Stop.
    var scanning = false
    /// While a scan runs with nothing to list yet, its place and count, as Smart Clean's tile draws them (D153); nil before core's first
    /// count, when the body says `Scanning…` over an empty bar.
    var scan: SmartCleanScanLine?
    /// While a scan runs with nothing of an earlier one to list: every group and where it stands (D280).
    var scanList: SmartCleanScanList?
    /// While Smart Clean's own Clean runs: the groups in it and where each stands (D315).
    var runList: SmartCleanRunList?
    /// While a scan runs over an earlier one's groups, its place and count (D281); nil before core's first count.
    var rescan: SmartCleanScanLine?
    /// `scanned 2 days ago`; nil for a folder's Smart Clean, which keeps no scan.
    var age: String?
    /// A scan from before this launch: how old it is, `2 days ago`, for the banner over its gray list (D353); nil otherwise.
    var lastScanAge: String?
    /// The figure over the list (D254); nil when no group is listed.
    var summary: BoardReviewSummary?
    /// The groups the last scan could not read in full (D255); nil when it read them all, while a scan runs, and on a kept scan.
    var gap: BoardReviewGap?
    /// The scan ticks something of what it found, so its Clean can open the confirmation. It does not follow the ticks: clearing them by
    /// hand moves nothing in the list.
    var scanTicks = true
    /// A group was skipped for something open that no line gives a size for (a build tool, or an app whose files a scan never ticks), so an empty
    /// list says only what could be scanned.
    var skipsUnsaid = false
    /// The open apps under a list the scan ticked nothing in: no confirmation can open to say what was skipped. Else empty, as when the
    /// second section has their line.
    var listedApps: [SmartCleanHeldCaches.OpenApp] {
        guard sections?.openApps == nil else { return [] }
        guard body == .nothing || body == .groups && (!scanTicks || rows.allSatisfy(\.heldOnly)) else { return [] }
        return openApps
    }
    /// How many groups the person turned off (`SmartCleanGroups`); 0 for a folder's Smart Clean, which reads by its own list.
    var groupsOff = 0
    /// The groups a row's menu may turn off now.
    var canLeaveOut: Set<String> = []
    /// The places a scan names now.
    var places = SmartCleanPlaces.placeCount
    /// The groups under `Ready to clean` and `Also found, not selected`, in `rows`' order; nil draws them as one list.
    var sections: FoundMoreSections?
    /// `Adding Browser Caches`: a held app closes, or what it held is scanned, and Clean waits.
    var adding: String?
    /// The scanned groups with nothing to clean (D256), by reason, without the groups `gap` holds or a line of `manual` tells of.
    var emptySections: [BoardReviewEmptySection] = []

    /// What a scan that found nothing says: over what it read alone when it read or looked at less than everything.
    var nothingWords: String {
        if gap != nil || skipsUnsaid { return BoardReviewGap.nothingInTheRest }
        return folder != nil ? FolderScopeCopy.emptyTitle : BoardClean.nothing
    }

    /// The header's words under D254: the scan's age, or what the sheet waits for; the figures stand under it.
    var caption: String? {
        switch body {
        case .kept where lastScanAge != nil: stopped ? Self.scanStopped : nil
        case .groups, .kept, .nothing: afterStop(age)
        case .scanning, .never, .cleaning: afterStop(subtitle)
        }
    }

    /// The whole Mac's sheet before its first results stands on its own body, with its button there: no footer, no schedule.
    /// A folder's keeps its footer, and a scan that lists its groups (D280) is a list.
    var standsAlone: Bool { folder == nil && (body == .never || body == .scanning && scanList == nil) }
    /// The header's words over that body: only a stop, which the body does not say, or where it stands.
    var aloneCaption: String { stopped ? Self.scanStopped : body == .scanning ? BoardTileContent.scanning : BoardTools.notScannedYet }
    /// `Scanning Xcode`, or `Scanning…` before core names a place.
    var scanTitle: String { scan?.place.map { "Scanning \($0)" } ?? BoardTileContent.scanning }

    /// `Scan stopped · scanned 16 minutes ago`. Never scanned, the body says `subtitle` already, so the header says only the stop.
    private func afterStop(_ words: String?) -> String? {
        guard stopped else { return words }
        return [Self.scanStopped, body == .never ? nil : words].compactMap { $0 }.joined(separator: " · ")
    }

    /// The footer's words under D254: a held control's reason first (D152), then how many groups are ticked.
    var countWords: String {
        guard body == .groups, cleanHeld == nil, locked == nil else { return footerWords }
        // A group with its box off is not one of those to select.
        return BoardReviewSummary.count(rows.filter { !$0.quiet }.count, of: rows.filter { !$0.heldOnly }.count, partly: rows.filter { $0.check == .mixed }.count,
                                        cleans: canClean)
    }

    /// The footer's words (D152): while a control is held, why (Clean's hold, then Scan Again's lock), never only in a tooltip; while
    /// Smart Clean scans with nothing to list, that the scan must finish, with no button (build line (5)); else the selection's split in the
    /// confirmation's words, or `Nothing selected`. They take the split's place, so the footer gains no line.
    var footerWords: String {
        if body == .cleaning { return SmartCleanRunList.closes }
        if body == .scanning { return CleanCopy.waitForScan }
        return cleanHeld ?? locked ?? footer ?? Self.nothingSelected
    }

    /// The scanning body's words: Smart Clean's tile's caption for the same scan (`Scanning · Xcode · 21 of 54 places`), or the folder
    /// scan's own title (FS9).
    var scanWords: String { folder != nil ? FolderScopeCopy.scanningTitle : BoardClean.scanningCaption(scan) }
    /// The scanning body's bar: places checked of the places the scan names (D34, D153); 0 before core's first count.
    var scanShare: Double { (scan ?? rescan).map { $0.total > 0 ? min(1, Double($0.completed) / Double($0.total)) : 0 } ?? 0 }

    /// A list of groups at work, the scan's or the Clean's, which keeps the one at work in view; each is a list of its own.
    enum WorkList: Hashable { case scan, clean }
    var workList: WorkList? { runList != nil ? .clean : scanList != nil ? .scan : nil }
    var workID: String? { runList?.currentID ?? scanList?.currentID }
    /// The rows of either.
    var workRows: Int { runList?.rows.count ?? scanList?.rows.count ?? 0 }

    /// The sheet while Smart Clean's own Clean runs: nothing to tick, scan or clean until it ends.
    static func running(_ list: SmartCleanRunList) -> BoardReview {
        var review = BoardReview(body: .cleaning, subtitle: CleanCopy.cleaning, rows: [])
        review.runList = list
        return review
    }

    /// The row the sheet scrolls to as it opens: none at the top, a group's own row.
    func row(for focus: BoardReviewFocus) -> String? {
        switch focus {
        case .top, .goal: nil
        case .group(let id): rows.contains { $0.id == id } ? id : nil
        }
    }

    /// The group a focus opens with its items (D79), when its row can show items; none at the top.
    func opened(by focus: BoardReviewFocus) -> String? {
        guard case .group(let id) = focus, rows.first(where: { $0.id == id })?.discloses == true else { return nil }
        return id
    }

    /// Select all's click (B12): `SmartCleanRefreshResults.tickAll`, made of the rows' own tick, so it takes nothing a row's tick would not,
    /// and refused under the rows' lock (`CleanReviewPanelModel.lockReason`).
    @MainActor static func tickAll(in clean: CleanState) {
        SmartCleanRefreshResults.make(clean: clean).tickAll(in: clean)
    }

    // MARK: From the window's state

    /// The sheet on `clean` (the whole home's state, or a folder's when `folder` is set, D103). `busy`: another action holds the app's
    /// guard (`ActionState`). `queues`: a press while the scan is held queues it, so nothing before this session's first scan is locked.
    @MainActor static func make(clean: CleanState, busy: Bool, now: Date, appName: OpenAppName = .system,
                                xcode: XcodePresence = .system, folder: String? = nil,
                                heldLine: (SmartCleanHeldCaches.Held) -> SmartCleanHeldCaches.Line = { .init(held: $0, action: .none) },
                                adding: String? = nil, containersReadable: Bool = false, queues: Bool = false) -> BoardReview {
        let locked = SmartCleanLockedCaches.byCard(categories: clean.heldCategories, entries: clean.smartCards)
        var review = sheet(clean: clean, busy: busy, now: now, appName: appName, xcode: xcode, folder: folder, locked: locked,
                           sandboxed: SandboxedAppsLine.of(leftOut: clean.containersLeftOut, readable: containersReadable))
        if review.body == .groups || review.body == .nothing {
            review.openApps = SmartCleanHeldCaches.apps(categories: clean.heldCategories, entries: clean.smartCards, appName: appName, line: heldLine)
            // A group an app holds whole is never said to hold nothing.
            let whole = SmartCleanHeldCaches.byCard(categories: clean.heldCategories, entries: clean.smartCards, appName: appName)
            // One with no size was not read, so its line alone does not make the list whole.
            let said = Set(review.openApps.filter { $0.line.held.bytes != nil }.flatMap(\.line.held.processes))
            review.skipsUnsaid = whole.values.joined().contains { !said.contains($0.process) }
            review.scanTicks = review.openApps.isEmpty || ticksAhead(clean)
        }
        if review.body == .groups {
            review.divide(clean: clean)
            review.route(clean: clean)
        }
        if let adding, review.body == .groups || review.body == .nothing {
            review.adding = adding
            review.nextStep = nil
            review.cleanHeld = adding
        }
        review.folder = folder
        // `Scan Without It` answers its question for good, so it waits while its scan could not start.
        if folder == nil, review.body == .never || review.body == .kept, !queues { review.locked = clean.scanBlockedReason }
        if folder == nil { review.age = clean.lastScan.map { "scanned \($0.age(at: now))" } }
        if folder == nil {
            let on = clean.smartCards.filter { $0.part == .idle }.map(\.card.id)
            review.groupsOff = SmartCleanGroups.all.count - on.count
            review.canLeaveOut = clean.canChangeIdleDays && adding == nil && on.count > 1 ? Set(on) : []
            review.places = clean.smartScanIDs.count
        }
        if folder != nil { review.folderResult = FolderResult.make(clean: clean, appName: appName) }
        review.stopped = clean.stoppedScanSaid
        review.notice = review.stopped ? nil : clean.error?.message
        return review
    }

    /// Whether a scan would tick something of what is left now: the scan's own rule, less what a run took or a Kept rule holds.
    @MainActor private static func ticksAhead(_ clean: CleanState) -> Bool {
        let scope = CleanCatalog.startsSelected.intersection(clean.smartScanSet)
        let left = clean.categories.filter { scope.contains($0.id) }.map { CleanState.withoutGone($0, gone: clean.goneIDs) }
        return !CleanState.preselected(FfiDiscovery(discoveryId: "review", categories: left), held: clean.protection.heldIDs, mode: clean.deleteMode).isEmpty
    }

    @MainActor private static func sheet(clean: CleanState, busy: Bool, now: Date, appName: OpenAppName, xcode: XcodePresence,
                                         folder: String?,
                                         locked: [String: [SmartCleanLockedCaches.Line]], sandboxed: SandboxedAppsLine?) -> BoardReview {
        let status = SmartCleanStatus.of(clean)
        let age = clean.lastScan.map { "scanned \($0.age(at: now))" }
        switch status.mode {
        case .idle:
            guard folder == nil, let saved = clean.lastScan?.freshCards(at: now), !saved.isEmpty else {
                return BoardReview(body: .never, subtitle: folder != nil ? FolderScopeCopy.idleTitle : CleanStageCopy.idleTitle, rows: [])
            }
            var review = kept(saved, age: age, held: clean.lastScan?.held ?? 0)
            review.lastScanAge = clean.lastScan?.age(at: now)
            return review
        case .scanning, .results:
            let results = SmartCleanRefreshResults.make(clean: clean, appName: appName)
            let scanning = status.mode == .scanning
            if results.rows.isEmpty, locked.isEmpty, scanning || sandboxed == nil {
                // Nothing of this launch to show yet: the last scan's groups stand, gray, until the new ones are in.
                if scanning, folder == nil, ReadyAtLaunchSwitch.isOn, clean.discovery == nil, let saved = clean.lastScan?.freshCards(at: now), !saved.isEmpty {
                    var review = kept(saved, age: age, held: clean.lastScan?.held ?? 0)
                    review.scanning = true
                    review.footer = KeptList.scanningNote
                    if clean.progress != nil { review.rescan = clean.scanTracker.line }
                    return review
                }
                let emptyLead = folder != nil ? FolderScopeCopy.emptyTitle : BoardClean.nothing
                var review = BoardReview(body: scanning ? .scanning : .nothing,
                                         subtitle: scanning ? BoardTileContent.scanning : [emptyLead, age].compactMap { $0 }.joined(separator: " · "),
                                         rows: [])
                review.scanning = scanning
                // `scanTracker` is not observed; the sheet's host reads `progress` so each of core's updates redraws it.
                review.scan = scanning && clean.progress != nil ? clean.scanTracker.line : nil
                review.scanList = scanning ? SmartCleanScanList.of(clean) : nil
                if folder == nil, !scanning { review.nextStep = SmartCleanNextStep.afterAll(clean: clean, results: results) }
                review.manual = scanning ? [] : SmartCleanManual.lines(clean: clean, xcode: xcode)
                if !scanning { review.readGaps(results, clean: clean, appName: appName) }
                return review
            }
            let split = SmartCleanSelectedToClean.split(removal: results.layout.selection, clean: clean)
            let scope = BoardReviewClean.scope(removal: results.layout.selection, clean: clean, folder: folder)
            let blocked = results.band.canClean ? BoardReviewClean.held(scope, clean: clean, busy: busy) : nil
            var review = live(results, split: split, age: age, held: FoundMore.heldBytes(in: clean))
            review.manual = SmartCleanManual.lines(clean: clean, xcode: xcode)
            review.cleanHeld = blocked
            review.locked = CleanReviewPanelModel.lockReason(clean)
            review.scanning = scanning
            if folder == nil, !scanning, review.locked == nil { review.nextStep = SmartCleanNextStep.make(clean: clean, results: results) }
            review.readGaps(results, clean: clean, appName: appName)
            // The row says what a finished scan missed; the grid stays while the next one runs, as the rows do.
            if scanning { review.gap = nil }
            if scanning, clean.progress != nil { review.rescan = clean.scanTracker.line }
            review.place(locked, entries: clean.smartCards)
            if let sandboxed { review.place(sandboxed, entries: clean.smartCards) }
            return review
        }
    }

    /// Puts the groups in their two sections, with what open apps hold as a line of the second, and says what the added groups are.
    @MainActor private mutating func divide(clean: CleanState) {
        let cards = Dictionary(clean.smartCards.map { ($0.card.id, $0.card) }, uniquingKeysWith: { first, _ in first })
        for index in rows.indices where rows[index].inUse == nil {
            if let about = cards[rows[index].id].flatMap({ FoundMore.about($0, categories: clean.categories) }) { rows[index].about = about }
        }
        let ready = FoundMore.ready(in: clean)
        for index in rows.indices where ready.contains(rows[index].id) { rows[index].saysAbout = false }
        let layout = SmartCleanCards.make(clean: clean, basis: clean.cachedHeadroomBasis)
        guard !layout.cards.isEmpty else { return }
        let held = FoundMore.heldBytes(in: clean)
        let open = FoundMore.names(openApps.filter { $0.line.held.bytes != nil }.map(\.line.held.app))
            .flatMap { held > 0 ? FoundMoreSections.OpenApps(names: $0, bytes: held) : nil }
        sections = FoundMoreSections(cards: layout.cards, rows: rows.map(\.id), ready: ready, openApps: open)
        // The rows follow the order drawn: opening one asks which of two stands above the other.
        guard let sections else { return }
        let byID = Dictionary(rows.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let lines = [sections.ready, sections.rest].compactMap { $0 }.flatMap(\.lines).map(\.id)
        rows = lines.compactMap { byID[$0] }
    }

    /// Says where a group's items go on its own line, once, when they all go one way.
    @MainActor private mutating func route(clean: CleanState) {
        let entries = Dictionary(clean.smartCards.map { ($0.card.id, $0) }, uniquingKeysWith: { first, _ in first })
        for index in rows.indices where rows[index].discloses {
            rows[index].route = entries[rows[index].id].flatMap { CleanRoute.shared(by: $0, in: clean) }
        }
    }

    /// Puts the line about sandboxed apps in App Caches, under its row or as a row of its own when nothing else of it was found.
    @MainActor private mutating func place(_ sandboxed: SandboxedAppsLine, entries: [CleanCatalog.SmartEntry]) {
        let id = SandboxedAppsLine.cardID
        guard let card = entries.first(where: { $0.card.id == id })?.card else { return }
        if !rows.contains(where: { $0.id == id }) {
            rows.append(Row(id: id, name: CleanCatalog.cardNames[id] ?? card.title, symbol: SmartCleanGroupSymbol.of(id), pill: card.pill,
                            pillWarns: card.tone == .danger, figure: "", figureSpoken: "", of: nil, check: .off, inUse: nil,
                            about: card.caption, heldOnly: true))
        }
        for index in rows.indices where rows[index].id == id { rows[index].sandboxed = sandboxed }
        emptySections = emptySections.compactMap { $0.without(id) }
    }

    /// Puts the locked lines in their groups: under the row a group has, or as a row of its own after the others when that is all there is
    /// in it.
    @MainActor private mutating func place(_ locked: [String: [SmartCleanLockedCaches.Line]], entries: [CleanCatalog.SmartEntry]) {
        for index in rows.indices { rows[index].locked = locked[rows[index].id] ?? [] }
        let listed = Set(rows.map(\.id))
        for entry in entries {
            let lines = locked[entry.card.id] ?? []
            guard entry.part == .idle, !listed.contains(entry.card.id), !lines.isEmpty else { continue }
            rows.append(Row(id: entry.card.id, name: CleanCatalog.cardNames[entry.card.id] ?? entry.card.title,
                            symbol: SmartCleanGroupSymbol.of(entry.card.id), pill: entry.card.pill, pillWarns: entry.card.tone == .danger,
                            figure: "", figureSpoken: "", of: nil, check: .off, inUse: nil,
                            about: entry.card.caption, locked: lines, heldOnly: true))
        }
    }

    /// Sorts the groups with no row, and the rows whose figure is a floor, into the warning row (D255) and the grid under it (D256): a
    /// group is in one of them, so one that was not read is never said to hold nothing. `manual` is set before: what it says is not said again.
    @MainActor private mutating func readGaps(_ results: SmartCleanRefreshResults, clean: CleanState, appName: OpenAppName) {
        let unread = SmartCleanUnread.groups(categories: clean.categories, rowOrder: rows.map(\.id), cards: clean.smartCards)
        var gaps: [BoardReviewGap.Group] = []
        for card in results.layout.empty {
            let cause: BoardReviewGap.Cause? = switch card.reason {
            case .unread: .unread
            case .needsAccess: .needsAccess
            case .leftOut(let apps): .leftOut(apps)
            case .failed: .failed
            // Clean's confirmation names a held group's app (`openApps`).
            case .nothingFound, .cleaned, .nothingToClean, .needsAdministrator, .held: nil
            }
            guard let cause else { continue }
            gaps.append(BoardReviewGap.Group(id: card.id, name: card.name, cause: cause, alsoUnread: unread.contains { $0.id == card.id }))
        }
        let floors = Set(clean.categories.filter(CleanCopy.isLowerBound).map(\.id))
        for group in unread where !gaps.contains(where: { $0.id == group.id }) {
            // With no floor among its categories, all it lacks is Safari.
            let partly = clean.smartCards.contains { $0.card.id == group.id && !floors.isDisjoint(with: $0.card.categoryIDs) }
            gaps.append(BoardReviewGap.Group(id: group.id, name: group.name, cause: partly ? .partly : .needsAccess))
        }
        // A group with rows of its own says which apps' data was left out of it too.
        for (card, apps) in SandboxAndWebCaches.leftOutGroups(clean.categories, entries: clean.smartCards) where !gaps.contains(where: { $0.id == card.id }) {
            gaps.append(BoardReviewGap.Group(id: card.id, name: CleanCatalog.cardNames[card.id] ?? card.title, cause: .leftOut(apps)))
        }
        gap = BoardReviewGap(gaps)
        var missed = Set(gaps.map(\.id))
        missed.formUnion(SmartCleanHeldCaches.byCard(categories: clean.heldCategories, entries: clean.smartCards, appName: appName).keys)
        missed.formUnion(SmartCleanLockedCaches.byCard(categories: clean.heldCategories, entries: clean.smartCards).keys)
        let told = Set(manual.map(\.id))
        let categories = Dictionary(clean.smartCards.map { ($0.card.id, $0.card.categoryIDs) }, uniquingKeysWith: { first, _ in first })
        emptySections = BoardReviewEmptySection.make(results.layout.empty.compactMap { card in
            let reason: BoardReviewEmptySection.Reason? = switch card.reason {
            case .nothingFound, .nothingToClean: .nothing
            case .cleaned: .cleaned
            // Its own line over the grid says so already, with its size and its command.
            case .needsAdministrator: told.isDisjoint(with: categories[card.id] ?? []) ? .administrator : nil
            case .unread, .needsAccess, .leftOut, .held, .failed: nil
            }
            guard let reason, !missed.contains(card.id) else { return nil }
            return (id: card.id, name: card.name, reason: reason)
        })
    }

    /// The groups of this session's scan, ticks live. `held`: what open apps hold back, in the found figure beside a group.
    static func live(_ results: SmartCleanRefreshResults, split: HeroFigures.CleanSplit, age: String?, held: UInt64 = 0) -> BoardReview {
        let byID = Dictionary(results.rows.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        // A group that counts only once ticked has its place before that too.
        let order = BoardClean.ordered(results.layout.cards.map {
            (id: $0.id, bytes: $0.countsOnlyTicks ? $0.availableBytes : $0.foundBytes, mark: $0.foundMark)
        }).map(\.id)
        let ordered = order.compactMap { byID[$0] } + results.rows.filter { !order.contains($0.id) }
        let rows = ordered.map { row in
            let inUse: String? = if case .inUse(let text) = row.line { text } else { nil }
            let about: String? = if case .caption(let text) = row.line { text } else { nil }
            return Row(id: row.id, name: row.name, symbol: SmartCleanGroupSymbol.of(row.id), pill: row.outcome, pillWarns: row.outcomeWarns,
                       figure: row.figure, figureSpoken: row.figureSpoken, of: row.of, check: row.check, inUse: inUse,
                       opensToTick: row.groupClick == .nothing && row.check == .off,
                       ticksOnceOpen: row.ticksOnceOpen, about: about)
        }
        let held = results.layout.cards.isEmpty ? 0 : held
        let found = results.layout.cards.reduce(held) { $0.saturatingAdd($1.foundBytes) }
        let foundMark = CleanSizeMark.combined(results.layout.cards.map(\.foundMark))
        // Only a group outside the total was found: its row says its size.
        let nothingCounted = found == 0 && results.layout.cards.contains(where: \.countsOnlyTicks)
        let foundText = nothingCounted ? FoundMore.nothingReady : "\(CleanFigure.amount(found, mark: foundMark)) found"
        // Found is what the groups' clicks take, on the tile too; more ticked by hand in Review is never "of" it.
        let joins = results.band.bytes > found ? " selected · " : " selected of "
        let lead = results.band.canClean && results.band.bytes > 0 ? "\(results.band.figureText)\(joins)\(foundText)" : foundText
        var review = BoardReview(body: .groups, subtitle: [lead, age].compactMap { $0 }.joined(separator: " · "), rows: rows)
        review.allCheck = results.offersSelectAll ? results.allCheck : nil
        review.countsLeft = held > 0 || results.layout.cards.contains { !$0.isInUse && $0.foundBytes > 0 }
        let parts = split.total > 0 || split.toPrune > 0
        review.footer = results.band.canClean ? (parts ? CleanCopy.splitLine(split) : nil) : nil
        let figure = CleanFigure(bytes: found, mark: foundMark)
        // Ticked by hand beyond what a group's click takes never fills more of the bar than the group has.
        let ticked = results.layout.cards.reduce(UInt64(0)) { $0.saturatingAdd(min($1.selectedBytes, $1.foundBytes)) }
        review.summary = nothingCounted ? nil : BoardReviewSummary(
            lead: figure.lead, figure: figure.measure + figure.trail, spokenFigure: figure.spoken, live: true,
            selectedFigure: results.band.canClean ? results.band.figureText : nil, found: found, ticked: ticked,
            rest: BoardReviewSummary.rest(of: split, selected: results.band.bytes))
        review.cleanTitle = results.band.cleanTitle
        review.canClean = results.band.canClean
        return review
    }

    /// The last scan's groups after a relaunch: what each held, no ticks; Scan Again to clean.
    static func kept(_ cards: [CleanLastScan.Card], age: String?, held: UInt64 = 0) -> BoardReview {
        let catalogue = CleanCatalog.smartCards(projectsOn: ProjectsPageSwitch.isOn)
        let entries = Dictionary(catalogue.map { ($0.card.id, $0.card) }, uniquingKeysWith: { first, _ in first })
        let groups = BoardClean.ordered(cards.filter { entries[$0.id] != nil }.map { (id: $0.id, bytes: $0.found, mark: $0.foundMark ?? .exact) })
        let noBuild = Dictionary(cards.compactMap { card in card.noBuild.map { (card.id, $0) } }, uniquingKeysWith: { first, _ in first })
        var rows = groups.compactMap { group -> Row? in
            guard let entry = entries[group.id] else { return nil }
            let figure = CleanFigure.amount(group.bytes, mark: group.mark)
            let spoken = [group.mark.spokenLead, CleanCopy.bytes(group.bytes)].filter { !$0.isEmpty }.joined(separator: " ")
            // The scan kept a group in use for what was ticked of it, so that part is counted.
            let isInUse = group.id == CleanCatalog.recentProjectsID
            return Row(id: group.id, name: CleanCatalog.cardNames[group.id] ?? entry.title, symbol: SmartCleanGroupSymbol.of(group.id),
                       pill: isInUse ? SmartCleanBuildOutputCopy.inUse : noBuild[group.id]?.pill ?? entry.pill, pillWarns: entry.tone == .danger, figure: figure, figureSpoken: spoken, of: nil, check: nil,
                       inUse: nil, about: FoundMore.about(entry, categories: []) ?? entry.caption)
        }
        let held = rows.isEmpty ? 0 : held
        if held > 0 {
            let figure = CleanCopy.bytes(held)
            rows.append(Row(id: FoundMoreSections.Line.openApps.id, name: FoundMoreSections.OpenApps.title, symbol: FoundMoreSections.OpenApps.symbol,
                            pill: "", pillWarns: false, figure: figure, figureSpoken: figure, of: nil, check: nil, inUse: nil,
                            about: FoundMoreSections.OpenApps.keptAbout))
        }
        let found = groups.reduce(held) { $0.saturatingAdd($1.bytes) }
        let foundText = "\(CleanFigure.amount(found, mark: BoardClean.mark(groups))) found"
        var review = BoardReview(body: .kept, subtitle: [foundText, age].compactMap { $0 }.joined(separator: " · "), rows: rows)
        review.footer = keptNote
        let figure = CleanFigure(bytes: found, mark: BoardClean.mark(groups))
        review.summary = BoardReviewSummary(lead: figure.lead, figure: figure.measure + figure.trail, spokenFigure: figure.spoken, live: false,
                                            selectedFigure: nil, found: found, ticked: 0)
        return review
    }
}

// MARK: Clean

/// The sheet's Clean: the round button's scope (the selected groups, `SmartCleanRefreshConfirmation.scope`) through the app's one
/// preview, confirmation and run (`CleanCardsOperations.requestClean`). The Trash alone confirms as "Empty the Trash?" naming the Trash
/// (D28, `CleanCardsConfirmation`), as Done's Empty Trash does.
@MainActor enum BoardReviewClean {
    static let trashName = "the Trash"

    /// What Clean confirms and runs: exactly the selection's items, under the selected groups' name, the Trash's when it is all, or the
    /// folder's `~/` path when scoped to a folder (FS9, D103).
    static func scope(removal: CleanRemoval, clean: CleanState, folder: String? = nil) -> CleanControlScope {
        let named = removal.categoryIDs == [CleanCardsOperations.trashID] ? trashName : SmartCleanRefreshConfirmation.scopeName
        var scope = SmartCleanCards.confirmationScope(name: named, removal: removal, clean: clean)
        scope.folder = folder
        scope.leadsWithFigure = folder == nil
        return scope
    }

    /// Why Clean would not reach its dialog now, so the button is off with the reason rather than a press that does nothing:
    /// `CleanCardsOperations.blocker`, then what `CleanState` refuses before a preview (an error that needs a rescan, the saved rules
    /// not read, a preview that already failed for these ticks).
    static func held(_ scope: CleanControlScope, clean: CleanState, busy: Bool) -> String? {
        if let held = operations(clean: clean).blocker(scope, busy: busy) { return held }
        if clean.error?.needsRescan == true { return [clean.error?.message, CleanCopy.scanFirst].compactMap { $0 }.joined(separator: " ") }
        if !clean.protection.permitsCleanup { return clean.protection.blockedReason ?? CleanCopy.protectionNotLoaded }
        if let failed = clean.previewFailedFor, Set(failed) == scope.candidateIDs { return clean.error?.message ?? CleanCopy.scanFirst }
        return nil
    }

    /// Smart Clean's operations with its hooks: the run is Smart Clean's own (its page shows Cleaning and Done for it), a confirmed
    /// Clean that never ran puts the ticks back, and `confirmed` runs on every confirm no other scan held up, whether or not the run
    /// then started (`CleanState` refused an expired preview or a busy guard: Smart Clean's page shows why).
    /// `started` hands over the confirmed Clean and its run (nil when none started): the board waits on it for the Result sheet (D70).
    static func operations(clean: CleanState, navigation: CleanCardsNavigation = CleanCardsNavigation(), permissions: PermissionsState? = nil,
                           confirmed: @escaping @MainActor () -> Void = {},
                           started: @escaping @MainActor (CleanConfirmed) -> Void = { _ in }) -> CleanCardsOperations {
        var operations = CleanCardsOperations(clean: clean, navigation: navigation, screen: .cachesLogs, permissions: permissions,
                                              hooks: SmartCleanRefreshConfirmation.hooks(clean: clean, started: { confirmed(); started($0) }))
        operations.screenScoped = false
        return operations
    }

    /// Clean pressed: the selection as the board shows it, nothing more. `ask` lets the sheet drop the press (`AppState.boardCleanAsk`);
    /// `present` replaces the dialog in checks.
    static func request(clean: CleanState, busy: Bool, folder: String? = nil, navigation: CleanCardsNavigation = CleanCardsNavigation(),
                        permissions: PermissionsState? = nil, ask: CleanAsk? = nil, deletingForGood: Bool? = nil, confirmed: @escaping @MainActor () -> Void = {},
                        started: @escaping @MainActor (CleanConfirmed) -> Void = { _ in },
                        present: (@MainActor (CleanState, ConfirmationCopy, String, @escaping @MainActor (Bool) -> Void) -> Void)? = nil) {
        let removal = SmartCleanCards.make(clean: clean, basis: clean.cachedHeadroomBasis).selection
        var operations = operations(clean: clean, navigation: navigation, permissions: permissions, confirmed: confirmed, started: started)
        if let present { operations.showConfirmation = present }
        if let ask { operations.ask = ask }
        operations.deletingForGood = deletingForGood
        operations.requestClean(scope(removal: removal, clean: clean, folder: folder), rowID: nil, busy: busy)
    }
}

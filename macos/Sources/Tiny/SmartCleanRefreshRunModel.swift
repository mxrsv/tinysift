import Foundation
import TinyEngine

// The refreshed Smart Clean page from Clean on: the confirmation's scope name, the run drawn in place, Stop and Done
// (SC-F50, SC-U60, SC-F60 to SC-F62, SC-U70, SC-U71, SC-F70). Logic only: no SwiftUI,
// no disk reads. Every figure comes from today's sources: the run from `CleanRunMeter`, the groups from `SmartCleanCards` (the page
// says group, the code says card), freed from `CleanDoneModel` (FG2), Done's table and band from the Results model
// (`SmartCleanRefreshResults`), the confirmation from `CleanCardsConfirmation`. No selection of its own: the ticks are `CleanState`'s.
//
// Public API
//   SmartCleanRefreshState.of(_:status:ranHere:) / ranHere(_:)   the page's state; Cleaning and Done only for Smart Clean's own run
//   SmartCleanRefreshPageRules              notices (today's), the header's rescan or Stop, a scan that never queues a second full one
//   SmartCleanRefreshConfirmation.scopeName / scope(removal:clean:) / copy(_:removal:clean:)   today's confirmation under `the selected groups`
//   SmartCleanRefreshConfirmation.scope(on:removal:clean:) / hooks(clean:close:)   the routed page's name; its run marked
//   SmartCleanRefreshConfirmation.hooks(clean:started:)   the same, handing over the confirmed Clean (the board's Result sheet)
//   SmartCleanRefreshConfirmation.emptyTrash(clean:permissions:close:) / (clean:permissions:started:)   Done's Empty Trash; the board's
//   SmartCleanRefreshRunPlan(clean:)        built when a run starts: the card of every item, and the figure the person confirmed
//   SmartCleanRefreshRun(meter:plan:at:)    the band (bytes so far of the total, N of M, percent) and each card's status
//   SmartCleanRefreshRun.Status             waiting, running(done, total), done; a card with nothing in the run has none
//   SmartCleanRefreshRunEnd                 the run's last moment in place: the groups it emptied leave, then Done (SC-F62, SC-M05)
//   SmartCleanRefreshDone.make(clean:appName:)   Complete or Stopped, freed (FG2), and `Left to clean`: the results table as it is now
//   SmartCleanRefreshDone.lines(_:)         today's done facts under the band: the Trash and Empty Trash, causes but in-use, macOS holding space

// MARK: State (sections 3.2 to 3.8, 3.11)

/// The new page's five states.
enum SmartCleanRefreshState: Equatable, Sendable {
    case idle, scanning, results, cleaning, done

    /// `mode` is `SmartCleanStatus`'s (does a scan of Smart Clean's places run, or do their results stand). Every scan is the hero, a
    /// rescan from Results or Done too (ledger SR-19, replacing RP12's table kept up); a rescan stopped part way goes back to the results
    /// that stood (SC-F22). Smart Clean's own clean while results stand is drawn in place (SC-U60), and its report is Done (SC-U70) until
    /// the next scan drops it. `executing` and `ranHere` speak for that run only: another feature's run is Results, ticks locked.
    static func derive(mode: SmartCleanMode, executing: Bool, ranHere: Bool) -> Self {
        switch mode {
        case .idle: .idle
        case .scanning: .scanning
        case .results: executing ? .cleaning : ranHere ? .done : .results
        }
    }

    /// `ranHere`: the run `clean` holds is this page's own (`ranHere(_:)`; a scene that drew its own run passes true).
    @MainActor static func of(_ clean: CleanState, status: SmartCleanStatus, ranHere: Bool) -> Self {
        let executing = clean.phase == .executing
        return derive(mode: status.mode, executing: executing && ranHere,
                      ranHere: ranHere && !executing && clean.report != nil && clean.runOutcomes != nil)
    }

    /// The run `clean` holds is the one Smart Clean's own Clean started: while it runs, the running operation is that run; after, `report`
    /// is that run's own (a run that threw left an earlier report). A run started elsewhere (Large Files' Empty Trash) never is.
    @MainActor static func ranHere(_ clean: CleanState) -> Bool {
        guard let mark = clean.smartCleanRun else { return false }
        return clean.phase == .executing ? clean.operation == mark : clean.reportRun == mark
    }
}

// MARK: Page rules (3.11, SC-F22)

@MainActor enum SmartCleanRefreshPageRules {
    /// The header's rescan icon, on Results only (SC-U02); the rescan it starts is the hero, whose Stop cancels it (SR-19, SC-F22).
    static func showsRescan(state: SmartCleanRefreshState) -> Bool { state == .results }

    /// Today's notices (`CleanCardsStatusBars`, as `SmartCleanScreen.notices`): a run in progress, or why a scan, a preview or a run
    /// failed. This page's own run is drawn by the Cleaning band, so its running line is left out; another feature's run keeps it.
    static func showsNotices(state: SmartCleanRefreshState, clean: CleanState) -> Bool {
        clean.phase == .executing ? state != .cleaning : clean.error != nil
    }

    /// Start Scan, the rescan, Scan Again and the held line's Scan again: a scan of every place this state's cards hold, except while Smart Clean's own scan
    /// runs, when a press would only queue a second full scan behind it (the hero shows Stop then).
    static func scan(_ clean: CleanState) {
        guard SmartCleanStatus.of(clean).mode != .scanning else { return }
        clean.scan(categoryIDs: clean.smartScanIDs)
    }

    /// Stop reaches the engine only while a scan or a clean runs (SN6), as on today's page.
    static func stop(_ clean: CleanState) {
        if clean.phase == .scanning || clean.phase == .executing { clean.cancel() }
    }

    /// Why the toolbar's Stop is off while the run goes: macOS's password dialog holds the run, and only its Cancel ends it. Nil when
    /// Stop can act.
    static func stopHeld(_ clean: CleanState) -> String? {
        clean.waitingForAuthentication ? "\(CleanCopy.waitingForAuthentication) \(CleanCopy.authenticationNote)" : nil
    }
}

// MARK: Confirmation (SC-F50)

enum SmartCleanRefreshConfirmation {
    /// The page draws groups, not cards ([I 1]).
    static let scopeName = "the selected groups"

    /// What the band's Clean confirms: today's scope (the selection's items, the band's figure, the projects Recent Projects takes) under
    /// this page's name. Pass it where today's page passes `SmartCleanCards.confirmationScope(name:removal:clean:)`.
    /// `folder`, Smart Clean on one folder: its `~/` path, which the confirmation names (folder-scope FS9).
    @MainActor static func scope(removal: CleanRemoval, clean: CleanState, folder: String? = nil) -> CleanControlScope {
        var scope = SmartCleanCards.confirmationScope(name: scopeName, removal: removal, clean: clean)
        scope.folder = folder
        return scope
    }

    /// The dialog's copy: `base` is the preview's (`CleanCopy.confirmation`, as `CleanState.requestMove()` builds it), named and
    /// amounted by `CleanCardsConfirmation` exactly as today, with this page's scope name.
    @MainActor static func copy(_ base: ConfirmationCopy, removal: CleanRemoval, clean: CleanState) -> ConfirmationCopy {
        CleanCardsConfirmation.copy(base, scope: scope(removal: removal, clean: clean))
    }

    /// Smart Clean's Clean: today's hooks (`SmartCleanReviewFlow.hooks`, the panel closes as the run starts), and the run it started
    /// marked as Smart Clean's own, so the page shows Cleaning and Done for that run and for no other.
    /// The run keeps what a Stop never reached ticked (SR-2), and a confirmed Clean that `CleanState` then refused puts the ticks back
    /// (`CleanRowsHooks.restoresTicksWithoutRun`).
    @MainActor static func hooks(clean: CleanState, close: @escaping @MainActor () -> Void) -> CleanRowsHooks {
        hooks(clean: clean, started: { _ in close() })
    }

    /// The same hooks, handing over the confirmed Clean itself (its run, nil when none started) once the run is marked Smart Clean's: the
    /// board waits on that run to open its Result sheet (widget-board D70).
    @MainActor static func hooks(clean: CleanState, started: @escaping @MainActor (CleanConfirmed) -> Void) -> CleanRowsHooks {
        var hooks = CleanRowsHooks()
        hooks.cleanConfirmed = { confirmed in
            if confirmed.run != nil { clean.markSmartCleanRun(keepsUnreachedTicks: true) }
            started(confirmed)
        }
        hooks.restoresTicksWithoutRun = true
        return hooks
    }

    /// Done's Empty Trash (SC-F71, FG3): the Trash row's own scan, preview and red confirmation, under Smart Clean's hooks, so the run is
    /// Smart Clean's and Done speaks for it.
    @MainActor static func emptyTrash(clean: CleanState, permissions: PermissionsState?,
                                      close: @escaping @MainActor () -> Void) -> CleanCardsOperations {
        emptyTrash(clean: clean, permissions: permissions, started: { _ in close() })
    }

    /// Empty Trash handing over the confirmed run, as `hooks(clean:started:)` does (the board's Result sheet, D70).
    @MainActor static func emptyTrash(clean: CleanState, permissions: PermissionsState?,
                                      started: @escaping @MainActor (CleanConfirmed) -> Void) -> CleanCardsOperations {
        var operations = CleanCardsOperations(clean: clean, navigation: CleanCardsNavigation(), screen: .filesTrash, permissions: permissions,
                                              hooks: hooks(clean: clean, started: started))
        operations.screenScoped = false
        return operations
    }
}

// MARK: Cleaning in place (SC-U60, SC-F60)

/// What a run needs that the meter does not hold, read once when the run starts (`clean.phase` turns to `.executing`; the run's ticks
/// are cleared when its report arrives, so build it before).
struct SmartCleanRefreshRunPlan: Equatable {
    /// The card of every item of the discovery, by candidate ID: `SmartCleanCards.groups` over the whole discovery with nothing gone, so
    /// an item keeps its card after the run removed it.
    let cardOf: [String: String]
    /// What the person confirmed: the band's figure when Clean was pressed (FG4, HC32), the run's `of`.
    let totalBytes: UInt64
    let totalMark: CleanSizeMark

    init(cardOf: [String: String], totalBytes: UInt64, totalMark: CleanSizeMark) {
        self.cardOf = cardOf
        self.totalBytes = totalBytes
        self.totalMark = totalMark
    }

    @MainActor init(clean: CleanState) {
        let whole = CleanHeadroomBasis(categories: clean.categories, held: [], gone: [], mode: clean.deleteMode)
        let layout = SmartCleanCards.make(clean: clean, basis: clean.cachedHeadroomBasis)
        self.init(cardOf: Self.cards(of: SmartCleanCards.groups(whole, clean.smartCards), in: clean.smartCards), totalBytes: layout.sumBytes, totalMark: layout.sum.mark)
    }

    /// Item to card, in catalogue order: no item sits in two cards (Project Output and Recent Projects split their categories by part).
    static func cards(of groups: [String: Set<String>], in entries: [CleanCatalog.SmartEntry]) -> [String: String] {
        var cardOf: [String: String] = [:]
        for entry in entries {
            for item in groups[entry.card.id] ?? [] where cardOf[item] == nil { cardOf[item] = entry.card.id }
        }
        return cardOf
    }
}

/// The band and the table while a run goes, read from the meter at `now`. The bytes and the percent follow the meter's level, paced as
/// the round button's (RD3), so the figure, the bar and the percent never disagree; the counts are the items core has processed. After
/// the report every item but those the person's Stop left counts as processed: the run dealt with it, removed or not (Done says which).
struct SmartCleanRefreshRun: Equatable {
    enum Status: Equatable {
        /// Not all processed, and not the card core is acting on; core's order (administrator items, deletions, tools, the Trash, moves)
        /// can leave a card part done until its next turn, as the mock shows.
        case waiting
        /// The card holds the item core is acting on: `done` of its `total` items processed.
        case running(done: Int, total: Int)
        case done

        /// `Waiting`, `2 of 5`, `Done`.
        var text: String {
            switch self {
            case .waiting: "Waiting"
            case let .running(done, total): "\(done) of \(total)"
            case .done: "Done"
            }
        }
    }

    /// 0...1: the meter's level (bytes processed over the preview's, paced).
    let level: Double
    /// The level times the confirmed figure, so the count reaches the figure the person confirmed exactly when the bar fills.
    let processedBytes: UInt64
    let totalBytes: UInt64
    let totalMark: CleanSizeMark
    let itemsDone: Int
    let itemsTotal: Int
    /// Per card with something in the run (the table's Status column); a card with nothing in the run has no entry.
    let statuses: [String: Status]

    init(meter: CleanRunMeter, plan: SmartCleanRefreshRunPlan, at now: Date) {
        level = meter.level(at: now)
        totalBytes = plan.totalBytes
        totalMark = plan.totalMark
        processedBytes = UInt64((level * Double(plan.totalBytes)).rounded(.down))
        let processed: Set<String>
        if let settlement = meter.settlement {
            processed = Set(meter.items.map(\.candidateID)).subtracting(settlement.leftByStop)
        } else {
            processed = meter.processedIDs
        }
        itemsTotal = meter.items.count
        itemsDone = meter.items.filter { processed.contains($0.candidateID) }.count
        let current = meter.currentID.flatMap { plan.cardOf[$0] }
        var counts: [String: (done: Int, total: Int)] = [:]
        for item in meter.items {
            guard let card = plan.cardOf[item.candidateID] else { continue }
            var count = counts[card] ?? (0, 0)
            count.total += 1
            if processed.contains(item.candidateID) { count.done += 1 }
            counts[card] = count
        }
        var statuses: [String: Status] = [:]
        for (card, count) in counts {
            statuses[card] = count.done == count.total ? .done : card == current ? .running(done: count.done, total: count.total) : .waiting
        }
        self.statuses = statuses
    }

    var percent: Int { Int((level * 100).rounded(.down)) }

    /// `1.20 GB`: the band's figure so far.
    var processedText: String { CleanFigure.amount(processedBytes, mark: .exact) }
    /// `of up to 2.10 GB`.
    var ofTotal: String { "of \(CleanFigure.amount(totalBytes, mark: totalMark))" }
    /// `Cleaning… 3 of 12`.
    var line: String { "Cleaning… \(itemsDone) of \(itemsTotal)" }
    /// The line under the band's figure: `Cleaning… 3 of 12 · 25%`, or `Waiting for authentication…` while the run waits behind macOS's
    /// password dialog (the administrator items go first), where a count and a percent would sit still with no reason given.
    static func caption(_ run: SmartCleanRefreshRun?, waitingForAuthentication: Bool) -> String {
        if waitingForAuthentication { return CleanCopy.waitingForAuthentication }
        return run.map { "\($0.line) · \($0.percent)%" } ?? ""
    }
    /// The table's footer while the run goes (the mock's): `Cleaning 6 groups · up to 3.68 GB`, the groups with something in the run.
    var footer: String { "Cleaning \(statuses.count) \(statuses.count == 1 ? "group" : "groups") · \(CleanFigure.amount(totalBytes, mark: totalMark))" }
}

/// The run's last moment in place (SC-F62, SC-M05): once the report is in, the band settles where the run ended, the groups the run
/// emptied collapse out of the table (HC39), then the page turns to Done. With Reduce Motion it turns at once (SC-M06).
enum SmartCleanRefreshRunEnd {
    /// The mock's rows leave in 0.55 s after 0.15 s, and Done comes 0.9 s after the band filled.
    static let collapseDelay = 0.15
    static let collapseTime = 0.55
    static let afterSettle: TimeInterval = 0.9

    /// The groups the table showed when the run began that the table no longer shows: the run emptied them.
    static func leaving(began: SmartCleanRefreshResults, now: SmartCleanRefreshResults) -> Set<String> {
        Set(began.rows.map(\.id)).subtracting(now.rows.map(\.id))
    }

    /// How long the page stays on the run before Done: until the band's level reaches where the run ended (the meter's pace), then the
    /// collapse when a group leaves. Nothing to settle and nothing leaving: no wait.
    static func hold(meter: CleanRunMeter?, leaving: Bool, at now: Date) -> TimeInterval {
        let settle = meter?.settleDelay(at: now) ?? 0
        return leaving ? settle + afterSettle : settle
    }
}

// MARK: Done (SC-U70, SC-U71, SC-F61, SC-F62, SC-F70)

/// What the page shows once a run's report is in: the band's title and freed figure, and the `Left to clean` table, which is the results
/// table as it is now (SC-U71: the rows and rules of SC-U31 and SC-F30) with the band's Clean for what is ticked now (SC-U70, FG4).
struct SmartCleanRefreshDone: Equatable {
    static let completeTitle = "Cleanup Complete"
    static let stoppedTitle = "Cleanup Stopped"

    /// The run ended before its last item: the person pressed Stop (core's `cancelled`, a cancelled authentication dialog included, which
    /// changed nothing), or core stopped it itself (Finder refused, the kept paths changed or could not be read again).
    let stopped: Bool
    /// Deleted for good as core measured it (FG2), never the planned amount; moves to the Trash are `summary.trashLine` (FG3).
    let freedBytes: UInt64
    let freedMark: CleanSizeMark
    /// Today's done figures: the Trash, requested removals, failures by cause, the holds-space line (SC-F70). Nil when the run neither
    /// removed anything nor left a cause to name (a Stop before the first item).
    let summary: CleanDoneModel?
    /// `Left to clean`: the groups still found, a group the run emptied gone (HC39, `SmartCleanCards.make`), a group an open app held
    /// reading `<size> in use by <app>` (HC4), and the band's `Clean <figure>` for the ticks now (`SmartCleanBand`).
    let table: SmartCleanRefreshResults
    /// Why core stopped the run when no other line says it: the kept paths changed or could not be read. A Stop the person pressed
    /// needs no line, and a Finder refusal has its own cause line with its action.
    var stopLine: String?

    var title: String { stopped ? Self.stoppedTitle : Self.completeTitle }
    /// The run left something it was asked to remove (a cause line or an in-use row, never "already gone"): the status warns.
    var leftSome: Bool { summary?.failures.contains(where: \.isFailure) == true }
    /// `1.20 GB`, the band's figure; `0 KB` when a Stop came before anything was removed (SC-F62).
    var freedText: String { CleanFigure.amount(freedBytes, mark: freedMark) }
    /// `freedText` as VoiceOver says it.
    var freedSpoken: String { CleanFigure(bytes: freedBytes, mark: freedMark).spoken }
    static let cleanedWord = "cleaned"
    /// `1.20 GB cleaned`.
    var freedLine: String { "\(freedText) \(Self.cleanedWord)" }
    /// Today's done facts under the band (SC-F70, SC-F71, HC4).
    var lines: [SmartCleanRefreshDoneLine] {
        (stopLine.map { [SmartCleanRefreshDoneLine(id: "stopped", text: $0, warning: true, action: nil)] } ?? []) + (summary.map(Self.lines) ?? [])
    }

    /// `stopLine` for core's reason.
    static func stopLine(_ reason: FfiStopReason?) -> String? {
        switch reason {
        case .protectionChanged?, .protectionUnavailable?: CleanCopy.stopped(reason)
        case nil, .cancelled?, .automationDenied?: nil
        }
    }

    /// Today's done view's lines, in its order and words (`CleanRunFindings`, `CleanDoneView`): what moved to the Trash with Empty Trash
    /// (HC7, FG3), a removal a tool finishes later, one line per cause the run left with its action (RM2), and macOS still holding part
    /// of what was freed (HC2, FG2). In use is not among them: the table says it on the group's row (HC4: one cause, one line).
    static func lines(_ summary: CleanDoneModel) -> [SmartCleanRefreshDoneLine] {
        var lines: [SmartCleanRefreshDoneLine] = []
        if let trash = summary.trashLine { lines.append(SmartCleanRefreshDoneLine(id: "trash", text: trash, warning: false, action: .emptyTrash)) }
        if let requested = summary.requestedLine { lines.append(SmartCleanRefreshDoneLine(id: "requested", text: requested, warning: false, action: nil)) }
        for group in summary.failures where group.kind != .inUse {
            lines.append(SmartCleanRefreshDoneLine(id: "cause-\(group.kind)", text: group.sentence, warning: group.isFailure, action: group.action.map { .cause($0) }))
        }
        if let holds = summary.holdsSpaceLine { lines.append(SmartCleanRefreshDoneLine(id: "holds", text: holds, warning: false, action: nil)) }
        return lines
    }

    /// Nil before a run since the last scan. Reads the latest run's report and the groups as they are now.
    @MainActor static func make(clean: CleanState, appName: OpenAppName = .system) -> SmartCleanRefreshDone? {
        guard let report = clean.report, clean.runOutcomes != nil else { return nil }
        let summary = CleanDoneModel.make(clean: clean, screens: CleanCatalog.Screen.allCases, afterRun: nil)
        return SmartCleanRefreshDone(stopped: report.stopped != nil, freedBytes: summary?.freedBytes ?? 0,
                                     freedMark: summary?.freedMark ?? .exact, summary: summary,
                                     table: SmartCleanRefreshResults.make(clean: clean, appName: appName),
                                     stopLine: stopLine(report.stopped))
    }
}

/// One of Done's lines under the band: today's sentence, a warning when it is a cause the run left, and its one action.
struct SmartCleanRefreshDoneLine: Equatable, Identifiable {
    enum Action: Equatable {
        /// FG3: the Trash row's own preview and red confirmation.
        case emptyTrash
        /// RM2: the cause's action (`CleanFailureGroup.Action`).
        case cause(CleanFailureGroup.Action)

        var title: String {
            switch self {
            case .emptyTrash: SmartCleanRefreshDoneLine.emptyTrashTitle
            case .cause(let action): action.title
            }
        }
    }

    static let emptyTrashTitle = "Empty Trash"

    let id: String
    let text: String
    let warning: Bool
    let action: Action?
}

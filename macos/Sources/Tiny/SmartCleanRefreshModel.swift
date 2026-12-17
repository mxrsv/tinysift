import Foundation
import TinyEngine

// The refreshed Smart Clean page's logic (SC-F20, SC-F21, SC-U21, SC-U30, SC-U31, SC-U32,
// SC-F30, SC-F40, SC-U05). Logic only: no SwiftUI, no disk reads, no clock of its own. It adds no rule of its own: scan figures are
// core's progress as `SmartCleanScanTracker` folds it; the groups and their figures are `SmartCleanCards.make` (FG4); the band is
// `SmartCleanButton.sum` (HC32, FG5); a tick is `CleanState.toggle(card:)` (SL6) on `CleanState.selection`; a group's folders are the
// Review panel's (`CleanReviewPanelModel`); the sidebar item extends `SidebarMark.make` (SR1).
//
// Core's scan, read on 2026-11-16: one Clean scan checks one place at a time, in its provider order (`all_providers_with`), not the
// catalogue's, so the three families interleave (Caches & Logs is first and nearly last, Files & Trash ends the scan). Before each
// place it reports `completed` = places before it, `currentCategory` = that place, `category` = the place it finished last and
// `foundBytes` = what the counted places found so far; its last update is `total of total` with no current place. It reports no
// time left.
//
// Public API
//   SmartCleanScanFigures(tracker:startedAt:now:)  percent, Found, Places checked, places, Elapsed; never ahead of core, no time left
//   SmartCleanFamilyRow.rows(_:)                   Currently checking: one row per family, waiting, part checked, checking a place or complete
//   SmartCleanBand(_:)                             the band: the selection's figure with its mark, `Ready to clean`, `Clean <figure>`
//   SmartCleanResultRow                            one group: name, outcome, one line (caption or `<size> in use by <app>`), what was found, items, figure, tick
//   SmartCleanFound                                a row's second line: its two largest items by name and size, then `N more`
//   SmartCleanRefreshResults.make(clean:...)       the band, the rows largest first, tick-all, the footer, the held-back line
//   SmartCleanRowIntent / .perform(_:in:openPage:openReview:)  a row click opens Review (or its group's page) and ticks nothing; only the tick box ticks
//   SmartCleanRowPage.of(_:)                       B7: the page a group's click opens in place of Review (`Browser Caches` opens Browsers)
//   SmartCleanRefreshResults.tickAll(in:)          tick-all: every row on clears them all, otherwise every row takes its figure
//   SmartCleanSort / .rows(sortedBy:)              `Sort by Size` (the model's order, SL4) or by name
//   SmartCleanSelectedToClean                      `Review Selected…`: the groups selected when it opened, their folders, the footer
//   SmartCleanSelectedToClean.facts(removal:clean:)  its box: the confirmation's lines for the whole selection, as the dialog says them
//   SmartCleanReviewColumn / SmartCleanReviewing   what the right column's panel shows: one group, or `Selected to clean`, and the clicks
//   SmartCleanSidebar.mark(today:mode:words:kept:) the Smart Clean sidebar item: today's mark, the selection's figure on Results, else the last scan
//   SmartCleanSidebar.mark(in:)                    the same, read from the app state

// MARK: Scan hero

/// The scanning hero's figures (SC-F20): the ring and the bar fill by places checked over places, `Found` is core's `foundBytes`,
/// `Places checked` is core's `completed`, and `Elapsed` is the app's clock since Start. Core reports no time left, so none is here.
struct SmartCleanScanFigures: Equatable {
    /// Places checked over places, rounded down: never more than core reported, and 100 only once every place is checked (SC-F21).
    let percent: Int
    /// The same ratio, unrounded: what the ring and the bar ease toward.
    let fraction: Double
    let foundBytes: UInt64
    let placesChecked: Int
    let places: Int
    let elapsedSeconds: Int

    /// `startedAt`: when Start was pressed, kept by the page; `now`: the page's clock tick.
    init(tracker: SmartCleanScanTracker, startedAt: Date, now: Date) {
        places = tracker.total
        placesChecked = min(tracker.completed, tracker.total)
        fraction = tracker.fraction
        percent = placesChecked * 100 / max(places, 1)
        foundBytes = tracker.foundBytes ?? 0
        elapsedSeconds = max(0, Int(now.timeIntervalSince(startedAt).rounded(.down)))
    }

    /// `Found`: "0 KB" before anything is found, as the band reads an empty selection.
    var found: String { CleanFigure.sizeText(foundBytes) }
    var percentText: String { "\(percent)%" }
    var elapsed: String { Self.elapsedText(elapsedSeconds) }

    /// "42 s", then "1 min 05 s" (the mock's `Elapsed`).
    static func elapsedText(_ seconds: Int) -> String {
        let seconds = max(0, seconds)
        guard seconds >= 60 else { return "\(seconds) s" }
        let rest = seconds % 60
        return "\(seconds / 60) min \(rest < 10 ? "0" : "")\(rest) s"
    }
}

// MARK: Currently checking

/// One family's row under `Currently checking` (SC-U21). Derived from the places core says it finished and the one it checks now, so a
/// row is never ahead of core. Core checks one place at a time, so at most one row is checking; because its order interleaves the
/// families, a family can wait again after some of its places are checked, and it is complete only when all of them are.
struct SmartCleanFamilyRow: Equatable, Identifiable {
    enum State: Equatable {
        /// Core is not on this family now: none of its places checked yet, or some checked and others still to come.
        case waiting
        /// Core is checking one of this family's places: its name as core reports it.
        case checking(place: String)
        /// Every place of the family is checked, or the whole scan is.
        case complete
    }

    let family: CleanCatalog.Screen
    let state: State
    /// What the family's places found so far: core's `foundBytes`, each new part given to the place core finished last.
    let foundBytes: UInt64
    let checked: Int
    let places: Int

    var id: CleanCatalog.Screen { family }
    var name: String { family.title }
    /// The row's size at its right; nil while nothing is found.
    var found: String? { foundBytes > 0 ? CleanCopy.bytes(foundBytes) : nil }

    /// `Waiting…` before the family's first place, `<n> of <m> places` once some are checked and core is elsewhere (its order interleaves
    /// the families), `<place>…` while core checks one of them, `Complete` at the end (the mock's words, SC-U21).
    var line: String {
        switch state {
        case .waiting where checked > 0: "\(checked) of \(places) \(places == 1 ? "place" : "places")"
        case .waiting: "Waiting…"
        case .checking(let place): "\(place)…"
        case .complete: "Complete"
        }
    }

    /// The categories a Smart Clean scan names in `family` (SM1): its places.
    static func places(of family: CleanCatalog.Screen) -> Set<String> {
        Set((CleanCatalog.cards[family] ?? []).flatMap(\.categoryIDs)).intersection(SmartCleanPlaces.scanSet)
    }

    /// The three families in catalogue order, as the scan stands.
    static func rows(_ tracker: SmartCleanScanTracker) -> [SmartCleanFamilyRow] {
        CleanCatalog.Screen.allCases.map { family in
            let places = places(of: family)
            let checked = tracker.isComplete ? places.count : places.intersection(tracker.checkedIDs).count
            let state: State = if checked == places.count {
                .complete
            } else if let id = tracker.currentID, places.contains(id) {
                .checking(place: tracker.place ?? CleanCatalog.displayName(of: id, engineLabel: id))
            } else {
                .waiting
            }
            return SmartCleanFamilyRow(family: family, state: state, foundBytes: tracker.foundBytes(in: family), checked: checked,
                                       places: places.count)
        }
    }
}

// MARK: Band

/// SC-U30: what Clean takes, in the hero size. The figure is the round button's (`SmartCleanButton.sum`): the selected groups' figures
/// added up, `up to` when a prune is ticked, a trailing `+` when part could not be read.
struct SmartCleanBand: Equatable {
    static let label = "Ready to clean"

    let figure: CleanFigure
    let bytes: UInt64
    /// Something is ticked, so Clean acts; a selection of empty folders still cleans, with no figure (as the round button).
    let canClean: Bool

    init(_ layout: SmartCleanCards.Layout) {
        canClean = SmartCleanButton.of(layout, hasCards: true).isClean
        bytes = canClean ? layout.sumBytes : 0
        figure = canClean ? layout.sum : CleanFigure(bytes: 0)
    }

    /// "up to 19.0 GB"; "0 KB" when nothing is ticked.
    var figureText: String { CleanFigure.amount(bytes, mark: figure.mark) }
    /// "Clean up to 19.0 GB…": D30's verb and figure, then "…" since the press opens the confirmation; "Clean…" when the ticks add up
    /// to nothing yet still clean (empty folders); "Clean" alone, with no "…", only while nothing is ticked and the button is off.
    var cleanTitle: String { bytes > 0 ? "Clean \(figureText)…" : canClean ? "Clean…" : "Clean" }
    /// The sidebar item on Results (SC-U05); nil when there is nothing to say. Rounded so it fits beside the name (UR-S2); the page keeps
    /// the exact `figureText`.
    var sidebarWords: String? { bytes > 0 ? Self.sidebarFigure(bytes: bytes, mark: figure.mark) : nil }

    /// UR-S2: whole GB under 1 TB (`3 GB+`, `45 GB`), one decimal in TB (`1,3 TB`), whole MB, and the floor or ceiling mark kept
    /// (`CleanSizeMark.write`: `3 GB+`, `up to 4 GB`). Decimal units, as every disk size in the app; the numbers go through `ResourceFormat` so
    /// the decimal mark follows the Mac. The rounding never breaks the mark: a floor rounds down (`3,9 GB+` reads `3 GB+`), a ceiling rounds up
    /// (`up to 19,4 GB` reads `up to 20 GB`), an exact figure to the nearest. A size that rounds up to the next unit reads in it (999,6 GB is `1,0 TB`, never `1000 GB`).
    static func sidebarFigure(bytes: UInt64, mark: CleanSizeMark) -> String {
        let text = sidebarSize(bytes, mark: mark)
        return mark.write(text)
    }

    /// Whole bytes divided into `quantum`s, rounded toward `mark`: no floating point, so a figure on a boundary never moves.
    private static func quanta(_ bytes: UInt64, of quantum: UInt64, mark: CleanSizeMark) -> UInt64 {
        switch mark {
        case .atLeast: bytes / quantum
        case .upTo: bytes / quantum + (bytes % quantum == 0 ? 0 : 1)
        // `both` (a floor and a ceiling at once) bounds nothing one way: it rounds to the nearest, as an exact figure does.
        case .exact, .both: (bytes + quantum / 2) / quantum
        }
    }

    private static func sidebarSize(_ bytes: UInt64, mark: CleanSizeMark) -> String {
        let mb: UInt64 = 1_000_000, gb: UInt64 = 1_000_000_000, tb: UInt64 = 1_000_000_000_000
        guard bytes >= mb else { return CleanFigure.sizeText(bytes) }
        // Whole MB, whole GB, then tenths of a TB; a count that reaches 1000 of its unit moves up to the next one.
        var step = bytes >= tb ? 2 : bytes >= gb ? 1 : 0
        while true {
            let unit: UInt64 = [mb, gb, tb][step]
            let quantum = step == 2 ? unit / 10 : unit
            let count = quanta(bytes, of: quantum, mark: mark)
            if step < 2, count * quantum >= 1_000 * unit { step += 1; continue }
            return step == 2 ? ResourceFormat.decimal(Double(count) / 10, digits: 1) + " TB"
                : ResourceFormat.decimal(Double(count), digits: 0) + (step == 1 ? " GB" : " MB")
        }
    }
}

// MARK: Rows

/// What a row does (RM2, RM3; replaces SC-F30). Only the tick box (and Space) is `tick`;
/// a click anywhere else on a row, `›` and Return are `review`, which names the group for the modal, or `open` for a group with a page of its own (B7).
enum SmartCleanRowIntent: Equatable {
    case review(cardID: String)
    case tick(cardID: String)
    /// The group's own page, opened in place of Review (`SmartCleanRowPage`).
    case open(AppState.Screen)
}

/// B7: the groups whose click opens a page of their own instead of Review. Its tick box still
/// ticks the group, and the figure stays what that tick takes.
enum SmartCleanRowPage {
    static let pages: [String: AppState.Screen] = ["browser-caches": .browsers]

    /// The page `cardID`'s click opens; nil when it opens Review.
    static func of(_ cardID: String) -> AppState.Screen? { pages[cardID] }
}

/// A results row's second line (owner, 2026-12-11): the largest things a tick on the row takes, by name and size, then how many more.
/// Only what the tick takes is named, so a report-only item (Ollama's models) or one an open app holds never shows a size here.
struct SmartCleanFound: Equatable {
    /// How many items the line names.
    static let named = 2

    /// `pnpm up to 6.2 GB · Cargo 4.1 GB`. One item alone is named without its size: that size is the row's own figure.
    let names: String
    /// `7 more`; nil when every item is named. The row draws it apart, so it stays when a long name is cut.
    let more: String?

    var text: String { [names, more].compactMap { $0 }.joined(separator: " · ") }

    /// `largest`: the row's largest items, largest first; `count`: every item the tick takes.
    init?(largest: [(name: String, size: String)], count: Int) {
        guard let first = largest.first else { return nil }
        let shown = largest.prefix(Self.named)
        names = count <= 1 ? first.name : shown.map { "\($0.name) \($0.size)" }.joined(separator: " · ")
        let rest = count - shown.count
        more = rest > 0 ? "\(rest) more" : nil
    }

    /// The line for one group: the largest of `click`'s items in `categories`, named and sized as Review names and sizes them. A cache
    /// its tool prunes in `mode` (pnpm, uv, Bun, pip) reads `up to` its size (owner, 2026-12-12): the row's figure leaves it out, since a
    /// prune keeps what projects use, so the line never names a size the figure does not hold without saying it is a ceiling.
    static func make(click: CleanRemoval, categories: [FfiCleanCategory], count: Int, mode: FfiDeleteMode = .permanent) -> SmartCleanFound? {
        // The largest `named` in one pass, largest first, the path breaking a tie: the rows are rebuilt on every draw.
        var top: [(category: Int, candidate: FfiCleanCandidate)] = []
        for (index, category) in categories.enumerated() {
            for candidate in category.candidates where click.candidateIDs.contains(candidate.id) {
                let at = top.firstIndex { (candidate.sizeBytes, $0.candidate.path) > ($0.candidate.sizeBytes, candidate.path) } ?? top.count
                guard at < named else { continue }
                top.insert((index, candidate), at: at)
                if top.count > named { top.removeLast() }
            }
        }
        guard !top.isEmpty else { return nil }
        // Review's own names and sizes, asked for these items only.
        let asked = Set(top.map(\.category)).sorted().map { index -> FfiCleanCategory in
            var category = categories[index]
            category.candidates = top.filter { $0.category == index }.map(\.candidate)
            return category
        }
        let rows = Dictionary(CleanReviewPresentation.sections(asked).flatMap(\.blocks).flatMap(\.rows).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let largest = top.compactMap { item -> (name: String, size: String)? in
            guard let row = rows[item.candidate.id] else { return nil }
            let pruned = CleanState.prunes(categories[item.category], mode: mode)
            return (row.name, pruned ? CleanSizeMark.upTo.write(CleanCopy.bytes(item.candidate.sizeBytes)) : CleanCopy.reviewSize(row.size))
        }
        return SmartCleanFound(largest: largest, count: count)
    }
}

/// SC-U31: one group of `Scan Results`, built from its `SmartCleanCard` (`CleanState` calls it a card; the page says group).
struct SmartCleanResultRow: Equatable, Identifiable {
    enum Line: Equatable {
        /// The catalogue's caption.
        case caption(String)
        /// HC4, SC-U71: what an open app kept the last run from removing, `14 MB in use by Slack`; amber, with the warning icon.
        case inUse(String)

        var text: String {
            switch self {
            case .caption(let text), .inUse(let text): text
            }
        }
    }

    let id: String
    let name: String
    let family: CleanCatalog.Screen
    /// What cleaning the group costs, the catalogue's word for it: `Rebuilds itself`, `Downloads again`, `Your files`, `Can't undo`.
    let outcome: String
    /// The outcome is one that cannot be taken back (the catalogue's danger tone): it carries the warning triangle.
    let outcomeWarns: Bool
    let line: Line
    /// The largest things the tick takes; nil when the group names none (the Trash, whose figure counts its top-level items).
    let found: SmartCleanFound?
    /// What the figure counts: the paths a tick takes, or the Trash's top-level items.
    let itemCount: Int
    /// "1.86 GB" without its mark; the selected part when the group is partly ticked.
    let value: String
    /// Its mark: `up to` for a prune-only group, a `+` for a floor.
    let mark: CleanSizeMark
    /// "of 1.86 GB" when partly ticked (SL5); nil otherwise.
    let of: String?
    let check: ListCheck

    /// `value` written with its mark: "1.86 GB", "up to 2.10 GB".
    var figure: String { mark.write(value) }
    /// What VoiceOver says for the figure: "at least 1.86 GB".
    var figureSpoken: String { [mark.spokenLead, value].filter { !$0.isEmpty }.joined(separator: " ") }

    var items: String { "\(itemCount) \(itemCount == 1 ? "item" : "items")" }
    /// What a click does: the group's own page when it has one, Review otherwise.
    var click: SmartCleanRowIntent { SmartCleanRowPage.of(id).map(SmartCleanRowIntent.open) ?? .review(cardID: id) }
    /// VoiceOver's hint for the click: `Opens Review`, or `Opens Browsers`.
    var clickHint: String { SmartCleanRowPage.of(id).map { "Opens \($0.rawValue)" } ?? "Opens Review" }
    /// What `click` is called on the page: the `›`'s tooltip and the row's named VoiceOver action (RM3).
    var itemsAction: String { SmartCleanRowPage.of(id).map { "Open \($0.rawValue)" } ?? "Show items" }
    var tickBox: SmartCleanRowIntent { .tick(cardID: id) }

    /// The line under the name: what was found, else the item count.
    var foundLine: String { found?.text ?? items }

    init(card: SmartCleanCard, entry: CleanCatalog.Card, inUse: String?, itemCount: Int, found: SmartCleanFound? = nil) {
        id = card.id
        name = card.name
        family = card.family
        outcome = entry.pill
        outcomeWarns = entry.tone == .danger
        line = inUse.map(Line.inUse) ?? .caption(entry.caption)
        self.found = found
        self.itemCount = itemCount
        // As the card: the part when partly ticked, or when more is ticked by hand than a tick takes; the whole otherwise.
        let part = card.mark == .mixed || card.selectedBytes > card.availableBytes
        value = CleanFigure.sizeText(part ? card.selectedBytes : card.availableBytes)
        mark = part ? card.selected.mark : card.available.mark
        of = card.mark == .mixed ? "of \(CleanFigure.amount(card.availableBytes, mark: card.available.mark))" : nil
        check = switch card.mark {
        case .on: .on
        case .off: .off
        case .mixed: .mixed
        }
    }
}

/// A scanned group with nothing to clean (`SmartCleanEmptyCard`), as the table lists it under the groups found: dimmed, with why in
/// place of what was found. It has no tick and no figure and opens nothing.
struct SmartCleanEmptyRow: Equatable, Identifiable {
    let id: String
    let name: String
    /// `Nothing found`, `Quit Google Chrome to scan`, `Needs an administrator`.
    let reason: String
}

// MARK: Results

struct SmartCleanRefreshResults: Equatable {
    static let title = "Scan Results"
    static let trashCardID = "trash"

    let band: SmartCleanBand
    /// Every group with something found, largest first; a tick never moves a row (SL4).
    let rows: [SmartCleanResultRow]
    /// SC-U32: `Quit Slack to scan Chat & Streaming.`, with Scan again; nil when no open app held a group back (HC35–HC38).
    let heldLine: String?
    /// The pass the band and the rows come from.
    let layout: SmartCleanCards.Layout
    /// The apps `heldLine` names, by their Dock names (UR-M3's Quit).
    var heldApps: [String] = []
    /// The scanned groups with nothing to clean, in the catalogue's order: drawn under `rows`, and in no count, tick or figure.
    var empty: [SmartCleanEmptyRow] = []

    var selectedCount: Int { rows.filter { $0.check != .off }.count }
    /// `N of M selected · <figure>`.
    var footer: String { "\(selectedCount) of \(rows.count) selected · \(band.figureText)" }
    var canReviewSelected: Bool { selectedCount > 0 }

    /// The header's tick: on when every row is, off when none has anything ticked, mixed otherwise.
    var allCheck: ListCheck {
        if !rows.isEmpty, rows.allSatisfy({ $0.check == .on }) { return .on }
        return rows.contains { $0.check != .off } ? .mixed : .off
    }

    @MainActor static func make(clean: CleanState, basis: CleanHeadroomBasis? = nil, appName: OpenAppName = .system) -> SmartCleanRefreshResults {
        let basis = basis ?? clean.cachedHeadroomBasis
        let layout = SmartCleanCards.make(clean: clean, basis: basis)
        let entries = Dictionary(clean.smartCards.map { ($0.card.id, $0) }, uniquingKeysWith: { first, _ in first })
        let held = inUse(clean: clean, groups: SmartCleanCards.groups(basis, clean.smartCards), appName: appName)
        let rows = layout.cards.compactMap { card -> SmartCleanResultRow? in
            guard let entry = entries[card.id] else { return nil }
            var count = basis.ownClean(in: Set(entry.card.categoryIDs), part: entry.part).totals.count
            if card.id == trashCardID, let trash = CleanReviewPanelModel(clean: clean, cardID: card.id, basis: basis)?.trash { count = trash.count }
            let ids = Set(entry.card.categoryIDs)
            let found = card.id == trashCardID ? nil : SmartCleanFound.make(
                click: basis.ownClean(in: ids, part: entry.part),
                categories: clean.categories.filter { ids.contains($0.id) }.map { CleanState.withoutGone($0, gone: clean.goneIDs) }, count: count,
                mode: clean.deleteMode)
            return SmartCleanResultRow(card: card, entry: entry.card, inUse: held[card.id], itemCount: count, found: found)
        }
        return SmartCleanRefreshResults(band: SmartCleanBand(layout), rows: rows, heldLine: layout.skippedLine(appName), layout: layout,
                                       heldApps: layout.skippedApps(appName),
                                       empty: layout.empty.map { SmartCleanEmptyRow(id: $0.id, name: $0.name, reason: $0.reason.text(appName)) })
    }

    /// Per group, what the last run could not remove because it was in use (RM2's cause, HC4): the leftover as the failure groups count
    /// it, and the apps core named for the skips (by their Dock name, HC36). Only items still in the discovery and not gone count, so a
    /// new scan, which drops the report, or a later run that took them, ends the line.
    @MainActor static func inUse(clean: CleanState, groups: [String: Set<String>], appName: OpenAppName) -> [String: String] {
        guard let report = clean.report else { return [:] }
        let trashRows = CleanCopy.trashRows(clean.categories)
        let adminIDs = Set(clean.categories.filter(\.needsAdmin).flatMap { $0.candidates.map(\.id) })
        let present = Set(clean.categories.flatMap { $0.candidates.map(\.id) }).subtracting(clean.goneIDs)
        let cardOf = Dictionary(groups.flatMap { card, ids in ids.map { ($0, card) } }, uniquingKeysWith: { first, _ in first })
        var bytes: [String: UInt64] = [:], apps: [String: [String]] = [:]
        for result in report.results where present.contains(result.candidateId)
            && CleanFailureGroup.kind(of: result, trashRows: trashRows) == .inUse {
            guard let card = cardOf[result.candidateId] else { continue }
            bytes[card] = bytes[card, default: 0].saturatingAdd(CleanFailureGroup.left(result))
            if case .skipped(reason: let reason, detail: let process?) = result.outcome, reason == .appRunning || reason == .heldByProcess {
                let name = heldBy(process, needsAdmin: adminIDs.contains(result.candidateId), appName: appName)
                if apps[card]?.contains(name) != true { apps[card, default: []].append(name) }
            }
        }
        return bytes.reduce(into: [:]) { lines, part in
            let who = apps[part.key].map(SmartCleanCards.list) ?? "an open app"
            lines[part.key] = "\(CleanCopy.bytes(part.value)) in use by \(who)"
        }
    }

    /// Who held an item a run skipped as busy: the app by its Dock name (HC36), except a root-owned simulator cache (`needsAdmin`),
    /// which names Xcode or a simulator and never the process core saw (`launchd_sim`), as the run's outcome line does
    /// (`CleanCopy.outcome`, `CleanCopy.simulatorBusy`).
    @MainActor static func heldBy(_ process: String, needsAdmin: Bool, appName: OpenAppName) -> String {
        needsAdmin ? simulatorHolder : appName(process)
    }

    /// `CleanCopy.simulatorBusy` without its verb, for "in use by …".
    static let simulatorHolder = "Xcode or a simulator"
}

// MARK: Sort

/// `Sort by Size` at the table's title (SC-U31, `[I 7]`). Size is the model's order: largest found first, the whole a tick takes (`y`), so
/// a tick never moves a row (SL4) and a partly ticked row that leads with its part (`x of y`) keeps its place by `y`. Name is A to Z.
enum SmartCleanSort: String, CaseIterable, Identifiable {
    case size = "Size", name = "Name"

    var id: Self { self }
    /// The control's words: `Sort by Size`.
    var title: String { "Sort by \(rawValue)" }
}

extension SmartCleanRefreshResults {
    /// The rows in `sort`'s order; Size keeps the model's (SL4).
    func rows(sortedBy sort: SmartCleanSort) -> [SmartCleanResultRow] {
        switch sort {
        case .size: rows
        case .name: rows.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }
}

// MARK: Intents

extension SmartCleanRefreshResults {
    /// `review` hands the group to the review modal and touches no tick, `open` hands its page over (B7); `tick` is a row's click or its tick box. Ticks wait while a scan or a clean runs (RP12, SC-F41). A tick box passes no `openPage`: only a row's click opens a page.
    @MainActor static func perform(_ intent: SmartCleanRowIntent, in clean: CleanState, openPage: (AppState.Screen) -> Void = { _ in },
                                   openReview: (String) -> Void) {
        switch intent {
        case .review(let id): openReview(id)
        case .open(let page): openPage(page)
        case .tick(let id):
            guard CleanReviewPanelModel.lockReason(clean) == nil else { return }
            clean.toggle(card: id)
        }
    }

    /// Tick-all (SC-F30): when every row is on it clears them all; otherwise every row ends selecting what its figure counts. Made of the
    /// tick box's own click only, so it takes nothing a row's tick would not: a partly ticked row is cleared, then selected.
    @MainActor func tickAll(in clean: CleanState) {
        guard CleanReviewPanelModel.lockReason(clean) == nil else { return }
        let clearing = allCheck == .on
        for row in rows {
            switch (row.check, clearing) {
            case (.on, true), (.off, false): clean.toggle(card: row.id)
            case (.mixed, false):
                clean.toggle(card: row.id)
                clean.toggle(card: row.id)
            case (.on, false), (.off, true), (.mixed, true): continue
            }
        }
    }
}

// MARK: Selected to clean

/// SC-F40: `Review Selected…` opens the panel on every group selected when it opened, each a section with its own tick and amount and
/// its folders under it. A group unticked there keeps its section until the panel closes, so the list is fixed at opening.
struct SmartCleanSelectedToClean: Equatable {
    static let title = "Selected to clean"

    /// The groups selected when the panel opened, in the table's order.
    let cardIDs: [String]

    init(opening results: SmartCleanRefreshResults) {
        cardIDs = results.rows.filter { $0.check != .off }.map(\.id)
    }

    /// One listed group: its row (name, three-state tick and its intent, amount, `x of y`) and its folders as the Review panel builds them.
    @MainActor struct Section {
        let row: SmartCleanResultRow
        let review: CleanReviewPanelModel
    }

    /// The listed groups as they stand now. A group a rescan or a run took out of the table has nothing left to show and is dropped.
    /// `model`: the panel's model for a group; a view passes its cache.
    @MainActor func sections(in results: SmartCleanRefreshResults, clean: CleanState,
                             model: ((String) -> CleanReviewPanelModel?)? = nil) -> [Section] {
        let rows = Dictionary(results.rows.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let build = model ?? { CleanReviewPanelModel(clean: clean, cardID: $0) }
        return cardIDs.compactMap { id in
            guard let row = rows[id], let review = build(id) else { return nil }
            return Section(row: row, review: review)
        }
    }

    /// `N of M folders · <figure>`: the ticked items of the listed groups over what their ticks take (counted as the Review panel's
    /// footer counts them: a private-looking item ticked by hand adds to both), then the band's figure, what Clean takes.
    @MainActor func footer(in results: SmartCleanRefreshResults, clean: CleanState, basis: CleanHeadroomBasis? = nil) -> String {
        let basis = basis ?? clean.cachedHeadroomBasis
        let cards = clean.smartCards
        let listed = cardIDs.compactMap { id in cards.first { $0.card.id == id } }
        let members = Dictionary(listed.map { ($0.card.id, basis.members(of: Set($0.card.categoryIDs), part: $0.part)) },
                                 uniquingKeysWith: { first, _ in first })
        let parts = basis.selection(clean.selection, in: clean.smartScanSet, groups: members).byGroup
        var ticked = 0, total = 0
        for entry in listed {
            let click = basis.ownClean(in: Set(entry.card.categoryIDs), part: entry.part)
            let part = parts[entry.card.id]?.count ?? 0
            let byHand = clean.selection.intersection(members[entry.card.id] ?? []).subtracting(click.candidateIDs).count
            ticked += part
            total += max(click.totals.count + byHand, part)
        }
        return "\(ticked) of \(total) \(total == 1 ? "folder" : "folders") · \(results.band.figureText)"
    }

    /// The panel's box (SC-F40, the mock's `confirmLines` less its first): the lines the band's Clean would confirm for `removal` (the
    /// band's selection), in the dialog's own words and order. The count and figure line is left out: the header and the footer say them.
    /// The one that cannot be undone is bold with the Orange icon (RP4).
    @MainActor static func facts(removal: CleanRemoval, clean: CleanState) -> [CleanReviewFact] {
        guard !removal.isEmpty else { return [] }
        let base = confirmationBase(removal: removal, clean: clean)
        // The scope's own note (`SmartCleanCards.confirmationScope`): the projects Recent Projects takes.
        let note = SmartCleanCards.rebuildNote(for: removal, basis: clean.cachedHeadroomBasis, categories: clean.categories)
        return (lines(of: base.message) + [note].compactMap { $0 }).map(fact)
    }

    /// `CleanCopy.confirmation` for `removal` as `CleanState.requestMove()` builds it before the preview: the split of the items it takes
    /// (each path once, Kept paths and what a run removed left out), whether it empties the Trash, and whether everything comes back by
    /// itself. The dialog then names its scope around this (`SmartCleanRefreshConfirmation.copy`).
    @MainActor static func confirmationBase(removal: CleanRemoval, clean: CleanState) -> ConfirmationCopy {
        let categories = clean.categories
        let unique = items(of: removal, clean: clean)
        let split = HeroFigures.CleanSplit(selecting: unique, categories: categories, mode: clean.deleteMode)
        let groupOf = Dictionary(categories.flatMap { category in category.candidates.map { ($0.id, CleanState.group(of: category)) } },
                                 uniquingKeysWith: { first, _ in first })
        let categoryOf = Dictionary(categories.flatMap { category in category.candidates.map { ($0.id, category.id) } },
                                    uniquingKeysWith: { first, _ in first })
        // A cache no app claims sits in Rebuilt automatically, but nothing says an app makes it again (mxrsv/tinysift#32).
        let rebuildsAll = !unique.isEmpty && unique.allSatisfy {
            [.rebuilt, .buildOutput].contains(groupOf[$0.id]) && !CleanModelNames.categories.contains(categoryOf[$0.id] ?? "")
                && !CleanState.isUnclaimed($0) && !CleanCatalog.comeBackOnlyByHand.contains(categoryOf[$0.id] ?? "")
        }
        let models = CleanModelNames.confirmationLine(unique.map { (categoryID: categoryOf[$0.id] ?? "", path: $0.path) })
        let emptiesTrash = !removal.candidateIDs.isDisjoint(with: CleanCopy.trashRows(categories))
        let preview = FfiPreview(previewId: "", items: [], excluded: [], bytesSelected: split.total, expiresInSeconds: 0)
        return CleanCopy.confirmation(preview, emptiesTrash: emptiesTrash, split: split, rebuildsAll: rebuildsAll, models: models)
    }

    /// What the confirmation splits for `removal`: its items less Kept paths and what a run removed, each path once. The board's Review
    /// sheet writes its footer from the same split (`BoardReview`, D55), so the footer and the dialog name the same parts.
    @MainActor static func split(removal: CleanRemoval, clean: CleanState) -> HeroFigures.CleanSplit {
        HeroFigures.CleanSplit(selecting: items(of: removal, clean: clean), categories: clean.categories, mode: clean.deleteMode)
    }

    @MainActor private static func items(of removal: CleanRemoval, clean: CleanState) -> [FfiCleanCandidate] {
        let left = clean.protection.heldIDs.union(clean.goneIDs)
        let picked = clean.categories.flatMap(\.candidates).filter { removal.candidateIDs.contains($0.id) && !left.contains($0.id) }
        return CleanState.withoutOverlaps(picked)
    }

    /// The dialog's message one sentence per line: `CleanCopy.confirmation` joins its lines with a space, each ending in a full stop, and
    /// an amount never holds `. ` (its decimal point is followed by a digit).
    static func lines(of message: String) -> [String] {
        let parts = message.components(separatedBy: ". ")
        return parts.enumerated().map { index, part in index < parts.count - 1 ? part + "." : part }.filter { !$0.isEmpty }
    }

    /// Each line with the icon of what it says (the built box's symbols); the one that cannot be undone is the warning.
    static func fact(_ line: String) -> CleanReviewFact {
        if line.hasSuffix("can’t be put back.") { return .warning(line) }
        let symbol = switch line {
        case CleanCopy.rebuildsAgain: "arrow.clockwise"
        case CleanCopy.emptyTrashReach: "macwindow"
        case CleanCopy.passwordPrompt: "lock"
        case _ where line.hasSuffix("next install or build."): "arrow.clockwise"
        case _ where line.contains("Trash"): "arrow.uturn.backward"
        case _ where line.contains("own tool"): "checkmark.shield"
        default: "clock"
        }
        return CleanReviewFact(symbol: symbol, text: line)
    }
}

// MARK: Review column

/// What the right column's panel shows (SC-F30, SC-F40): one group's Review panel, or `Selected to clean`.
enum SmartCleanReviewing: Equatable {
    case group(String)
    case selected(SmartCleanSelectedToClean)

    /// The table marks this group's row; `Selected to clean` marks none.
    var groupID: String? {
        if case .group(let id) = self { return id }
        return nil
    }
}

/// The Review column's state and its clicks. The group is `CleanFlowScreen`'s (`reviewCard`, as on today's page); `Selected to clean` is
/// the page's own, frozen when `Review Selected…` opened it. A row click in the table switches the panel to that group; ✕ and Escape close
/// either; a run closes either and the panel stays closed afterwards (RP13).
struct SmartCleanReviewColumn: Equatable {
    var card: String?
    var selected: SmartCleanSelectedToClean?

    /// `Review Selected…`: the groups selected now, kept until the panel closes; the group's panel gives way.
    mutating func reviewSelected(_ results: SmartCleanRefreshResults) {
        guard results.canReviewSelected else { return }
        selected = SmartCleanSelectedToClean(opening: results)
        card = nil
    }

    /// A click on a row of the table (SC-F30), also while `Selected to clean` is open.
    mutating func review(_ id: String) {
        selected = nil
        card = id
    }

    mutating func close() {
        selected = nil
        card = nil
    }

    /// What shows now. Nothing while a run goes or the table is not on screen (RP13, `SmartCleanReviewFlow.shown`); `Selected to clean` while
    /// one of its groups is still in the table; otherwise the group, while it is in the table.
    func shown(table: Bool, phase: CleanState.Phase, cards: [SmartCleanCard]) -> SmartCleanReviewing? {
        if let selected {
            let listed = Set(selected.cardIDs)
            guard table, phase != .executing, cards.contains(where: { listed.contains($0.id) }) else { return nil }
            return .selected(selected)
        }
        return SmartCleanReviewFlow.shown(card, drawn: table ? .results : .idle, phase: phase, cards: cards).map(SmartCleanReviewing.group)
    }
}

// MARK: Sidebar

/// The Smart Clean item in the sidebar (SC-U05, SR1, SD28). It extends the CLEAN rows' one rule (`SidebarMark.make`, read through
/// `AppState.sidebarMark`) rather than replacing it: an unseen failure and the running spinner keep their place; on Results the item
/// reads the selection's figure even while the page is open; elsewhere it is today's mark, else the last scan kept across launches.
enum SmartCleanSidebar {
    /// `words`: the band's figure (`SmartCleanBand.sidebarWords`), nil when nothing is ticked. `kept`: the last full scan's figure
    /// (`CleanLastScan.sidebarWords`), shown while this session has no results, as the other Clean rows show their kept totals (spec
    /// 2026-12-08-sidebar-figures, S2). Without it the row went blank at every launch: `markEveryRowSeen` marks the kept scan as seen.
    static func mark(today: SidebarMark?, mode: SmartCleanMode, words: String?, kept: String?) -> SidebarMark? {
        switch today {
        case .failed?, .running?: today
        case .result?, nil:
            switch mode {
            case .results: words.map(SidebarMark.result)
            case .idle: today ?? kept.map(SidebarMark.result)
            case .scanning: today
            }
        }
    }

    @MainActor static func mark(in state: AppState) -> SidebarMark? {
        let today = state.sidebarMark(of: state.cleanRow)
        let mode = SmartCleanStatus.of(state.clean).mode
        guard mode == .results else {
            return mark(today: today, mode: mode, words: nil, kept: state.clean.lastScan?.sidebarWords(at: state.clean.currentDate))
        }
        let band = SmartCleanBand(SmartCleanCards.make(clean: state.clean, basis: state.clean.cachedHeadroomBasis))
        return mark(today: today, mode: mode, words: band.sidebarWords, kept: nil)
    }
}

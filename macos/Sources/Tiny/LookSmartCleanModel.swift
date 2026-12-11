import SwiftUI
import TinyEngine

// Smart Clean's page in look v2, as logic (LV-S1 to LV-S4, LV-B4, LV-C3; plan task 09; function list
// items 21 to 28, 36). Mock, `page=smart`: `smartNums`,
// `barSegments`, `nSmart`, `nSmartStates`, `pageStatus` smart. Adds no rule of its own: every figure is `SmartCleanRefreshResults`' (the
// band is `SmartCleanButton.sum`, a row's part is its card's `selectedBytes`, FG4), the ticks are `CleanState.selection`'s, the run is
// `SmartCleanRefreshRun`'s and Done is `SmartCleanRefreshDone`'s. A logic file the native checks compile: no view.
//
// Public API
//   LookSmartCleanHero(_:)              the hero: the band's figure, `n of m categories`, the stepped bar and the row tones from ONE ticked
//                                       set (A5), the grouped `N more` part and `Not selected`
//   LookSmartCleanHero.tone(ofRow:)     the dot and bar tone of a row: its segment's, nil when unticked (neutral, LV-S3)
//   LookSmartCleanSort                  a click on a column title (owner item 22): Category A to Z first, Size largest first
//   LookSmartCleanStatus.make(...)      the toolbar title's status (LV-B4, function list "Toolbar status line", item 36)
//   LookSmartCleanRunRow.rows(...)      `Currently cleaning`: the run's groups in table order, `Waiting`, `n of m items`, `Done`
//   LookSmartCleanFreeSpace(...)        Done's before/after line and bar: free space measured before the run and now

/// The hero and the table's tones (LV-S2, LV-S3). The ticked set is the table's rows whose tick is on or partly on, each with the part a
/// Clean takes from it; the bar cuts that set into steps of the action blue, largest first, and a row's dot and bar read their tone from
/// the same `LookSteps`, so the bar, the rows and the toolbar's figure cannot disagree.
struct LookSmartCleanHero: Equatable {
    /// What the bar cuts: the ticked rows' parts in the action steps, the unticked rest as track.
    let steps: LookSteps
    /// The band's figure: what Clean takes, `SmartCleanButton.sum` (FG4, HC32), with its mark.
    let figure: CleanFigure
    let bytes: UInt64
    /// `5 of 7 categories`; `No categories` when the scan found nothing.
    let count: String
    /// The rows in the ticked set, by ID, in table order.
    let ticked: [String]
    /// What the unticked part of every row adds up to: the bar's track and the legend's `Not selected`.
    let notSelected: UInt64
    /// The largest row's figure: every row's bar is a share of it (mock `share(gb, max)`).
    let largest: UInt64
    private let names: [String: String]
    private let available: [String: UInt64]

    static let notSelectedName = "Not selected"
    /// Ticked items outside every row, which `SmartCleanButton.sum` adds: drawn as one more part so the bar adds up to the figure.
    static let otherName = "Other selected items"

    init(_ results: SmartCleanRefreshResults) {
        let cards = Dictionary(results.layout.cards.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let shown = results.rows.compactMap { row in cards[row.id].map { (row: row, card: $0) } }
        let picked = shown.filter { $0.row.check != .off && $0.card.selectedBytes > 0 }
        let inRows = picked.reduce(UInt64(0)) { $0.saturatingAdd($1.card.selectedBytes) }
        var parts = picked.map { LookSteps.Part(name: $0.row.name, value: Double($0.card.selectedBytes)) }
        if results.band.bytes > inRows { parts.append(LookSteps.Part(name: Self.otherName, value: Double(results.band.bytes - inRows))) }
        let rest = shown.reduce(UInt64(0)) { total, pair in
            total.saturatingAdd(pair.card.availableBytes > pair.card.selectedBytes ? pair.card.availableBytes - pair.card.selectedBytes : 0)
        }
        steps = LookSteps(parts: parts, tones: .diskSpace, rest: LookSteps.Part(name: Self.notSelectedName, value: Double(rest)))
        figure = results.band.figure
        bytes = results.band.bytes
        notSelected = rest
        ticked = picked.map(\.row.id)
        largest = shown.map(\.card.availableBytes).max() ?? 0
        names = Dictionary(shown.map { ($0.row.id, $0.row.name) }, uniquingKeysWith: { first, _ in first })
        available = Dictionary(shown.map { ($0.row.id, $0.card.availableBytes) }, uniquingKeysWith: { first, _ in first })
        count = Self.countWords(drawn: picked.count, rows: results.rows.count)
    }

    /// `Clean 3 selected…`: Done's forward button, in the foot of `Left to clean` (the confirmation sheet it opens is the review step).
    static func doneCleanTitle(selected: Int) -> String { "Clean \(selected) selected…" }

    /// `5 of 7 categories`: `drawn` is the rows that have a segment in the bar, never one ticked while it holds nothing (A5: the count
    /// and the bar read one set), `rows` the table's.
    static func countWords(drawn: Int, rows: Int) -> String {
        rows == 0 ? "No categories" : "\(drawn) of \(rows) \(rows == 1 ? "category" : "categories")"
    }

    /// The tone a row's dot and bar carry: its segment's (also inside `N more`), nil for a row outside the ticked set.
    func tone(ofRow id: String) -> Color? { names[id].flatMap(steps.tone(of:)) }

    /// A row's bar: its whole figure as a share of the largest row's (0 to 1).
    func share(ofRow id: String) -> Double {
        guard largest > 0, let bytes = available[id] else { return 0 }
        return Double(bytes) / Double(largest)
    }

    /// The `N more` part, when more rows are ticked than the action has steps: the legend names it.
    var grouped: LookSteps.Segment? { steps.segments.first { $0.members.count > 1 } }
}

/// A click on a column title sorts the table (owner item 22, as the process tables do; the `Sort by` menu goes). Size, largest first, is
/// the model's own order (SL4: a tick never moves a row); a second click turns it round. Category sorts A to Z first.
struct LookSmartCleanSort: Equatable {
    enum Key: Equatable { case name, size }

    var key = Key.size
    var ascending = false

    func picking(_ next: Key) -> Self {
        next == key ? Self(key: key, ascending: !ascending) : Self(key: next, ascending: next == .name)
    }

    func apply(to rows: [SmartCleanResultRow]) -> [SmartCleanResultRow] {
        switch key {
        case .size: ascending ? rows.reversed() : rows
        case .name:
            rows.sorted { first, second in
                let order = first.name.localizedStandardCompare(second.name)
                if order == .orderedSame { return first.id < second.id }
                return (order == .orderedAscending) == ascending
            }
        }
    }
}

/// The toolbar title's status (LV-B4): one state the page already knows, in the app's words (owner item 36). Idle `Not scanned yet`, or
/// `Waiting` while a pressed scan waits (item 25); `Scanning…`; Results `Ready to review`, `N items need you` when TinySift can't remove
/// some found items, `Nothing to clean`; `Cleaning…`; Done `Cleanup complete` with the check, `Cleanup stopped` with none (item 28),
/// `Some items couldn’t be cleaned` with the warning when the run left something it was asked to remove;
/// `Scan failed` when the scan that left the page idle failed, `Scan stopped` with no mark when the person stopped it.
enum LookSmartCleanStatus {
    static let notScanned = "Not scanned yet"
    static let scanning = "Scanning…"
    static let ready = "Ready to review"
    static let nothing = "Nothing to clean"
    static let cleaning = "Cleaning…"
    static let complete = "Cleanup complete"
    static let stopped = "Cleanup stopped"
    static let leftSome = "Some items couldn’t be cleaned"
    static let failed = "Scan failed"
    static let scanStopped = "Scan stopped"
    /// R1: the pill Large Files draws (`LargeFilesCopy.unreadTitle`).
    static var unreadTitle: String { LargeFilesCopy.unreadTitle }

    /// UR-M4: `Safari and Mail were left out`, beside the status, for the groups macOS refused to read; nil when none were.
    static func leftOut(_ names: [String]) -> String? {
        names.isEmpty ? nil : "\(SmartCleanCards.list(names)) \(names.count == 1 ? "was" : "were") left out"
    }

    /// `scanStopped`: the scan that left the page idle was stopped by the person (`CleanState.scanCancelled`), which is no failure.
    /// `leftSome`: Done's run could not remove part of what it was asked to (`SmartCleanRefreshDone.leftSome`).
    /// `unread`: the groups the last scan could not read in full (`SmartCleanUnread.names`); on Results they win over every other line
    /// (R1), with the sentence that names them in the tooltip, Full Disk Access named only
    /// when `access` says the probe was refused (R8).
    static func make(state: SmartCleanRefreshState, waiting: Bool, rows: Int, byHand: Int, stopped: Bool, failed: Bool,
                     scanStopped: Bool = false, leftSome: Bool = false, unread: [String] = [], access: UnreadAccess = .unknown) -> LookPageStatus {
        switch state {
        case .idle:
            if waiting { return LookPageStatus(.none, SmartCleanPlaces.waitingTitle) }
            if scanStopped { return LookPageStatus(.none, Self.scanStopped) }
            return failed ? LookPageStatus(.warning, Self.failed) : LookPageStatus(.none, notScanned)
        case .scanning: return LookPageStatus(.none, scanning)
        case .results:
            if !unread.isEmpty {
                return LookPageStatus(.warning, unreadTitle, help: PermissionCopy.unreadPart(unread, blamesAccess: access.blamesAccess))
            }
            if rows == 0 { return LookPageStatus(.ok, nothing) }
            if byHand > 0 { return LookPageStatus(.warning, byHand == 1 ? "1 item needs you" : "\(byHand) items need you") }
            return LookPageStatus(.ok, ready)
        case .cleaning: return LookPageStatus(.none, cleaning)
        case .done:
            if stopped { return LookPageStatus(.none, Self.stopped) }
            // A run that left something behind is no success: the lines under the ring say what and why.
            return leftSome ? LookPageStatus(.warning, Self.leftSome) : LookPageStatus(.ok, complete)
        }
    }
}

/// The groups whose categories the last scan could not read in full (R1): an unreadable path, or an item with unreadable entries, so its
/// figure is a floor (`CleanCopy.isLowerBound`). Named as the table names them, each group once: first the groups left out entirely, which
/// have no row to show it (UR-M4's `<names> were left out`, now said here), in the catalogue's order; then the table's rows in its order.
enum SmartCleanUnread {
    static func names(categories: [FfiCleanCategory], rowOrder: [String], cards: [CleanCatalog.SmartEntry]) -> [String] {
        let unread = Set(categories.filter(CleanCopy.isLowerBound).map(\.id))
        guard !unread.isEmpty else { return [] }
        var seen: Set<String> = []
        let groups = cards.compactMap { entry -> (id: String, name: String)? in
            guard seen.insert(entry.card.id).inserted, !unread.isDisjoint(with: entry.card.categoryIDs) else { return nil }
            return (entry.card.id, CleanCatalog.cardNames[entry.card.id] ?? entry.card.title)
        }
        let rank = Dictionary(rowOrder.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        return groups.enumerated().sorted { first, second in
            (rank[first.element.id] ?? -1, first.offset) < (rank[second.element.id] ?? -1, second.offset)
        }.map(\.element.name)
    }
}

/// One row of `Currently cleaning` (LV-S4): a group with something in the run, its status in the run's words with `items` after a count.
struct LookSmartCleanRunRow: Equatable, Identifiable {
    let id: String
    let name: String
    let status: SmartCleanRefreshRun.Status
    /// The group's figure without its mark.
    let figure: String
    var figureMark = CleanSizeMark.exact

    /// `Waiting`, `3 of 7 items`, `Done`.
    var line: String {
        if case let .running(done, total) = status { return "\(done) of \(total) \(total == 1 ? "item" : "items")" }
        return status.text
    }

    /// The groups the run holds, in the table's order (ticked categories only); before the meter's first reading, every ticked row waits.
    static func rows(_ results: SmartCleanRefreshResults, run: SmartCleanRefreshRun?) -> [LookSmartCleanRunRow] {
        results.rows.compactMap { row in
            if let run {
                return run.statuses[row.id].map { LookSmartCleanRunRow(id: row.id, name: row.name, status: $0, figure: row.value, figureMark: row.mark) }
            }
            return row.check == .off ? nil : LookSmartCleanRunRow(id: row.id, name: row.name, status: .waiting, figure: row.value, figureMark: row.mark)
        }
    }
}

/// Done's before/after line (LV-S4, spec section 5): the free space read before the run (`CleanRunReport.freeSpace`) and now (the disk
/// Storage reads when the page appears and when a run ends). The bar is the disk: used now, the part the free space rose by, free before.
/// Nothing when either reading is missing; it never shows a planned figure.
struct LookSmartCleanFreeSpace: Equatable {
    let before: Int64
    let now: Int64
    let capacity: Int64?

    init?(before: Int64?, now: Int64?, capacity: Int64?) {
        guard let before, let now, before >= 0, now >= 0 else { return nil }
        self.before = before
        self.now = now
        self.capacity = capacity.flatMap { $0 >= max(before, now) && $0 > 0 ? $0 : nil }
    }

    static let usedName = "Used now", freedName = "Freed", beforeName = "Free before"

    /// `Free now 251 GB · was 248 GB`.
    var line: String { "Free now \(Self.text(now)) · was \(Self.text(before))" }

    /// What the free space rose by; zero when macOS still holds it.
    var rise: Int64 { max(0, now - before) }

    /// The bar's parts in bar order: used now, the rise, free before; nil without a capacity.
    var parts: [(name: String, bytes: Int64)]? {
        guard let capacity else { return nil }
        return [(Self.usedName, capacity - now), (Self.freedName, rise), (Self.beforeName, min(before, now))]
    }

    private static func text(_ bytes: Int64) -> String { CleanCopy.bytes(UInt64(max(0, bytes))) }
}

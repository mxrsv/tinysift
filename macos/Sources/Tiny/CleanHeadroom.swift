import Foundation
import TinyEngine

// Headroom figures for the Clean screens (CR1, CR5, CR6, CS1–CS3, SM3, SM3a).
// Logic only: no SwiftUI, no disk reads, no polling. Nothing here reads `CleanState.selection`: the figures follow the rules
// of CS2, never the ticks (ticks belong to the Review sheet).
//
// Public API
//   struct HeadroomSegment / HeadroomReading      the disk bar: segments in bar order, and the three "free" figures
//   HeadroomReading.build(capacity:freeNow:screens:ownBytes:round:)   pure arithmetic, no engine needed
//   struct CleanBytesSplit                        bytes deleted for good vs moved to the Trash
//   struct CleanRemoval                           what one control's Clean removes: IDs, unique-path totals, split, per screen
//   CleanState.ownClean(in: Set<String>)          a row, group, tile or category list: every item but the ones the app never chooses
//   CleanHeadroomBasis.ownClean(in:part:) / members(of:part:)   a Smart Clean card's figure and every item it holds (HC29)
//   CleanHeadroomBasis.cardClick(in:part:)       that card's click: its figure, less what asks for a tick of its own (`ownTicks`)
//   CleanState.roundButton(screens:)              the round button's scope (CS1 categories with results, as IDs and bytes)
//   CleanHeadroomBasis.roundButton(screens:within:) / roundBytesByGroup(screens:)   the part of the round button in some categories, per group (a tile's bar)
//   CleanState.headroom(screens:capacity:freeBytes:)   the reading for one screen (CR1) or all three (SM3)
//   CleanHeadroomBasis                            the same three queries over a snapshot (`CleanState.headroomBasis`)
//   CleanHeadroomCache                            keeps the basis between renders; the screen owns one

// MARK: Reading

/// One part of the disk bar. Bar order: `otherUsed`, then per screen `ownCleanOnly`, then `roundButtonToTrash`, then
/// `roundButton`, then `free`. The trash-bound part sits before the deleted part so "After Clean" is the left edge of the
/// deleted part and "After emptying the Trash" the left edge of the trash-bound part.
struct HeadroomSegment: Equatable, Sendable {
    enum Kind: Equatable, Sendable { case otherUsed, ownCleanOnly, roundButton, roundButtonToTrash, free }

    let kind: Kind
    let screen: CleanCatalog.Screen?
    let bytes: Int64
}

struct HeadroomReading: Equatable, Sendable {
    let capacity: Int64
    let freeNow: Int64
    /// `freeNow` plus what the round button deletes for good; what it moves to the Trash is still used (SM3a).
    let freeAfterClean: Int64
    /// Non-nil only when part of the round button goes to the Trash.
    let freeAfterEmptyingTrash: Int64?
    /// Zero-byte parts are left out, except `otherUsed` and `free`. The sum can pass `capacity` when scan sizes overshoot
    /// the disk (clones, upper bounds); a view scales by `max(capacity, sum)`.
    let segments: [HeadroomSegment]

    /// Bytes the round button deletes for good / moves to the Trash, for a view's labels.
    var deletedBytes: Int64 { freeAfterClean - freeNow }
    var trashBytes: Int64 { (freeAfterEmptyingTrash ?? freeAfterClean) - freeAfterClean }

    /// `ownBytes`: per screen, what its own Clean removes (it contains the round button's part). `round`: per screen, the
    /// round button's part. Screens appear in the bar in the order given.
    static func build(capacity: Int64, freeNow: Int64, screens: [CleanCatalog.Screen], ownBytes: [CleanCatalog.Screen: UInt64],
                      round: [CleanCatalog.Screen: CleanBytesSplit]) -> HeadroomReading {
        let capacity = max(0, capacity)
        let free = min(max(0, freeNow), capacity)
        var seen = Set<CleanCatalog.Screen>()
        let ordered = screens.filter { seen.insert($0).inserted }
        func signed(_ bytes: UInt64) -> Int64 { Int64(clamping: bytes) }
        var ownOnly: [HeadroomSegment] = [], trash: [HeadroomSegment] = [], deleted: [HeadroomSegment] = []
        var inPlay: Int64 = 0
        for screen in ordered {
            let part = round[screen] ?? CleanBytesSplit()
            let own = signed(ownBytes[screen] ?? 0), kept = signed(part.deleted.saturatingAdd(part.toTrash))
            // The round button's part is inside the row-level Clean; if sizes disagree the round part wins.
            let onlyOwn = max(0, own - kept)
            inPlay += onlyOwn + kept
            if onlyOwn > 0 { ownOnly.append(HeadroomSegment(kind: .ownCleanOnly, screen: screen, bytes: onlyOwn)) }
            if part.toTrash > 0 { trash.append(HeadroomSegment(kind: .roundButtonToTrash, screen: screen, bytes: signed(part.toTrash))) }
            if part.deleted > 0 { deleted.append(HeadroomSegment(kind: .roundButton, screen: screen, bytes: signed(part.deleted))) }
        }
        let deletedTotal = deleted.reduce(Int64(0)) { $0 + $1.bytes }, trashTotal = trash.reduce(Int64(0)) { $0 + $1.bytes }
        let after = min(capacity, free + deletedTotal)
        let other = max(0, capacity - free - inPlay)
        return HeadroomReading(capacity: capacity, freeNow: free, freeAfterClean: after,
                               freeAfterEmptyingTrash: trashTotal > 0 ? min(capacity, after + trashTotal) : nil,
                               segments: [HeadroomSegment(kind: .otherUsed, screen: nil, bytes: other)] + ownOnly + trash + deleted
                                   + [HeadroomSegment(kind: .free, screen: nil, bytes: free)])
    }
}

// MARK: What a Clean removes

/// Which build output a card holds (HC29, SL3). `idle`: everything but the build output of
/// projects in use (Project Output and every other card); `recent`: only that build output (Recent Projects). Build output is the core
/// section and all of Project Output's categories (`SmartCleanBuildOutput`), `python-caches` among them. What a scan leaves to the person
/// though nobody works on it stays in Project Output (`CleanState.isIdleUnticked`, D4).
/// `unclaimed`: App Caches' caches no app claims, a group of their own; `idle` leaves them out.
enum CleanBuildOutputPart: Hashable, Sendable {
    case idle, recent, unclaimed

    /// The items of `category` this part holds.
    func items(of category: FfiCleanCategory) -> [FfiCleanCandidate] {
        if FoundMore.splits(category.id) {
            return self == .recent ? [] : category.candidates.filter { CleanState.isUnclaimed($0) == (self == .unclaimed) }
        }
        guard self != .unclaimed else { return [] }
        let covered = SmartCleanBuildOutput.covers(category.id)
        guard covered || CleanState.group(of: category) == .buildOutput else { return self == .idle ? category.candidates : [] }
        return category.candidates.filter { candidate in
            let inUse = candidate.risk != .safe && !(covered && CleanState.isIdleUnticked(candidate))
            return inUse == (self == .recent)
        }
    }
}

struct CleanBytesSplit: Equatable, Sendable {
    /// Removed for good (not a tool-pruned cache: those are counted apart, as everywhere else).
    var deleted: UInt64 = 0
    var toTrash: UInt64 = 0
    var total: UInt64 { deleted.saturatingAdd(toTrash) }
}

/// What pressing one control's Clean would run (CR6): the figure on that control equals `totals.bytes`.
struct CleanRemoval: Equatable {
    /// Every item it runs, before overlapping paths merge: what a preview is asked for.
    var candidateIDs: Set<String> = []
    /// Categories that contribute at least one item.
    var categoryIDs: Set<String> = []
    /// Unique paths (CS3). `bytes` leaves out tool-pruned caches (uv, pnpm when deleting for good); `pruneBytes` has them.
    var totals = CleanScopeTotals()
    /// Deleted for good vs moved to the Trash, from the delete mode and each category's route; requested runtime removals apart.
    var deletedBytes: UInt64 = 0
    var trashBytes: UInt64 = 0
    var requestedBytes: UInt64 = 0
    var byScreen: [CleanCatalog.Screen: CleanBytesSplit] = [:]

    var isEmpty: Bool { candidateIDs.isEmpty }
}

/// A snapshot of the discovery with the rules of CS1 and CS2 applied. Built once per change (`CleanHeadroomCache`), queried per
/// control. Items a run removed or a path went with (`gone`) are out of everything.
@MainActor struct CleanHeadroomBasis {
    private let live: [FfiCleanCategory]
    private let held: Set<String>
    private let mode: FfiDeleteMode
    private let screenOfCategory: [String: CleanCatalog.Screen]
    private let categoryOfCandidate: [String: String]
    private let prunedIDs: Set<String>
    /// The selectable categories' items by ID, for every split this basis works out (built once, not per figure).
    private let splitCategoryOf: [String: FfiCleanCategory]
    /// Items the app never chooses for the user, or that need a person's eye (Review risk, private-looking): when one is not part
    /// of a Clean, a path above it is not either (the FFI consent rule). The Review sheet's footer asks the same index.
    let consent: CleanConsentIndex
    /// The round button's items per category, in discovery order, worked out on first use (all three screens share one pass).
    private let roundMemo = RoundMemo()
    /// A card's click and its items do not depend on the selection: worked out once per basis, read back on every redraw and click.
    private let cardMemo = CardMemo()

    private final class RoundMemo {
        var byCategory: [(screen: CleanCatalog.Screen, items: [FfiCleanCandidate])]?
    }

    private struct CardKey: Hashable {
        let ids: Set<String>
        let part: CleanBuildOutputPart
        var listed = false
    }

    private final class CardMemo {
        var own: [CardKey: CleanRemoval] = [:]
        var clicks: [CardKey: Set<String>] = [:]
        var members: [CardKey: Set<String>] = [:]
    }

    init(categories: [FfiCleanCategory], held: Set<String>, gone: Set<String>, mode: FfiDeleteMode) {
        live = categories.map { CleanState.withoutGone($0, gone: gone) }
        self.held = held
        self.mode = mode
        screenOfCategory = Dictionary(live.compactMap { category in CleanCatalog.screen(of: category.id).map { (category.id, $0) } },
                                      uniquingKeysWith: { first, _ in first })
        categoryOfCandidate = Dictionary(live.flatMap { category in category.candidates.map { ($0.id, category.id) } },
                                         uniquingKeysWith: { first, _ in first })
        prunedIDs = Set(live.filter { CleanState.prunes($0, mode: mode) }.flatMap(\.candidates).map(\.id))
        splitCategoryOf = HeroFigures.CleanSplit.selectableCategoryOf(live)
        consent = CleanConsentIndex(live.flatMap(\.candidates))
#if TINY_LOGIC_CHECKS
        SmartCleanWorkCount.bases += 1
#endif
    }

    /// Categories a Clean can act on at all: found, actionable, not report only (SC3), never one the cards do not offer (SC1).
    private func isCleanable(_ category: FfiCleanCategory) -> Bool {
        CleanState.isSelectable(category) && !CleanState.isReportOnly(category) && !CleanCatalog.neverOffered.contains(category.id)
    }

    // MARK: Queries

    /// A row's, group's, tile's or category list's Clean (CS2): every item of its categories except those the app never chooses
    /// for the user from a card or row click: active or unknown-activity build output (Recent Projects' own click takes it), a virtualenv outside git (`isIdleUnproven`;
    /// Project Output's figure counts it and `cardClick` leaves it out), private-looking items,
    /// items a running process holds (`isHeldByProcess`), Kept paths, report-only categories, and caches no app claims beside ones an
    /// app does (`CleanState.leavingUnclaimed`).
    /// Review risk alone does not exclude (App Caches is Review and is in CS1); your files and the Trash are included.
    /// `part: .recent` is Recent Projects' click: the build output of projects in use, which no other Clean takes (HC29).
    func ownClean(in categoryIDs: Set<String>, part: CleanBuildOutputPart = .idle) -> CleanRemoval {
        let key = CardKey(ids: categoryIDs, part: part)
        if let kept = cardMemo.own[key] { return kept }
        let own = removal(of: resolved(ownItems(in: categoryIDs, part: part)), scope: categoryIDs)
        cardMemo.own[key] = own
        return own
    }

    /// What a click on a whole card ticks: its `ownClean`, less `ownTickOnly`, which a closed row would tick unseen.
    /// `listed`: the group is open over its items, so unavailable simulators, which a closed row leaves out, are ticked too (owner, 2027-01-01).
    func cardClick(in categoryIDs: Set<String>, part: CleanBuildOutputPart = .idle, listed: Bool = false) -> Set<String> {
        let key = CardKey(ids: categoryIDs, part: part, listed: listed)
        if let kept = cardMemo.clicks[key] { return kept }
        let apart = listed ? ownTickOnly(in: categoryIDs).subtracting(unavailableSimulators(in: categoryIDs)) : ownTickOnly(in: categoryIDs)
        let click = apart.isEmpty ? ownClean(in: categoryIDs, part: part).candidateIDs
            : Set(resolved(ownItems(in: categoryIDs, part: part).filter { !apart.contains($0.id) }).allowed.map(\.id))
        cardMemo.clicks[key] = click
        return click
    }

    private func unavailableSimulators(in categoryIDs: Set<String>) -> Set<String> {
        Set(live.filter { categoryIDs.contains($0.id) && FoundMore.needsOwnTick($0.id) }.flatMap(\.candidates).map(\.id))
    }

    /// What no click on a closed card or on Select all takes: `ownTicks`, unavailable simulators, and a system
    /// simulators use beside one nothing uses. Deleting a system makes its simulators unavailable, and their apps' data goes with them.
    func ownTickOnly(in categoryIDs: Set<String>) -> Set<String> {
        let systems = live.filter { categoryIDs.contains($0.id) }.flatMap(\.candidates)
        let used = systems.filter(FoundMore.isUsedSystem).map(\.id)
        // Alone they are all the group is, and its line names them.
        let apart = used.count < systems.count ? used : []
        return ownTicks(in: categoryIDs).union(unavailableSimulators(in: categoryIDs)).union(apart)
    }

    /// Build output that asks for a tick of its own: Project Output's `Not in git` and `Hard to get
    /// back`, ticked on those lines or one by one, and what is hard to get back in Recent Projects, ticked one by one.
    func ownTicks(in categoryIDs: Set<String>) -> Set<String> {
        Set(live.filter { categoryIDs.contains($0.id) && SmartCleanBuildOutput.covers($0.id) }.flatMap(\.candidates)
            .filter(CleanState.asksForItsOwnTick).map(\.id))
    }

    /// Every item a card holds, whatever a click takes of it (Kept, private-looking): what clearing the card unticks and the part of the
    /// selection drawn on it.
    func members(of categoryIDs: Set<String>, part: CleanBuildOutputPart) -> Set<String> {
        let key = CardKey(ids: categoryIDs, part: part)
        if let kept = cardMemo.members[key] { return kept }
        let members = Set(live.filter { categoryIDs.contains($0.id) && isCleanable($0) }.flatMap { category in
            part.items(of: category).map(\.id)
        })
        cardMemo.members[key] = members
        return members
    }

    /// The round button (CS1/CS2): the CS1 categories of `screens` that have results, with the existing preselection rules
    /// (`CleanState.preselected`: Rebuilt automatically, no private-looking item, no Kept path, nothing as administrator, nothing
    /// without a Trash route when the Settings switch is on) and its ancestor guard re-run on what is left.
    func roundButton(screens: [CleanCatalog.Screen]) -> CleanRemoval {
        removal(of: resolved(roundItems(screens: screens)), scope: roundScope(screens: screens))
    }

    /// The part of `roundButton(screens:)` that sits in `categoryIDs` (a tile's group bar, SM3). Exclusions and overlaps are decided over the
    /// whole round button first, then the result is narrowed, so the parts of a screen's groups add up to what the round button removes
    /// there (a path above a Review item in another group is left out here exactly as it is in the button).
    func roundButton(screens: [CleanCatalog.Screen], within categoryIDs: Set<String>) -> CleanRemoval {
        removal(of: resolved(roundItems(screens: screens)), within: categoryIDs, scope: roundScope(screens: screens).intersection(categoryIDs))
    }

    /// `roundButton(screens:within:)` for every card of `screens`, by card ID: what a tile's group bar draws in full tone (SM3). The round
    /// button is taken over `screens` as a whole, so the parts add up to its amount.
    func roundBytesByGroup(screens: [CleanCatalog.Screen]) -> [String: UInt64] {
        let round = resolved(roundItems(screens: screens))
        var bytes: [String: UInt64] = [:]
        for card in screens.flatMap({ CleanCatalog.cards[$0] ?? [] }) {
            bytes[card.id] = removal(of: round, within: Set(card.categoryIDs)).totals.bytes
        }
        return bytes
    }

    /// The reading for `screens` (one screen: CR1; all three: SM3). Sizes are cross-screen deduplicated.
    func headroom(screens: [CleanCatalog.Screen], capacity: Int64, freeBytes: Int64) -> HeadroomReading {
        let ownIDs = Set(screens.flatMap { CleanCatalog.cards[$0]?.flatMap(\.categoryIDs) ?? [] })
        let own = removal(of: resolved(screens.flatMap { ownItems(in: Set(CleanCatalog.cards[$0]?.flatMap(\.categoryIDs) ?? [])) }), scope: ownIDs)
        let round = removal(of: resolved(roundItems(screens: screens)), scope: roundScope(screens: screens))
        return .build(capacity: capacity, freeNow: freeBytes, screens: screens, ownBytes: own.byScreen.mapValues(\.total), round: round.byScreen)
    }

    /// Smart Clean's round button (SL7): the ticked items of `scope`, each path once, under the
    /// consent rule, and the part of it on each card (`groups`: a card's `members`), decided over the whole selection first so the parts
    /// add up to the button.
    func selection(_ ticked: Set<String>, in scope: Set<String>, groups: [String: Set<String>] = [:])
        -> (whole: CleanRemoval, byGroup: [String: CleanScopeTotals])
    {
        let items = live.filter { scope.contains($0.id) && isCleanable($0) }
            .flatMap { $0.candidates.filter { ticked.contains($0.id) && !held.contains($0.id) } }
        let all = resolved(items)
        return (removal(of: all, scope: scope), groups.mapValues { removal(of: all, items: $0).totals })
    }

    /// Why no build restores any item a card's figure counts; nil when one restores some of it.
    func noBuildRestores(in categoryIDs: Set<String>, part: CleanBuildOutputPart = .idle) -> NoBuildRestores? {
        let rest = ownItems(in: categoryIDs, part: part).filter { !CleanState.comesBackChanged($0) }
        if rest.isEmpty { return .hardToGetBack }
        return rest.allSatisfy(CleanState.isVirtualenv) ? .byHand : nil
    }

    // MARK: Item sets

    private func ownItems(in ids: Set<String>, part: CleanBuildOutputPart = .idle) -> [FfiCleanCandidate] {
        // Over every category asked for, so a card of two (App Caches) leaves unclaimed caches out while either has something else.
        CleanState.leavingUnclaimed(live.filter { ids.contains($0.id) && isCleanable($0) }.flatMap { category -> [FfiCleanCandidate] in
            let covered = SmartCleanBuildOutput.covers(category.id)
            return part.items(of: category).filter { candidate in
                !held.contains(candidate.id) && !CleanState.isSensitive(candidate) && (covered || !CleanState.isIdleUnproven(candidate))
                    && !CleanState.isHeldByProcess(candidate)
            }
        })
    }

    /// The categories the round button covers on `screens`, whether or not they yield an item: an app left out (no candidates) still makes a figure a floor (CS3).
    private func roundScope(screens: [CleanCatalog.Screen]) -> Set<String> {
        Set(live.filter { CleanCatalog.tickedAhead.contains($0.id) && screenOfCategory[$0.id].map(screens.contains) == true }.map(\.id))
    }

    private func roundItems(screens: [CleanCatalog.Screen]) -> [FfiCleanCandidate] {
        if roundMemo.byCategory == nil {
            let ticked = CleanState.preselected(FfiDiscovery(discoveryId: "headroom", categories: live), held: held, mode: mode)
            roundMemo.byCategory = live.compactMap { category in
                guard let screen = screenOfCategory[category.id], CleanCatalog.tickedAhead.contains(category.id), isCleanable(category) else { return nil }
                return (screen, category.candidates.filter { ticked.contains($0.id) })
            }
        }
        return (roundMemo.byCategory ?? []).filter { screens.contains($0.screen) }.flatMap(\.items)
    }

    // MARK: Totals

    /// The items of one control after the consent rule and the overlap merge: the part of a removal that does not depend on `within`.
    private struct Resolved {
        let allowed: [FfiCleanCandidate]
        let unique: [FfiCleanCandidate]
    }

    private func resolved(_ items: [FfiCleanCandidate]) -> Resolved {
        let allowed = consent.without(items, requested: Set(items.map(\.id)))
        return Resolved(allowed: allowed, unique: CleanState.withoutOverlaps(allowed))
    }

    /// `within` / `items`: the exclusions and the overlap merge run over all of the items; only then are the survivors narrowed to these
    /// categories or these items.
    private func removal(of resolved: Resolved, within categoryIDs: Set<String>? = nil, items: Set<String>? = nil, scope: Set<String>? = nil) -> CleanRemoval {
        func narrowed(_ list: [FfiCleanCandidate]) -> [FfiCleanCandidate] {
            list.filter { candidate in
                (categoryIDs.map { ids in categoryOfCandidate[candidate.id].map(ids.contains) == true } ?? true) && (items?.contains(candidate.id) ?? true)
            }
        }
        let kept = narrowed(resolved.allowed)
        let unique = narrowed(resolved.unique)
        let pruned = unique.filter { prunedIDs.contains($0.id) }
        let counted = unique.filter { !prunedIDs.contains($0.id) }
        var result = CleanRemoval()
        result.candidateIDs = Set(kept.map(\.id))
        result.categoryIDs = Set(kept.compactMap { categoryOfCandidate[$0.id] })
        let split = HeroFigures.CleanSplit(selecting: unique, categoryOf: splitCategoryOf, mode: mode)
        result.deletedBytes = split.toFree
        result.trashBytes = split.toTrash
        result.requestedBytes = split.requested
        let touched = live.filter { result.categoryIDs.contains($0.id) }
        let leftOutScope = result.categoryIDs.union(scope ?? [])
        let leftOut = live.contains { category in
            guard leftOutScope.contains(category.id), case .appRunning = category.status else { return false }
            return true
        }
        let limits = CleanSizeUncertainty(unique)
        result.totals = CleanScopeTotals(count: unique.count, bytes: CleanState.bytes(counted), pruneBytes: CleanState.bytes(pruned),
                                         lostOverlap: unique.count < kept.count, isFloor: leftOut || limits.unreadable || touched.contains { !$0.unreadable.isEmpty },
                                         uncertainty: limits)
        for (screen, group) in Dictionary(grouping: unique, by: { categoryOfCandidate[$0.id].flatMap { screenOfCategory[$0] } }) {
            guard let screen else { continue }
            let part = HeroFigures.CleanSplit(selecting: group, categoryOf: splitCategoryOf, mode: mode)
            result.byScreen[screen] = CleanBytesSplit(deleted: part.toFree, toTrash: part.toTrash)
        }
        return result
    }
}

// MARK: CleanState

extension CleanState {
    /// A snapshot of the current discovery under the rules above. It walks every candidate once; ask a `CleanHeadroomCache`
    /// from a view body instead of building one per render.
    var headroomBasis: CleanHeadroomBasis {
        CleanHeadroomBasis(categories: categories, held: protection.heldIDs, gone: goneIDs, mode: deleteMode)
    }

    func ownClean(in categoryIDs: Set<String>) -> CleanRemoval { headroomBasis.ownClean(in: categoryIDs) }

    func roundButton(screens: [CleanCatalog.Screen]) -> CleanRemoval { headroomBasis.roundButton(screens: screens) }

    func headroom(screens: [CleanCatalog.Screen], capacity: Int64, freeBytes: Int64) -> HeadroomReading {
        headroomBasis.headroom(screens: screens, capacity: capacity, freeBytes: freeBytes)
    }
}

/// Keeps the basis until the discovery, the Kept rules, the delete mode or what a run removed changes. A screen owns one
/// (`@State`); building the basis walks every candidate.
@MainActor final class CleanHeadroomCache {
    private struct Key: Equatable {
        var discovery: Int
        var held: Set<String>
        var gone: Set<String>
        var mode: FfiDeleteMode
    }

    private var kept: (key: Key, basis: CleanHeadroomBasis)?

    func basis(for state: CleanState) -> CleanHeadroomBasis {
        // `discoveryVersion` is not observed; reading `discovery` makes the calling view follow a new scan.
        _ = state.discovery
        let key = Key(discovery: state.discoveryVersion, held: state.protection.heldIDs, gone: state.goneIDs, mode: state.deleteMode)
        if let kept, kept.key == key { return kept.basis }
        let basis = state.headroomBasis
        kept = (key, basis)
        return basis
    }
}

#if TINY_LOGIC_CHECKS
/// How much figure work ran, for the checks that guard Smart Clean's redraw and click cost (`SmartCleanPerfTests`).
enum SmartCleanWorkCount {
    nonisolated(unsafe) static var bases = 0
    nonisolated(unsafe) static var categoryMaps = 0
}
#endif

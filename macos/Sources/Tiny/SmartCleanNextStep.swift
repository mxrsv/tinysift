import Foundation
import TinyEngine

// What the Smart Clean sheet leads to while a finished clean's result stands (spec 2026-12-13-widget-board, D300). A clean clears its
// ticks (CL11), so the sheet was left with no button that stood out. Logic only: `BoardReview` holds the step, `BoardReviewSheet` draws it.
//
// Public API
//   SmartCleanNextStepSwitch         on in development and canary builds only
//   SmartCleanNextStep.make(clean:)  the footer's one blue button while nothing is ticked: Select what comes back by itself, or Done
//   BoardReviewCleaned               the head of the sheet after a clean: what it freed, in place of what the scan found

/// Whether the sheet leads on after a clean: on in development and canary builds, where the Develop menu turns it off and on; off in a
/// release until the owner says it is on. It needs the sheet's summary (`SmartCleanSummarySwitch`), whose place its head takes. Checks and
/// scenes set `override`.
enum SmartCleanNextStepSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? (DevFlags.shared.isOn(.cleanNextStep) && SmartCleanSummarySwitch.isOn) }
}

struct SmartCleanNextStep: Equatable {
    static let done = "Done"
    static let allWords = "Nothing selected yet. Pick groups, or take them all."
    static let someWords = "Nothing selected yet. Pick groups, or take what apps and tools make again."
    static let yourCall = "The rest is your call"
    static let nothingToTick = "Nothing here to select now"
    static let nothingLeft = "Nothing else to select"
    static let stayed = "Some items stayed. Show Result says why."

    /// The items Select ticks; empty when the step is Done.
    let ids: Set<String>
    /// `Select 1.1 GB`, or `Done`.
    let title: String
    /// The footer's words beside the button.
    let words: String

    var selects: Bool { !ids.isEmpty }

    /// Nil unless Smart Clean's own finished run still stands and nothing is ticked: with a tick, Clean is the button.
    @MainActor static func make(clean: CleanState, results: SmartCleanRefreshResults) -> SmartCleanNextStep? {
        guard SmartCleanNextStepSwitch.isOn, clean.phase == .ready, clean.error?.needsRescan != true,
              clean.protection.permitsCleanup, SmartCleanRefreshState.ranHere(clean), let result = SmartCleanRefreshDone.make(clean: clean) else { return nil }
        let basis = clean.cachedHeadroomBasis
        let groups = SmartCleanCards.groups(basis, clean.smartCards)
        guard !results.band.canClean, groups.values.allSatisfy({ $0.isDisjoint(with: clean.selection) }) else { return nil }
        let entries = Dictionary(clean.smartCards.map { ($0.card.id, $0) }, uniquingKeysWith: { first, _ in first })
        // What the groups' own ticks would take, as Select all does.
        let clicked = results.rows.filter { !$0.skipsSelectAll }.compactMap { entries[$0.id] }
            .reduce(into: Set<String>()) { $0.formUnion(basis.cardClick(in: Set($1.card.categoryIDs), part: $1.part)) }
        let again = clean.categories.flatMap { category in
            category.candidates.filter { clicked.contains($0.id) && CleanState.isMadeAgain($0, in: category, mode: clean.deleteMode) }
        }
        let failed = failedPaths(clean)
        let wanted = again.filter { item in !failed.contains { CleanState.contains($0, item.path) } }
        // The selection as Clean would take it, so the button's figure is the one Clean shows after the press.
        let (whole, byGroup) = basis.selection(Set(wanted.map(\.id)), in: clean.smartScanSet, groups: groups)
        let sum = SmartCleanButton.sum(whole: whole, byGroup: byGroup)
        guard sum.bytes > 0 else {
            let failures = result.summary?.failures.contains(where: \.isFailure) == true
            return SmartCleanNextStep(ids: [], title: done, words: again.count > wanted.count && failures ? stayed
                : results.rows.isEmpty ? nothingToTick : yourCall)
        }
        let all = results.rows.allSatisfy { row in
            guard let entry = entries[row.id] else { return false }
            return basis.ownClean(in: Set(entry.card.categoryIDs), part: entry.part).candidateIDs.isSubset(of: whole.candidateIDs)
        }
        return SmartCleanNextStep(ids: whole.candidateIDs, title: "Select \(CleanFigure.amount(sum.bytes, mark: sum.mark))",
                                  words: all ? allWords : someWords)
    }

    /// The step where the clean left no group at all: only Done.
    @MainActor static func afterAll(clean: CleanState, results: SmartCleanRefreshResults) -> SmartCleanNextStep? {
        make(clean: clean, results: results).map { SmartCleanNextStep(ids: [], title: $0.title, words: nothingLeft) }
    }

    /// Paths the last run tried and could not clean. Offering them again at once would only fail again, so each waits for a tick of the
    /// person's own; one the run never reached is not among them.
    @MainActor private static func failedPaths(_ clean: CleanState) -> [String] {
        let failed = Set((clean.report?.results ?? []).filter { if case .notAttempted = $0.outcome { false } else { true } }.map(\.candidateId))
            .subtracting(clean.cleanedIDs)
        return clean.categories.flatMap(\.candidates).filter { failed.contains($0.id) }.map(\.path)
    }

    /// Select pressed: adds the step's items to the ticks and starts nothing.
    @MainActor func select(in clean: CleanState) {
        guard selects, CleanReviewPanelModel.lockReason(clean) == nil else { return }
        clean.setTicks(of: ids, to: ids)
    }
}

/// The head of the sheet while a clean's result stands: `1.9 GB freed`, with the run's other figures beside it. It stays whatever is
/// ticked, so a tick never moves the list; the next scan puts what it found back.
struct BoardReviewCleaned: Equatable {
    /// `cleaned just now`, or how the run ended when it did not complete.
    let caption: String
    let figure: String
    let word: String
    /// Green only for space freed, as on the Result sheet (D76).
    let isCleanable: Bool
    /// `5.2 GB moved to the Trash · 1.1 GB stayed`; nil when the run had one figure.
    let rest: String?
    let spoken: String

    /// Nil with the switch off or no result.
    init?(_ result: BoardResult?) {
        guard SmartCleanNextStepSwitch.isOn, let result, let lead = result.figures.first else { return nil }
        caption = result.title == BoardResult.completeTitle
            ? ["cleaned", result.age].compactMap { $0 }.joined(separator: " ")
            : [result.title, result.age].compactMap { $0 }.joined(separator: " · ")
        figure = lead.text
        word = lead.word
        isCleanable = result.leadIsCleanable
        let others = result.figures.dropFirst().map { "\($0.text) \($0.word)" }
        rest = others.isEmpty ? nil : others.joined(separator: " · ")
        spoken = result.spokenFigures
    }
}

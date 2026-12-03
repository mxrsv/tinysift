import Foundation
import TinyEngine

/// One checkbox per section header: a click ticks or clears every row of the section the way each row's own checkbox
/// would, so Review and private-looking items follow the same rules. Emptying the Trash is never part of it: that row is
/// permanent and is only ever ticked on its own.
extension CleanState {
    /// The rows of a section that the section checkbox acts on: none that a click could not tick (every item private-looking,
    /// kept by a rule or already cleaned), so the checkbox never does nothing.
    func sectionRows(_ categories: [FfiCleanCategory]) -> [FfiCleanCategory] {
        categories.filter {
            canInspect(category: $0.id) && $0.desktopAction != .emptyTrash && (checkState(of: $0) != .off || !clickAdds($0).isEmpty)
        }
    }

    /// A click on a row or its checkbox: ticks or clears it, or, when a tick would add nothing because every item needs
    /// its own tick (private-looking items), opens the row's review so they can be ticked one by one instead of nothing happening.
    func click(category: FfiCleanCategory) {
        if checkState(of: category) == .off, clickAdds(category).isEmpty, canInspect(category: category.id) {
            openReview(category: category.id)
        } else {
            toggle(category: category.id)
        }
    }

    /// On when every such row has something ticked and a click would add nothing more to it, off when none has anything
    /// ticked, mixed otherwise. A row with a private-looking item is never fully ticked by a click, so "fully ticked"
    /// would leave the section mixed right after ticking it; a build output row with its active projects unticked, as a
    /// scan leaves it, is not done yet.
    func checkState(ofSection categories: [FfiCleanCategory]) -> CheckState {
        let rows = sectionRows(categories)
        let ticked = rows.map { checkState(of: $0) != .off }
        if !rows.isEmpty, zip(rows, ticked).allSatisfy({ $1 && clickAdds($0).isSubset(of: selection) }) { return .on }
        return ticked.contains(true) ? .mixed : .off
    }

    /// Anything ticked in the section clears it; nothing ticked ticks every row, as a click on each row would.
    func toggle(section categories: [FfiCleanCategory]) {
        let rows = sectionRows(categories)
        let ticked = rows.filter { checkState(of: $0) != .off }
        for category in ticked.isEmpty ? rows : ticked { toggle(category: category.id) }
    }
}

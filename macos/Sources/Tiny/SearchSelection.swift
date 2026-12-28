import Foundation

/// Where the keys are in the modal (SR1, SR5): the chosen result, and ⌘K's list with its own chosen action. The result is kept by
/// its identity, so a new sample that reorders equal matches never moves the choice under the user's hand.
struct SearchSelection: Equatable, Sendable {
    var selected: String?
    var actionIndex = 0
    var actionsOpen = false

    /// The chosen result's place in what is drawn; the first when nothing is chosen or the chosen one no longer matches.
    func index(in ids: [String]) -> Int? {
        guard !ids.isEmpty else { return nil }
        return selected.flatMap { ids.firstIndex(of: $0) } ?? 0
    }

    /// ↑↓ wraps at both ends.
    mutating func move(_ step: Int, in ids: [String]) {
        guard let current = index(in: ids) else { return }
        selected = ids[(current + step + ids.count) % ids.count]
        actionIndex = 0
    }

    /// The pointer moved onto a result.
    mutating func point(at id: String) {
        guard selected != id else { return }
        selected = id
        actionIndex = 0
    }

    /// ↑↓ in ⌘K's list wraps too.
    mutating func moveAction(_ step: Int, count: Int) {
        guard count > 0 else { return }
        actionIndex = (actionIndex + step + count) % count
    }

    /// ⌘K opens the list for the chosen result, or closes it; with nothing chosen it stays closed.
    mutating func toggleActions(hasResult: Bool) {
        actionsOpen = actionsOpen ? false : hasResult
        actionIndex = 0
    }

    /// → goes to the actions beside the list, on the first that ↵ does not already do (D340).
    mutating func enterActions() {
        actionsOpen = true
        actionIndex = 1
    }

    /// A new query starts from the best match again.
    mutating func queryChanged() {
        selected = nil
        actionIndex = 0
        actionsOpen = false
    }

    /// Esc closes ⌘K's list first, then the modal; returns whether the modal closes.
    mutating func escape() -> Bool {
        guard actionsOpen else { return true }
        actionsOpen = false
        actionIndex = 0
        return false
    }
}

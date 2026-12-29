import Foundation

/// Where the keys are in the modal (SR1, SR5): the chosen result, and ⌘K's list with its own chosen action. The result is kept by
/// its identity, so a new sample that reorders equal matches never moves the choice under the user's hand.
struct SearchSelection: Equatable, Sendable {
    var selected: String?
    var actionIndex = 0
    var actionsOpen = false
    /// The row the person moved to, which VoiceOver says; nil while the best match is held by itself.
    private(set) var moved: String?
    /// Beside a detail (D340), the action the keys stand on, by what it does: a list that changes under the hand never puts another in its place.
    private(set) var action: SearchAction?

    /// The chosen result's place in what is drawn; the first when nothing is chosen or the chosen one no longer matches.
    func index(in ids: [String]) -> Int? {
        guard !ids.isEmpty else { return nil }
        return selected.flatMap { ids.firstIndex(of: $0) } ?? 0
    }

    /// What the detail shows and the keys act on: the row held, the best match until there is one. The held row gone, nothing is chosen:
    /// another row's buttons never slide under the pointer.
    func chosen(in rows: [SearchItem]) -> SearchItem? {
        guard let selected else { return rows.first }
        return rows.first { $0.id == selected }
    }

    /// ↑↓ beside a detail: back in the list whatever the keys stood on. With the held row gone, ↓ goes to the first and ↑ to the last.
    mutating func step(_ step: Int, in rows: [SearchItem]) {
        actionsOpen = false
        action = nil
        if chosen(in: rows) != nil { return move(step, in: rows.map(\.id)) }
        if let edge = step > 0 ? rows.first : rows.last { point(at: edge.id) }
    }

    /// ↑↓ wraps at both ends.
    mutating func move(_ step: Int, in ids: [String]) {
        guard let current = index(in: ids) else { return }
        selected = ids[(current + step + ids.count) % ids.count]
        moved = selected
        actionIndex = 0
    }

    /// The pointer moved onto a result.
    mutating func point(at id: String) {
        guard selected != id else { return }
        selected = id
        moved = id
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
    mutating func enterActions(of item: SearchItem) {
        let actions = item.sideActions
        guard actions.count > 1 else { return }
        stand(on: actions[1], of: item)
    }

    mutating func moveAction(_ step: Int, of item: SearchItem) {
        let actions = item.sideActions
        moveAction(step, count: actions.count)
        if actions.indices.contains(actionIndex) { action = actions[actionIndex] }
    }

    /// An action that leaves Search open keeps the keys, so a second Return is that action again or nothing: never the row's own.
    mutating func ran(_ action: SearchAction, of item: SearchItem) {
        if item.sideActions.first != action { stand(on: action, of: item) }
    }

    private mutating func stand(on action: SearchAction, of item: SearchItem) {
        selected = item.id
        actionsOpen = true
        self.action = action
        actionIndex = item.sideActions.firstIndex(of: action) ?? -1
    }

    /// The panel drew `rows` for the same words. The best match is held once it was shown, and the action stays under the keys wherever it
    /// moved; one that is gone leaves no action lit. `shown` is the first row of the last draw, nil for new words.
    mutating func redrawn(_ rows: [SearchItem], shown: String?) {
        // The words an empty answer offered give way to what arrived for the same query: they are no choice to hold.
        if let selected, SearchCommands.tries.contains(where: { $0.id == selected }), !rows.contains(where: { $0.id == selected }) {
            queryChanged()
            self.selected = rows.first?.id
        }
        if selected == nil { selected = shown ?? rows.first?.id }
        guard actionsOpen, let action else { return }
        actionIndex = rows.first { $0.id == selected }?.sideActions.firstIndex(of: action) ?? -1
    }

    /// What Return does among `rows` as they are now. Nil when the chosen row or action went since it was drawn: the keys go to what is
    /// drawn instead, for the next Return.
    mutating func answer(in rows: [SearchItem]) -> (action: SearchAction, item: SearchItem)? {
        guard let first = rows.first else { return nil }
        guard let item = rows.first(where: { $0.id == selected ?? first.id }) else {
            queryChanged()
            point(at: first.id)
            return nil
        }
        guard actionsOpen else { return item.sideActions.first.map { ($0, item) } }
        guard let action, item.sideActions.contains(action) else {
            _ = escape()
            return nil
        }
        return (action, item)
    }

    /// A new query starts from the best match again.
    mutating func queryChanged() {
        selected = nil
        moved = nil
        action = nil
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

import AppKit
import SwiftUI

/// Search open on the board's field, on live state (D340): what the query finds in what the app holds now, and the keys. A new sample redraws it;
/// the selection is kept apart in `SearchPanelKeys`. Only the row held comes back here: a busy list that changes
/// order never drops it.
struct SearchPanel: View {
    let state: AppState
    @State private var query = ""
    @State private var kept: String?

    var body: some View {
        let goals = Self.goals(query), free = goals.isEmpty ? nil : state.diskNow?.free
        SearchPanelKeys(state: state, query: $query, kept: $kept, results: Self.results(state, query: query, keep: kept))
            // `40 GB`: core's answer comes a moment after the row (D371).
            .task(id: goals.isEmpty ? nil : SpaceGoalState.key(goals, free: free, clean: state.clean)) {
                if !goals.isEmpty { await state.spaceGoal.ask(goals, free: free, clean: state.clean) }
            }
    }

    static func results(_ state: AppState, query: String, keep: String?) -> SearchResults {
        SearchCommands.results(state.searchSources(locked: false), state.searchCommandSources(now: Date(), goals: goals(query)), query: query, keep: keep)
    }

    private static func goals(_ query: String) -> [SpaceGoal] { SpaceGoalSwitch.isOn ? SpaceGoal.parse(query) ?? [] : [] }
}

private struct SearchPanelKeys: View {
    let state: AppState
    @Binding var query: String
    @Binding var kept: String?
    let results: SearchResults
    @State private var selection = SearchSelection()
    /// The Quit asked for here, held until its confirmation answers: confirmed closes Search, cancelled returns to it.
    @State private var asked: UUID?
    /// The words the rows on screen answer.
    @State private var drawn: String?
    @State private var keys = SearchKeyMonitor()

    var body: some View {
        SearchPanelView(query: $query, results: results, selection: $selection, asking: state.actions.pending != nil, run: { run($0, on: $1) }, dismiss: state.closeSearch)
            .onAppear { keys.start(once: true) { handle($0) } }
            .onDisappear { keys.stop() }
            .onChange(of: Drawn(query: query, rows: SearchPanelView.rows(results)), initial: true) { old, new in
                drawn = new.query
                if old.query != new.query { selection.queryChanged() }
                selection.redrawn(new.rows, shown: old.query == new.query ? old.rows.first?.id : nil)
            }
            .onChange(of: selection.selected) { _, id in kept = id }
            .onChange(of: state.actions.pending?.id) { _, pending in
                guard let request = asked, pending == nil else { return }
                asked = nil
                if state.actions.running?.id == request { state.closeSearch() }
            }
    }

    private struct Drawn: Equatable {
        let query: String
        let rows: [SearchItem]
    }

    private func run(_ action: SearchAction, on item: SearchItem) {
        if case .run(.type(let word), _) = action {
            query = word
        } else if SearchActionRunner.perform(action, on: item, state: state) {
            state.closeSearch()
        } else {
            selection.ran(action, of: item)
            asked = state.actions.pending?.id
        }
    }

    /// Whether the key was Search's. The answer is read when the key arrives, so it never acts on an older one.
    private func handle(_ key: SearchKey) -> Bool {
        // Tab can reach the top bar, which stays in use beside Search: there Return and the arrows are that control's own.
        if ![.escape, .commandK].contains(key), !Self.typing { return false }
        let rows = SearchPanelView.rows(SearchPanel.results(state, query: query, keep: selection.selected))
        let chosen = selection.chosen(in: rows)
        switch key {
        case .up, .down:
            let step = key == .down ? 1 : -1
            if selection.actionsOpen, let chosen { selection.moveAction(step, of: chosen) } else { selection.step(step, in: rows) }
        case .right:
            if selection.actionsOpen { return true }
            // Inside the words the arrow is the caret's.
            guard let chosen, chosen.sideActions.count > 1, Self.caretAtEnd else { return false }
            selection.enterActions(of: chosen)
        case .left:
            guard selection.actionsOpen else { return false }
            _ = selection.escape()
        case .enter:
            // Words typed faster than they were drawn: nothing on screen answers them yet.
            if drawn == query, let answer = selection.answer(in: rows) { run(answer.action, on: answer.item) }
        case .commandK:
            state.closeSearch()
        case .escape:
            if selection.escape() { state.closeSearch() }
        }
        return true
    }

    private static var typing: Bool { NSApp.keyWindow?.firstResponder is NSTextView }

    private static var caretAtEnd: Bool {
        guard let editor = NSApp.keyWindow?.firstResponder as? NSTextView else { return false }
        let caret = editor.selectedRange()
        return caret.length == 0 && caret.location == (editor.string as NSString).length
    }
}

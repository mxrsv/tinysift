import AppKit
import SwiftUI

/// The window's search modal (SR1–SR5), on live state: `SearchIndex` ranks what the last samples hold for the query typed, and the
/// keys and clicks go to `AppState`. ↵ opens the item's page and asks it to open the popover (SR3, SR4); ⌘K lists the actions, and
/// Quit and Force Quit show `ConfirmDialog` before anything is sent (SR5, PO5). It exists only while search is on and open.
struct SearchModal: View {
    let state: AppState
    @State private var query = ""
    @State private var selection = SearchSelection()
    /// The Quit this modal asked for, held until its confirmation answers: confirmed closes the modal, cancelled returns to it.
    @State private var asked: UUID?
    @State private var keys = SearchKeyMonitor()

    var body: some View {
        SearchModalView(query: $query, results: results, selection: $selection,
                        run: { run($0, on: $1) }, dismiss: state.closeSearch)
            .onAppear { keys.start { handle($0) } }
            .onDisappear { keys.stop() }
            .onChange(of: state.actions.pending?.id) { _, pending in
                guard let request = asked, pending == nil else { return }
                asked = nil
                if state.actions.running?.id == request { state.closeSearch() }
            }
    }

    /// What the query finds in what the app holds now; the keys read it when they arrive, so they never act on an older answer.
    private var results: SearchResults {
        SearchIndex.results(for: SearchIndex.items(state.searchSources(locked: false)), query: query)
    }

    private func run(_ action: SearchAction, on item: SearchItem) {
        selection.actionsOpen = false
        if SearchActionRunner.perform(action, on: item, state: state) {
            state.closeSearch()
        } else {
            asked = state.actions.pending?.id
        }
    }

    /// Whether the key was the modal's.
    private func handle(_ key: SearchKey) -> Bool {
        let results = results
        let ids = results.items.map(\.id)
        let chosen = selection.index(in: ids).map { results.items[$0] }
        switch key {
        case .up, .down:
            let step = key == .down ? 1 : -1
            if selection.actionsOpen, let chosen { selection.moveAction(step, count: chosen.actions.count) } else { selection.move(step, in: ids) }
        case .enter:
            guard let chosen else { return true }
            let actions = chosen.actions
            run(selection.actionsOpen ? actions[min(selection.actionIndex, actions.count - 1)] : actions[0], on: chosen)
        case .commandK:
            selection.toggleActions(hasResult: chosen?.offersActions ?? false)
        // The caret's own keys.
        case .left, .right: return false
        case .escape:
            if selection.escape() { state.closeSearch() }
        }
        return true
    }
}

/// The keys Search takes whatever has focus: ↑↓, Return, Escape and ⌘K, and ←→ beside a detail (D340). Space and every letter stay typing.
enum SearchKey: Equatable {
    case up, down, left, right, enter, escape, commandK

    init?(_ event: NSEvent) {
        let command = event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command
        let plain = event.modifierFlags.isDisjoint(with: [.command, .option, .control, .shift])
        switch event.keyCode {
        case 126: self = .up
        case 125: self = .down
        case 123 where plain: self = .left
        case 124 where plain: self = .right
        case 36, 76: self = .enter
        case 53: self = .escape
        case 40 where command: self = .commandK
        default: return nil
        }
    }
}

/// A local key monitor that lives while the modal does. A text field's own editor takes ↑↓ and Return before a SwiftUI key handler
/// sees them, so the modal listens to the window's events instead. It leaves alone every event of another window (Settings, the
/// confirmation) and anything typed through an input method.
@MainActor final class SearchKeyMonitor {
    private var token: Any?
    private var handler: (SearchKey) -> Bool = { _ in false }

    /// `once`: a held Return, Escape or ⌘K acts once. It would turn a switch back and forth, or open and close Search.
    func start(once: Bool = false, _ handler: @escaping (SearchKey) -> Bool) {
        stop()
        self.handler = handler
        let host = NSApp.keyWindow
        token = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            // AppKit calls a local monitor on the main thread; `NSEvent` itself is not `Sendable`.
            nonisolated(unsafe) let event = event
            let consumed = MainActor.assumeIsolated {
                guard let self, ConfirmDialog.current == nil, event.window === host, let key = SearchKey(event),
                    !Self.isComposing(event)
                else { return false }
                if once, event.isARepeat, [.enter, .escape, .commandK].contains(key) { return true }
                return self.handler(key)
            }
            return consumed ? nil : event
        }
    }

    private static func isComposing(_ event: NSEvent) -> Bool {
        (event.window?.firstResponder as? NSTextInputClient)?.hasMarkedText() ?? false
    }

    func stop() {
        token.map(NSEvent.removeMonitor)
        token = nil
        // The handler captures the modal, which holds this monitor: letting go of it breaks that cycle.
        handler = { _ in false }
    }

    isolated deinit { stop() }
}

import AppKit
import TinyEngine

/// What ⌘K's actions do (SR5). Quit and Force Quit only ask: they go through `ActionState`, which shows `ConfirmDialog` first and acts
/// on the identity it captured. Every subject is looked up again here, so an app or session that ended, or a PID the system gave to
/// another process, is told so and nothing is sent (PO5). Nothing is silent: a refusal or a missing target posts a notice.
@MainActor enum SearchActionRunner {
    /// Whether Search closes now. A Quit stays open under its confirmation and closes once it is confirmed. A Quit that asked
    /// nothing (the target ended, or the request was refused) closes it: its notice is a toast on the page, which Search would cover.
    @discardableResult
    static func perform(_ action: SearchAction, on item: SearchItem, state: AppState) -> Bool {
        switch action {
        case .open, .openPage, .showIn, .openSettings:
            state.open(item.landing)
            return true
        case .run(let command, _):
            return state.run(command)
        case .quit, .forceQuit:
            ask(action, item: item, state: state)
            return state.actions.pending == nil
        case .copyPID:
            guard let pid = item.pid else { return false }
            Finder.copy(String(pid))
            state.actions.post(ActionNotice(tone: .success, text: "Copied PID \(pid)."))
            return true
        case .revealInFinder:
            return reveal(item.revealPath, name: item.subjectName ?? item.title, state: state)
        case .openRepo:
            guard let directory = Finder.existing(item.repoPath) else {
                state.actions.post(ActionNotice(tone: .info, text: "The folder of “\(item.subjectName ?? item.title)” is not there any more."))
                return true
            }
            NSWorkspace.shared.open(URL(fileURLWithPath: directory))
            return true
        }
    }

    private static func reveal(_ path: String?, name: String, state: AppState) -> Bool {
        guard let path = Finder.existing(path) else {
            state.actions.post(ActionNotice(tone: .info, text: "“\(name)” has no file to reveal."))
            return true
        }
        Finder.reveal(path)
        return true
    }

    private static func ask(_ action: SearchAction, item: SearchItem, state: AppState) {
        guard let target = state.searchTarget(of: item.subject) else {
            state.actions.post(ActionNotice(tone: .info, text: "“\(item.subjectName ?? item.title)” is no longer running. Nothing was sent."))
            return
        }
        let plan = ResourceActions(target: target, running: state.actions.isRunning)
        if let request = action == .forceQuit ? plan.forceQuit : plan.quit {
            request(state.actions)
        } else if let reason = plan.reason {
            state.actions.post(ActionNotice(tone: .failure, text: reason))
        }
    }
}

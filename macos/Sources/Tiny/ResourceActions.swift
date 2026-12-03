import Foundation
import TinyEngine

/// What the pane's buttons do for a row, each behind the guards the shipped screens use: core's refusal for one process,
/// `AppQuit.resolve` for an app. Each only asks: `ActionState` shows the confirmation before anything runs.
@MainActor struct ResourceActions {
    let quit: ((ActionState) -> Void)?
    let forceQuit: ((ActionState) -> Void)?
    let reason: String?

    init(target: ResourceTarget, running: Bool) {
        switch target {
        case .process(let process):
            let blocked = ActionCopy.eligibility(process) ?? (running ? ActionCopy.busy.text : nil)
            quit = blocked == nil ? { $0.request(process, kind: .graceful) } : nil
            forceQuit = blocked == nil ? { $0.request(process, kind: .force) } : nil
            reason = blocked
        case .app(let group):
            switch AppQuit.resolve(group) {
            case .ready where running:
                (quit, forceQuit, reason) = (nil, nil, ActionCopy.busy.text)
            case .ready(let target):
                quit = { $0.request(app: target) }
                // Force Quit is one process, never a tree: the app's own, the one `resolve` matched by PID and launch time.
                let main = group.members.first { Int32(exactly: $0.pid) == target.pid }
                forceQuit = main.map { process in { $0.request(process, kind: .force) } }
                reason = nil
            case .unavailable(let why):
                (quit, forceQuit, reason) = (nil, nil, why)
            }
        }
    }
}

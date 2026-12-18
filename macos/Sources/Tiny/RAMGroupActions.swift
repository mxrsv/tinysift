import Foundation
import TinyEngine

/// What a RAM row, move or popover does to the app or process behind it. Each only asks: `ActionState` shows `ConfirmDialog` before
/// anything runs (AC-S8), and every action is bound to the PID plus start time the sample read (PO5).
@MainActor enum RAMGroupActions {
    /// The process a popover is bound to: the group's oldest, which started the others.
    static func main(of group: AppGroup) -> FfiProcessInfo? {
        group.members.min { ($0.startTime, $0.pid) < ($1.startTime, $1.pid) }
    }

    private static func target(_ group: AppGroup) -> ResourceTarget? {
        group.isApplication ? .app(group) : main(of: group).map(ResourceTarget.process)
    }

    /// Quit asks the app through `AppQuit`, or one process through core, behind core's refusal; a refusal is said, never swallowed.
    static func quit(_ group: AppGroup, state: AppState) { run(group, state: state, \.quit) }

    static func forceQuit(_ group: AppGroup, state: AppState) { run(group, state: state, \.forceQuit) }

    private static func run(_ group: AppGroup, state: AppState, _ action: KeyPath<ResourceActions, ((ActionState) -> Void)?>) {
        // The group may come from an earlier sample (an open popover keeps its row): nothing is asked for a process that has since
        // ended or whose PID was reused (PO5).
        guard let target = target(group), let main = main(of: group), PopoverBinding.live(main.identity, in: state.processes) != nil else { return }
        let plan = ResourceActions(target: target, running: state.actions.isRunning)
        if let run = plan[keyPath: action] {
            run(state.actions)
        } else if let reason = plan.reason {
            state.actions.post(ActionNotice(tone: .warning, text: reason))
        }
    }

    static func perform(_ action: PopoverAction, group: AppGroup, state: AppState) {
        switch action {
        case .quit: quit(group, state: state)
        case .forceQuit: forceQuit(group, state: state)
        case .revealInFinder:
            if let path = Finder.existing(group.bundlePath ?? main(of: group)?.executablePath) { Finder.reveal(path) }
        case .copyPID, .openFolder, .copyPath, .endSession, .endAll: break
        }
    }

    /// Ports the group's processes listen on, only for a listener whose PID still has the start time it was probed with.
    static func ports(of group: AppGroup, in state: AppState) -> [UInt16] {
        let members = Dictionary(group.members.map { ($0.pid, $0.startTime) }, uniquingKeysWith: { first, _ in first })
        let found = (state.listeners?.listeners ?? []).filter { listener in
            listener.process != nil && members[listener.pid] == listener.process?.startTime
        }
        return Array(Set(found.map(\.port))).sorted()
    }
}

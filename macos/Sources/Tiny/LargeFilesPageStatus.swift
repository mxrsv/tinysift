
import Foundation

/// The notice that floats over the list's foot (owner item 32): the move's line first, then what stayed and the per-file problem as
/// its second line; a refusal with no move is the warning line alone.
struct LargeFilesToast: Equatable {
    /// `running`: the move in progress (UR-L1), drawn as the notice's spinner.
    enum Mark: Equatable { case running, ok, info, warning }

    let mark: Mark
    let title: String
    let detail: String?
    /// macOS has turned off TinySift's control of Finder, observed or met by Empty Trash: the notice offers `Open Automation Settings`
    /// where Empty Trash was (R4).
    var finderOff = false

    /// `finder`: what the Finder Automation probe last read. Blocked replaces the Undo line with the reason; once it reads Observed
    /// again (back from System Settings), the notice offers Empty Trash again, even after a refused run.
    @MainActor static func of(_ state: LargeFilesState, finder: PermissionObservation = .checking) -> LargeFilesToast? {
        // UR-L1: from the moment the move starts until its own result notice replaces this one.
        if let moving = state.moving { return LargeFilesToast(mark: .running, title: LargeFilesCopy.moving(moving, of: state.movingItems), detail: nil) }
        let blocked = if case .blocked = finder { true } else { false }
        let granted = if case .observed = finder { true } else { false }
        // The refusal while the move's own notice stands; an Undo's outcome (a put-back line, a failure) replaces it, as it would the move's.
        if state.emptyTrashRefused, !granted, let move = state.lastMove, state.notice == LargeFilesCopy.moved(move) {
            return LargeFilesToast(mark: .warning, title: PermissionCopy.trashNotEmptied, detail: state.problem, finderOff: true)
        }
        if let notice = state.notice {
            if let move = state.lastMove, notice == LargeFilesCopy.moved(move) {
                // The toast stays until it is closed; Undo puts back only this move, and the second line says so when nothing else needs it.
                let second = [LargeFilesCopy.stayed(move), state.problem].compactMap { $0 }
                if blocked, move.moved > 0 {
                    let detail = (second + [PermissionCopy.finderTurnedOff]).joined(separator: " · ")
                    return LargeFilesToast(mark: second.isEmpty ? .ok : .warning, title: LargeFilesCopy.movedHead(move), detail: detail,
                                           finderOff: true)
                }
                let detail = second.isEmpty ? (state.canUndo ? undoLine : nil) : second.joined(separator: " · ")
                return LargeFilesToast(mark: second.isEmpty ? .ok : .warning, title: LargeFilesCopy.movedHead(move), detail: detail)
            }
            return LargeFilesToast(mark: state.problem == nil ? .info : .warning, title: notice, detail: state.problem)
        }
        return state.problem.map { LargeFilesToast(mark: .warning, title: $0, detail: nil) }
    }

    static let undoLine = "Undo restores the last move only"
}

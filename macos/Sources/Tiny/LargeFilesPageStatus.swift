import Foundation

// What Large Files says in look v2's toolbar and floating notice (LV-B4, LV-L4; function list
// "Toolbar status line per page" and owner batch items 32, 33, 36). Logic only: every line is the app's own words for a state
// `LargeFilesState` already holds, so the title, the sidebar and the page say one thing. Look v2 mock
// `pageStatus.large`, `.lgtoast`.
//
// Public API
//   LargeFilesPageStatus.of(_:chipNamesFolder:)     the toolbar title's status for the page's state; nil over a plain list
//   LargeFilesPageStatus.folder(_:chipNamesFolder:) the one-folder scan's name before the unread pill
//   LargeFilesToast.of(_:finder:)  the floating notice while files move, after a move, an Undo or a refusal: its mark, its line and
//                                  its second line; Finder's refusal and the way to the Automation pane (R4)

@MainActor enum LargeFilesPageStatus {
    /// `chipNamesFolder`: the page's scope chip names the folder (FS7), so the status does not.
    static func of(_ state: LargeFilesState, chipNamesFolder: Bool = false) -> LookPageStatus? {
        let root = chipNamesFolder ? nil : state.root
        switch state.phase {
        case .idle: return LookPageStatus(.none, "Not scanned yet")
        case .scanning: return LookPageStatus(.none, "Scanning…")
        case .cancelled: return LookPageStatus(.none, "Scan stopped")
        case .failed(let message):
            return message == LargeFilesState.busyMessage ? LookPageStatus(.none, "Another operation is running")
                : LookPageStatus(.warning, "The scan couldn’t finish")
        case .found:
            if state.lastMove != nil, state.notice != nil { return LookPageStatus(.ok, "Moved to the Trash") }
            if state.found.isEmpty {
                return state.unreadableFolders.isEmpty ? LookPageStatus(.ok, "No large files") : LookPageStatus(.warning, LargeFilesCopy.unreadTitle)
            }
            // Folders the scan could not read: the list is not everything, whatever it holds. The pill alone, its folders in the tooltip;
            // a one-folder scan's name stands before it (`folder`) and gives way first (R2).
            if !state.unreadableFolders.isEmpty {
                return LookPageStatus(.warning, LargeFilesCopy.unreadTitle, help: LookLargeFilesHubModel.unreadable(state.unreadableFolders))
            }
            if let root { return LookPageStatus(.none, "In \(StorageState.displayName(root))") }
            // A list to pick from has nothing to say: a click picks, no review step is left.
            return nil
        }
    }

    /// `In Client Projects`, drawn before the unread pill over a list of a one-folder scan (R2); nil when the status names the folder
    /// itself, the page's scope chip does (`chipNamesFolder`, folder-scope FS7) or there is none.
    static func folder(_ state: LargeFilesState, chipNamesFolder: Bool = false) -> String? {
        guard !chipNamesFolder, state.phase == .found, !state.found.isEmpty, !state.unreadableFolders.isEmpty, let root = state.root else {
            return nil
        }
        return "In \(StorageState.displayName(root))"
    }
}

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
        if let moving = state.moving { return LargeFilesToast(mark: .running, title: LargeFilesCopy.moving(moving), detail: nil) }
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

import Foundation
import TinyEngine

// Smart Clean's tile stands out while there is something to clean, and says what its Clean freed (spec 2026-12-13-widget-board, D271,
// D272). Logic only: `BoardClean` picks the state and `BoardTile` draws it.
//
// Public API
//   CleanHighlightSwitch   on in development and canary builds only
//   CleanState.locksCleanTile   the results cannot be cleaned as they stand
//   BoardFreed             what Smart Clean's own last Clean deleted for good, for its tile

/// Whether Smart Clean's tile turns blue when there is something to clean and says what a Clean freed: on in development and canary
/// builds, where the Develop menu turns it off and on; off in a release until the owner says it is on. Checks set `override`.
enum CleanHighlightSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.cleanHighlight) }
}

extension CleanState {
    /// These results cannot be cleaned as they stand: this state scans or runs, or they need a new scan first (a run that broke, a
    /// confirmation answered too late), or the Kept rules could not be read. Another page's own scan or run does not count, though the
    /// Review waits for it: it is short, and the tile would flash gray each time.
    var locksCleanTile: Bool { phase != .ready || error?.needsRescan == true || protection.status != .available }
}

/// What Smart Clean's last Clean freed. Only what it deleted for good counts: what it moved to the Trash still takes its space, so that is
/// kept apart and only with the Trash tile (`TrashTileSwitch`, D276).
struct BoardFreed: Equatable {
    let bytes: UInt64
    let mark: CleanSizeMark
    /// Moved to the Trash; 0 without the Trash tile.
    var moved: UInt64 = 0

    /// Nil with the switch off, before a Clean of Smart Clean's own, once a new scan or another run starts, and for a run that deleted
    /// nothing for good, unless it moved something and the board has a Trash tile.
    @MainActor static func of(_ clean: CleanState) -> BoardFreed? {
        guard CleanHighlightSwitch.isOn, clean.phase != .executing, SmartCleanRefreshState.ranHere(clean),
              let done = CleanDoneModel.make(clean: clean, screens: CleanCatalog.Screen.allCases, afterRun: nil) else { return nil }
        let moved = TrashTileSwitch.isOn ? done.trashBytes : 0
        guard done.freedBytes > 0 || moved > 0 else { return nil }
        // A scan queued during the Clean keeps its report on screen (`keepingFeedback`), but what it found is newer than the Clean.
        if let ran = clean.runRecorder.current?.finishedAt, let scanned = clean.lastScan?.finishedAt, scanned > ran { return nil }
        return BoardFreed(bytes: done.freedBytes, mark: done.freedMark, moved: moved)
    }
}

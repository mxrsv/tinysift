import Foundation

/// The development switch for Smart Clean's board: on in development builds (`TINY_SNAPSHOTS`,
/// the dev app and its scenes), off in a `--distribution` build, so `main` stays releasable with today's list until the owner approves the
/// board by eye. The cut-over deletes this type and the list's Results, Cleaning and Done drawing. Idle and Scanning never read it (D3).
enum SmartCleanBoardSwitch {
#if TINY_SNAPSHOTS
    /// A `--snapshot` run sets it once before anything draws: on for a `smart-clean-board-*` scene, off for every other, so today's
    /// `look-smart-clean-*` scenes keep rendering the list.
    nonisolated(unsafe) static var isOn = true
#else
    static let isOn = false
#endif
}

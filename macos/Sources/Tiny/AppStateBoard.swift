import Foundation

// The board's reads of the window's state (spec 2026-12-13-widget-board), shared by its strips and its sheets so a sheet writes the figure
// its tile writes.
//
// Public API
//   AppState.boardClean(now:)        the CLEAN strip: Smart Clean, its four largest groups and More
//   AppState.openDiskSheet()         the Startup disk tile's and the disk chip's click: the sheet, and no measurement (D31, AC11)
//   AppState.openReviewSheet(_:)     CLEAN's arrow, children and More: the Smart Clean Review sheet at its top, a group or the rest (D29, D30)
//   AppState.boardDiskInputs(now:)   what the Startup disk sheet reads

/// A sheet over the board. One at a time.
enum BoardSheet: Equatable, Sendable {
    /// The Startup disk sheet (D31).
    case disk
    /// The Smart Clean Review sheet (D29, D30), opened at `focus`.
    case review(BoardReviewFocus)
}

extension AppState {
    /// CLEAN as its strip draws it: this session's scan or the last one kept for 7 days, its groups' safety pills, and a failed scan.
    func boardClean(now: Date) -> BoardClean {
        let source = OverviewCleanLists.source(clean: clean, now: now)
        let pills = Dictionary(clean.smartCards.map { ($0.card.id, $0.card.pill) }, uniquingKeysWith: { first, _ in first })
        let kept = clean.lastScan?.standing(at: now) == .stale ? nil : clean.lastScan
        return BoardClean(phase: source.phase, cards: source.cards, lastScan: kept, pills: pills, failed: clean.scanFailed, now: now)
    }

    /// Opens the Startup disk sheet over the board. It reads the last measurement and starts none: only its Measure button does (AC11).
    func openDiskSheet() {
        boardSheet = .disk
    }

    /// Opens the Smart Clean Review sheet over the board. It scans nothing and ticks nothing: it lists what the selection already holds.
    func openReviewSheet(_ focus: BoardReviewFocus = .top) {
        boardSheet = .review(focus)
    }

    /// The sheet's inputs from what the window already holds: the last measurement (or the one saved, A16), the live disk reading the
    /// tile shows, the samples kept across Quit, and Smart Clean's found figure exactly as its tile writes it.
    func boardDiskInputs(now: Date) -> BoardDiskSheet.Inputs {
        let capacity = storage.diskCapacity ?? machine?.disk
        let failure: String? = if case .failed(let message) = breakdown.phase { message } else { nil }
        let found: String? = {
            let model = boardClean(now: now)
            guard let smart = model.tiles.first, smart.valueTone == .cleanable, case .value(let figure) = smart.state else { return nil }
            return figure
        }()
        let observed: Bool = if case .observed = permissions.observation(.fullDiskAccess) { true } else { false }
        return BoardDiskSheet.Inputs(diskName: capacity.map(StorageState.diskTitle) ?? "Startup disk", report: breakdown.result?.report,
                                     measuredAt: breakdown.result?.at, measuredWithAccess: breakdown.result?.measuredWithAccess ?? false,
                                     measuring: breakdown.isMeasuring, progress: breakdown.progress, failure: failure, capacity: capacity,
                                     record: machine?.diskRecord ?? DiskRecord(), smartCleanFound: found, accessObserved: observed, now: now)
    }
}

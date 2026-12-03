import Foundation

/// Overview's Cleanup card (NL-F14, NL-F60 to NL-F66; DS74, DS76). Read-only: it shows
/// what Smart Clean's last scan found and opens Smart Clean. It holds no selection, ticks nothing, starts no scan and runs no Clean;
/// cleaning, its confirmation and its buy-sheet check stay on Smart Clean. A logic type: the checks read it.
struct LookCleanup: Equatable {
    enum State: Equatable {
        /// No Smart Clean scan this session: the last scan's figure while it is under 7 days old (NL-F61).
        case notScanned(lastScan: String?)
        /// `Scanning… 1.2 GB so far`.
        case scanning(soFar: String)
        /// `The scan did not finish.`
        case failed
        /// The user stopped the scan, which is no failure: Smart Clean's own words for it (`Scan stopped. Nothing was changed.`), then
        /// the last scan's line, as the sidebar's Smart Clean item keeps the last figure and shows no failure.
        case stopped(message: String, lastScan: String?)
        /// A clean runs on Smart Clean; its progress lives there and in the sidebar.
        case cleaning
        /// The scan found nothing to clean.
        case nothing
        /// The scan found something: the card lists Smart Clean's ticked categories.
        case found
    }

    struct Row: Equatable, Identifiable {
        let id: String
        let name: String
        /// The figure Smart Clean's card shows for the same scan (NL-F63).
        let figure: CleanFigure
        let symbol: String
    }

    let state: State
    let rows: [Row]
    /// The neutral chip (open question 7: never amber): the figure Smart Clean's round button gives for the scan, as the sidebar's Smart
    /// Clean item shows it with its `+` or `up to` (`CleanLastScan`, HC27). One figure for "found" on the whole screen, after a scan and after a
    /// relaunch alike; nil when the sidebar shows none.
    let found: String?

    /// The card's one button, in every state (NL-F66).
    static let buttonTitle = "Review in Smart Clean"

    /// What the window draws: Smart Clean's own cards, status, last scan and running scan, read and never written (NL-F60).
    @MainActor init(clean: CleanState, now: Date) {
        // `scanTracker` is not observed; reading `progress` makes the card redraw on each of core's updates while a scan runs.
        _ = clean.progress
        // A scan the user stopped is no failure (`scanCancelled`, as the sidebar reads it); its words are the ones Smart Clean shows.
        let stopped = clean.scanCancelled ? clean.error?.message : nil
        self.init(layout: SmartCleanCards.make(clean: clean, basis: clean.cachedHeadroomBasis), status: SmartCleanStatus.of(clean),
                  phase: clean.phase, failed: clean.error != nil && stopped == nil, stopped: stopped, lastScan: clean.lastScan,
                  scan: clean.scanTracker, now: now)
    }

    /// `layout` is `SmartCleanCards.make` (cards with something found, largest first); `status` is Smart Clean's own
    /// (`SmartCleanStatus.of`); `stopped` is Smart Clean's line for a scan the user stopped (nil when none was); `scan` is the running
    /// scan as `CleanState` folds core's progress, the figure Smart Clean counts up.
    init(layout: SmartCleanCards.Layout, status: SmartCleanStatus, phase: CleanState.Phase, failed: Bool, stopped: String? = nil,
         lastScan: CleanLastScan?, scan: SmartCleanScanTracker = SmartCleanScanTracker(), now: Date) {
        let cards = layout.cards.filter { $0.availableBytes > 0 }
        // Owner item 8: the rows are Smart Clean's ticked categories (`tickedRows`).
        rows = Self.tickedRows(cards: cards)
        let fresh = lastScan.flatMap { $0.standing(at: now) == .stale ? nil : $0 }
        found = lastScan?.words
        if phase == .executing {
            state = .cleaning
        } else if status.mode == .scanning {
            // NL-F61: the discovery is emptied until the scan ends, so the figure so far is core's, as Smart Clean's `Found` reads it.
            state = .scanning(soFar: CleanFigure.sizeText(scan.foundBytes ?? 0))
        } else if status.mode == .idle {
            let line = fresh.map { "Last scan found \($0.words ?? CleanCopy.bytes(0)), \($0.age(at: now))." }
            if let stopped {
                state = .stopped(message: stopped, lastScan: line)
            } else if failed {
                state = .failed
            } else {
                state = .notScanned(lastScan: line)
            }
        } else {
            state = cards.isEmpty ? .nothing : .found
        }
    }
}

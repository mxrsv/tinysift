import Foundation

// The board's reads of the window's state (spec 2026-12-13-widget-board), shared by its strips and its sheets so a sheet writes the figure
// its tile writes.
//
// Public API
//   BoardNotYet.notice(_:)           the toast for a page the board has no sheet for yet, which stays shut (D68)
//   AppState.boardClean(now:)        the CLEAN strip: Smart Clean, its four largest groups and More
//   AppState.boardScanSmartClean()   Smart Clean's Scan on the board: in place, or waiting behind what runs (D32, D34)
//   AppState.boardScanAsks           Smart Clean's Scan asks the first-scan Full Disk Access question first (D32)
//   AppState.openDiskSheet()         the Startup disk tile's and the disk chip's click: the sheet, and no measurement (D31, AC11)
//   AppState.openReviewSheet(_:)     CLEAN's arrow, children and More: the Smart Clean Review sheet at its top, a group or the rest (D29, D30)
//   AppState.boardDiskInputs(now:)   what the Startup disk sheet reads
//   AppState.boardLimits(now:)       AGENTS' limits: each tool account's shortest window, waiting or unreadable (D48)
//   AppState.boardSessions           AGENTS' live sessions with their CPU
//   AppState.openFromPopoverBoard(_:)   a menu bar popover tile's click: the window on what its board tile opens, or the page

/// The toast a page with no board sheet yet gets in place of the page (widget-board D68): the window stays on the board.
enum BoardNotYet {
    static func text(_ page: AppState.Screen) -> String {
        "\(page == .apps ? "Applications" : page.title) isn't on the board yet."
    }

    static func notice(_ page: AppState.Screen) -> ActionNotice { ActionNotice(tone: .info, text: text(page)) }

    /// Smart Clean's scan pressed while something holds it that the board does not draw (an open Clean confirmation, a write on another
    /// feature, a folder's Smart Clean): nothing was started.
    static let cannotScan = ActionNotice(tone: .warning, text: "Smart Clean can't scan right now. Nothing was started; try again when the current task ends.")
}

/// A sheet over the board. One at a time.
enum BoardSheet: Equatable, Sendable {
    /// The Startup disk sheet (D31).
    case disk
    /// The Smart Clean Review sheet (D29, D30), opened at `focus`.
    case review(BoardReviewFocus)

    /// Which sheet, whatever its focus: a new focus moves within the open Review sheet, while a new kind closes one sheet and opens another.
    enum Kind: Sendable { case disk, review }

    var kind: Kind {
        switch self {
        case .disk: .disk
        case .review: .review
        }
    }
}

extension AppState {
    /// CLEAN as its strip draws it: this session's scan or the last one kept for 7 days, its groups' safety pills, and a failed scan.
    func boardClean(now: Date) -> BoardClean {
        let source = OverviewCleanLists.source(clean: clean, now: now)
        let pills = Dictionary(clean.smartCards.map { ($0.card.id, $0.card.pill) }, uniquingKeysWith: { first, _ in first })
        let kept = clean.lastScan?.standing(at: now) == .stale ? nil : clean.lastScan
        // `scanTracker` is not observed; reading `progress` redraws the strip on each of core's updates.
        let scan: SmartCleanScanLine? = source.phase == .scanning && clean.progress != nil ? clean.scanTracker.line : nil
        return BoardClean(phase: source.phase, cards: source.cards, lastScan: kept, pills: pills, failed: clean.scanFailed, scan: scan,
                          waiting: SmartCleanStatus.of(clean).isWaiting, now: now)
    }

    /// AGENTS' limits as the board and the menu bar popover read them: each tool's first window, a waiting or unreadable source as
    /// such; an offer to show Claude's limits is no tile.
    func boardLimits(now: Date) -> [BoardAgents.Limit] {
        agentLimits.tiles(at: now, offerCollapsed: claudeOfferCollapsed, note: claudeLimitsError).compactMap { tile in
            switch tile.content {
            case .windows(let windows):
                guard let first = windows.first else { return nil }
                let limit = OverviewLimit(tool: tile.tool, window: first, now: now)
                return BoardAgents.Limit(tool: tile.tool, window: limit.window, percentLeft: limit.percentLeft, share: limit.share)
            case .unavailable:
                return BoardAgents.Limit(tool: tile.tool, window: nil, percentLeft: 0, share: 0)
            case .waiting:
                return BoardAgents.Limit(tool: tile.tool, window: nil, percentLeft: 0, share: 0, waiting: true)
            case .offer:
                return nil
            }
        }
    }

    /// AGENTS' live sessions: the tool, the folder's name and the CPU as a percent of one core.
    var boardSessions: [BoardAgents.Session] {
        agentSessions.map { BoardAgents.Session(id: $0.id, tool: $0.tool, label: $0.label, cpu: $0.usage.cpuPercent) }
    }

    /// A popover tile's click (menu bar spec, inferred): the window on what its board tile opens, and nothing scans or cleans. On the
    /// board, Smart Clean and its groups open the Review sheet and the disk its sheet; CPU and Memory open their pages, as the board's own
    /// popovers hang from tiles the menu bar cannot reach. The sidebar window, which a release still draws, has no sheets: Smart Clean
    /// opens its page's Review (`openCleanReview`, as today's popover's Review cleanup did) and the disk opens Storage.
    func openFromPopoverBoard(_ target: BoardTarget) {
        switch target {
        case .smartClean, .smartCleanScan, .smartCleanStop, .cleanMore:
            guard WidgetBoardSwitch.isOn else { return openCleanReview() }
            screen = .overview
            openReviewSheet(target == .cleanMore ? .more : .top)
        case .cleanGroup(let id):
            guard WidgetBoardSwitch.isOn else { return openCleanReview(card: id) }
            screen = .overview
            openReviewSheet(.group(id))
        case .diskSheet:
            guard WidgetBoardSwitch.isOn else {
                screen = .storage
                return
            }
            screen = .overview
            openDiskSheet()
        case .popover(let kind): screen = kind.page
        case .session(let id): open(.item(.agents, .session(id, directory: agentSessions.first { $0.id == id }?.directory)))
        case .screen(.largeFiles): openLargeFiles()
        // A limit and More open Agents at its limits, as the old popover's Agents column did.
        case .screen(.agents): openAgents(.limits)
        case .screen(let page): screen = page
        }
    }

    /// Smart Clean's `Scan this Mac` asks the first-scan Full Disk Access question before it scans (D32, R7): the question stands and no
    /// scan has run this session, as `findSpaceToClean()` decides for the sidebar window.
    var boardScanAsks: Bool { permissions.asksBeforeScan && clean.discovery == nil }

    /// Smart Clean's whole-home scan with the board on, from every way in (its tile, the Review sheet, the menu bar, an attention line,
    /// the relaunch after `Allow Full Disk Access`). It never opens a page (D68). While the first-scan question stands it opens the Full
    /// Disk Access popover under Smart Clean's tile instead (D32). A folder's Smart Clean goes first, as its ✕ takes it, and one still
    /// stopping is waited for. A press while Clean scans or cleans waits for it as the page's press does (SN6), and the tile says so
    /// (D34). A scan that cannot start (an open Clean confirmation, a write elsewhere) says so in a toast.
    @discardableResult
    func boardScanSmartClean() -> Task<Void, Never>? {
        if boardScanAsks {
            boardScanAsking = true
            return nil
        }
        leaveSmartCleanFolder()
        guard smartCleanFolder == nil else {
            actions.post(BoardNotYet.cannotScan)
            return nil
        }
        if smartCleanFolderLeaving?.phase == .scanning, let settling = folderDiscard {
            return Task { [weak self] in
                await settling.value
                guard let self, smartCleanFolder == nil else { return }
                await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
            }
        }
        let runs = clean.phase == .scanning || clean.phase == .executing
        if !runs, clean.scanBlocked || clean.reviewing {
            actions.post(BoardNotYet.cannotScan)
            return nil
        }
        return clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)
    }

    /// The scanning tile's Stop: the Smart Clean page's own Stop, which also forgets a press waiting behind the scan (SN6). Read-only.
    func boardStopSmartClean() { clean.cancel() }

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

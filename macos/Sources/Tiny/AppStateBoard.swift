import AppKit
import Foundation
import TinyEngine

// The board's reads of the window's state (spec 2026-12-13-widget-board), shared by its strips and its sheets so a sheet writes the figure
// its tile writes.
//
// Public API
//   BoardNotYet.notice(_:)           the toast for a page the board has no sheet for yet, which stays shut (D68)
//   AppState.openOnBoard(_:)         a page the board draws its own way: Smart Clean's Review sheet, Storage's Startup disk sheet,
//                                    Large Files', Duplicates', Projects', Docker's, Browsers', Applications', Login Items' and the Agents
//                                    sheets, CPU's and Memory's popovers
//   AppState.openProcessesSheet(_:)  the popovers' Show all processes: the Processes sheet on that measure (D99)
//   AppState.boardClean(now:)        CLEAN's Smart Clean tile
//   AppState.boardScanSmartClean()   Smart Clean's Scan, shown in its sheet, or waiting behind what runs
//   AppState.boardScanAsks           Smart Clean's Scan asks the first-scan Full Disk Access question first (D32)
//   AppState.openDiskSheet()         the Startup disk tile's and the disk chip's click: the sheet, and no measurement (D31, AC11)
//   AppState.openReviewSheet(_:)     Smart Clean's arrow: the Smart Clean Review sheet at its top, or at a group (D29, D30)
//   AppState.boardFollow(_:)         a sheet opened from the open one, which waits behind it for Back (D154)
//   AppState.boardOpenTool(_:)       the Startup disk sheet's way on: the tool for the group shown (D300)
//   AppState.boardReviewChange(_:)   What Changed's Review: the tool that can clean the place (D345)
//   AppState.boardUninstall(_:)      a Startup disk app row's Uninstall…: the Applications sheet, on that app's review (D300)
//   AppState.boardBack(steps:)       Back, ⌘[ or a crumb step: the sheet it came from, where it was (D154, D158)
//   AppState.boardCrumb(now:)        the open sheet's crumb: where the person came from, oldest first (D158)
//   AppState.boardRequestClean()     the Review sheet's Clean, dropped when the sheet goes before its confirmation is up
//   AppState.boardCleanStarted(_:)   a Clean confirmed on the board started: its sheet closes, and the Result sheet opens when it ends (D70)
//   AppState.boardResult(now:)       the Result sheet for Smart Clean's last run, while its report stands (D39, D71 to D77, D83, D84)
//   AppState.readOlderTrash()        what the Trash held before that run, for the sheet's row
//   AppState.boardEmptyTrash()       the Result sheet's Empty Trash: the Trash row's own scan, preview and red confirmation (D28)
//   AppState.boardDiskInputs(now:)   what the Startup disk sheet reads
//   AppState.boardLimits(now:)       AGENTS' limits: each tool account's shortest window, waiting or unreadable (D48)
//   AppState.boardSessions           AGENTS' live sessions with their CPU
//   AppState.openFromPopoverBoard(_:)   a menu bar popover tile's click: the window on what its board tile opens, or the page

/// The toast a page with no board sheet yet gets in place of the page (widget-board D68): the window stays on the board.
enum BoardNotYet {
    static func text(_ page: AppState.Screen) -> String {
        "\(name(page)) isn’t on the board yet."
    }

    /// A page as the board names it: `Applications` for the apps screen, and `Memory`, the SYSTEM tile's word for RAM.
    static func name(_ page: AppState.Screen) -> String {
        switch page {
        case .apps: "Applications"
        case .memory: "Memory"
        default: page.title
        }
    }

    static func notice(_ page: AppState.Screen) -> ActionNotice { ActionNotice(tone: .info, text: text(page)) }

    /// Smart Clean's scan pressed while something holds it that the board does not draw (an open Clean confirmation, a write on another
    /// feature, a folder's Smart Clean): nothing was started.
    static let cannotScan = ActionNotice(tone: .warning, text: "Smart Clean can’t scan right now. Nothing was started; try again when the current task ends.")
}

/// What opens when the Startup disk sheet closes, for a run that ended under it (D70): its Result sheet, or the Review sheet for a run
/// that threw.
struct BoardAfterDisk: Equatable {
    let run: UUID
    let sheet: BoardSheet
}

/// An app whose uninstall review another sheet asks the Applications sheet to open (D300).
struct BoardUninstallAsk: Equatable {
    /// Its bundle path.
    let path: String
    let name: String
}

/// The updates Search asks the Applications sheet to review (D340).
enum BoardUpdateAsk: Equatable {
    case all
    /// One app, by its bundle path.
    case app(path: String)
}

/// One step of a sheet's crumb (D158): the sheet's name and how many steps back it is.
struct BoardCrumbStep: Equatable {
    let name: String
    let steps: Int
}

/// A sheet over the board: one shows at a time, the ones it was opened from wait behind it (`AppState.boardTrail`, D154).
enum BoardSheet: Equatable, Sendable {
    /// The Startup disk sheet (D31).
    case disk
    /// The Smart Clean Review sheet (D29, D30), opened at `focus`.
    case review(BoardReviewFocus)
    /// The Smart Clean Result sheet (D39, D70): what Smart Clean's last run freed, moved and left.
    case result
    /// The Large Files sheet (track B, D90 to D94, D109): the first tool sheet, on the shared blocks of `BoardToolSheet.swift`.
    case largeFiles
    /// The Duplicates sheet (track B, D95, D110 to D113).
    case duplicates
    /// The Projects sheet (track B, D90 to D94, D114 to D116, D124).
    case projects
    /// The Docker sheet (track B, D117 to D119, D200), behind `DockerPageSwitch` as its tile is.
    case docker
    /// The Browsers sheet (track B, D96, D202 to D206).
    case browsers
    /// The Applications sheet (track B, D97, D207 to D217): the app list, with its reviews and report in the same frame.
    case applications
    /// The Processes sheet (track B, D99 to D101, D218 to D227), on the popover's measure: CPU or Memory. A new measure moves within the open
    /// sheet, as a new focus does on the Review sheet.
    case processes(BoardPopoverKind)
    /// The Agents sheet (track C item 4, D124 to D139 as a sheet, owner 2026-12-18): limits, then sessions by repo.
    case agents
    /// The Login Items sheet (track B, D201, D242 to D248): what starts on its own, each with its switch.
    case loginItems

    /// Clean History: the Projects sheet's last runs, opened from it.
    case cleanHistory

    /// What a run the app was closed in the middle of was about to take, opened from its notice at launch.
    case interrupted

    /// `Scan Everything`: the tools' scans in turn, then their one total (D285 to D288).
    case everything
    /// Moved to the Trash: what one Smart Clean run (`FfiRemovalReport.putBackRun`) left there, opened from its result; nil is every past
    /// clean's, opened from the Review sheet.
    case putBack(run: String?)

    /// Which sheet, whatever its focus: a new focus moves within the open Review sheet, while a new kind closes one sheet and opens another.
    enum Kind: Sendable { case disk, review, result, largeFiles, duplicates, projects, docker, browsers, applications, processes, agents, loginItems, cleanHistory, interrupted, everything, putBack }

    var kind: Kind {
        switch self {
        case .disk: .disk
        case .review: .review
        case .result: .result
        case .largeFiles: .largeFiles
        case .duplicates: .duplicates
        case .projects: .projects
        case .docker: .docker
        case .browsers: .browsers
        case .applications: .applications
        case .processes: .processes
        case .agents: .agents
        case .loginItems: .loginItems
        case .cleanHistory: .cleanHistory
        case .interrupted: .interrupted
        case .everything: .everything
        case .putBack: .putBack
        }
    }

    /// The ids of the tiles that open this sheet: they show the selected ring while it is open. A sheet opened from another sheet, Search
    /// or the menu bar rings its own tile too, since the ring says what is open, not what was clicked. AGENTS has one of two such tiles.
    var tiles: Set<String> {
        switch self {
        case .disk: ["disk"]
        case .review, .result, .putBack: [BoardClean.smartCleanID]
        case .largeFiles: [AppState.Screen.largeFiles.rawValue]
        case .duplicates: [AppState.Screen.duplicates.rawValue]
        case .projects: [AppState.Screen.projects.rawValue]
        case .docker: [AppState.Screen.docker.rawValue]
        case .browsers: [AppState.Screen.browsers.rawValue]
        case .applications: ["applications"]
        case .processes(let kind): [kind.rawValue]
        case .agents: ["sessions", "agents-none"]
        case .loginItems: ["login-items"]
        case .cleanHistory: [AppState.Screen.projects.rawValue]
        // The top bar's button and a notice open them, not a tile.
        case .everything, .interrupted: []
        }
    }
}

extension AppState {
    /// Smart Clean as CLEAN draws it: this session's scan or the last one kept for 7 days, its groups' safety pills, and a failed scan.
    func boardClean(now: Date) -> BoardClean {
        let source = OverviewCleanLists.source(clean: clean, now: now)
        let pills = Dictionary(clean.smartCards.map { ($0.card.id, $0.card.pill) }, uniquingKeysWith: { first, _ in first })
        let kept = clean.lastScan?.standing(at: now) == .stale ? nil : clean.lastScan
        // `scanTracker` is not observed; reading `progress` redraws the strip on each of core's updates.
        let scan: SmartCleanScanLine? = source.phase == .scanning && clean.progress != nil ? clean.scanTracker.line : nil
        let status = SmartCleanStatus.of(clean)
        return BoardClean(phase: source.phase, cards: source.cards, lastScan: kept, pills: pills, failed: clean.scanFailed, scan: scan,
                          waiting: status.isWaiting, cleaning: boardCleaning(now: now), cleanable: status.mode == .results,
                          heldTicks: clean.holdsUnshownStart, locked: trash.press == .none && clean.locksCleanTile, freed: boardFreed, list: SmartCleanScanList.of(clean),
                          places: clean.smartScanIDs.count, held: FoundMore.heldBytes(in: clean, kept: kept), now: now)
    }

    /// The update count is the least there is (`8+`): a source was not asked yet, or did not answer. One dead feed alone does not count.
    var updatesPartly: Bool {
        let listed = if case .loaded = cask.outdated { true } else { false }
        return releases?.found(in: uninstall.sizing ?? uninstall.apps, besides: cask.updates) == nil || releases?.incomplete == true
            || (!listed && cask.homebrew != .missing)
    }

    /// Smart Clean's own Clean while it runs, as its tile draws it (D78); nil otherwise, a run another feature started included.
    func boardCleaning(now: Date) -> BoardClean.Cleaning? {
        guard let (run, plan) = boardCleanRunning(now: now) else { return nil }
        var cleaning = BoardClean.Cleaning(run: run, waitingForAuthentication: clean.waitingForAuthentication, stopping: clean.runStopping)
        cleaning.listed = plan.groups.contains { run.statuses[$0.id] != nil }
        return cleaning
    }

    /// The same run as the Smart Clean sheet lists it, group by group (D315); nil while none runs.
    func boardCleanList(now: Date) -> SmartCleanRunList? {
        guard let (run, plan) = boardCleanRunning(now: now) else { return nil }
        return SmartCleanRunList(run: run, plan: plan, waitingForAuthentication: clean.waitingForAuthentication, stopping: clean.runStopping)
    }

    private func boardCleanRunning(now: Date) -> (SmartCleanRefreshRun, SmartCleanRefreshRunPlan)? {
        // Reading `progress` redraws the strip on each of core's run events, as it does for a scan.
        _ = clean.progress
        guard clean.phase == .executing, SmartCleanRefreshState.ranHere(clean), let meter = clean.runMeter else { return nil }
        let plan = boardCleanPlan ?? SmartCleanRefreshRunPlan(cardOf: [:], totalBytes: meter.items.reduce(UInt64(0)) { $0.saturatingAdd($1.bytes) }, totalMark: .exact)
        return (SmartCleanRefreshRun(meter: meter, plan: plan, at: now), plan)
    }

    /// AGENTS' limits as the board and the menu bar popover read them: each tool's first window with its reset or projected run-out
    /// (D136), a waiting or unreadable source as such; an offer to show Claude's limits is no tile. Claude's limit shows only while
    /// the board is on (D128, D141), so the released popover keeps none.
    func boardLimits(now: Date, locale: Locale = .autoupdatingCurrent) -> [BoardAgents.Limit] {
        let tiles = agentLimits.tiles(at: now, offerCollapsed: claudeOfferCollapsed, note: claudeLimitsError)
        return BoardAgents.Limit.readings(tiles, history: statsFacts.limits.history, now: now, locale: locale, tab: false)
    }

    /// CLEAN's tools' standing per scan-backed page: its phase, its kept total and, while it scans, its count so far (D153).
    var boardToolsFound: [Screen: BoardTools.Found] {
        Dictionary(uniqueKeysWithValues: Self.foundScreens.map { screen in
            let checked: UInt64? = switch screen {
            case .largeFiles: largeFiles.checked
            case .duplicates: duplicates.progress.checked
            default: nil
            }
            return (screen, BoardTools.Found(page: pageFound(screen), kept: foundTotals[screen.rawValue], checked: checked))
        })
    }

    /// AGENTS' live sessions: the tool, the folder's name, the CPU as a percent of one core, and whether it is at work.
    var boardSessions: [BoardAgents.Session] {
        let working = workingAgentIDs
        return agentSessions.map {
            BoardAgents.Session(id: $0.id, tool: $0.tool, label: $0.label, cpu: $0.usage.cpuPercent, working: working.contains($0.id))
        }
    }

    /// A popover tile's click (menu bar spec, inferred): the window on what its board tile opens, and nothing scans or cleans. On the
    /// board, Smart Clean opens the Review sheet, the disk its sheet, and CPU and Memory their popovers under their tiles
    /// (`openBoardPopover`; before 2026-12-16 they opened pages the board bounced). The sidebar window, which a release still draws, has no sheets: Smart Clean
    /// opens its page's Review (`openCleanReview`, as today's popover's Review cleanup did) and the disk opens Storage.
    func openFromPopoverBoard(_ target: BoardTarget) {
        switch target {
        case .smartClean, .smartCleanStop:
            screen = .overview
            openReviewSheet(.top)
        // Only Scan Again over a scan from before this launch asks for it (M35): the board's own scan, in the sheet it opens.
        case .smartCleanScan:
            screen = .overview
            boardScanSmartClean()
        case .diskSheet:
            screen = .overview
            openDiskSheet()
        case .popover(let kind):
            openBoardPopover(kind)
        case .screen(.largeFiles): openLargeFiles()
        // A limit and the Sessions tile open Agents at its limits, as the old popover's Agents column did.
        case .screen(.agents): openAgents(.limits)
        case .screen(let page): screen = page
        // No popover tile opens these; the board's own do.
        case .emptyTrash, .trashAccess, .leftovers, .detail: screen = .overview
        // The popover maps a board tile's reason back to its page (`MenuBarBoard.limitsRow`); a reason itself opens the window's board.
        case .reason: screen = .overview
        }
    }

    /// Smart Clean's `Scan this Mac` asks the first-scan Full Disk Access question before it scans (D32, R7): the question stands and no
    /// scan has run this session, as `findSpaceToClean()` decides for the sidebar window. The welcome's first look left places out, so it
    /// answers nothing.
    var boardScanAsks: Bool { permissions.asksBeforeScan && (clean.discovery == nil || clean.firstLook != nil) }

    /// Smart Clean's whole-home scan with the board on, from every way in (its tile, the Review sheet, the menu bar, an attention line,
    /// the relaunch after `Allow Full Disk Access`). It never opens a page (D68). It opens the Smart Clean sheet, which shows the
    /// scan or, while the first-scan question stands, asks it (onboarding spec, D1). A folder's Smart Clean goes first, as its ✕ takes it, and one still
    /// stopping is waited for. A press while Clean scans or cleans waits for it as the page's press does (SN6), and the tile says so
    /// (D34). A scan that cannot start (an open Clean confirmation, a write elsewhere) says so in a toast. `opensSheet` is false for a
    /// queued scan, which starts by itself: it never opens a sheet over what the person does now. `firstLook`: the welcome's own scan, which
    /// asks nothing and reads only what macOS asks nothing about (`CleanState.firstLookScan`).
    @discardableResult
    func boardScanSmartClean(opensSheet: Bool = true, firstLook: Bool = false) -> Task<Void, Never>? {
        if boardScanAsks, !firstLook {
            // The sheet shows the whole home's question, so a folder's Smart Clean goes first, as below.
            leaveSmartCleanFolder()
            guard smartCleanFolder == nil else {
                actions.post(BoardNotYet.cannotScan)
                return nil
            }
            openScanSheet()
            boardScanAskInSheet = true
            return nil
        }
        leaveSmartCleanFolder()
        guard smartCleanFolder == nil else {
            actions.post(BoardNotYet.cannotScan)
            return nil
        }
        if smartCleanFolderLeaving?.phase == .scanning, let settling = folderDiscard {
            if opensSheet { openScanSheet() }
            return Task { [weak self] in
                await settling.value
                guard let self, smartCleanFolder == nil else { return }
                await scanSmartClean(firstLook: firstLook)?.value
            }
        }
        let runs = clean.phase == .scanning || clean.phase == .executing
        if !runs, !clean.reviewing, scanJob(for: .clean) != nil {
            // The Review sheet says what runs and offers `Scan When Done`, which a toast could not.
            if opensSheet, boardSheet?.kind != .review { openReviewSheet() }
            return nil
        }
        if !runs, clean.scanBlocked || clean.reviewing {
            actions.post(BoardNotYet.cannotScan)
            return nil
        }
        if opensSheet { openScanSheet() }
        return scanSmartClean(firstLook: firstLook)
    }

    private func scanSmartClean(firstLook: Bool) -> Task<Void, Never>? {
        firstLook ? clean.firstLookScan() : clean.scan(categoryIDs: clean.smartScanIDs)
    }

    /// Part A of the onboarding spec: a scan a person starts shows in the Smart Clean sheet, already open or opened now. Closing the
    /// sheet leaves the scan running, on the tile.
    func openScanSheet() {
        guard boardSheet?.kind != .review else { return }
        openReviewSheet(.top)
    }

    /// ⌘R on the board with no sheet open: Smart Clean's Scan Again once results exist, as in the Review sheet's header (D67, Kept:
    /// "⌘R on the board"). Never a first scan, which is the tile's own press, and never while Clean scans or cleans.
    var boardRescans: Bool {
        // `isBusy`: a scan, a run (whose mode stays `results`) or a Kept rule being saved; Search draws over the board.
        // On another tab Smart Clean is out of sight.
        guard boardSheet == nil, !settingsShowing, boardShowsClean, !statsSearchOpen, smartCleanFolder == nil, !clean.isBusy else { return false }
        switch SmartCleanStatus.of(clean).mode {
        case .results: return true
        case .idle: return clean.lastScan?.freshCards(at: Date()) != nil
        case .scanning: return false
        }
    }

    /// The scanning or cleaning tile's Stop: the Smart Clean page's own Stop, which also forgets a press waiting behind the scan (SN6).
    /// Read-only.
    func boardStopSmartClean() {
        // Behind macOS's password dialog Stop cannot reach a run: only the dialog's Cancel ends it (the page's rule, `stopHeld`).
        // A run already asked to stop ends at core's next check: a second press has nothing to add.
        guard !clean.waitingForAuthentication, !clean.runStopping else { return }
        clean.cancel()
    }

    /// Opens the Startup disk sheet over the board. It reads the last measurement and starts none: only its Measure button does (AC11).
    /// Opened from a tile or the chip, it starts a new trail (D154).
    func openDiskSheet() {
        boardTrail = []
        boardSheet = .disk
    }

    /// A sheet opened from the open one (D154): it takes that one's place, which waits behind it, drawn and hidden, for Back. Following a
    /// link to a sheet already in the trail goes back to it, so the trail never loops: it holds each kind of sheet at most once. Opens
    /// nothing new, measures nothing and scans nothing (AC11).
    func boardFollow(_ next: BoardSheet) {
        // With the Docker page's switch off the sheet is not reachable from another sheet either.
        if next.kind == .docker, !DockerPageSwitch.isOn { return }
        // The Review sheet's head opens a result that waited behind the disk sheet (D84), as `openReviewSheet` does.
        // So does Find Large Files, which asks for something else and keeps a waiting result on the Review sheet's head (D84).
        // The disk sheet's other tools (D300) ask for something else too.
        if [.review, .largeFiles, .duplicates, .projects, .applications].contains(next.kind) { boardAfterDisk = nil }
        guard let current = boardSheet, current.kind != next.kind else {
            boardSheet = next
            return
        }
        if let index = boardTrail.firstIndex(where: { $0.kind == next.kind }) {
            boardTrail.removeSubrange(index...)
        } else {
            boardTrail.append(current)
        }
        boardSheet = next
    }

    /// The interrupted run's notice, from any page: its items, on the board.
    func openInterrupted() {
        showBoard()
        screen = .overview
        boardFollow(.interrupted)
    }

    /// The disk sheet's button for a group's tool: its sheet in the disk sheet's place, which waits at that group for Back. Scans nothing.
    func boardOpenTool(_ tool: BoardDiskSheet.Tool) {
        switch tool {
        case .applications: boardFollow(.applications)
        case .largeFiles: boardFollow(.largeFiles)
        case .duplicates: boardFollow(.duplicates)
        case .projects: boardFollow(.projects)
        case .smartClean:
            // The whole home's, as the summary's Review.
            leaveSmartCleanFolder()
            boardFollow(.review(.top))
        }
    }

    /// What Changed's Review (D345): the tool that can clean the place, at its group in Smart Clean. Scans, ticks and removes nothing.
    func boardReviewChange(_ tool: DiskGrowth.Tool) {
        switch tool {
        case .smartClean(let category):
            leaveSmartCleanFolder()
            boardFollow(.review(CleanCatalog.card(containing: category).map { .group($0.id) } ?? .top))
        case .largeFiles: boardOpenTool(.largeFiles)
        case .projects: boardOpenTool(.projects)
        case .applications: boardOpenTool(.applications)
        }
    }

    /// The Applications sheet, which answers the ask as its own `Uninstall…` press (`BoardApplicationsSheet.ask`): a running app is
    /// asked to quit first, and nothing moves before the review is confirmed.
    /// With an uninstall or a leftovers move under way, or its result not seen yet, the sheet shows that and the ask is not kept: a new
    /// review would drop it.
    func boardUninstall(_ ask: BoardUninstallAsk) {
        boardFollow(.applications)
        boardUninstallAsk = uninstall.phase == .closed && !leftovers.holdsSheet ? ask : nil
    }

    /// A sheet that has nothing left to show (the Result sheet once the next scan drops its report): open, it closes with its trail, as it
    /// did alone; waiting in the trail, it leaves the trail and the open sheet stays.
    func boardDrop(_ kind: BoardSheet.Kind) {
        if boardSheet?.kind == kind { boardSheet = nil } else { boardTrail.removeAll { $0.kind == kind } }
    }

    /// Back (⌘[, the crumb's chevron) or a crumb step: the sheet `steps` back in the trail, where it was. Does nothing with no trail.
    func boardBack(steps: Int = 1) {
        guard steps > 0, boardTrail.count >= steps else { return }
        let target = boardTrail[boardTrail.count - steps]
        boardTrail.removeLast(steps)
        boardSheet = target
    }

    /// The crumb of the open sheet (D158): where the person came from, oldest first, each step a link `steps` back. Empty with no trail.
    func boardCrumb(now: Date) -> [BoardCrumbStep] {
        boardTrail.enumerated().map { index, sheet in
            let name = switch sheet.kind {
            case .disk: boardDiskName
            case .review: BoardReview.title
            case .result: boardResult(now: now)?.title ?? BoardResult.completeTitle
            case .largeFiles: BoardLargeFilesSheet.title
            case .duplicates: BoardDuplicatesSheet.title
            case .projects: BoardProjectsSheet.title
            case .docker: Screen.docker.title
            case .browsers: BoardBrowsersSheet.title
            case .applications: BoardApplicationsSheet.title
            case .processes: BoardProcessesSheet.title
            case .agents: AgentsSheetCopy.title
            case .loginItems: BoardLoginItemsSheet.title
            case .cleanHistory: CleanHistory.title
            case .interrupted: InterruptedRuns.title
            case .everything: BoardEverythingSheet.title
            case .putBack: BoardPutBack.title
            }
            return BoardCrumbStep(name: name, steps: boardTrail.count - index)
        }
    }

    /// The startup disk's name as the disk sheet titles it (`Macintosh HD`).
    var boardDiskName: String { (storage.diskCapacity ?? machine?.disk).map(StorageState.diskTitle) ?? "Startup disk" }

    /// The Startup disk sheet's Close (its button, Esc, a click on the dimmed board): a run that ended while it was open opens what it
    /// would have opened with no sheet open (D70), its Result sheet, or the Review sheet that says why it threw. `openingWaiting` false
    /// (Find Large Files, which asks for something else) only forgets it; the Review sheet's head still opens the result.
    func closeDiskSheet(openingWaiting: Bool = true) {
        let waiting = boardAfterDisk
        boardAfterDisk = nil
        boardSheet = nil
        guard openingWaiting, let waiting else { return }
        switch waiting.sheet {
        case .result: if clean.reportRun == waiting.run, boardResult(now: Date()) != nil { boardSheet = .result }
        default: if clean.error != nil { boardSheet = waiting.sheet }
        }
    }

    /// A page the board draws its own way, opened in place of the page (D68: only a page with no board drawing yet stays shut with its
    /// toast): Smart Clean is the Review sheet at its top, Storage the Startup disk sheet. Returns whether it opened something.
    @discardableResult
    func openOnBoard(_ page: Screen) -> Bool {
        switch page {
        case .smartClean:
            openReviewSheet(.top)
            return true
        case .storage:
            openDiskSheet()
            return true
        // The tile, Search and the menu bar land on the sheet, which scans nothing (D94), as a new trail (D154); the disk sheet's Find Large
        // Files follows (`boardFollow`). A folder's list stays where the page keeps it (`openLargeFiles`).
        case .largeFiles:
            boardAfterDisk = nil
            boardTrail = []
            boardSheet = .largeFiles
            return true
        // As Large Files: the tile, Search and the menu bar, over the whole home's list or the folder's. It scans nothing (D94).
        case .duplicates:
            boardAfterDisk = nil
            boardTrail = []
            boardSheet = .duplicates
            return true
        // As Large Files: the sheet scans nothing (D94), and a tile, Search or the menu bar starts a new trail (D154).
        case .projects:
            boardAfterDisk = nil
            boardTrail = []
            boardSheet = .projects
            return true
        // The tile, Search and the menu bar, as a new trail; the sheet scans nothing (D94). With the Docker page's switch off the page is
        // listed nowhere and has no sheet either.
        case .docker where DockerPageSwitch.isOn:
            boardAfterDisk = nil
            boardTrail = []
            boardSheet = .docker
            return true
        // As Large Files: the tile, Search and the menu bar open the sheet as a new trail, and it scans nothing (D94, D96).
        case .browsers:
            boardAfterDisk = nil
            boardTrail = []
            boardSheet = .browsers
            return true
        // The tile, Search and the menu bar land on the Applications sheet, as a new trail (D154); it uninstalls and updates nothing by opening.
        case .apps:
            openApplicationsSheet()
            return true
        // The AGENTS strip's Sessions tile, Search and the menu bar open the Agents sheet as a new trail (D154); a
        // session's landing opens its repo there (`statsOpenRequest`).
        case .agents:
            boardAfterDisk = nil
            boardTrail = []
            boardSheet = .agents
            return true
        // The tile, Search and the menu bar open the Login Items sheet as a new trail (D154). It reads the list once if it never has
        // (D94) and switches nothing by opening; an `Unavailable` tile opens its reason popover instead (D150).
        case .loginItems:
            boardAfterDisk = nil
            boardTrail = []
            boardSheet = .loginItems
            return true
        // Search's Open and the menu bar's app rows land on the tile's popover (D67, Kept: "Open lands on the tile's popover or
        // sheet"). The popover lists the top five apps, so a searched app may not be among them; a request for its row is dropped.
        case .cpu, .memory:
            statsOpenRequest = nil
            showBoardPopover(page == .cpu ? .cpu : .memory)
            return true
        default:
            return false
        }
    }

    /// The Applications sheet as a new trail; `leftovers` opens it on that list, which scans as it comes up.
    func openApplicationsSheet(leftovers: Bool = false) {
        boardAfterDisk = nil
        boardTrail = []
        boardAppsOnLeftovers = leftovers
        boardSheet = .applications
    }

    /// The CPU or Memory popover's `Show all processes` (D27, D99): the Processes sheet on that measure, as a new trail (D154). It reads
    /// what the window already holds and starts nothing.
    func openProcessesSheet(_ kind: BoardPopoverKind) {
        boardAfterDisk = nil
        boardTrail = []
        boardSheet = .processes(kind)
    }

    /// Opens the Smart Clean Review sheet over the board. It scans nothing and ticks nothing: it lists what the selection already holds.
    /// Whole-home entries leave an idle folder Smart Clean so the sheet shows the whole Mac; an active folder Clean or confirmation holds
    /// the folder in place (FS8).
    func openReviewSheet(_ focus: BoardReviewFocus = .top) {
        // The Review sheet's head opens a result that waited behind the disk sheet (D84).
        boardAfterDisk = nil
        // From a tile, the chip, a toast, Search or the menu bar: a new trail (D154). A sheet's own Review follows (`boardFollow`).
        boardTrail = []
        leaveSmartCleanFolder()
        // After a scheduled scan, the first open ticks what a hand scan would have (CA2, `boardSheet`), so the sheet's figure is what Clean takes.
        boardSheet = .review(smartCleanFolder == nil ? focus : .top)
    }

    /// The Review sheet's Clean, on the folder's Smart Clean while one is open (D103), else the whole Mac's: the app's one preview and
    /// confirmation, dropped when the sheet goes first (`boardCleanAsk`). A folder's Clean stays inside the sheet and never touches Smart
    /// Clean's tile. `present` replaces the dialog in checks.
    ///
    /// The whole Mac's confirmation names the open apps it leaves alone. `back` is one that comes back after an app was
    /// asked to close from it.
    func boardRequestClean(present: (@MainActor (CleanState, ConfirmationCopy, String, @escaping @MainActor (Bool) -> Void) -> Void)? = nil,
                           back: BoardCleanBack? = nil) {
        let folder = smartCleanFolder
        var shown = present
        if shown == nil, folder == nil {
            shown = { [weak self] clean, copy, previewId, decide in
                guard let self else { decide(false); return }
                boardConfirmClean(clean, copy, previewId, back: back, decide: decide)
            }
        }
        BoardReviewClean.request(clean: folder?.clean ?? clean, busy: actions.isRunning, folder: folder?.display,
                                 navigation: cleanNavigation, permissions: permissions, ask: back?.ask ?? boardCleanAsk(),
                                 deletingForGood: settings.startsDeletingForGood && back?.unticked != true,
                                 started: { [weak self] confirmed in
                                     if folder == nil { self?.boardCleanStarted(confirmed) }
                                 }, present: shown)
    }

    /// The running apps a held cache's process name is looked up in: what macOS lists now, then the last process sample for a helper
    /// macOS does not list, so an app the sample missed is still named, counted and offered its Quit.
    func openAppGroups() -> [AppGroup] { runningApps().compactMap(\.group) + groups }

    /// The words and button of each held cache's app, for one drawing of the sheet: macOS is asked for its running apps once, and only when
    /// an app holds something.
    func heldLines() -> (SmartCleanHeldCaches.Held) -> SmartCleanHeldCaches.Line {
        var read: [AppGroup]?
        return { [self] held in
            let running = read ?? openAppGroups()
            read = running
            return heldFlow.line(held, running: running)
        }
    }

    /// What the board's sheet and the confirmation say about the open apps. `running` is `openAppGroups()`, read once by the caller.
    func boardOpenApps(in clean: CleanState, running: [AppGroup]) -> [SmartCleanHeldCaches.OpenApp] {
        SmartCleanHeldCaches.apps(categories: clean.heldCategories, entries: clean.smartCards, appName: .system,
                                  line: { heldFlow.line($0, running: running) })
    }

    /// The app's one confirmation, with the open apps under it. A press on one of them is a Cancel of this Clean, whose preview is
    /// dropped; the app is then asked to close, and a fresh Clean asks again.
    private func boardConfirmClean(_ clean: CleanState, _ copy: ConfirmationCopy, _ previewId: String, back: BoardCleanBack?,
                                   decide: @escaping @MainActor (Bool) -> Void) {
        let running = openAppGroups(), apps = boardOpenApps(in: clean, running: running)
        let named = SmartCleanHeldCaches.confirmation(copy, apps: apps, added: back?.added, note: back?.note, open: back != nil,
                                                      icon: { SmartCleanHeldQuitRules.groups(named: [$0], in: running)?.first?.bundlePath })
        // One that comes back stands where it stood: the app that was asked to close, or another, may be in front now, and then TinySift has
        // no key window.
        guard let window = back?.window.flatMap({ ConfirmDialog.canHost($0) ? $0 : nil }) ?? ConfirmDialog.hostWindow() else {
            // Said last: putting the ticks back clears Clean's error.
            decide(false)
            clean.confirmationUnavailable(previewId)
            return
        }
        ConfirmDialog.present(named, on: window) { [weak self, weak window] response in
            ConfirmDialog.answer(response, ticked: { if let tick = copy.tick { clean.deleteForGood(tick.ids, previewId: previewId) } }, finish: decide)
            guard case .closeApp(let id, let unticked) = response, let app = apps.first(where: { $0.id == id }) else { return }
            self?.boardCloseHeld(app.line, in: clean, asksAgain: true, unticked: unticked, over: window)
        }
    }

    /// Quits or stops the app behind `line`, through the app's one confirmation, then scans only what it held. `asksAgain`: it came from
    /// Clean's confirmation, which comes back with a fresh preview, unless the person left the sheet, pressed Cancel or stopped the scan.
    /// `window` is the one that confirmation covered, `unticked` how it left the box to delete for good. Of several processes in one line
    /// only the app itself is asked: what another still holds after it stays held, and has its own row then.
    func boardCloseHeld(_ line: SmartCleanHeldCaches.Line, in clean: CleanState, asksAgain: Bool = false, unticked: Bool = false,
                        over window: NSWindow? = nil) {
        // Stop takes core's gate alone, as a write does: another feature's scan holds it up.
        if line.working == nil, line.action == .stop, let scan = clean.scanElsewhere() {
            actions.post(ActionNotice(tone: .warning, text: ActionCopy.waitsForScan(scan)))
            return
        }
        guard line.working == nil else { boardCancelHeld(in: clean); return }
        let running = openAppGroups(), app = boardOpenApps(in: clean, running: running).first { $0.id == line.id }
        let ask = asksAgain ? boardCleanAsk() : nil
        let before = clean.heldCategories
        let guarded = self.actions
        var refused: AppQuitResult?
        let started = heldFlow.start(line, groups: SmartCleanCards.list(app?.groups ?? []), categories: { clean.categories }, close: { [weak self] action in
            if action == .stop {
                let result = await AppQuitControl.stop(tool: line.held.process, actions: guarded)
                refused = result.appIsGone ? nil : result
                return result.appIsGone
            }
            guard let self, let mine = heldFlow.work else { return false }
            // Closed since the line was drawn: nothing to ask, and what it held is scanned.
            if case .notRunning = await clean.toolState(line.held.process) { return true }
            guard let app = SmartCleanHeldQuitRules.groups(named: [line.held.process], in: running)?.first,
                  let path = app.bundlePath else { refused = .unconfirmed; return false }
            // The app is read again at the press: the sample may be older than it, or name a process it has since replaced.
            let found = await resolveUninstallQuit(path: path, name: app.name)
            // A Cancel or another press during those reads, or the sheet of a Clean closed: nothing is asked.
            guard heldFlow.work == mine, ask?.isDropped != true else { return false }
            let result = await AppQuitControl.quit(found, actions: guarded)
            refused = result.appIsGone ? nil : result
            return result.appIsGone
        }, scan: { ids in
            // Queued behind another scan its end would not be known here: the line offers Scan again instead.
            guard !clean.scanBlocked, let task = clean.scan(categoryIDs: ids) else { return false }
            await task.value
            return !clean.scanCancelled && !clean.scanFailed
        }, ended: { [weak self] end in
            guard let self, let ask, !ask.isDropped else { return }
            // The sheet may be on a folder by now, and its Clean was never pressed.
            guard SmartCleanHeldCaches.asksAgain(after: end, refused: refused), (smartCleanFolder?.clean ?? self.clean) === clean else {
                ask.end()
                return
            }
            let added = end == .scanned
                ? SmartCleanHeldCaches.freed(by: line.held.processes, before: before, now: clean.categories, ticked: clean.selection) : 0
            boardRequestClean(back: BoardCleanBack(
                ask: ask, window: window, added: SmartCleanHeldCaches.added(from: line.held.app, bytes: added),
                note: end == .notClosed ? SmartCleanHeldCaches.stayedOpen(line.held.app, refused) : nil,
                unticked: unticked))
        })
        if started == nil { ask?.end() }
    }

    /// Cancel while an app closes or what it held is scanned: Clean is free again and nothing asks by itself.
    func boardCancelHeld(in clean: CleanState) {
        heldFlow.cancel(stopScan: { SmartCleanRefreshPageRules.stop(clean) })
    }

    /// A Clean pressed on the open sheet: kept until its confirmation is up, so leaving that sheet meanwhile (Close, Esc, Back, a link, an
    /// alert) drops it. One pressed on the board itself (the Trash tile) is dropped by the first sheet opened over it.
    func boardCleanAsk() -> CleanAsk {
        let ask = CleanAsk()
        boardCleanAsks.removeAll { !$0.ask.isWaiting }
        boardCleanAsks.append((sheet: boardSheet?.kind, ask: ask))
        return ask
    }

    /// The open sheet changed (`boardSheet`): a Clean whose confirmation is still on its way goes with the sheet it was pressed on, so no
    /// dialog appears over what the person opened instead. A confirmation already up, and a run, are left alone.
    func dropCleansOfClosedSheets() {
        guard !boardCleanAsks.isEmpty else { return }
        let left = boardCleanAsks.filter { $0.sheet != boardSheet?.kind }
        boardCleanAsks.removeAll { $0.sheet != boardSheet?.kind }
        for asked in left { asked.ask.drop() }
    }

    /// A Clean confirmed on the board (the Review sheet's, or the Result sheet's Empty Trash) started its run: the sheet closes, so the
    /// run shows on Smart Clean's tile, and the Result sheet opens by itself when the run's report arrives (D70). A confirmed Clean
    /// whose run never started leaves the sheet open: it says why (`CleanState.error`). Returns the wait, for checks.
    @discardableResult
    func boardCleanStarted(_ confirmed: CleanConfirmed) -> Task<Void, Never>? {
        guard let run = confirmed.run, let mark = clean.smartCleanRun else { return nil }
        boardCleanRun = mark
        firstCleanStarted(mark)
        // The run shows on Smart Clean's tile, whichever tab the sheet stood over.
        boardPage = .clean
        // A flight nobody came back to is an earlier clean's: this one shows its own.
        boardFlightWaits = nil
        boardResultWaits = nil
        boardCleanPlan = SmartCleanRefreshRunPlan(clean: clean)
        boardAfterDisk = nil
        // Only the sheet the Clean came from closes (the Review sheet, or the Result sheet's Empty Trash); one opened meanwhile stays.
        if boardSheet?.kind != .disk { boardSheet = nil }
        return Task { @MainActor [weak self] in
            await run.value
            self?.boardCleanEnded(mark)
        }
    }

    /// The run `mark` ended. With its report, the Result sheet opens (D70), in place of the Review sheet if the person opened it meanwhile
    /// (its ticks were locked for the run); the Startup disk sheet stays, and the result opens when it closes (`closeDiskSheet`), or
    /// from the Review sheet's head (D84).
    /// A run that threw has no report of its own: the Review sheet opens and says why, as Smart Clean's page did.
    /// While the run's flight plays over the board (D277), the sheet waits for it. An Empty Trash that emptied it opens nothing: the board
    /// stays in view and one toast says what was freed, as from the Trash tile (D283).
    func boardCleanEnded(_ mark: UUID) {
        guard boardCleanRun == mark else { return }
        boardCleanRun = nil
        boardCleanPlan = nil
        // The welcome's card says it, in place of the Result sheet.
        if firstCleanShows(mark) { return }
        if clean.reportRun == mark, let report = clean.report, BoardResult.trashRun(report) == .emptied {
            return sayTrashFreed(report, place: nil)
        }
        guard clean.reportRun == mark else { return showCleanEnd(mark) }
        // The person is in another app or in Settings: the sheet would cover the board the flight is kept for (D294).
        if boardFlightWaits != nil {
            boardResultWaits = mark
            return
        }
        guard boardFlight != nil else { return showCleanEnd(mark) }
        // The Review sheet that stepped aside showed the run: the result takes its place, as it does with no flight.
        showCleanEndAfterFlight(mark, overReview: boardSheetAside && boardSheet?.kind == .review)
    }

    /// The Result sheet of the run `mark`, once the flight that plays over the board has landed. `overReview`: the run ended under the
    /// Review sheet, which it replaces.
    func showCleanEndAfterFlight(_ mark: UUID, overReview: Bool) {
        let flight = boardFlight == nil ? nil : boardFlightTask
        boardResultFollows = true
        Task { [weak self] in
            await flight?.value
            // Opened or not, no sheet stays out of sight.
            defer {
                self?.boardResultFollows = false
                self?.boardSheetReturns()
            }
            // A scan or another run started meanwhile took the report with it. A sheet opened meanwhile (the disk's waits its turn) or a
            // press on the Trash tile is what the person wants now: the Review sheet's head still opens the result.
            // The Review sheet brought back by a click and in use again stays too.
            guard let self, clean.reportRun == mark,
                  boardSheet == nil || boardSheet?.kind == .disk
                    || overReview && boardSheet?.kind == .review && (boardSheetAside || !usesSheet()),
                  trash.press == .none,
                  !boardCleanAsks.contains(where: { $0.ask.isWaiting }), ConfirmDialog.isFree else { return }
            showCleanEnd(mark)
        }
    }

    private func showCleanEnd(_ mark: UUID) {
        if boardSheet?.kind == .disk {
            if clean.reportRun == mark, SmartCleanRefreshDone.make(clean: clean) != nil {
                boardAfterDisk = BoardAfterDisk(run: mark, sheet: .result)
            } else if clean.error != nil {
                boardAfterDisk = BoardAfterDisk(run: mark, sheet: .review(.top))
            }
            return
        }
        guard boardSheet == nil || boardSheet?.kind == .review else { return }
        // Opened by the run, not by a link: no crumb back to the sheets from before it (D154).
        if clean.reportRun == mark, SmartCleanRefreshDone.make(clean: clean) != nil {
            boardTrail = []
            boardSheet = .result
        } else if clean.error != nil {
            boardTrail = []
            boardSheet = .review(.top)
        }
    }

    /// The Result sheet for Smart Clean's own last run, while its report stands: the next scan drops it (as Done today). Nil otherwise.
    func boardResult(now: Date) -> BoardResult? {
        guard clean.phase != .executing, SmartCleanRefreshState.ranHere(clean), let done = SmartCleanRefreshDone.make(clean: clean) else {
            return nil
        }
        let record = clean.runRecorder.current
        // Free now is the recorder's latest reading after the run (right after it, then once it settles), so the sheet never opens on
        // the reading from before; the disk's own reading only when the recorder has none after the run.
        let disk = CleanDiskReading(storage.diskCapacity)
        let after = (record?.freeSpace.count ?? 0) > 1 ? record?.freeSpace.last?.freeBytes : disk?.free
        let free = LookSmartCleanFreeSpace(before: record?.freeSpace.first?.freeBytes, now: after, capacity: disk?.capacity)
        return BoardResult.make(done: done, freeSpace: free, left: BoardResult.left(clean: clean),
                                unread: BoardResult.unread(clean: clean), finishedAt: record?.finishedAt, now: now,
                                trashRun: clean.report.flatMap(BoardResult.trashRun), trashLeft: clean.report.map(BoardResult.trashLeft) ?? 0,
                                trashGone: clean.reportRun != nil && clean.trashFoundEmptyAfter == clean.reportRun,
                                trashOlder: olderTrash.flatMap { $0.run == clean.reportRun ? $0.older : nil },
                                putBack: smartCleanPutBack)
    }

    /// Reads what the Trash held before Smart Clean's last run, for its Result sheet. Only a run that moved something there has a use for it.
    func readOlderTrash() async {
        guard let run = clean.reportRun, let report = clean.report, report.bytesMovedToTrash > 0,
              BoardResult.trashRun(report) == nil, let start = clean.runRecorder.current?.startedAt else { return }
        while let reading = olderTrashReading { _ = await reading.value }
        guard !Task.isCancelled else { return }
        let reading = Task { [weak self, storage] in
            let older = await storage.trashOlder(than: start)
            // Before the task ends, so one that waited for it finds none under way.
            self?.olderTrashReading = nil
            return older
        }
        olderTrashReading = reading
        let older = await reading.value
        guard !Task.isCancelled, clean.reportRun == run else { return }
        // A Trash that could not be read may hold older items: the row says so, as for one nobody can date.
        // One read before for the same run stands.
        if older == nil, olderTrash?.run == run { return }
        olderTrash = (run: run, older: older ?? FfiTrashOlder(items: 0, bytes: 0, incomplete: true))
    }

    /// The Result sheet's Empty Trash: the Trash row scanned again, its own preview and red confirmation (D28), under Smart Clean's
    /// hooks, so the run is Smart Clean's and the next Result sheet speaks for it. Leaving the sheet while the row is scanned or its
    /// preview is built drops it, as the Review sheet's Clean. `present` replaces the dialog in checks.
    func boardEmptyTrash(present: (@MainActor (CleanState, ConfirmationCopy, String, @escaping @MainActor (Bool) -> Void) -> Void)? = nil) {
        // The clean whose result it was pressed on: a folder's in the Review sheet, else the whole home's. After an Empty Trash that failed,
        // still the clean before it.
        let before = (boardSheet == .result ? clean : smartCleanFolder?.clean ?? clean).cleanBeforeTrash
        var operations = SmartCleanRefreshConfirmation.emptyTrash(clean: clean, permissions: permissions, started: { [weak self] confirmed in
            // The run is the home's: should it fail, its Result sheet's next press compares with the same clean.
            self?.clean.cleanBeforeTrash = before
            self?.boardCleanStarted(confirmed)
        })
        operations.cleanStartedAt = before
        if let present { operations.showConfirmation = present }
        operations.ask = boardCleanAsk()
        operations.emptyTrash()
    }

    /// The sheet's inputs from what the window already holds: the last measurement (or the one saved, A16), the live disk reading the
    /// tile shows, the samples kept across Quit, Smart Clean's found figure as its tile writes it, without its `found`, and the folder level's state.
    func boardDiskInputs(now: Date, parentGroup: FfiDiskGroup? = nil, sort: BoardDiskSheet.Sort = .largest,
                         query: String = "", list: BoardDiskSheet.List = .used, span: DiskGrowthSpan = .week) -> BoardDiskSheet.Inputs {
        let capacity = storage.diskCapacity ?? machine?.disk
        let failure: String? = if case .failed(let message) = breakdown.phase { message } else { nil }
        let found = boardClean(now: now).foundAmount
        let observed: Bool = if case .observed = permissions.observation(.fullDiskAccess) { true } else { false }
        let folder = BoardDiskSheet.Inputs.Folder(phase: storage.phase, progress: storage.progress, crumbs: storage.crumbs,
                                                  scannedAt: storage.scannedAt, scanHeld: storage.scanHeldReason,
                                                  parentGroup: parentGroup, cleanInsideHeld: smartCleanFolderHeldReason,
                                                  largeFilesHeld: largeFilesFolderHeldReason)
        let listed: [FfiInstalledApp]? = if let sizing = uninstall.sizing { sizing } else if case .loaded(let apps) = uninstall.listing { apps } else { nil }
        return BoardDiskSheet.Inputs(diskName: boardDiskName, report: breakdown.result?.report,
                                     measuredAt: breakdown.result?.at, measuredWithAccess: breakdown.result?.measuredWithAccess ?? false,
                                     measuring: breakdown.isMeasuring, progress: breakdown.progress, failure: failure, capacity: capacity,
                                     record: machine?.diskRecord ?? DiskRecord(), smartCleanFound: found, accessObserved: observed,
                                     measureHeld: breakdown.isMeasuring ? nil : breakdown.heldReason, cleanedAt: boardLastCleanAt,
                                     now: now, folder: folder, sort: sort, query: query,
                                     installed: listed.map(BoardDiskSheet.Installed.init), history: breakdown.history, list: list, span: span)
    }

    /// When Smart Clean's last run ended, while its report stands (the Result sheet's run): a measurement from before it is out of date
    /// (D159). Nil with no such report.
    var boardLastCleanAt: Date? {
        guard clean.phase != .executing, SmartCleanRefreshState.ranHere(clean), SmartCleanRefreshDone.make(clean: clean) != nil else { return nil }
        return clean.runRecorder.current?.finishedAt
    }
}

/// Clean's confirmation coming back after an app was asked to close from it.
struct BoardCleanBack {
    /// Kept from that press: leaving the sheet meanwhile drops it.
    let ask: CleanAsk
    /// The window the confirmation covered.
    weak var window: NSWindow?
    let added: String?
    let note: String?
    /// The box to delete for good stood unticked: the setting does not tick it again.
    var unticked = false
}

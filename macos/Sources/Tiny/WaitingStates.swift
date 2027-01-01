import Foundation
import TinyEngine

// What a scan or a Clean waits for, and the scan left to start by itself (spec 2026-12-24-waiting-states). Only scans queue: nothing here
// starts a Clean, a move, an uninstall or an update.
//
// Public API
//   RunningJob                        the job in the way: its words, its step and count, the sheet it is on, whether it can stop
//   BoardHold                         what one board sheet draws of it, with the presses it offers (`AppState.boardHold(for:)`)
//   AppState.scanJob(for:)            the job a feature's scan waits for; nil when a press scans
//   AppState.scansBesideHomebrew(_:)  the one write that runs is Homebrew's, and this scan reads nothing it changes
//   AppState.queueScan(_:)            `Scan When Done`

extension RunningScan {
    /// Core lets this scan run beside Homebrew: it reads no app bundle an update replaces, and Projects' look at the command links and
    /// launch jobs is repeated before its Clean removes anything (`ScanSlot::runs_beside_homebrew` in `session.rs`).
    var runsBesideHomebrew: Bool {
        switch self {
        case .largeFiles, .duplicates, .projects, .browsers, .docker: true
        case .clean, .storage, .appList, .caskList, .leftovers: false
        }
    }
}

/// A write that holds core's gate, as a control it holds up names it.
enum RunningWrite: Equatable {
    case clean, keptRule, largeFiles, projects, browsers, duplicates, uninstall, leftovers, homebrew, docker, worktrees, loginItems, putBack
    /// A held cache's background tool, by its process name (`ActionState.stoppingTool`).
    case stoppingTool(String)

    var name: String {
        switch self {
        case .clean, .keptRule: "Clean"
        case .largeFiles: "Large Files"
        case .projects: "Projects"
        case .browsers: "Browsers"
        case .duplicates: "Duplicates"
        case .uninstall: "the uninstall"
        case .leftovers: "the leftovers move"
        case .homebrew: "Homebrew"
        case .docker: "Docker"
        case .worktrees: "the worktree move"
        case .loginItems: "Login Items"
        case .putBack: "Put Back"
        case .stoppingTool(let tool): "stopping \(tool)"
        }
    }
}

/// The job that holds up a scan or a Clean, in the words a sheet shows.
struct RunningJob: Equatable {
    /// `Apps are updating`.
    let title: String
    /// Why the scan waits, in one sentence.
    let reason: String
    /// `Updating Slack`; nil where the job says no more than its title.
    var step: String?
    /// `3 of 11`.
    var count: String?
    /// How far it is, 0 to 1, only where the code knows a total.
    var level: Double?
    /// The sheet that shows the job, and the words of the button that goes there.
    var sheet: BoardSheet?
    var showTitle: String?
    /// The scan a held Clean can stop in place, and the words of that button.
    var stops: RunningScan?
    var stopTitle: String?
    /// What a queued scan's tile says it comes after (`app updates`).
    var after = ""

    /// The footer's line: `Updating Slack · 3 of 11`.
    var line: String { [step ?? title, count].compactMap { $0 }.joined(separator: " · ") }

    static let sizesMove = "Sizes are only right once they’re done."
    static let filesMove = "Files are changing right now."
    static let moment = "This takes a moment."
}

enum WaitingCopy {
    static let queue = "Scan When Done"
    static let cancel = "Cancel Scan"
    static let nextTitle = "Your scan is next"
    static let nextText = "It starts by itself. You can close this."
    /// Leftovers scans by itself when its list opens, so closing it leaves no scan behind.
    static let nextHere = "It starts by itself."
    static let nextCaption = "scan is next"
    static let nextTile = "Scan is next"

    /// The words under a sheet's title, as a sentence starts: `Scanned 3 hours ago · scan is next`.
    static func caption(_ caption: String, queued: Bool) -> String {
        let start = caption.prefix(1).uppercased() + caption.dropFirst()
        guard queued else { return start }
        return caption.isEmpty ? nextTile : "\(start) · \(nextCaption)"
    }
}

/// What a board sheet draws while a job holds it up or its scan is queued. The sheet's host reads it from the state
/// (`AppState.boardHold(for:)`) and hands it to the shared blocks through the environment.
@MainActor struct BoardHold {
    /// The job in the way; nil once it has ended and a queued scan waits for something on its own sheet (an open confirmation).
    var job: RunningJob?
    /// The sheet's scan cannot start now. False while only its Clean waits.
    var holdsScan = false
    var queued = false
    /// The first scan's Full Disk Access question (R7), which comes before queueing.
    var ask: ScanAccessAsk?
    var show: (() -> Void)?
    var stop: (() -> Void)?
    var queue: (() -> Void)?
    /// Nil for a scan that starts by itself with no press (Leftovers).
    var cancel: (() -> Void)?

    /// The sheet's scan waits, asked for or not: a body with no list gives its place to the waiting body.
    var waits: Bool { holdsScan || queued }
    /// `Scan Again` queues; nil where the first scan's question comes first or nothing holds the scan.
    var queuesAgain: (() -> Void)? { holdsScan && !queued && ask == nil ? queue : nil }
    var title: String { queued ? WaitingCopy.nextTitle : job?.title ?? "" }
    var text: String { queued ? (cancel == nil ? WaitingCopy.nextHere : WaitingCopy.nextText) : job?.reason ?? "" }
}

extension BoardReview {
    /// The job the footer's button waits for; nil while that button can act.
    @MainActor func footerHold(_ hold: BoardHold?) -> BoardHold? {
        // Select and Done after a clean wait for nothing, and their words say what they do.
        guard let hold, nextStep == nil else { return nil }
        return switch body {
        // With nothing selected the job is not what holds Clean, unless Scan Again waits for it too.
        case .groups where footerWords == BoardReview.nothingSelected && !hold.holdsScan: nil
        case .groups: !canClean || cleanHeld != nil ? hold : nil
        case .kept: hold.waits ? hold : nil
        case .never, .scanning, .nothing, .cleaning: nil
        }
    }
}

extension BoardTileContent {
    /// A queued scan's tile (spec, Behavior 7): `Scan is next` over `after app updates`, and on a 1x tile the caption alone, which is as
    /// wide as the tile.
    func queued(after: String?, opens: BoardTarget?) -> BoardTileContent {
        var tile = self
        if width == .one {
            switch state {
            case .value, .neverScanned: break
            default: tile.state = .neverScanned
            }
            tile.caption = WaitingCopy.nextCaption
        } else {
            tile.state = .value(WaitingCopy.nextTile)
            tile.valueTone = .plain
            tile.segments = nil
            tile.foundFill = nil
            tile.fromLastScan = false
            tile.caption = after.map { "after \($0)" }
            tile.spokenFigure = nil
            tile.compactFigure = nil
        }
        tile.middleCaption = nil
        tile.shortCaption = nil
        // A large tile would write the last result over these words (`BoardGrid`).
        tile.largeWords = nil
        tile.detail = nil
        tile.marks = nil
        // Neither what is ready to clean nor what a Clean freed leads while the tile says what comes next (D271, D272).
        tile.emphasis = .none
        tile.captionDates = false
        // The scan is already on its way, so the button no longer starts one (D353).
        if tile.graphic == .rescan {
            tile.graphic = .go
            tile.target = tile.faceTarget
            tile.faceTarget = nil
        }
        if let opens { tile.target = opens }
        return tile
    }
}

extension CaskState {
    /// Casks that bring the `docker` command: while one is replaced, Docker's scan would say that Docker is not installed.
    static let dockerCasks: Set<String> = ["docker", "docker-desktop", "orbstack", "rancher"]

    /// The open review or run is about one of them. The review counts too, since its run follows from it.
    var touchesDocker: Bool {
        switch subject {
        case .install(let app)?: Self.dockerCasks.contains(app.id)
        case .updates(let tokens)?: !Self.dockerCasks.isDisjoint(with: tokens)
        case nil: false
        }
    }

    /// The update that runs: the app, its place in the ticked queue, and the queue's length.
    var updating: (name: String, place: Int, total: Int)? {
        guard isExecuting, case .updates? = subject else { return nil }
        let queue = (updatePreview?.updates ?? []).filter { selection.contains($0.id) }
        guard let index = queue.firstIndex(where: { $0.id == currentToken }) else { return nil }
        return (queue[index].name, index, queue.count)
    }
}

extension AppState {
    // MARK: What runs beside Homebrew

    /// The one write that runs is Homebrew's, and `own`'s scan reads nothing it changes: core admits it (`begin_scan`). An action that is
    /// not Homebrew's own run (a Quit) still holds it, as it always has.
    func scansBesideHomebrew(_ own: RunningScan) -> Bool {
        guard own.runsBesideHomebrew, cask.holdsGate else { return false }
        if own == .docker, cask.touchesDocker { return false }
        if actions.isRunning, !cask.isExecuting { return false }
        return runningWrites(besides: own) == [.homebrew]
    }

    /// The scan a Homebrew review or run waits for: one it would disturb, but its own lists'.
    var scanHoldingHomebrew: RunningScan? {
        runningScans.first { scan in
            guard scan != .caskList else { return false }
            guard scan.runsBesideHomebrew else { return true }
            return scan == .docker && cask.touchesDocker
        }
    }

    /// The write that holds `own`'s scan up, by name; nil when none runs or the scan runs beside it.
    func scanWrite(besides own: RunningScan) -> String? {
        scansBesideHomebrew(own) ? nil : runningWrite(besides: own)
    }

    // MARK: What a sheet waits for

    /// The job `own`'s scan waits for; nil when a press scans and when the feature is itself at work.
    func scanJob(for own: RunningScan) -> RunningJob? {
        guard !isAtWork(own), !scansBesideHomebrew(own) else { return nil }
        if let write = runningWrites(besides: own).first { return job(of: write) }
        // A Kept rule is Clean's own write, but its scan waits for it all the same.
        if own == .clean, clean.protection.isWriting { return job(of: .keptRule) }
        // Large Files and Duplicates share the window's action guard: a Quit holds them for a moment.
        if own == .largeFiles || own == .duplicates, let running = actions.running {
            return RunningJob(title: running.summary, reason: RunningJob.moment, after: "this")
        }
        return nil
    }

    /// What `own`'s sheet draws of the job in its way and of its queued scan; nil when neither is there.
    func boardHold(for own: RunningScan, ask: ScanAccessAsk? = nil) -> BoardHold? {
        let holding = scanJob(for: own)
        let queued = queuedScans.contains(own) && !isAtWork(own)
        var job = holding
        if job == nil, !isAtWork(own) {
            job = runningWrites(besides: own).first.map { self.job(of: $0) } ?? runningScan(besides: own).map { self.job(of: $0) }
        }
        guard queued || job != nil else { return nil }
        var hold = BoardHold(job: job, holdsScan: holding != nil, queued: queued, ask: queued ? nil : ask)
        if let sheet = job?.sheet, sheet.kind != boardSheet?.kind { hold.show = { [weak self] in self?.boardFollow(sheet) } }
        if let scan = job?.stops { hold.stop = { [weak self] in self?.stopScan(scan) } }
        // An Undo that can be tried again keeps Browsers' scan off, and its own words say so.
        if holding != nil, own != .browsers || !browsers.offersUndoRetry { hold.queue = { [weak self] in self?.askThenQueue(own) } }
        hold.cancel = { [weak self] in self?.cancelQueuedScan(own) }
        return hold
    }

    /// Leftovers scans by itself as soon as it can, so its list says so and offers no press.
    var leftoversHold: BoardHold? {
        guard leftovers.phase == .idle, let job = scanJob(for: .leftovers) else { return nil }
        return BoardHold(job: job, holdsScan: true, queued: true)
    }

    // MARK: The queue

    /// Smart Clean's first scan asks about Full Disk Access before it queues, in its sheet; every other question is on
    /// the sheet.
    private func askThenQueue(_ own: RunningScan) {
        if own == .clean, smartCleanFolder == nil, boardScanAsks {
            openScanSheet()
            boardScanAskInSheet = true
        } else {
            queueScan(own)
        }
    }

    /// `Scan Without It` in Smart Clean's sheet: the scan, or its place in the queue with the Review sheet saying what runs.
    func boardScanAnswered() {
        leaveSmartCleanFolder()
        if scanJob(for: .clean) != nil { queueScan(.clean) }
        boardScanSmartClean()
    }

    /// Leaves `own`'s scan to start once nothing it waits for runs, whether that job finished, failed or was stopped. In memory only:
    /// quitting drops it.
    func queueScan(_ own: RunningScan) {
        queuedScans.insert(own)
        startQueuedScans()
        if !watchesQueuedScans { watchQueuedScans() }
    }

    func cancelQueuedScan(_ own: RunningScan) { queuedScans.remove(own) }

    /// Starts every queued scan that nothing holds. One started by hand meanwhile uses its place up, and so does the feature's own Clean,
    /// move or Undo: a scan right after it would take away the result and the Undo it leaves. A start that is refused is dropped too, so
    /// no scan waits for a reason nothing here watches; the sheet offers its Scan again.
    func startQueuedScans() {
        for own in RunningScan.allCases where queuedScans.contains(own) {
            if (runningScans.contains(own) && !endsStoppedScan(own)) || changesFiles(own) {
                queuedScans.remove(own)
            } else if !queuedScanWaits(own) {
                queuedScans.remove(own)
                startScan(own)
            }
        }
    }

    /// Core still ends a scan of `own` that Stop was pressed on: no scan started by hand, so the queued one waits for it.
    private func endsStoppedScan(_ own: RunningScan) -> Bool {
        switch own {
        case .largeFiles: largeFiles.isEndingScan || largeFilesFolder?.files.isEndingScan == true
        case .duplicates: duplicates.isEndingScan || duplicatesFolder?.state.isEndingScan == true
        default: false
        }
    }

    private func watchQueuedScans() {
        watchesQueuedScans = !queuedScans.isEmpty
        guard watchesQueuedScans else { return }
        withObservationTracking {
            for own in queuedScans {
                _ = queuedScanWaits(own)
                _ = changesFiles(own)
                _ = runningScans
            }
        } onChange: { [weak self] in
            // The change is not made yet when this is called: the next turn reads it.
            Task { @MainActor in
                self?.startQueuedScans()
                self?.watchQueuedScans()
            }
        }
    }

    /// A job in the way, the feature's own work, or a confirmation open on its sheet: a scan under it would drop what it asks about.
    private func queuedScanWaits(_ own: RunningScan) -> Bool {
        scanJob(for: own) != nil || isAtWork(own) || isConfirming(own)
    }

    /// The feature scans, cleans or moves: its own sheet shows that, and no job elsewhere holds it.
    private func isAtWork(_ own: RunningScan) -> Bool {
        switch own {
        case .clean: clean.phase == .scanning || clean.phase == .executing || smartCleanFolderBusy
        case .storage: storage.holdsSlot || breakdown.holdsSlot
        case .largeFiles: largeFiles.isBusy || largeFilesFolderBusy
        case .duplicates: duplicates.isBusy || duplicatesFolderBusy
        case .projects: projects.isScanning || projects.cleaning || projects.clean.phase == .scanning || projects.clean.writes
        case .browsers: browsers.ownScanRunning || browsers.phase == .scanning || browsers.cleaning || browsers.clean.isBusy
        case .docker: docker.isScanning || docker.cleaning
        case .leftovers: leftovers.isScanning || leftovers.isMoving
        case .appList, .caskList: false
        }
    }

    /// The feature's own Clean, move or Undo runs: not a preview, and not a Kept rule, which leave its results as they are.
    private func changesFiles(_ own: RunningScan) -> Bool {
        switch own {
        case .clean: clean.phase == .executing || smartCleanFolder?.clean.phase == .executing
        case .largeFiles: largeFiles.holdsActionGuard || largeFilesFolder?.files.holdsActionGuard == true
        case .duplicates: duplicates.holdsActionGuard || duplicatesFolder?.state.holdsActionGuard == true
        case .projects: projects.cleaning
        case .browsers: browsers.cleaning
        case .docker: docker.cleaning
        case .storage, .leftovers, .appList, .caskList: false
        }
    }

    private func isConfirming(_ own: RunningScan) -> Bool {
        switch own {
        case .clean:
            [clean, smartCleanFolder?.clean].compactMap { $0 }.contains { $0.reviewing || $0.isAsking }
        case .largeFiles: (largeFilesFolder?.files ?? largeFiles).holdsFolderPage
        case .duplicates: (duplicatesFolder?.state ?? duplicates).holdsFolderPage
        case .projects: projects.isAsking || projects.clean.isAsking
        case .browsers: browsers.isWorking || browsers.confirming || browsers.clean.isAsking
        case .docker: docker.confirming
        case .storage, .leftovers, .appList, .caskList: false
        }
    }

    /// The feature's own scan, as its sheet's button starts it: the folder's while the sheet lists one.
    private func startScan(_ own: RunningScan) {
        switch own {
        case .clean:
            if let folder = smartCleanFolder {
                folder.clean.scan()
            } else if !boardScanAsks {
                // The question was answered before the scan was queued; one that stands again is asked by the next press, never from here.
                boardScanSmartClean(opensSheet: false)
            }
        case .storage: breakdown.measure()
        case .largeFiles: (largeFilesFolder?.files ?? largeFiles).scan()
        case .duplicates: (duplicatesFolder?.state ?? duplicates).scan()
        case .projects: projects.scan()
        case .browsers: browsers.scan(endingUndo: true)
        case .docker: docker.scan()
        case .appList, .caskList, .leftovers: break
        }
    }

    // MARK: Jobs

    private func job(of write: RunningWrite) -> RunningJob {
        var job = switch write {
        case .homebrew: homebrewJob
        case .clean: cleanJob
        case .keptRule: RunningJob(title: "A Kept rule is being saved", reason: RunningJob.moment)
        case .loginItems: RunningJob(title: "Login Items is changing", reason: RunningJob.moment)
        case .putBack: RunningJob(title: "Putting items back", reason: RunningJob.moment, after: "this")
        case .stoppingTool(let tool): RunningJob(title: "Stopping \(tool)", reason: RunningJob.moment, after: "this")
        case .largeFiles: largeFilesJob
        case .duplicates: duplicatesJob
        case .projects where !projects.movingWorktrees: moving(.projects, "Projects is cleaning", show: "Show Projects")
        case .projects, .worktrees: moving(.projects, "Worktrees are moving to the Trash", show: "Show Projects")
        case .browsers:
            // Its Undo cleans nothing.
            moving(.browsers, browsers.cleaning && !browsers.runningClean ? "Browsers is putting data back" : "Browsers is cleaning",
                   show: "Show Browsers")
        case .docker: moving(.docker, "Docker is cleaning", show: "Show Docker")
        case .uninstall:
            uninstall.phase == .executing ? moving(.applications, "An app is being uninstalled", show: "Show Applications")
                : checking(.applications, "Checking an app to uninstall", show: "Show Applications")
        case .leftovers: moving(.applications, "Leftovers is moving files", show: "Show Applications")
        }
        if job.after.isEmpty { job.after = write.name }
        return job
    }

    private func moving(_ sheet: BoardSheet, _ title: String, show: String) -> RunningJob {
        RunningJob(title: title, reason: RunningJob.filesMove, sheet: sheet, showTitle: show)
    }

    /// A preview or a check: it holds the gate and changes nothing.
    private func checking(_ sheet: BoardSheet, _ title: String, show: String) -> RunningJob {
        RunningJob(title: title, reason: RunningJob.moment, sheet: sheet, showTitle: show)
    }

    private var largeFilesJob: RunningJob {
        let files = largeFilesFolder?.files.isWorking == true ? largeFilesFolder?.files ?? largeFiles : largeFiles
        let show = "Show Large Files"
        guard files.holdsActionGuard else { return checking(.largeFiles, "Large Files is checking files", show: show) }
        return moving(.largeFiles, files.moving == nil ? "Large Files is putting files back" : "Large Files is moving files", show: show)
    }

    private var duplicatesJob: RunningJob {
        let page = duplicatesFolder?.state.isWorking == true ? duplicatesFolder?.state ?? duplicates : duplicates
        let show = "Show Duplicates"
        guard page.holdsActionGuard else { return checking(.duplicates, "Duplicates is checking files", show: show) }
        return moving(.duplicates, page.phase == .moving ? "Duplicates is moving files" : "Duplicates is putting files back", show: show)
    }

    private var cleanJob: RunningJob {
        var job = moving(.review(.top), "Smart Clean is cleaning", show: "Show Smart Clean")
        if let run = boardCleaning(now: Date()) {
            job.step = "Cleaning"
            job.count = run.processed
            job.level = run.level
        }
        return job
    }

    private var homebrewJob: RunningJob {
        guard cask.isExecuting else {
            // A review closed while `brew` was still answering has no sheet left to show.
            guard case .reviewing = cask.flow else {
                return RunningJob(title: "Homebrew is finishing a check", reason: RunningJob.moment, after: "Homebrew")
            }
            return RunningJob(title: cask.installApp == nil ? "Checking app updates" : "Checking an app to install", reason: RunningJob.moment,
                              sheet: .applications, showTitle: "Show Applications", after: "Homebrew")
        }
        if let app = cask.installApp {
            return RunningJob(title: "An app is installing", reason: "Sizes are only right once it’s done.", step: "Installing \(app.name)",
                              sheet: .applications, showTitle: "Show Applications", after: "the install")
        }
        var job = RunningJob(title: "Apps are updating", reason: RunningJob.sizesMove, step: "Updating apps", sheet: .applications,
                             showTitle: "Show Updates", after: "app updates")
        if let now = cask.updating {
            job.step = "Updating \(now.name)"
            if now.total > 1 {
                job.count = "\(now.place + 1) of \(now.total)"
                job.level = Double(now.place) / Double(now.total)
            }
        }
        return job
    }

    /// A scan in a Clean's way: it only reads, so the footer stops it in place. One already ending, and a list read, have no Stop.
    private func job(of scan: RunningScan) -> RunningJob {
        var job = RunningJob(title: scan.holdsUp, reason: "Cleaning waits for every scan.", after: "the scan")
        switch scan {
        case .clean:
            job.step = "Scanning Smart Clean"
            let scanning = smartCleanFolder?.clean.phase == .scanning ? smartCleanFolder?.clean : clean
            // `scanTracker` is not observed; `progress` is, and moves with it.
            if let scanning, scanning.phase == .scanning {
                job.count = scanning.progress == nil ? nil : scanning.scanTracker.line.count
                job.stops = .clean
            }
        case .storage:
            job.step = breakdown.holdsSlot ? "Measuring Disk" : "Scanning a Folder"
            job.count = (breakdown.holdsSlot ? breakdown.progress : storage.progress).flatMap { Self.files($0.completed) }
            if breakdown.isMeasuring || storage.isScanning { job.stops = .storage }
            job.stopTitle = breakdown.isMeasuring ? "Stop Measuring" : nil
        case .largeFiles:
            job.step = "Scanning Large Files"
            let files = largeFilesFolder?.files.isScanning == true ? largeFilesFolder?.files : largeFiles
            if let files, files.isScanning {
                job.count = Self.files(files.checked)
                job.stops = .largeFiles
            }
        case .duplicates:
            job.step = "Scanning Duplicates"
            let page = duplicatesFolder?.state.isScanning == true ? duplicatesFolder?.state : duplicates
            if let page, page.isScanning {
                job.count = Self.files(page.progress.checked)
                job.stops = .duplicates
            }
        case .projects:
            job.step = "Scanning Projects"
            job.stops = .projects
        case .browsers:
            job.step = "Scanning Browsers"
            if browsers.phase == .scanning { job.stops = .browsers }
        case .leftovers:
            job.step = "Scanning Leftovers"
            if !leftovers.stopping { job.stops = .leftovers }
        case .docker: job.step = "Scanning Docker"
        case .appList: job.step = "Reading the app list"
        case .caskList: job.step = "Checking Homebrew"
        }
        if job.stops != nil, job.stopTitle == nil { job.stopTitle = "Stop Scan" }
        return job
    }

    /// `41,203 files`, and from 100,000 on `1.3M files`, as the tiles count (`BoardTools.checkedShort`); nil before the first.
    private static func files(_ count: UInt64) -> String? {
        guard count > 0 else { return nil }
        guard count >= 100_000 else { return "\(count.formatted()) files" }
        return "\(count.formatted(.number.notation(.compactName).precision(.fractionLength(0...1)))) files"
    }

    private func stopScan(_ scan: RunningScan) {
        switch scan {
        case .clean: if let folder = smartCleanFolder, folder.clean.phase == .scanning { folder.clean.cancel() } else if clean.phase == .scanning { clean.cancel() }
        case .storage: if breakdown.isMeasuring { breakdown.cancel() } else if storage.isScanning { storage.cancel() }
        case .largeFiles: if let folder = largeFilesFolder, folder.files.isScanning { folder.files.cancel() } else { largeFiles.cancel() }
        case .duplicates: if let folder = duplicatesFolder, folder.state.isScanning { folder.state.cancel() } else { duplicates.cancel() }
        case .projects: projects.cancel()
        case .browsers: browsers.cancel()
        case .leftovers: leftovers.stop()
        case .docker, .appList, .caskList: break
        }
    }

    // MARK: Tiles

    /// The tile of a feature whose scan is queued; any other as it is.
    func marked(_ tile: BoardTileContent, for own: RunningScan) -> BoardTileContent {
        guard queuedScans.contains(own), !isAtWork(own) else { return tile }
        // A failed scan's tile opened why it failed, and a never-scanned Smart Clean's started its scan: both now open the sheet.
        let opens: BoardTarget? = own == .clean ? .smartClean : Self.screen(of: own).map { BoardTarget.screen($0) }
        return tile.queued(after: scanJob(for: own)?.after, opens: opens)
    }

    /// The tools' tiles, each marked when its scan is queued.
    func marked(_ tiles: [BoardTileContent]) -> [BoardTileContent] {
        tiles.map { tile in
            let own = [RunningScan.largeFiles, .duplicates, .projects, .browsers, .docker].first { Self.screen(of: $0)?.rawValue == tile.id }
            return own.map { marked(tile, for: $0) } ?? tile
        }
    }

    private static func screen(of scan: RunningScan) -> Screen? {
        switch scan {
        case .largeFiles: .largeFiles
        case .duplicates: .duplicates
        case .projects: .projects
        case .browsers: .browsers
        case .docker: .docker
        case .clean, .storage, .appList, .caskList, .leftovers: nil
        }
    }

    /// What the Applications tile shows while Homebrew changes apps, whether its sheet is open or not; nil otherwise.
    var boardAppsRun: BoardApps.Run? {
        guard cask.isExecuting else { return nil }
        let job = homebrewJob
        return BoardApps.Run(count: job.count, caption: "\(job.step ?? job.title)…", level: job.level,
                             short: cask.installApp == nil ? BoardApps.updating : BoardApps.installing)
    }
}

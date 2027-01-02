import Foundation
import Observation
import TinyEngine

/// The cleanup calls the screen needs; `Engine` in the app, a fake in checks.
protocol CleanEngine: Sendable {
    func cleanDiscover(_ options: FfiCleanOptions, token: CancellationToken,
                       progress: any ProgressListener) async throws -> FfiDiscovery
    /// Rust freezes `mode` in the preview, with each item's route (`permanent`, `needsAdmin`).
    func cleanPreview(_ candidateIds: [String], mode: FfiDeleteMode) async throws -> FfiPreview
    /// What a scheduled Clean may take, picked by core; nil when that is nothing.
    /// `skipping`: the categories of the groups the person turned off, which the last scan may still hold.
    func cleanPreviewUnattended(mode: FfiDeleteMode, skipping: [String]) async throws -> FfiPreview?
    /// What reaches `gapBytes` more free space (the space goal), picked by core among what is `ticked` and what the sheet offers; nil when
    /// the engine does not say. Ticks nothing.
    func cleanGoal(gapBytes: UInt64, ticked: [String], among: [String], mode: FfiDeleteMode) async throws -> FfiGoalSelection?
    /// The folders every later scan leaves alone (`Folders to leave alone`). Throws while core is busy, and changes nothing then.
    func setLeftOutFolders(_ folders: [String]) throws
    /// What the next scan does with each folder added to where projects are looked for. Read-only; it can list the home.
    func checkProjectFolders(_ folders: [String]) -> [FfiProjectFolder]
    /// Saves a rule for a path that a file of settings names; core refuses one that is gone, a link or the home.
    func cleanKeepPath(_ path: String, expectedRevision: UInt64) async throws -> FfiProtection
    /// The saved "always keep" rules and what they say about each discovered candidate. Read-only.
    func cleanProtection() async throws -> FfiProtection
    /// Rule writes name a discovered candidate or a saved rule by ID, never a path, and pass back
    /// the revision of the last reading; Rust refuses any other.
    func cleanKeep(_ candidateId: String, expectedRevision: UInt64) async throws -> FfiProtection
    func cleanUnkeep(_ ruleId: String, expectedRevision: UInt64) async throws -> FfiProtection
    /// Runs a confirmed preview once, each item as the preview said. Items needing administrator rights go first,
    /// behind one macOS authentication dialog.
    func cleanRemove(_ previewId: String, token: CancellationToken,
                     progress: any ProgressListener) async throws -> FfiRemovalReport
    /// `cleanRemove`, deleting `forGood` for good in place of moving them to the Trash. Core refuses any item that may only go there.
    func cleanRemove(_ previewId: String, forGood: [String], token: CancellationToken,
                     progress: any ProgressListener) async throws -> FfiRemovalReport
    /// Whether Smart Clean's runs are kept on disk too, for 30 days.
    func cleanKeepPutBack(_ on: Bool) async
    /// Smart Clean's runs with something that may still be in the Trash, newest first, earlier launches' included. Read-only.
    func cleanPutBackRuns() async -> [FfiPutBackRun]
    /// What a run left in the Trash and where each item is now; nil for a run core does not know. Read-only.
    func cleanPutBackRun(_ runId: String) async -> FfiPutBackRun?
    /// Puts items of that run back where they were, by ID. Core replaces nothing.
    func cleanPutBack(_ runId: String, items: [String]) async throws -> FfiPutBackReport
    /// How many places a scan checks: the core's list of desktop-visible categories. Nil while the core does not export
    /// that list, so no screen invents a number (waiting-states spec, data truth).
    func visibleCleanPlaceCount() async -> Int?
    /// The Projects page's last scan's build output grouped by project. Empty while the engine has none.
    func cleanProjects(token: CancellationToken) async throws -> [FfiProject]
    /// Whether the background tool holding a cache can be stopped now. Read-only.
    func cleanToolState(_ process: String) async -> FfiToolState
    /// Stops that tool with its own command, unless a build uses it. Cleans nothing.
    func cleanStopTool(_ process: String) async throws -> FfiToolStop
}

extension CleanEngine {
    /// An engine that does not say deletes nothing for good: it refuses rather than moving what the person asked to delete.
    func cleanRemove(_ previewId: String, forGood: [String], token: CancellationToken,
                     progress: any ProgressListener) async throws -> FfiRemovalReport {
        throw FfiError.Unsupported(detail: "this engine does not delete your files for good")
    }
    func cleanKeepPutBack(_ on: Bool) async {}
    func cleanPutBackRuns() async -> [FfiPutBackRun] { [] }
    /// An engine that does not say puts nothing back.
    func cleanPutBackRun(_ runId: String) async -> FfiPutBackRun? { nil }
    func cleanPutBack(_ runId: String, items: [String]) async throws -> FfiPutBackReport {
        throw FfiError.Unsupported(detail: "this engine does not put items back")
    }
    func visibleCleanPlaceCount() async -> Int? { nil }
    /// An engine that does not say takes nothing unattended.
    func cleanPreviewUnattended(mode _: FfiDeleteMode, skipping _: [String]) async throws -> FfiPreview? { nil }
    func cleanGoal(gapBytes _: UInt64, ticked _: [String], among _: [String], mode _: FfiDeleteMode) async throws -> FfiGoalSelection? { nil }
    func setLeftOutFolders(_: [String]) throws {}
    func checkProjectFolders(_ folders: [String]) -> [FfiProjectFolder] { folders.map { _ in .searched } }
    func cleanKeepPath(_: String, expectedRevision _: UInt64) async throws -> FfiProtection {
        throw FfiError.Unsupported(detail: "this engine keeps no path by name")
    }
    func cleanProjects(token: CancellationToken) async throws -> [FfiProject] { [] }
    /// An engine that does not say stops nothing.
    func cleanToolState(_ process: String) async -> FfiToolState { .unsupported }
    func cleanStopTool(_ process: String) async throws -> FfiToolStop { .refused(state: .unsupported) }
}

extension Engine: CleanEngine {
    func visibleCleanPlaceCount() async -> Int? {
        let places = (try? await cleanPlaces(CleanState.options)) ?? []
        return places.isEmpty ? nil : places.count
    }
}

extension FfiProgress {
    /// An update that carries no scan findings: every operation but a scan, and the scan's own count of places.
    init(operation: String, completed: UInt64, total: UInt64?, message: String) {
        self.init(operation: operation, completed: completed, total: total, message: message, foundBytes: nil, category: nil, currentCategory: nil)
    }

    /// Done share from 0 to 1; nil while Rust does not know the total.
    var fraction: Double? { total.flatMap { $0 > 0 ? min(1, Double(completed) / Double($0)) : nil } }
}

/// Rust calls back on a background thread; `deliver` hops to the main actor.
final class ProgressRelay: ProgressListener {
    private let deliver: @Sendable (FfiProgress) -> Void
    init(_ deliver: @escaping @Sendable (FfiProgress) -> Void) { self.deliver = deliver }
    func onProgress(progress: FfiProgress) { deliver(progress) }
}

/// Scan → select → review/preview → confirm → Clean (delete, move to the Trash, empty it, request removal) → per-item
/// report. Nothing is replayed: an invalid, expired or busy preview requires a new scan.
@MainActor @Observable
final class CleanState {
    enum Phase: Equatable { case idle, scanning, ready, executing }
    enum Operation: Equatable { case scan, preview, execute }

    /// The CLI default's scope (safe and review, never destructive), plus what only the app acts on: every project's build
    /// output, the Trash row, and caches cleaned by their own tool (uv, pnpm, simulator runtimes).
    static let options = FfiCleanOptions(categories: [], includeReview: true, includeDestructive: false, idleDays: 30,
                                         allBuildOutput: true, includeTrash: true, toolCommands: true)
    /// The Settings switch (OC1), off by default: Rebuilt automatically and Project build output are deleted for good.
    /// On, they go to the Trash. Your files go there either way, unless the confirmation's box is ticked.
    static let trashesRebuiltKey = "cleanMovesRebuiltToTrash"

    private(set) var phase: Phase = .idle
    private(set) var discovery: FfiDiscovery?
    private(set) var selection: Set<String> = []
    /// The hero shows the last run's result until the selection changes or a new scan starts.
    private(set) var showsResult = false
    /// When the person last changed a tick here, or a run they confirmed ended. A scheduled scan waits a day after it (`holdsUser`); the
    /// ticks a scan sets by itself are not the person's and hold nothing.
    @ObservationIgnored private(set) var touchedAt: Date?
    /// The scope the run behind that result had (nil: the whole discovery), so a card screen shows the result only where it is in view.
    private(set) var resultScope: Set<String>?
    private(set) var progress: FfiProgress?
    private(set) var error: CleanError?
    /// The last scan ended because the user cancelled it, not because it failed.
    private(set) var scanCancelled = false
    /// The last scan's own failure in `error`'s words, nil after a stop or a finished scan. `error` is shared by scan, preview, move and
    /// run, and a later one replaces it; this is the scan's alone, so the board's reason popover never blames the scan for a run (D151).
    private(set) var scanFailure: String?
    /// The last scan ended on an error that is not the user's stop.
    var scanFailed: Bool { scanFailure != nil }
    /// The line `error` holds is the stopped scan's own (`Scan stopped. Nothing was changed.`): said plainly, never as a warning. It
    /// reads the line itself: `scanCancelled` stays set until the next operation, and a later failure (a preview, kept
    /// paths) must still warn.
    var stoppedScanSaid: Bool { scanCancelled && error?.message == CleanCopy.scanStoppedMessage }
    /// The last scan that asked for other apps' containers ran without Full Disk Access, so core read none (`SandboxedAppsLine`).
    private(set) var containersLeftOut = false
    /// How many places a scan checks; nil until known, and for good when the engine cannot say.
    private(set) var placeCount: Int?
    private(set) var preview: FfiPreview?
    private(set) var previewExpiresAt: Date?
    private(set) var previewLoading = false
    /// Clean was pressed and its preview is still being built: the confirmation opens a turn after `previewLoading` ends, and a queued scan
    /// must not start in between.
    private(set) var confirmationsComing = 0
    /// Selection whose preview failed; asking again would only repeat the error.
    private(set) var previewFailedFor: [String]?
    private(set) var report: FfiRemovalReport?
    /// The run `report` came from (its operation ID); nil from the moment any run starts until its report arrives. A run that throws
    /// leaves the earlier report but not this, so a page never takes that report for the run it started or for one before it.
    private(set) var reportRun: UUID?
    /// The run after which Empty Trash read the Trash and found nothing in it (emptied in Finder meanwhile): its result offers it no more.
    var trashFoundEmptyAfter: UUID?
    /// The run that ended with no report, so nobody knows what it moved.
    @ObservationIgnored private var brokenRun: UUID?
    /// The run nobody confirmed (`cleanUnattended`) and what started it, so turning that off stops this one and never the person's own.
    @ObservationIgnored private var unattendedRun: (id: UUID, by: UnattendedClean)?
    /// Called with each run's report as it arrives, on the shared state and on a folder's: what must follow a run wherever the person is
    /// (a run that emptied the Trash ends every page's Undo), with no view needed. Not called for a run that threw.
    @ObservationIgnored var reportArrived: (FfiRemovalReport) -> Void = { _ in }
    /// When the last run that was more than an Empty Trash began, which the next Empty Trash is compared with. One that failed keeps it, one
    /// that emptied the Trash ends it. An Empty Trash pressed on a folder's clean runs here and brings that clean's own.
    @ObservationIgnored var cleanBeforeTrash: Date?
    /// Empty Trash read the Trash and found nothing in it.
    @ObservationIgnored var trashFoundEmpty: @MainActor () -> Void = {}
    /// Some tool still offers an Undo that puts back from the Trash.
    @ObservationIgnored var trashHoldsUndo: @MainActor () -> Bool = { false }
    /// The run Smart Clean's own Clean started (its operation ID, `markSmartCleanRun()`): a run started elsewhere (Large Files' Empty
    /// Trash, a card screen) never is, so Smart Clean's new page never shows it as its own.
    private(set) var smartCleanRun: UUID?
    /// The run after whose Stop what was never reached keeps its ticks: only a run Smart Clean's new page started (smart-clean-refresh
    /// SR-2). Today's page and every other run clear their scope's ticks as before, so a release behaves as it did.
    private(set) var keepsUnreachedTicksRun: UUID?
    /// The run whose Stop was pressed (its operation ID), so a press never carries over to the next run.
    private(set) var stopAskedRun: UUID?
    /// Stop was pressed on the running Clean, which has not ended yet: core reads a cancel only between items, and one Empty Trash can
    /// take minutes.
    var runStopping: Bool { phase == .executing && operation != nil && stopAskedRun == operation }
    /// When the running or last scan began, on this state's clock (`now`, which checks pin), so Smart Clean's `Elapsed` (SC-F20)
    /// survives leaving the page mid-scan.
    private(set) var scanStartedAt: Date?
    /// What the runs since the last scan did, per candidate and category (CL10–CL14); nil before a run and after a scan.
    /// Stored, not derived from `report`: it accumulates across runs, and a row reads it on every render.
    private(set) var runOutcomes: CleanRunOutcomes?
    /// The run under way or just ended, for the round button (RD3, RD4): built from the confirmed preview, folded from the engine's
    /// per-item progress, settled by the report. Nil before a run and after one that threw.
    private(set) var runMeter: CleanRunMeter?
    /// The running scan so far (places checked, bytes found by screen), folded from every update. Smart Clean's screen is rebuilt when
    /// the user comes back to it mid-scan; it starts from this, not from "0 of N places" until core's next update. Not observed: the
    /// screen keeps its own copy in step through `progress`.
    @ObservationIgnored private(set) var scanTracker = SmartCleanScanTracker()
    /// Candidates whose path another state's run removed (a page's own Clean, IS1): gone from disk, so out of every selection and
    /// figure here, as this state's own run's are (`cleanedIDs`).
    private(set) var removedElsewhereIDs: Set<String> = []
    /// Told the paths each run of this state removed, so the other states drop them (`removedElsewhere`). Set by `AppState`.
    @ObservationIgnored var removedPaths: @MainActor ([String]) -> Void = { _ in }
    /// Told once a rule write of this state ended, saved or not, so the other states read the shared rules again. Set by `AppState`.
    @ObservationIgnored var rulesChanged: @MainActor () -> Void = {}
    /// The run behind `report` removed something for good, so its result leads with freed bytes, not moved ones.
    private(set) var reportFrees = false
    /// Candidate IDs of the running (then reported) preview deleted as administrator; Rust runs them first, behind the
    /// dialog, and refuses them all while Xcode or a simulator runs.
    private(set) var adminItems: Set<String> = []
    private(set) var trashesRebuilt: Bool
    /// The last completed scan's figure and per-card figures, kept across launches; the sidebar and Overview read it before this session scans (CleanLastScan).
    private(set) var lastScan: CleanLastScan?
    /// Preview ID shown in the open confirmation; it can be confirmed once.
    private(set) var pendingConfirmation: String?
    /// What the open confirmation's ticked box asked to delete for good, and the preview it was asked on.
    @ObservationIgnored private var askedForGood: (previewId: String, ids: [String])?
    var reviewing = false
    /// What each category's card says: covered by the current discovery, being scanned, or left from an earlier one.
    var scopeLedger = CleanScopeLedger()
    /// The category IDs the clean button speaks for (a screen, a group or one category); nil is the whole discovery, as the
    /// old Clean screen uses it. A selection outside it is never previewed, counted or run.
    private(set) var cleanScope: Set<String>?
    /// Presentation scope for this open sheet, never cleanup selection or authorization.
    private(set) var reviewCategoryIDs: Set<String> = []
    /// Progress is accepted only from the call that started this operation.
    private(set) var operation: UUID?
    /// The running scan is a step of an action (`scan(categoryIDs:keepingFeedback:)`, Done's Empty Trash), by its operation.
    @ObservationIgnored var stepScan: UUID?
    /// A scan was queued behind that step: it is the person's (or the schedule's) rescan, so it drops the report as a direct one would,
    /// though a queued scan otherwise keeps it.
    @ObservationIgnored var queuedBehindStep = false
    /// The last scan that read what it was asked to, by its operation: a step that follows a scan reads its outcome here, since `error`
    /// may already have been cleared by the scan that started behind it.
    @ObservationIgnored private(set) var lastScanRead: UUID?
    @ObservationIgnored var token: CancellationToken?
    @ObservationIgnored private var safeSelection: Set<String> = []
    /// The one preview request whose result may still apply. Any change of selection, discovery or
    /// phase clears it, so a late success or error cannot restore a preview or authorization.
    @ObservationIgnored private var currentPreview: PreviewRequest?
    @ObservationIgnored private(set) var selectionVersion = 0
    @ObservationIgnored private(set) var discoveryVersion = 0
    /// What `figures(in:)` last computed, and from which state (CleanScopeSelection.swift).
    @ObservationIgnored var scopeCache = CleanScopeCache()
    /// The one kept basis of Smart Clean's figures: Last scan following the ticks (HC27), a card's click and the screen's redraw all read
    /// it, so none of them walks every candidate again until the discovery, the Kept rules, the mode or what a run removed changes.
    @ObservationIgnored private let figureBasis = CleanHeadroomCache()
    /// `headroomBasis`, kept: ask this from a view body, a click or a tick instead of building a new one.
    var cachedHeadroomBasis: CleanHeadroomBasis { figureBasis.basis(for: self) }
    /// Which categories a scan also asks for (`CleanCatalog.overlapPartners`); the checks that are not about them empty it.
    @ObservationIgnored var overlapPartners = CleanCatalog.overlapPartners
    @ObservationIgnored private let engine: any CleanEngine
    /// The saved "always keep" rules and Rust's per-candidate projection. Selection stays here.
    let protection = CleanProtectionState()
    /// Writes each run's report and reads the free space around it (RM4, FG2).
    let runRecorder = CleanRunRecorder()
    /// Shared guard and notices for every tracked mutation.
    @ObservationIgnored let actions: ActionState
    /// The days a project's build output must sit idle (CA1), read when a scan starts. The app reads its settings store; everywhere
    /// else it is the default, so a check never touches the standard defaults.
    /// The folders the person added to where scans look for projects (S8). A folder scan has its own root and is given none.
    @ObservationIgnored var projectFolders: @MainActor () -> [String] = { [] }
    @ObservationIgnored var buildOutputIdleDays: @MainActor () -> Int = { AppSettings.Default.buildOutputIdleDays }
    /// Told what each finished run freed for good, as core measured it, and whether that is only an upper bound. The app hands it
    /// to `CleanStatsReporter`; everywhere else it does nothing.
    @ObservationIgnored var runFreed: @MainActor (_ bytes: UInt64, _ isUpperBound: Bool) -> Void = { _, _ in }
    /// Told when a scan the person started finished, and when a Clean they confirmed removed something; a scheduled one tells neither, and
    /// nor does emptying the Trash alone or the scan that is its step. The app hands both to `UsageSharing`; everywhere else they do nothing.
    @ObservationIgnored var scanFinished: @MainActor () -> Void = {}
    @ObservationIgnored var runRemoved: @MainActor () -> Void = {}
    /// Full Disk Access is on, so a scan may read other apps' containers without macOS asking the person. Set by `AppState` on the whole
    /// home's state; everywhere else none is read.
    @ObservationIgnored var readsContainers: @MainActor () -> Bool = { false }
    /// Another state that follows the same Settings switches is busy: Smart Clean's folder state (
    /// FS9), shown or left while it scanned. The switches wait for it too, so a mode or idle-day change never lands under its scan, Clean
    /// or rule change. Set by `AppState`; everywhere else nothing else is busy.
    @ObservationIgnored var busyElsewhere: @MainActor () -> Bool = { false }
    /// Told once the Trash switch flipped here, so a state that shares it (a folder's) follows at once, its preview dropped as this one's
    /// is. Set by `AppState`; everywhere else it does nothing.
    @ObservationIgnored var trashesRebuiltChanged: @MainActor (Bool) -> Void = { _ in }
    /// The number each category's results were scanned with. A change of the setting discards results sorted by another number
    /// (`idleDaysChanged`), so a result in use always carries the number now chosen.
    @ObservationIgnored private var scannedIdleDays: [String: Int] = [:]
    /// The added project folders each build-output category was scanned with. A result found in one the person removed since is discarded the
    /// same way.
    @ObservationIgnored private var scannedProjectFolders: [String: [String]] = [:]
    /// The result was discarded for a removed folder; adding it back does not bring the ticks back, so this stands until a scan ends.
    @ObservationIgnored private var discardedForFolder = false
    /// The number changed while a scan or run was under way: the last-scan figure it leaves is forgotten when it ends.
    @ObservationIgnored private var forgetsLastScanWhenDone = false
    /// CA2: what a hand scan would have ticked, held by a scheduled scan that ticked nothing, with the discovery it belongs to. The first
    /// time the user opens a Clean surface it is applied once (`applyDeferredStart`), so the figure shown equals what the control takes.
    @ObservationIgnored private var deferredStart: (discovery: Int, ids: Set<String>)?
    /// The running scan, or the last one, is the person's own; false for one the schedule or a low disk started (CA2).
    private(set) var scanIsAsked = true
    /// `deferredStart`'s ticks while nobody has seen them: nothing is ticked and its discovery is still the one shown
    /// (`applyDeferredStart`'s rule). A scan keeps them as ticks, so the categories that scan ticked ahead do not read as cleared.
    private var unshownHeldStart: Set<String> {
        guard let held = deferredStart, selection.isEmpty, discoveryVersion == held.discovery else { return [] }
        return held.ids
    }
    /// The ticks as opening Smart Clean shows them: a scheduled scan's are applied then (`applyDeferredStart`).
    var ticksAsShown: Set<String> { selection.union(unshownHeldStart) }
    /// A scheduled scan found something to tick that nobody has seen yet, so nothing is ticked though opening Smart Clean will tick it.
    /// What another page removed or a Kept rule holds since then does not count.
    var holdsUnshownStart: Bool { !unshownHeldStart.subtracting(protection.heldIDs).subtracting(cleanedIDs).isEmpty }
    /// Paths the person unticked and did not tick again (`clearedBeforeHeld`). What a run or a rescan left unticked is not among them.
    @ObservationIgnored var personCleared: Set<String> = []
    @ObservationIgnored let now: () -> Date
    @ObservationIgnored private let defaults: UserDefaults
    /// False for Smart Clean's folder state (FS11): Last scan, and so the menu bar, the sidebar,
    /// Overview and `Scan automatically`, stays the whole home's. Such a state neither reads, writes nor forgets the saved figure.
    @ObservationIgnored let recordsLastScan: Bool
    /// A page's own state (Projects, Browsers), not Smart Clean's whole home or folder.
    @ObservationIgnored private let isPage: Bool

    /// Smart Clean's cards for this state. The Projects page lists the whole home's DerivedData (`ProjectsPageSwitch`), so only
    /// the whole home's state leaves it out; a folder's state keeps it, since build output is what a folder scan looks for.
    var smartCards: [CleanCatalog.SmartEntry] {
        let hidden = hiddenCards()
        return CleanCatalog.smartCards(projectsOn: projectsOwnBuildOutput).filter { !hidden.contains($0.card.id) }
    }
    /// The groups the person turned off (`SmartCleanGroups`). Only the app's own whole-home state is given any: a folder's scan and the
    /// pages' own are asked for by name.
    @ObservationIgnored var hiddenCards: @MainActor () -> Set<String> = { [] }
    /// The categories only hidden groups hold. A scan may still read one, so an open group's outer folder never takes what is in it
    /// (`CleanCatalog.overlapPartners`): what it finds there is not listed, ticked, summed or cleaned.
    var hiddenCategories: Set<String> {
        let hidden = hiddenCards()
        guard !hidden.isEmpty else { return [] }
        let all = CleanCatalog.smartCards(projectsOn: projectsOwnBuildOutput)
        return Set(all.filter { hidden.contains($0.card.id) }.flatMap(\.card.categoryIDs))
            .subtracting(all.filter { !hidden.contains($0.card.id) }.flatMap(\.card.categoryIDs))
    }
    /// The categories this state's cards sum and its Smart Clean scan names: `smartCards`' scope.
    var smartScanIDs: [String] {
        let hidden = hiddenCategories
        return CleanCatalog.smartCleanIDs(projectsOn: projectsOwnBuildOutput).filter { !hidden.contains($0) }
    }
    var smartScanSet: Set<String> { Set(smartScanIDs) }
    /// What the scan before Full Disk Access read (`firstLookScan`), until the whole Smart Clean was scanned.
    var firstLook: Set<String>?
    /// What `firstLook` was before one that still waits in the queue, which a Stop or a refusal puts back; nil once it runs.
    @ObservationIgnored var firstLookReplaced: Set<String>??
    /// What such a scan found last, as Last scan keeps a whole one: for the low space notice alone.
    private(set) var firstLookRecord: CleanLastScan?
    private var projectsOwnBuildOutput: Bool { ProjectsPageSwitch.isOn && recordsLastScan }
    /// The categories the Projects page owns here: none on a folder's state. Smart Clean's figures leave their ticks out.
    var projectsCategories: Set<String> { projectsOwnBuildOutput ? Set(ProjectsPageSwitch.ownedIDs) : [] }

    /// Checks and fixtures pass their own defaults; the app reads and writes the standard ones.
    init(engine: any CleanEngine, actions: ActionState, defaults: UserDefaults = .standard, now: @escaping () -> Date = Date.init,
         recordsLastScan: Bool = true, isPage: Bool = false) {
        self.engine = engine
        self.actions = actions
        self.defaults = defaults
        self.now = now
        self.recordsLastScan = recordsLastScan
        self.isPage = isPage
        trashesRebuilt = defaults.bool(forKey: Self.trashesRebuiltKey)
        lastScan = recordsLastScan ? CleanLastScan.load(from: defaults) : nil
    }

    /// The clock `lastScan` is read against; checks and snapshot scenes pass their own.
    var currentDate: Date { now() }
    var deleteMode: FfiDeleteMode { trashesRebuilt ? .trash : .permanent }
    var canChangeDeletionMode: Bool { !actions.isRunning && !isBusy && !busyElsewhere() }
    /// The idle-days row follows the Trash switch: not while a scan or a clean runs, here or in a folder's state.
    var canChangeIdleDays: Bool { canChangeDeletionMode }

    /// Flips the Settings switch. Rust froze the old mode in the preview, so it and any open confirmation go; the
    /// selection stays as the user left it (switching never ticks anything).
    func setTrashesRebuilt(_ on: Bool) {
        guard canChangeDeletionMode, on != trashesRebuilt else { return }
        trashesRebuilt = on
        defaults.set(on, forKey: Self.trashesRebuiltKey)
        invalidatePreview()
        previewFailedFor = nil
        // The mode changes where items go and what a tool prunes, so the button's figure moved (HC27).
        followSelectionInLastScan()
        trashesRebuiltChanged(on)
    }

    /// A project folder was removed. The figures go as `idleDaysSettingChanged` says, unless this session's whole result was found
    /// without it.
    func projectFolderRemoved() {
        if phase == .ready, lastScanFollowsSelection, removedFolderIDs.isEmpty { idleDaysChanged() } else { idleDaysSettingChanged() }
    }

    /// CA1: the chosen number really changed (`AppState` compares it), so a last-scan figure computed under the old one goes, held result
    /// or not, here and in the saved defaults. A scan or run in progress forgets again when it ends, so a figure it writes under the old
    /// number does not survive it. Then the held result is checked as `idleDaysChanged` does.
    func idleDaysSettingChanged() {
        forgetLastScan()
        forgetsLastScanWhenDone = phase == .scanning || phase == .executing
        idleDaysChanged()
    }

    private func forgetLastScan() {
        guard recordsLastScan else { return }
        lastScan = nil
        CleanLastScan.forget(from: defaults)
    }

    /// The person turned Smart Clean groups on or off. What a hidden group had ticked goes, and Last scan no longer counts it; every other
    /// tick stays. A group turned on again is listed when the last scan read it, else after the next scan.
    /// `turnedOff` are the cards that went just now.
    func hiddenCardsChanged(turnedOff: Set<String>) {
        // A run or a scan holds the switches off; only Reset comes here then, which hides nothing.
        guard phase != .scanning, phase != .executing else { return }
        let hidden = hiddenCategories
        unlistedSinceScan.formUnion(hidden)
        let gone = Set(categories.filter { hidden.contains($0.id) }.flatMap { $0.candidates.map(\.id) })
        if let held = deferredStart { deferredStart = (held.discovery, held.ids.subtracting(gone)) }
        selection.subtract(gone)
        selectionChanged()
        let cards = hiddenCards()
        // A result kept from before this session has only its own record to follow; this session's was written anew with the selection.
        guard recordsLastScan, !lastScanFollowsSelection, let kept = lastScan, !cards.isEmpty,
              kept.held != nil && !turnedOff.isEmpty || kept.cards?.contains(where: { cards.contains($0.id) }) != false else { return }
        if let left = kept.without(cards) { remember(left) } else { forgetLastScan() }
    }

    /// The categories of groups that were off at some point since their last scan.
    @ObservationIgnored private var unlistedSinceScan: Set<String> = []

    /// Gives core the folders to leave alone. Every state of the app shares the one session, so this is asked of the whole home's alone.
    func useLeftOutFolders(_ folders: [String]) throws { try engine.setLeftOutFolders(folders) }

    /// Off the main actor: core lists the home to know the folders it looks in already.
    func checkProjectFolders(_ folders: [String]) async -> [FfiProjectFolder] {
        guard !folders.isEmpty else { return [] }
        return await Task.detached { [engine] in engine.checkProjectFolders(folders) }.value
    }

    /// The folders to leave alone changed: core dropped every result found under the old list, so this is as before a first scan. What the
    /// person had unticked stays known, by path. `AppState` changes the list only while nothing runs.
    func leftOutFoldersChanged() {
        forgetLastScan()
        guard phase == .ready || phase == .idle else { return }
        discardResult(nil)
        discoveryVersion += 1
        discovery = nil
        firstLook = nil
        scopeLedger = CleanScopeLedger()
        scannedIdleDays = [:]
        scannedProjectFolders = [:]
        discardedForFolder = false
        unlistedSinceScan = []
        protection.invalidate()
        runOutcomes = nil
        report = nil
        cleanBeforeTrash = nil
        reportRun = nil
        showsResult = false
        phase = .idle
    }

    /// CA1: results sorted by another number than the one now chosen are never cleanable. They go the way an expired review goes
    /// (`requireRescan`): the ticks and the preview are dropped and only a new scan clears the error. The whole result goes, not
    /// only the build-output categories, because a rescan error blocks every review and Clean until then. A category keeps the number
    /// it was scanned with, so a scan of some categories cannot make the others look current. Nothing held, nothing to do; a scan or a
    /// run in progress is answered when it ends (`finish`), since the row is off then and only `Reset…` can still move the number.
    func idleDaysChanged() {
        guard phase == .ready, discovery != nil else { return }
        if discardedForFolder || !removedFolderIDs.isEmpty {
            discardedForFolder = true
            return discardResult(ProjectFolders.changed)
        }
        guard scannedIdleDays.values.contains(where: { $0 != chosenIdleDays }) else { return }
        discardResult("The idle days changed. Nothing was changed; scan again.")
    }

    /// `message` nil leaves no line: the whole result goes, and the screens ask for a scan by themselves.
    private func discardResult(_ message: String?) {
        // A scheduled scan's ticks belong to the result being discarded: never apply them on the next visit.
        deferredStart = nil
        selection = []
        safeSelection = []
        if message != nil { clearedBuildOutput = [] }
        selectionVersion += 1
        runMeter = nil
        invalidatePreview()
        error = message.map { CleanError(message: $0, needsRescan: true) }
        reviewing = false
        reviewCategoryIDs = []
    }

    /// The chosen days, and only ever one the settings offer: a value outside them never reaches core.
    private var chosenIdleDays: Int {
        let days = buildOutputIdleDays()
        return AppSettings.buildOutputIdleDaysChoices.contains(days) ? days : AppSettings.Default.buildOutputIdleDays
    }

    /// CA1: a scan of some categories also asks for every category scanned with another number than the one now chosen. Otherwise a
    /// screen's `Scan again` refreshes that screen only and its own finish (`idleDaysChanged`) raises the change again. An empty request
    /// is the all-categories scan and stays empty.
    private func withStaleIdleDays(_ ids: [String]) -> [String] {
        let stale = staleIdleDayIDs
        guard !ids.isEmpty, !stale.isSubset(of: ids) else { return ids }
        return Self.requestOrder(Set(ids).union(stale))
    }

    /// Categories whose results were scanned with another number than the one now chosen, or with a project folder removed since: their ticks were discarded, not chosen.
    var staleIdleDayIDs: Set<String> {
        let chosen = chosenIdleDays
        if discardedForFolder { return Set(scannedIdleDays.keys) }
        return Set(scannedIdleDays.filter { $0.value != chosen }.keys).union(removedFolderIDs)
    }

    /// Every scanned category, once build output may list something in a project folder the person removed since: the whole result is
    /// discarded then, so each group's ticks start anew.
    private var removedFolderIDs: Set<String> {
        guard scannedProjectFolders.values.contains(where: { !$0.isEmpty }) else { return [] }
        let now = Set(projectFolders())
        return scannedProjectFolders.values.allSatisfy(now.isSuperset) ? [] : Set(scannedIdleDays.keys)
    }

    /// The days the results of `categoryID` were scanned with; the chosen days for a category no scan of this run has covered.
    func idleDays(for categoryID: String) -> Int { scannedIdleDays[categoryID] ?? chosenIdleDays }

    var categories: [FfiCleanCategory] { discovery?.categories ?? [] }
    /// `categories` with only the held folders that closing another app would add, and the locked ones no Kept rule covers. A
    /// group that is off offers none, nor does the folder around what an app holds of it.
    var heldCategories: [FfiCleanCategory] {
        SmartCleanHeldCaches.withoutHidden(SmartCleanHeldCaches.withoutKept(SmartCleanHeldCaches.withoutOwn(categories), rules: protection.rules),
                                           hidden: hiddenCategories)
    }
    var reviewedCategories: [FfiCleanCategory] {
        // An unticked item that keeps its ticked folder in place is listed too, so the person finds what holds it.
        let holding = (preview?.excluded ?? []).flatMap { left -> [String] in
            if case .coversUnselected(let ids) = left.reason { return ids }
            return []
        }
        return CleanReviewPresentation.reviewed(withoutCleaned(categories), selection: selection, covered: Set(coveredBy.keys).union(holding),
                                         held: protection.heldIDs, retained: reviewCategoryIDs)
    }
    /// A scan, a move or a rule change is running; each refuses the others.
    var isBusy: Bool { phase == .scanning || phase == .executing || protection.isWriting }
    /// A Clean or a rule change runs: a write, which holds core's gate alone.
    var writes: Bool { phase == .executing || protection.isWriting }
    /// A write on another screen (a Large Files move, an uninstall, a Homebrew run) holds core's gate alone, so no scan starts.
    /// Another feature's scan does not refuse this one (PR8). Set by `AppState`.
    @ObservationIgnored var writeElsewhere: () -> Bool = { false }
    /// Another feature's running scan, in the words a held-up control shows ("Storage is scanning"); nil when none. A Clean, a
    /// Keep and a remove-Kept are writes, and core refuses a write while any scan runs (PR10). Set by `AppState`.
    @ObservationIgnored var scanElsewhere: () -> String? = { nil }
    /// The one write that runs is Homebrew's, which a page's own scan may run beside (`AppState.scansBesideHomebrew`); never Smart Clean's.
    @ObservationIgnored var runsBesideWrite: () -> Bool = { false }
    /// The write on another screen by name, for the words of a held scan; nil says only that one runs. Set by `AppState`.
    @ObservationIgnored var heldBy: () -> String? = { nil }
    /// A Clean is between its press and its answer: the preview is being built or the confirmation is open.
    var isAsking: Bool { previewLoading || confirmationsComing > 0 || pendingConfirmation != nil }
    /// The worktrees TinySift moved that are still in the Trash, read when an Empty Trash is about to ask. Set by `AppState` while agent
    /// worktrees are on; nil asks nothing. It answers nil when Clean History could not be read.
    @ObservationIgnored var trashedWorktrees: (@MainActor () async -> [TrashedWorktree]?)?
    /// How many items of past cleans are in the Trash, looked for at the press: emptying the Trash ends their way back.
    @ObservationIgnored var putBackOffered: (@MainActor () async -> Int)?
    /// `isBusy`, or a write elsewhere holds core's gate: what turns the scan buttons off.
    var scanBlocked: Bool { isBusy || (writeElsewhere() && !runsBesideWrite()) }
    /// Why a scan cannot start now: core's gate is held by a write on another screen or a Kept-rule write, which end on no signal this
    /// page hears, so a queued press could wait for ever. Another feature's scan does not hold it up (PR8). Nil while this state's own
    /// scan or Clean runs, which a press joins.
    var scanBlockedReason: String? {
        guard phase != .scanning, phase != .executing else { return nil }
        if protection.isWriting { return "A Kept rule is being saved" }
        guard writeElsewhere(), !runsBesideWrite() else { return nil }
        return heldBy().map(RunningScan.waitFor) ?? "Another operation is running"
    }
    var selectedCandidates: [FfiCleanCandidate] {
        let ticked = previewSelection
        return categories.flatMap(\.candidates).filter { ticked.contains($0.id) }
    }
    /// Selected items with duplicates and paths inside another selected item
    /// removed, so overlaps are counted once (as Rust's preview does).
    /// Items the current preview left out (PC-C3, saved rules) and items a rule holds are not counted
    /// either. They go first, as in Rust, so a held folder still lets its selected child count.
    var effectiveSelection: [FfiCleanCandidate] {
        let blocked = Set(preview?.excluded.filter { $0.blocksReview || $0.isProtected }.map(\.candidateId) ?? [])
            .union(protection.heldIDs)
        return Self.withoutOverlaps(selectedCandidates.filter { !blocked.contains($0.id) })
    }
    var selectedBytes: UInt64 { Self.bytes(effectiveSelection) }
    static func bytes(_ candidates: [FfiCleanCandidate]) -> UInt64 { candidates.reduce(0) { $0.saturatingAdd($1.sizeBytes) } }
    /// Everything this scan could move, each path once and without what a rule holds: the whole beside `selectedBytes`.
    var movableBytes: UInt64 { movableFigures.total }
    /// The Clean hero: the selection's share of `movableBytes`, per section, with the same deduplication.
    var heroFigures: HeroFigures.Clean { movableFigures.figures(selecting: effectiveSelection) }
    /// It changes only with the scan or the held items, so it is kept between renders (11 ms at 5,000 candidates).
    private var movableFigures: HeroFigures.CleanMovable {
        // A cleaned candidate is gone, so like a held one it is not part of what can still be cleaned.
        let held = protection.heldIDs.union(cleanedIDs)
        let mode = deleteMode
        if let cached = movable, cached.discovery == discoveryVersion, cached.held == held, cached.mode == mode { return cached.figures }
        let figures = HeroFigures.CleanMovable(categories: categories, held: held, mode: mode)
        movable = (discoveryVersion, held, mode, figures)
        return figures
    }
    /// Safe build output whose tick the user took, by path, so no rescan ticks it again (`scopedStart`). A tick a run or a rule took
    /// is not their answer.
    @ObservationIgnored private(set) var clearedBuildOutput: Set<String> = []
    @ObservationIgnored private var movable: (discovery: Int, held: Set<String>, mode: FfiDeleteMode, figures: HeroFigures.CleanMovable)?
    /// Why Rust left an item out. A blocked item whose inner items cannot be
    /// selected (report-only, failed, destructive) can only be kept.
    func exclusionText(_ excluded: FfiPreviewExclusion) -> String {
        guard case let .coversUnselected(ids) = excluded.reason else { return CleanCopy.exclusion(excluded.reason) }
        let selectable = Set(categories.filter(Self.isSelectable).flatMap(\.candidates).map(\.id))
        return ids.allSatisfy(selectable.contains) ? CleanCopy.exclusion(excluded.reason) : CleanCopy.unmovableInside
    }

    // MARK: Scan

    func toolState(_ process: String) async -> FfiToolState { await engine.cleanToolState(process) }

    @discardableResult
    func scan() -> Task<Void, Never>? { startScan(request: []) }

    /// `request` empty is the old all-categories scan, which the Clean screen runs exactly as before: it drops the whole
    /// discovery first. A scan of some categories keeps the discovery, the ticks and the run record until it completes, so a
    /// stop or a failure changes nothing.
    ///
    /// The scan a queued press starts the moment the running operation ends keeps that operation's report, result line and error
    /// (`keepingFeedback`), so they can be read; only the new scan's own error replaces them (CS5, SN6).
    ///
    /// A folder an app held at the last scan and holds no more is ticked as a first scan would, though its category had a result, unless
    /// the person had unticked it before (`clearedBeforeHeld`); every other tick stays.
    @discardableResult
    func startScan(request asked: [String], keepingFeedback: Bool = false, selecting: Bool = true) -> Task<Void, Never>? {
        guard !scanBlocked, !reviewing else { return nil }
        // CA2: a scheduled scan's held start that nobody has seen counts as ticked for the ticks this scan keeps, as a first open would
        // have shown it. Without it the next scan, scheduled or a page's own (Browsers), reads its categories as cleared by the user.
        let held = unshownHeldStart
        // After a first look no kind is brought along that it left out, in its own scan or a later one of some categories, queued or not: macOS
        // would ask. None of those lies in `~/Library/Caches`, so App Caches takes no folder of theirs.
        let partners = firstLook == nil ? overlapPartners : overlapPartners.mapValues(FirstClean.looks(in:))
        // A scan by hand makes its own start selection: a scheduled scan's held one is gone.
        if selecting { deferredStart = nil }
        let request = Self.withOverlapPartners(withStaleIdleDays(asked), covered: scopeLedger.covered.subtracting(hiddenCategories), partners: partners)
        firstLookReplaced = nil
        let scoped = !request.isEmpty
        scanIsAsked = selecting
        let id = start(.scanning, keepingFeedback: keepingFeedback)
        scanFailure = nil
        scanStartedAt = now()
        // Read before the discovery is replaced: the ticks a rescan keeps, by path.
        // Turning a group off took its ticks: the scan that lists it again starts it afresh, unless the person ticked in it since.
        let carried = carriedTicks(adding: held).filter { !$0.value.isEmpty || !unlistedSinceScan.contains($0.key) || (scoped && !request.contains($0.key)) }
        let released = Set(categories.flatMap(\.held).map(\.path))
        let stale = staleIdleDayIDs
        scopeLedger.begin(scanning: scoped ? Set(request) : Self.fullScanIDs, keepingResults: scoped)
        if !scoped {
            discoveryVersion += 1
            discovery = nil
            personCleared = []
            safeSelection = []
            selection = []
            clearedBuildOutput = []
            selectionVersion += 1
            runOutcomes = nil
            scannedIdleDays = [:]
            scannedProjectFolders = [:]
            protection.invalidate()
        }
        if !keepingFeedback {
            report = nil
            cleanBeforeTrash = nil
            reportRun = nil
            showsResult = false
        }
        reviewCategoryIDs = []
        invalidatePreview(clearingError: !keepingFeedback)
        previewFailedFor = nil
        guard let token else { return nil }
        let relay = relay(for: id)
        var options = Self.options
        options.categories = request
        options.buildOutputSafeDays = UInt64(chosenIdleDays)
        // Only Smart Clean shows the sizes; a page's own state (Browsers) names no held folder.
        options.measureHeld = recordsLastScan
        options.webAppProfiles = true
        options.appContainers = readsContainers()
        options.everyPnpmStore = recordsLastScan
        options.headlessChrome = recordsLastScan
        options.usedSimulatorRuntimes = recordsLastScan
        options.npxPackages = recordsLastScan
        // The Projects page lists and ticks by its own rule, so only Smart Clean's scans ask for this one.
        options.quietWorktrees = !isPage
        options.projectFolders = projectFolders()
        return Task { [options] in
            do {
                let found = try await engine.cleanDiscover(options, token: token, progress: relay)
                guard operation == id else { return }
                // Still scanning: Move stays unavailable until Rust has said what the saved rules hold.
                let request = protection.begin(.loading)
                let reading = await readProtection()
                guard operation == id else { return }
                applyProtection(reading, request, discoveryId: found.discoveryId)
                // The replaced categories' items are gone: so are their run record and the ids of their rows.
                let replaced = Set(options.categories)
                let dropped = Set(categories.filter { replaced.contains($0.id) }.flatMap { $0.candidates.map(\.id) })
                runOutcomes = runOutcomes?.removing(categories: replaced, candidates: dropped)
                discoveryVersion += 1
                discovery = found
                if recordsLastScan, SandboxAndWebCaches.containerIDs.contains(where: replaced.contains) { containersLeftOut = !options.appContainers }
                for id in options.categories.isEmpty ? found.categories.map(\.id) : Array(replaced) {
                    scannedIdleDays[id] = Int(options.buildOutputSafeDays)
                    if CleanCatalog.recentProjects.categoryIDs.contains(id) { scannedProjectFolders[id] = options.projectFolders }
                }
                discardedForFolder = false
                scopeLedger.finish(covering: (options.categories.isEmpty ? Self.fullScanIDs : replaced)
                    .union(found.categories.map(\.id)), fromIDList: !options.categories.isEmpty)
                // Never ticked, so the start leaves alone a folder around one of them too.
                let hidden = hiddenCategories
                let unlisted = found.categories.filter { hidden.contains($0.id) }.flatMap(\.candidates)
                unlistedSinceScan = unlistedSinceScan.subtracting(options.categories.isEmpty ? unlistedSinceScan : replaced).union(hidden)
                // What a click on a safe category may add, whatever the mode; the start follows the mode.
                safeSelection = Self.preselected(found, includingAdministrator: true, includingYourFiles: true).subtracting(cleanedIDs)
                let start = options.categories.isEmpty ? Self.preselected(found, mode: deleteMode)
                    : Self.scopedStart(found, mode: deleteMode, carried: carried, scanned: replaced, released: released,
                                       buildOutputStartsAgain: options.quietWorktrees,
                                       cleared: clearedBeforeHeld(in: found.categories, released: released, carried: Set(carried.keys), stale: stale)
                                           .union(options.quietWorktrees ? clearedBuildOutput : []).union(unlisted.map(\.path)))
                // Without a reading nothing is known to be free to move, so nothing starts selected.
                // CA2: a scheduled scan (`selecting` false) leaves nothing ticked; the figure below is still the one a hand scan would show.
                let started = protection.status == .available ? start.subtracting(protection.heldIDs).subtracting(unlisted.map(\.id)) : []
                selection = selecting ? started : []
                selectionVersion += 1
                deferredStart = selecting || started.isEmpty ? nil : (discoveryVersion, started)
                // After the rules apply and the start selection is set: what that selection surely frees (FG1); nothing found replaces a
                // larger total. A scan of some categories is not the machine's total, so only one that refreshed every offered category writes it.
                if isFullScan(options.categories) {
                    firstLook = nil
                    remember(lastScanRecord(by: started, finishedAt: now()))
                } else if firstLook?.isSubset(of: options.categories) == true, !selecting {
                    firstLookRecord = lastScanRecord(by: started, finishedAt: now())
                } else if selecting {
                    // A scoped scan set the selection without `selectionChanged()`: the button moved, so Last scan follows (HC27).
                    followSelectionInLastScan()
                }
                // The new reading answers an error that only a rescan could (CS5): it must not outlive the scan that fixed it.
                if error?.needsRescan == true { error = nil }
                scanCancelled = false
                scanFailure = nil
                lastScanRead = id
                // Before `finish`, which may start a queued scan and with it a new `stepScan`.
                if selecting, stepScan != id { scanFinished() }
                finish(.ready)
            } catch {
                guard operation == id else { return }
                scopeLedger.fail()
                let failure = CleanCopy.error(error, during: .scan)
                self.error = failure
                if case .Cancelled? = error as? FfiError { scanCancelled = true } else { scanFailure = failure.message }
                finish(discovery == nil ? .idle : .ready)
            }
        }
    }

    /// CA2: the user is on a Clean surface now. A scheduled scan left nothing ticked; the first time this runs after it, and only while
    /// nothing is ticked and its discovery is still the one shown, it ticks what a hand scan would have (same start, once), so Smart
    /// Clean's button, the popover, the Dock and Last scan all say what the control takes. Kept while a scan or a clean runs.
    func applyDeferredStart() {
        guard let held = deferredStart, phase != .scanning, phase != .executing else { return }
        deferredStart = nil
        guard selection.isEmpty, discoveryVersion == held.discovery, discovery != nil else { return }
        selection = held.ids
        selectionChanged()
    }

    /// Points the clean button at a screen, a group or one category, or (nil) at everything. The preview of the old scope
    /// is dropped, so it can never be confirmed under the new one.
    func setScope(_ ids: Set<String>?) {
        guard ids != cleanScope else { return }
        cleanScope = ids
        selectionVersion += 1
        invalidatePreview()
    }

    /// Keeps a completed scan's total for the sidebar across launches. A cancelled or failed scan never gets here.
    private func remember(_ scan: CleanLastScan) {
        guard recordsLastScan else { return }
        lastScan = scan
        scan.save(to: defaults)
    }

    /// Asks the engine once how many places a scan checks; the count is a fact of the build, so it is never asked twice.
    func loadPlaceCount() async {
        guard placeCount == nil else { return }
        placeCount = await engine.visibleCleanPlaceCount()
    }

    // MARK: Selection

    enum CheckState: Equatable { case off, mixed, on }

    /// A held item can never be selected, so it does not count against `.on`.
    static func checkState(_ category: FfiCleanCategory, selection: Set<String>, held: Set<String> = []) -> CheckState {
        let eligible = category.candidates.filter { !held.contains($0.id) }
        let selected = eligible.filter { selection.contains($0.id) }.count
        return selected == 0 ? .off : selected == eligible.count ? .on : .mixed
    }

    func checkState(of category: FfiCleanCategory) -> CheckState {
        Self.checkState(category, selection: selection, held: protection.heldIDs.union(cleanedIDs))
    }

    /// Any selected item clears the category. Otherwise a safe category adds only what a scan would tick for it (plus the
    /// Safe items of Your files, which a scan leaves to you) and that carry no unticked review item; a review category
    /// adds every item that does not look private. Build output is a Review category whose idle projects are Safe items;
    /// a click ticks its active projects too.
    /// Private-looking items are only ever ticked one by one, so a category with some
    /// of them tops out at `.mixed`.
    /// An item a saved rule holds is never added, and a rule removed meanwhile only frees it for this click. An item a run
    /// already cleaned is never added either, and a category with nothing left is not toggled at all.
    func toggle(category id: String) {
        guard phase == .ready, !protection.isWriting, let category = categories.first(where: { $0.id == id }),
              Self.isSelectable(category), !blockedByScope(category), rowOutcome(for: id)?.isComplete != true else { return }
        let ids = Set(category.candidates.map(\.id))
        let before = selection
        if !ids.isDisjoint(with: selection) { selection.subtract(ids) } else { selection.formUnion(clickAdds(category)) }
        touchedByPerson(since: before)
        selectionChanged()
    }

    /// The user's own click changed the ticks from `before`. Only a click on a Safe folder answers for a scan's tick: one in use is never
    /// ticked by a scan, so a click on it, or on its whole group and back, says nothing about later.
    private func touchedByPerson(since before: Set<String>) {
        notePersonTicks(from: before, to: selection)
        touchedAt = now()
        let changed = before.symmetricDifference(selection)
        let folders = categories.filter { SmartCleanBuildOutput.covers($0.id) }.flatMap(\.candidates)
        for folder in folders where folder.risk == .safe && changed.contains(folder.id) {
            if selection.contains(folder.id) { clearedBuildOutput.remove(folder.path) } else { clearedBuildOutput.insert(folder.path) }
        }
    }

    /// What a click on an unticked row adds: a Safe row only what a scan ticks for it (`safeSelection`), a Review row (build output too, so
    /// active projects) every item that does not look private and that no running process holds; either way a cache no app claims only when
    /// nothing else is left (`leavingUnclaimed`). Empty when nothing is left to add: then the row opens its review.
    func clickAdds(_ category: FfiCleanCategory) -> Set<String> {
        let ids = Set(category.candidates.map(\.id))
        let held = protection.heldIDs.union(cleanedIDs)
        if category.risk == .safe {
            let own = safeSelection.subtracting(held).intersection(ids)
            return Set(Self.leavingUnclaimed(category.candidates.filter { own.contains($0.id) }).map(\.id))
        }
        return Set(Self.leavingUnclaimed(category.candidates.filter { !Self.isSensitive($0) && !Self.isHeldByProcess($0) && !held.contains($0.id) })
            .map(\.id))
    }

    func toggle(candidate id: String) {
        guard phase == .ready, !protection.isWriting,
              categories.contains(where: { Self.isSelectable($0) && !blockedByScope($0) && $0.candidates.contains { $0.id == id } }) else { return }
        let before = selection
        if selection.remove(id) == nil {
            guard !protection.isHeld(id), !cleanedIDs.contains(id) else { return }
            selection.insert(id)
        }
        touchedByPerson(since: before)
        selectionChanged()
    }

    /// Makes the ticks inside the categories `ids` match `wanted`, validating the scope once as `toggle(candidate:)` does per item: only a
    /// selectable category the scope allows, and never a held or cleaned item. The rest of the selection stays. One selection change.
    func setTicks(in ids: Set<String>, to wanted: Set<String>) {
        let items = categories.filter { ids.contains($0.id) && Self.isSelectable($0) && !blockedByScope($0) }.flatMap(\.candidates).map(\.id)
        setTicks(of: Set(items), to: wanted)
    }

    /// `setTicks(in:to:)` over some items rather than whole categories: a Smart Clean card holds part of a category (HC29).
    /// `byPerson` is off for the ticks a page's own scan starts with, which hold no scheduled scan back (`touchedAt`).
    func setTicks(of items: Set<String>, to wanted: Set<String>, byPerson: Bool = true) {
        guard phase == .ready, !protection.isWriting else { return }
        let blocked = protection.heldIDs.union(cleanedIDs)
        let next = selection.subtracting(items.subtracting(wanted)).union(items.intersection(wanted).subtracting(blocked))
        guard next != selection else { return }
        let before = selection
        selection = next
        if byPerson { touchedByPerson(since: before) }
        selectionChanged()
    }

    // MARK: Review and preview

    func openReview(category id: String? = nil) {
        if let id {
            guard canInspect(category: id) else { return }
        } else {
            guard canReview else { return }
        }
        reviewCategoryIDs = id.map { Set([$0]) } ?? []
        reviewing = true
        retainReviewScope()
        requestPreview()
    }

    /// Keep every category shown in this session, so deselection never removes its checkboxes.
    private func retainReviewScope() {
        guard reviewing else { return }
        reviewCategoryIDs = Set(reviewedCategories.map(\.id))
    }

    /// Closes the review sheet. A preview still being built and an open confirmation are dropped;
    /// reopening asks again.
    func closeReview() {
        reviewing = false
        reviewCategoryIDs = []
        pendingConfirmation = nil
        currentPreview = nil
        previewLoading = false
    }

    private struct PreviewRequest: Equatable {
        let id = UUID()
        let selection: Int
        let discovery: Int
    }

    /// Only the newest request for this very selection and discovery may apply its outcome.
    private func isCurrent(_ request: PreviewRequest) -> Bool {
        currentPreview == request && request.selection == selectionVersion
            && request.discovery == discoveryVersion && phase == .ready
    }

    @discardableResult
    func requestPreview() -> Task<Void, Never>? {
        guard canUpdatePreview else { return nil }
        let ids = previewSelection.sorted()
        let mode = deleteMode
        let request = PreviewRequest(selection: selectionVersion, discovery: discoveryVersion)
        // Expiry counts from the request: a slow answer has less time left, never more.
        let askedAt = now()
        preview = nil
        previewExpiresAt = nil
        pendingConfirmation = nil
        currentPreview = request
        previewLoading = true
        previewFailedFor = nil
        return Task {
            do {
                let result = try await engine.cleanPreview(ids, mode: mode)
                guard isCurrent(request) else { return }
                currentPreview = nil
                previewLoading = false
                preview = result
                previewExpiresAt = askedAt.addingTimeInterval(TimeInterval(result.expiresInSeconds))
                retainReviewScope()
                if error?.needsRescan == false { error = nil }
            } catch {
                guard isCurrent(request) else { return }
                currentPreview = nil
                previewLoading = false
                previewFailedFor = ids
                self.error = CleanCopy.error(error, during: .preview)
                if Self.questionsProtection(error) { loadProtection(rebuildingPreview: false) }
            }
        }
    }

    /// Rust could not check the saved rules (unreadable, or changed while it worked): the last reading
    /// can no longer be trusted, so Swift reads it again instead of showing a stale "available".
    private static func questionsProtection(_ error: any Error) -> Bool {
        switch error as? FfiError {
        case .ProtectionUnavailable?, .ProtectionChanged?: return true
        default: return false
        }
    }

    /// A Clean about to start while another feature scans: says which scan, and nothing is sent, staged or spent
    /// (PR10).
    private func refusesWhileScanElsewhere() -> Bool {
        guard let scan = scanElsewhere() else { return false }
        error = CleanError(message: ActionCopy.waitsForScan(scan), needsRescan: false)
        return true
    }

    /// Opens the final confirmation for the current preview, or explains why not.
    func requestMove() -> ConfirmationCopy? {
        guard !actions.isRunning else { error = CleanError(message: ActionCopy.busy.text, needsRescan: false); return nil }
        guard !refusesWhileScanElsewhere() else { return nil }
        guard protection.permitsCleanup else {
            error = CleanError(message: protection.blockedReason ?? CleanCopy.protectionNotLoaded, needsRescan: false)
            return nil
        }
        guard let preview, !preview.items.isEmpty, !isBusy else { return nil }
        if let expires = previewExpiresAt, now() >= expires {
            requireRescan(CleanCopy.expired(after: preview.expiresInSeconds))
            return nil
        }
        pendingConfirmation = preview.previewId
        return CleanCopy.confirmation(preview, emptiesTrash: previewEmptiesTrash, split: selectionSplit,
                                      rebuildsAll: previewRebuildsAll, byHand: previewInstalledAgain,
                                      models: CleanModelNames.confirmationLine(preview.items.map { (categoryID: $0.categoryId, path: $0.path) }),
                                      warning: SmartCleanBuildOutputCopy.hardToGetBackLine(previewTakes.flatMap(\.candidates), categories: categories, mode: deleteMode))
    }

    /// Everything the preview takes, what an item carries along included, by category.
    private var previewTakes: [FfiCleanCategory] {
        let taken = Set(preview?.items.flatMap { [$0.candidateId] + $0.covers.map(\.candidateId) } ?? [])
        return categories.compactMap { category in
            var category = category
            category.candidates.removeAll { !taken.contains($0.id) }
            return category.candidates.isEmpty ? nil : category
        }
    }

    /// The confirmation's line on what the person installs again.
    var previewInstalledAgain: String? {
        let takes = previewTakes
        return CleanCopy.installedAgain(Set(takes.map(\.id)), virtualenv: takes.flatMap(\.candidates).contains(where: Self.isMadeByHand),
                                        stopsSimulators: previewStopsSimulators)
    }

    var previewStopsSimulators: Bool {
        let used = Set(categories.flatMap(\.candidates).filter(FoundMore.isUsedSystem).map(\.id))
        return preview?.items.contains { used.contains($0.candidateId) } == true
    }

    /// Every previewed item comes from Rebuilt automatically or Project build output, so a build or an app makes it again; not a
    /// cache no app claims, a virtualenv, one that comes back changed or a kind nothing makes again (`CleanCatalog.notMadeAgain`), nor an item
    /// that carries one along (mxrsv/tinysift#32).
    private var previewRebuildsAll: Bool {
        guard let items = preview?.items, !items.isEmpty else { return false }
        let rebuilding = Set(categories.filter(Self.rebuildsItself).map(\.id))
        let byHand = Set(categories.flatMap(\.candidates).filter { !Self.rebuildsItself($0) }.map(\.id))
        return items.allSatisfy { item in
            rebuilding.contains(item.categoryId) && !byHand.contains(item.candidateId) && !item.covers.contains { byHand.contains($0.candidateId) }
        }
    }

    /// A kind an app or a build makes again by itself; its items each have their own say.
    static func rebuildsItself(_ category: FfiCleanCategory) -> Bool {
        [.rebuilt, .buildOutput].contains(group(of: category)) && !CleanModelNames.categories.contains(category.id) && !CleanCatalog.notMadeAgain.contains(category.id)
    }

    static func rebuildsItself(_ candidate: FfiCleanCandidate) -> Bool {
        !isUnclaimed(candidate) && !isVirtualenv(candidate) && !comesBackChanged(candidate)
    }

    /// The preview takes build output that does not come back as it was (`comesBackChanged`), or a virtualenv, by itself or along with an item.
    var previewComesBackChanged: Bool {
        let changed = Set(categories.flatMap(\.candidates).filter { Self.comesBackChanged($0) || Self.isVirtualenv($0) }.map(\.id))
        return preview?.items.contains { item in
            changed.contains(item.candidateId) || item.covers.contains { changed.contains($0.candidateId) }
        } == true
    }

    /// The hero's Clean can act: a preview with items is held, even an expired one (the click asks for a fresh one), or
    /// none is and one can be requested. Not while a request is in flight, and not after a failed one for this selection.
    var canConfirmPreview: Bool {
        guard canReview, !previewLoading, !isBusy else { return false }
        return preview.map { !$0.items.isEmpty } ?? canUpdatePreview
    }

    /// The preview of this very selection failed; asking again would only repeat the error.
    var previewFailed: Bool { previewFailedFor == previewSelection.sorted() }

    private var previewExpired: Bool { previewExpiresAt.map { now() >= $0 } == true }

    /// The hero's Clean: hands `present` the confirmation of the current preview. An old preview (core keeps one for 15
    /// minutes) is replaced by a fresh one first, so a list left open never forces a new scan; a failed request shows the
    /// usual error and presents nothing. So does a preview whose `ask` was dropped while it was being built, even when a later press has
    /// a preview of its own by then.
    @discardableResult
    func confirmPreview(for ask: CleanAsk? = nil, present: @escaping @MainActor (ConfirmationCopy, String) -> Void) -> Task<Void, Never>? {
        let deliver = { @MainActor [self] in
            guard ask?.isDropped != true else { return }
            if let copy = requestMove(), let previewId = pendingConfirmation { present(copy, previewId) }
        }
        guard preview == nil || previewExpired else { deliver(); return nil }
        guard let refresh = requestPreview() else { return nil }
        confirmationsComing += 1
        return Task {
            await refresh.value
            deliver()
            confirmationsComing -= 1
        }
    }

    /// The confirmation's box was ticked: `finishConfirmation` runs `previewId` deleting `ids` for good. Nothing else reads it.
    func deleteForGood(_ ids: [String], previewId: String) {
        guard pendingConfirmation == previewId else { return }
        askedForGood = (previewId, ids)
    }

    /// Maps the confirmation once: only a confirmed, still-pending preview executes.
    @discardableResult
    func finishConfirmation(_ confirmed: Bool, previewId: String) -> Task<Void, Never>? {
        guard pendingConfirmation == previewId else { return nil }
        pendingConfirmation = nil
        let forGood = askedForGood.flatMap { $0.previewId == previewId ? $0.ids : nil } ?? []
        askedForGood = nil
        guard phase == .ready else { return nil }
        guard confirmed, let preview, preview.previewId == previewId else { return nil }
        if let expires = previewExpiresAt, now() >= expires {
            requireRescan(CleanCopy.expired(after: preview.expiresInSeconds))
            return nil
        }
        return execute(preview, forGood: forGood)
    }

    /// Stop was pressed (`cancel()`): remembered for the run under way only. A scan ends at its next check and needs no word.
    func noteStop() { if phase == .executing { stopAskedRun = operation } }

    /// Smart Clean's own Clean was just confirmed: the run it started, if one did, is Smart Clean's (`smartCleanRun`).
    func markSmartCleanRun(keepsUnreachedTicks: Bool = false) {
        guard phase == .executing, let operation else { return }
        smartCleanRun = operation
        keepsUnreachedTicksRun = keepsUnreachedTicks ? operation : nil
    }

    /// No window could show the confirmation: nothing runs, and the sheet says why.
    func confirmationUnavailable(_ previewId: String) {
        if pendingConfirmation == previewId { pendingConfirmation = nil }
        error = CleanError(message: ActionCopy.confirmationUnavailable.text, needsRescan: false)
    }

    // MARK: Execute

    /// The space goal's question to core, over what the person chose to count (`goalPicks`). Read-only.
    func goalAnswer(gap: UInt64, ticked: [String], among: [String]) async throws -> FfiGoalSelection? {
        try await engine.cleanGoal(gapBytes: gap, ticked: ticked, among: among, mode: deleteMode)
    }

    /// The schedule's own Clean, or a low disk's, with nobody to confirm it: the person did when they turned it on. Core picks the items, the ticks are
    /// neither read nor sent, and the run is `execute`'s, with every guard a confirmed one has. `stillWanted` is asked after the wait
    /// for core: the person may have turned it off, or opened something the run would disturb.
    func cleanUnattended(for owner: UnattendedClean, stillWanted: () -> Bool) async -> ScheduledCleanFlow.Outcome {
        let mode: FfiDeleteMode = owner == .lowSpace ? .permanent : .trash
        let skipped = hiddenCategories
        guard phase == .ready, !isBusy, let preview = try? await engine.cleanPreviewUnattended(mode: mode, skipping: skipped.sorted()) else { return .nothing }
        // A group turned off while core answered is still in its preview.
        guard hiddenCategories == skipped else { return .nothing }
        guard phase == .ready, !isBusy, pendingConfirmation == nil, stillWanted(), let run = execute(preview) else { return .nothing }
        let id = operation
        unattendedRun = id.map { ($0, owner) }
        // Its notice opens the run's result on the board, which shows Smart Clean's own runs only.
        if owner == .lowSpace { smartCleanRun = id }
        await run.value
        // What vanished by itself did not stay, and nothing is left of it to tick.
        let vanished = Set(id != nil && reportRun == id ? (report?.results ?? []).filter {
            if case .skipped(reason: .missing, detail: _) = $0.outcome { true } else { false }
        }.map(\.candidateId) : [])
        if let held = deferredStart {
            let left = ScheduledCleanRule.heldTicks(held.ids, afterCleaning: cleanedIDs.union(vanished))
            deferredStart = left.isEmpty ? nil : (held.discovery, left)
            followSelectionInLastScan()
        }
        if let id, brokenRun == id { return .unknown }
        guard let id, reportRun == id, let report else { return .refused }
        // Part of a folder deleted for good is gone too: such a run never says that nothing was removed.
        let items = report.movedCount + report.deletedCount + (owner == .lowSpace ? report.partlyRemovedCount : 0)
        return .done(moved: owner == .lowSpace ? report.bytesFreed : report.bytesMovedToTrash, items: Int(items),
                     stayed: Int(report.failedCount + report.skippedCount + report.notAttemptedCount) - vanished.count, stopped: report.stopped == .cancelled)
    }

    /// The result Smart Clean shows is a low disk's run, not one the person confirmed since.
    var resultIsLowSpaceRun: Bool { unattendedRun.map { $0.by == .lowSpace && $0.id == smartCleanRun } ?? false }

    /// The person turned off what started the run (`owner`): it ends before the next item. What went already is gone, or in the Trash.
    func stopUnattendedRun(of owner: UnattendedClean) {
        guard phase == .executing, let operation, let run = unattendedRun, run.id == operation, run.by == owner else { return }
        noteStop()
        token?.cancel()
    }

    /// `forGood`: the items the person ticked to delete for good; the run's figures and words read the preview as it then is.
    private func execute(_ confirmed: FfiPreview, forGood: [String] = []) -> Task<Void, Never>? {
        let preview = forGood.isEmpty ? confirmed : confirmed.deletingForGood(Set(forGood))
        // A scan that started elsewhere while the confirmation was open: core would answer busy, and that answer costs the review.
        guard !refusesWhileScanElsewhere() else { return nil }
        // The rules stopped permitting cleanup while the confirmation was open: say why, as `requestMove` does, or the sheet is silent.
        guard protection.permitsCleanup else {
            error = CleanError(message: protection.blockedReason ?? CleanCopy.protectionNotLoaded, needsRescan: false)
            return nil
        }
        let summary = CleanCopy.runSummary(preview, uncertainty: selectionSplit.uncertainty)
        let marker = UUID()
        let planned = InterruptedRuns.planned(preview, categories: categories)
        guard actions.beginTracked(marker, summary: summary, items: planned) else {
            // Shown in the sheet too; the shared notice sits behind it.
            error = CleanError(message: actions.notice?.text ?? ActionCopy.busy.text, needsRescan: false)
            return nil
        }
        let runScope = cleanScope
        let id = start(.executing)
        // A report belongs to the run that produced it: the earlier one stays readable, but no run claims it once this one starts.
        reportRun = nil
        reportFrees = preview.items.contains(where: \.permanent)
        adminItems = Set(preview.items.filter(\.needsAdmin).map(\.candidateId))
        reviewing = false
        reviewCategoryIDs = []
        runMeter = CleanRunMeter(preview: preview, startedAt: Date())
        runRecorder.begin(preview, at: now())
        // The preview is consumed by this call whatever happens; never offer it again.
        invalidatePreview()
        guard let token else { actions.endTracked(marker); return nil }
        let relay = relay(for: id)
        return Task {
            defer { actions.endTracked(marker) }
            do {
                if forGood.isEmpty {
                    report = try await engine.cleanRemove(preview.previewId, token: token, progress: relay)
                } else {
                    report = try await engine.cleanRemove(preview.previewId, forGood: forGood, token: token, progress: relay)
                }
                reportRun = id
                if let report {
                    switch BoardResult.trashRun(report) {
                    case .emptied: cleanBeforeTrash = nil
                    case .notEmptied: break
                    case nil: cleanBeforeTrash = runRecorder.current?.startedAt
                    }
                    reportArrived(report)
                    runRecorder.finish(report, at: now())
                    runFreed(report.bytesFreed, report.bytesFreedIsUpperBound)
                    let removed = report.deletedCount + report.movedCount + report.partlyRemovedCount > 0 || report.bytesFreed > 0 || report.bytesRequested > 0
                    if removed, id != unattendedRun?.id, preview.items.contains(where: { $0.categoryId != CleanCardsOperations.trashID }) { runRemoved() }
                    // Clears the run's ticks, so Last scan follows them (HC27) and never offers what the run took.
                    keepList(after: report, of: preview, scope: runScope, run: id)
                }
                finish(.ready)
            } catch let error as FfiError {
                runRecorder.fail(String(describing: error), at: now())
                touchedAt = now()
                requireRescan(CleanCopy.error(error, during: .execute))
            } catch {
                runRecorder.fail(String(describing: error), at: now())
                touchedAt = now()
                // A Rust panic or bridge failure: items may or may not have moved.
                brokenRun = id
                actions.post(CleanCopy.unknownOutcome(summary))
                requireRescan(CleanError(message: "TinySift could not confirm what was cleaned. Check the Trash and the paths you reviewed before scanning again.",
                                         needsRescan: true))
            }
        }
    }

    /// A returned report leaves the screen on the same list (CL10): what the run cleaned is still in the discovery, so it
    /// leaves the default selection for good, nothing the run processed stays ticked, and the old preview, built before, never applies.
    private func keepList(after report: FfiRemovalReport, of preview: FfiPreview, scope: Set<String>?, run: UUID) {
        let outcomes = CleanRunOutcomes(previous: runOutcomes, report: report, preview: preview, categories: categories, adminItems: adminItems)
        runOutcomes = outcomes
        removedPaths(preview.items.filter { outcomes.latestIDs.contains($0.candidateId) }.map(\.path))
        runMeter = runMeter?.settled(by: report)
        // The hero starts again from nothing (CL11): what failed stays tickable, but is never ticked for the user.
        // Only the ticks of the scope that ran: another group's stay as the user left them. After the person's Stop of a run the new
        // Smart Clean page started, only the ticks of what the run processed: what it never reached keeps its ticks, so Clean continues
        // at once (smart-clean-refresh SR-2, SC-F61); that Clean still asks for a new preview and confirmation.
        let ran = ticks(in: scope)
        let keepsUnreached = report.stopped == .cancelled && keepsUnreachedTicksRun == run
        selection.subtract(keepsUnreached ? ran.intersection(Self.processed(by: report, of: preview)) : ran)
        safeSelection.subtract(outcomes.doneIDs)
        selectionChanged()
        showsResult = true
        touchedAt = now()
        resultScope = scope
    }

    /// The items a run processed: every preview item core attempted (removed, moved, requested, failed or skipped), with the ticked items
    /// inside its path. Not those it never attempted because the person pressed Stop.
    static func processed(by report: FfiRemovalReport, of preview: FfiPreview) -> Set<String> {
        let covers = Dictionary(preview.items.map { ($0.candidateId, $0.covers.map(\.candidateId)) }, uniquingKeysWith: { first, _ in first })
        var processed = Set<String>()
        for result in report.results {
            if case .notAttempted = result.outcome { continue }
            processed.insert(result.candidateId)
            processed.formUnion(covers[result.candidateId] ?? [])
        }
        return processed
    }

    /// Another state's run removed `paths`: this state's candidates at or inside them are gone too. They leave the ticks and every
    /// figure, as a run of this state's own would take them; nothing is scanned.
    func removedElsewhere(paths: [String]) {
        let gone = candidateIDs(in: paths).subtracting(removedElsewhereIDs)
        guard !gone.isEmpty else { return }
        removedElsewhereIDs.formUnion(gone)
        safeSelection.subtract(gone)
        if !selection.isDisjoint(with: gone), phase != .executing {
            selection.subtract(gone)
            selectionChanged()
        } else {
            followSelectionInLastScan()
        }
    }

    /// Another tool's Undo put `paths` back: this state's candidates at or inside them count again, with no tick.
    func returnedElsewhere(paths: [String]) {
        let back = candidateIDs(in: paths).intersection(removedElsewhereIDs)
        guard !back.isEmpty else { return }
        removedElsewhereIDs.subtract(back)
        followSelectionInLastScan()
    }

    private func candidateIDs(in paths: [String]) -> Set<String> {
        let taken = PathSet(paths)
        guard !taken.isEmpty else { return [] }
        return Set(categories.flatMap(\.candidates).filter { taken.holds($0.path) }.map(\.id))
    }

    // MARK: Kept paths

    /// Reads the saved rules again (initial load for management, or Retry). Read-only: it never
    /// writes, and it drops the preview and any open confirmation because the rules may differ.
    @discardableResult
    func loadProtection(rebuildingPreview: Bool = true) -> Task<Void, Never>? {
        guard phase != .scanning, phase != .executing, protection.work == nil else { return nil }
        invalidatePreview(clearingError: false)
        let request = protection.begin(.loading)
        return Task {
            let reading = await readProtection()
            guard applyProtection(reading, request, discoveryId: discovery?.discoveryId) else { return }
            await projectionChanged(rebuildingPreview: rebuildingPreview)
        }
    }

    func canKeep(_ candidateId: String) -> Bool {
        phase == .ready && protection.permitsCleanup && !actions.isRunning && scanElsewhere() == nil
            && protection.keepScope(for: candidateId) != nil && !protection.isKept(candidateId)
    }

    func canUnkeep(_ ruleId: String) -> Bool {
        phase != .scanning && phase != .executing && protection.permitsCleanup && !actions.isRunning && scanElsewhere() == nil
            && protection.rule(ruleId) != nil
    }

    /// Saves a rule for a discovered candidate. Nothing is claimed until Rust returns the saved list;
    /// every selected item the rule now holds then leaves the selection.
    @discardableResult
    func keep(candidate id: String) -> Task<Void, Never>? {
        guard canKeep(id), let path = categories.flatMap(\.candidates).first(where: { $0.id == id })?.path else { return nil }
        let summary = CleanCopy.keepSummary(path)
        return write(.saving, summary: summary, done: CleanCopy.protectionSaved(path)) { engine, revision in
            try await engine.cleanKeep(id, expectedRevision: revision)
        }
    }

    /// Removes a saved rule. It never selects what the rule held and never refills the selection.
    @discardableResult
    func unkeep(rule id: String) -> Task<Void, Never>? {
        guard canUnkeep(id), let path = protection.rule(id)?.path else { return nil }
        let summary = CleanCopy.unkeepSummary(path)
        return write(.removing, summary: summary, done: CleanCopy.protectionRemoved(path)) { engine, revision in
            try await engine.cleanUnkeep(id, expectedRevision: revision)
        }
    }

    /// Saves a rule for each of `paths`, one at a time, for Import (S15). Returns the ones core refused, with its reason; one that is kept
    /// already counts as saved.
    func keep(paths: [String]) async -> [(path: String, reason: String)] {
        var refused: [(path: String, reason: String)] = []
        for path in paths {
            // A change of the folders to leave alone, or a refused path, dropped the reading a write needs.
            if !protection.permitsCleanup { await loadProtection()?.value }
            guard phase != .scanning, phase != .executing, protection.permitsCleanup else {
                refused.append((path, protection.blockedReason ?? CleanCopy.protectionWorking))
                continue
            }
            if protection.rules.contains(where: { $0.path == path }) { continue }
            var failure: String?
            let note: @MainActor (any Error) -> Void = { failure = Self.keepRefusal($0) }
            let task = write(.saving, summary: CleanCopy.keepSummary(path), done: CleanCopy.protectionSaved(path), failed: note) { engine, revision in
                try await engine.cleanKeepPath(path, expectedRevision: revision)
            }
            guard let task else { refused.append((path, CleanCopy.protectionWorking)); continue }
            await task.value
            // A write core could not confirm may have been saved: the rules were read again since.
            if let failure, !protection.rules.contains(where: { $0.path == path }) { refused.append((path, failure)) }
        }
        return refused
    }

    private static func keepRefusal(_ error: any Error) -> String {
        if case FfiError.InvalidInput(let detail) = error { return detail }
        return ActionCopy.describe(error)
    }

    private func readProtection() async -> Result<FfiProtection, any Error> {
        do { return .success(try await engine.cleanProtection()) } catch { return .failure(error) }
    }

    /// One rule write under the shared action guard and a durable marker. The preview and any open
    /// confirmation are dropped before the request leaves. A failed or unknown write is never repeated:
    /// Swift only reads the rules again.
    private func write(_ work: CleanProtectionState.Work, summary: String, done: ActionNotice, failed: (@MainActor (any Error) -> Void)? = nil,
                       _ call: @escaping @Sendable (any CleanEngine, UInt64) async throws -> FfiProtection) -> Task<Void, Never>? {
        let marker = UUID()
        guard actions.beginTracked(marker, summary: summary) else {
            protection.post(ActionNotice(tone: .failure, text: actions.notice?.text ?? ActionCopy.busy.text))
            return nil
        }
        invalidatePreview()
        previewFailedFor = nil
        protection.post(nil)
        let request = protection.begin(work)
        let revision = protection.revision
        let engine = engine
        return Task {
            let result: Result<FfiProtection, any Error>
            do { result = .success(try await call(engine, revision)) } catch { result = .failure(error) }
            actions.endTracked(marker)
            rulesChanged()
            guard protection.isCurrent(request) else { return }
            switch result {
            case .success:
                guard applyProtection(result, request, discoveryId: discovery?.discoveryId) else { return }
                if protection.status == .available { protection.post(done) }
                await projectionChanged(rebuildingPreview: true)
            case .failure(let error):
                failed?(error)
                protection.end(request)
                protection.post(CleanCopy.protectionWriteFailed(error, summary: summary))
                if !(error is FfiError) { actions.post(CleanCopy.protectionWriteFailed(error, summary: summary)) }
                await loadProtection()?.value
            }
        }
    }

    /// Applies a reading Rust just gave. False when the request is no longer current (a late answer).
    @discardableResult
    private func applyProtection(_ reading: Result<FfiProtection, any Error>, _ request: UUID, discoveryId: String?) -> Bool {
        switch reading {
        case .success(let value): return protection.apply(value, for: request, discoveryId: discoveryId)
        case .failure(let error): return protection.fail(CleanCopy.protectionLoadFailed(error), for: request)
        }
    }

    /// The rules are now what Rust said: anything they hold leaves the selection (never the reverse),
    /// and what a preview failed on may be asked again. Discovery did not run again.
    private func projectionChanged(rebuildingPreview: Bool) async {
        guard protection.status == .available else { return }
        let held = selection.intersection(protection.heldIDs)
        if !held.isEmpty {
            selection.subtract(held)
            selectionChanged()
        }
        retainReviewScope()
        previewFailedFor = nil
        if error?.needsRescan == false { error = nil }
        if rebuildingPreview, reviewing { await requestPreview()?.value }
    }

    // MARK: Progress

    func receive(_ update: FfiProgress, for id: UUID) {
        guard operation == id else { return }
        if let current = progress, current.operation == update.operation, update.completed < current.completed { return }
        progress = update
        if phase == .scanning { scanTracker.observe(update) }
        if phase == .executing { runMeter = runMeter?.folding(update) }
    }

    private func relay(for id: UUID) -> ProgressRelay {
        ProgressRelay { update in Task { @MainActor [weak self] in self?.receive(update, for: id) } }
    }

    private func start(_ next: Phase, keepingFeedback: Bool = false) -> UUID {
        let id = UUID()
        operation = id
        token = CancellationToken()
        progress = nil
        scanTracker = SmartCleanScanTracker()
        // A Stop belongs to the scan it ended, so a queued one never inherits it.
        scanCancelled = false
        if !keepingFeedback { error = nil }
        phase = next
        return id
    }

    private func finish(_ next: Phase) {
        phase = next
        operation = nil
        token = nil
        progress = nil
        if forgetsLastScanWhenDone {
            forgetsLastScanWhenDone = false
            forgetLastScan()
        }
        idleDaysChanged()
        startQueuedScan()
    }

    /// The selection changed: nothing built or asked for the old one may apply.
    private func selectionChanged() {
        showsResult = false
        selectionVersion += 1
        retainReviewScope()
        invalidatePreview()
        followSelectionInLastScan()
    }

    /// HC27: Last scan, and so the menu bar and the Dock, says what the round button says for the current ticks. Only once a scan
    /// has written one, and only while the discovery covers every offered category: a session that scanned some categories only is
    /// not the Mac's figure, so a saved result stays. The finish time stays the scan's.
    private func followSelectionInLastScan() {
        guard let lastScan, lastScanFollowsSelection else { return }
        // A scheduled scan's ticks that nobody has seen count: with nothing ticked the figure would fall to 0 after the schedule's Clean.
        let next = lastScanRecord(by: selection.union(unshownHeldStart), basis: cachedHeadroomBasis, finishedAt: lastScan.finishedAt)
        if next != lastScan { remember(next) }
    }

    private var lastScanFollowsSelection: Bool {
        discovery != nil && Set(CleanCatalog.offeredIDs).subtracting(projectsCategories).subtracting(hiddenCategories).isSubset(of: scopeLedger.covered)
    }

    /// Drops the preview, an open confirmation and any request in flight, and any error a new preview may fix.
    private func invalidatePreview(clearingError: Bool = true) {
        preview = nil
        previewExpiresAt = nil
        pendingConfirmation = nil
        currentPreview = nil
        previewLoading = false
        if clearingError, error?.needsRescan == false { error = nil }
    }

    private func requireRescan(_ error: CleanError) {
        runMeter = nil
        invalidatePreview()
        self.error = error
        reviewing = false
        reviewCategoryIDs = []
        finish(discovery == nil ? .idle : .ready)
    }
}

extension UInt64 {
    func saturatingAdd(_ other: UInt64) -> UInt64 {
        let (sum, overflow) = addingReportingOverflow(other)
        return overflow ? .max : sum
    }
}

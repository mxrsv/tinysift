import Foundation
import Observation
import TinyEngine

// The Browsers page's state (B8, B10, B12, B25, B28, B33; R6, R8, R12;
// task 08). One Scan runs core's Browsers scan beside a Clean scan of `browser-caches` and `browser-offline-data` on the page's
// own `CleanState` (spec 2026-12-10-independent-page-scans): its scan slot, results and ticks are never Smart Clean's. One Clean takes the ticked parts: their cache items through
// Clean's own preview, confirmation and run (`CleanCardsOperations`: consent is the exact item IDs), then each ticked profile's privacy
// write through `BrowsersEngine` (core's `browsers_clean_privacy`, consent = the scan's generation; Undo until the next scan, so no
// scan starts while Undo is offered: closing the notice rescans; the board's sheet scans with `scan(endingUndo:)`, spec D202). The privacy writes and their Undo hold the app's one `ActionState`
// guard with an in-flight marker, as Clean's run does. Clean is off, with the reason as its tooltip, whenever Clean's own path would
// refuse the press (`CleanCardsOperations.blocker`); a confirmed Clean whose cache part could not run runs nothing. Nothing is cleaned
// on selecting a profile, and nothing is scanned either (FE-I2). A scan also asks whether Safari's container can be read
// (`PermissionProbes.safariData`): refused, Safari shows the Full Disk Access line whatever core said (R11).
//
// Public API
//   BrowsersState(engine:clean:actions:tabs:now:)
//                                                 the page's state; `scan()`, `select(_:)`, `toggle(_:of:)`, `requestClean(profile:present:)`
//                                                 (one profile's Clean, or Clean All's),
//                                                 `undo()`, `dismissNotice()`
//   BrowsersState.cleanHeld / cleanHeld(_:)       why Clean All / a profile's Clean cannot start now (its tooltip), nil when it can
//   BrowsersState.discover() / found / reading    the browsers core's discovery lists before any scan, and the one a scan reads now:
//                                                 what the hub draws (SH4, SH9)
//   BrowsersState.browserQuit(_:stillRunning:) / scanIfQuit(stillRunning:)
//                                                 scan again once a browser shown as running has quit (B12)
//   BrowsersState.tabs                            each browser's open tabs (task 09, `BrowserTabsState`)
//   BrowsersState.appPaths                        where a browser is installed, to find its group for the head's figures
//   BrowsersState.page                            the page model for the current scan, discovery and ticks
//   BrowsersState.CleanStart                      what a press of Clean did: asked, nothing ticked, busy
//   BrowsersState.toggleRow(_:) / rowMark(of:)    the table row's one tick over Space and Privacy (owner 2026-12-07, D1)
//   BrowsersState.quitThenClean / QuitBrowser
//                                                 the table page's running browsers (D2): their parts can be ticked, and a Clean whose
//                                                 plan holds one asks to quit it first, scans again, then asks its Clean
//   BrowsersNotice                                the line after a Clean, with Undo where the write has one

/// What one Clean took: the cache run's bytes (of them, what was removed for good and what went to the Trash) and failures, and the
/// privacy writes' counts.
struct BrowsersCleaned: Equatable {
    var bytes: UInt64 = 0
    var freed: UInt64 = 0
    var trashed: UInt64 = 0
    var failed: UInt64 = 0
    var cookies: UInt64 = 0
    var history: UInt64 = 0
}

struct BrowsersNotice: Equatable {
    enum Mark: Equatable { case ok, warning }

    struct Undo: Equatable {
        let key: BrowserProfileKey
        let run: BrowserPrivacyRun
    }

    let mark: Mark
    let title: String
    var detail: String?
    /// The privacy writes Undo puts back. Clean's cache run has no Undo of its own: what went to the Trash is in the Trash.
    var undo: [Undo] = []
    /// An Undo of these writes failed in a way core lets the person try again (its button reads "Try Undo again"); closing this
    /// notice starts no scan, which would end core's Undo record with the profile half put back.
    var retry = false
    /// The failed Undo found its backup gone (core's `backup` refusal): the page still offers it again, the board's sheet says Undo is no
    /// longer possible and closes the line with a × (widget-board D104).
    var backupGone = false
    /// What the Clean's cache run moved to the Trash: the board's result line offers Empty Trash while this is above zero (D92).
    var trashed: UInt64 = 0
}

@MainActor @Observable
final class BrowsersState {
    enum Phase: Equatable { case idle, scanning, ready, failed(String) }

    /// What a press of Clean did.
    enum CleanStart: Equatable {
        /// The confirmation is being prepared or shown.
        case asking
        case nothing, busy
    }

    private(set) var phase: Phase = .idle
    private(set) var report: FfiBrowsersReport?
    /// When the last scan ended whole. One whose Clean half was stopped or failed leaves the earlier date, if any: its sizes are of then (D291).
    private(set) var scannedAt: Date?
    /// Why the Clean half of the last scan failed, while the profile half gave its report; nil once another scan starts.
    private(set) var cacheScanFailure: String?
    /// Why the last scan failed, either half.
    var scanFailure: String? { if case .failed(let message) = phase { message } else { cacheScanFailure } }
    /// The browser the scan reads now ("" before the first); nil while no Browsers scan runs.
    private(set) var scanning: String?
    /// The browsers core's discovery lists, in scan order (`browsers_discover`): what the hub draws on its ring before a scan and
    /// counts through during one (SH4, SH9). Empty until asked for, when discovery finds
    /// none and when it fails.
    private(set) var found: [BrowserFound] = []
    /// The last browser the running scan named; nil before it names one and when no scan runs. `scanning` goes back to "" at core's
    /// last report, where the hub keeps showing the browser it read last until the report draws.
    private(set) var reading: String?
    /// The profile whose detail panel is open on the table page; nil while it is closed. A click on a row sets it, never scanning.
    private(set) var detail: BrowserProfileKey?
    private(set) var ticks = BrowserTicks()
    /// What this session did since the scan: privacy writes that ran, consents spent, browsers found running at a write.
    private(set) var session = BrowsersPageModel.Session()
    /// A Clean is under way, from the confirmation to the last write.
    private(set) var cleaning = false
    /// The Clean's own run (`run`), apart from an Undo, which also holds `cleaning`: only it draws the running notice.
    private(set) var runningClean = false
    /// Stop was pressed during the Clean: the cache run ends where it is and the privacy writes do not start.
    private(set) var stopping = false
    /// The privacy writes go, after the cache run.
    private(set) var writingPrivacy = false
    /// A Clean waiting for a running browser in its plan to quit, and for the scan after it (D2); nil otherwise.
    private(set) var quitThenClean: QuitThenClean?
    /// The profile whose own Clean was pressed last, nil for Clean All: its button shows the Clean working (FE-L2).
    private(set) var cleanStartedFrom: BrowserProfileKey?
    private(set) var notice: BrowsersNotice?
    private(set) var cleanedAt: Date?
    /// A notice whose Undo failed and can be tried again was closed: nothing is offered now, but core still keeps the record until
    /// the next scan, which the Scan Again button's tooltip says it ends.
    private(set) var unfinishedUndo = false

    let clean: CleanState
    /// The app's one guard for changes, shared with Clean, Large Files and Quit.
    @ObservationIgnored let actions: ActionState
    /// Open tabs per browser: read only for a browser's card the person opened, asked for only from `Allow…` (B22).
    let tabs: BrowserTabsState
    /// Where macOS has a browser installed, as `AppGroups` names its bundle: the head's memory and CPU are that group's (R9).
    @ObservationIgnored var appPaths: (String) -> Set<String> = BrowserInstallPaths.of
    @ObservationIgnored private let engine: any BrowsersEngine
    /// Clean's operations want one; nothing here reads the order it keeps for the card screens.
    @ObservationIgnored private let navigation = CleanCardsNavigation()
    @ObservationIgnored private let now: () -> Date
    /// The name of a write running on another page, which holds core's gate alone: no scan starts beside it.
    @ObservationIgnored var writeElsewhere: () -> String? = { nil }
    /// The one write that runs is Homebrew's, which this scan may run beside (`AppState.scansBesideHomebrew`). A Clean still waits for it.
    @ObservationIgnored var runsBesideWrite: () -> Bool = { false }
    /// The write a scan waits for, by name.
    var scanWaitsFor: String? { runsBesideWrite() ? nil : writeElsewhere() }
    /// Whether Safari's own data can be read (R11); the app passes its permission probes' own, checks a fake.
    @ObservationIgnored var safariData: @Sendable () -> PermissionObservation = { PermissionProbes.safariData() }
    @ObservationIgnored private var operation: UUID?
    /// The scan pressed on this page, from the press until both of its halves end.
    private var ownScan: UUID?
    @ObservationIgnored private var token: CancellationToken?

    init(engine: any BrowsersEngine, clean: CleanState, actions: ActionState, tabs: BrowserTabsState? = nil, now: @escaping () -> Date = Date.init) {
        self.engine = engine
        self.clean = clean
        self.actions = actions
        self.tabs = tabs ?? BrowserTabsState(source: SystemBrowserTabSource(), actions: actions)
        self.now = now
    }

    var currentDate: Date { now() }

    // MARK: Model

    var page: BrowsersPageModel {
        BrowsersPageModel.build(report: report, browsersScanning: phase == .scanning, categories: clean.categories,
                                state: categoryState, basis: clean.cachedHeadroomBasis, gone: clean.goneIDs, ticks: ticks,
                                session: session)
    }

    /// How far the Clean scan of one of the page's two categories got.
    func categoryState(_ id: String) -> BrowsersPageModel.CategoryState {
        if clean.scopeLedger.scanning.contains(id) || clean.queuedScanIDs.contains(id) { return .scanning }
        guard clean.scopeLedger.covered.contains(id) else { return .unread }
        guard let category = clean.categories.first(where: { $0.id == id }) else { return .read }
        return category.status == .found ? .read : .unread
    }

    /// Either scan still runs: figures are not final, Clean waits.
    var isScanning: Bool { phase == .scanning || BrowsersPageModel.categoryIDs.contains { categoryState($0) == .scanning } }

    /// A scan pressed on this page runs: core's Browsers scan or the Clean scan of its categories (status-display SR1).
    var ownScanRunning: Bool { ownScan != nil }

    /// This page's own scan runs over the last report, which the sheet keeps to look at only (D291).
    var keepsList: Bool { report != nil && (ownScanRunning || phase == .scanning) }

    /// The last scan failed and the list from the one before it stays (D291).
    var showsEarlierList: Bool {
        guard report != nil, !ownScanRunning, case .failed = phase else { return false }
        return true
    }

    /// The Clean button is working: a browser's quit before it and the scan after, the preview, the confirmation or a run (FE-L2:
    /// pending at the control that started it).
    var isWorking: Bool { cleaning || quitThenClean != nil || clean.previewLoading || clean.pendingConfirmation != nil }

    /// The confirmation of a Clean that takes cookies or history alone is up: a queued scan waits for its answer.
    private(set) var confirming = false

    /// The profiles of `settledPage`: what the sidebar's found total sums.
    var settledProfiles: [BrowserProfileModel] { settledPage.profiles }

    /// `page` as the last finished scans left it: a category another page is scanning reads its last result, not `.scanning`.
    var settledPage: BrowsersPageModel {
        BrowsersPageModel.build(report: report, browsersScanning: false, categories: clean.categories, state: settledState,
                                basis: clean.cachedHeadroomBasis, gone: clean.goneIDs, ticks: ticks, session: session)
    }

    /// macOS kept a browser of the last report private, so what the scan found is not all there is (widget-board D332).
    var hasLocked: Bool { report != nil && settledProfiles.contains(where: \.locked) }
    /// Nothing the last report read says there is something to clean, and macOS kept a browser of it private: `Nothing to clean` would be a
    /// guess (D332).
    var needsAccess: Bool { report != nil && (settledPage.needsAccess || (hasLocked && foundTotal == nil)) }

    private func settledState(_ id: String) -> BrowsersPageModel.CategoryState {
        guard clean.scopeLedger.covered.contains(id) else { return .unread }
        guard let category = clean.categories.first(where: { $0.id == id }) else { return .read }
        return category.status == .found ? .read : .unread
    }

    // MARK: Scan

    /// Core's Browsers scan and the Clean scan of the page's categories, side by side; the task ends when both have. Refused while this
    /// page's own scan runs. Smart Clean's scan never holds it: the page's Clean scan has a slot of its own in core (IS1).
    /// `endingUndo` is the board sheet's Scan Again (widget-board D202): a standing Undo does not hold it and ends with the scan, except
    /// one that failed and can be tried again.
    @discardableResult
    func scan(endingUndo: Bool = false) -> Task<Void, Never>? {
        let undoHolds = notice?.backupGone == true ? false : endingUndo ? offersUndoRetry : offersUndo
        guard !ownScanRunning, phase != .scanning, !cleaning, !undoHolds, scanWaitsFor == nil else { return nil }
        let cleanScan = clean.scan(categoryIDs: BrowsersPageModel.categoryIDs)
        let id = UUID()
        let token = CancellationToken()
        operation = id
        ownScan = id
        self.token = token
        phase = .scanning
        cacheScanFailure = nil
        scanning = ""
        reading = nil
        // Undo of a privacy write lasts until the next scan (B25); the new counts are core's.
        // A kept list keeps what the last Clean took from it until the new report shows.
        if !keepsList { session = BrowsersPageModel.Session() }
        notice = nil
        unfinishedUndo = false
        let probe = safariData
        let safariAccess = Task.detached { probe() }
        let relay = ProgressRelay { update in Task { @MainActor [weak self] in self?.receive(update, for: id) } }
        let browsers = Task { () -> Bool in
            var reported = false
            do {
                let found = try await engine.browsersScan(token: token, progress: relay)
                guard operation == id else { return false }
                // Before the report shows, so Safari never reads as readable for a moment.
                var next = BrowsersPageModel.Session()
                if case .blocked = await safariAccess.value { next.noAccess.insert(.safari) }
                guard operation == id else { return false }
                session = next
                report = Self.installed(found, paths: appPaths)
                if scannedAt == nil { scannedAt = now() }
                phase = .ready
                reported = true
                if page.profile(detail) == nil { detail = nil }
            } catch {
                guard operation == id else { return false }
                if case .Cancelled? = error as? FfiError {
                    phase = report == nil ? .idle : .ready
                } else {
                    phase = .failed(CleanCopy.error(error, during: .scan).message)
                }
            }
            if operation == id {
                operation = nil
                self.token = nil
                scanning = nil
                reading = nil
            }
            return reported
        }
        let task = Task {
            await cleanScan?.value
            // Read at once: the next operation on this Clean clears them.
            let cachesRead = cleanScan != nil && !clean.scanCancelled && !clean.scanFailed
            let cacheFailure = cleanScan == nil ? nil : clean.scanFailure
            let reported = await browsers.value
            if ownScan == id, phase == .ready {
                if cachesRead, reported { scannedAt = now() }
                cacheScanFailure = cacheFailure
            }
            // Both halves have ended: a profile the scan no longer names takes its panel with it.
            if page.profile(detail) == nil { detail = nil }
            if ownScan == id { ownScan = nil }
        }
        ownScanTask = task
        return task
    }

    /// `report` without the browsers macOS refused to list and has no app for: other apps make a browser's folder too, and core cannot look
    /// inside to tell.
    private static func installed(_ report: FfiBrowsersReport, paths: (String) -> Set<String>) -> FfiBrowsersReport {
        // Firefox's other editions share its folder (core's `edition_bundle_ids`).
        func ids(_ browser: FfiBrowser) -> [String] {
            [browser.bundleId] + (browser.kind == .firefox ? ["org.mozilla.firefoxdeveloperedition", "org.mozilla.nightly"] : [])
        }
        var report = report
        report.browsers.removeAll { browser in
            browser.profiles.isEmpty && browser.issue?.kind == .permissionDenied && ids(browser).allSatisfy { paths($0).isEmpty }
        }
        return report
    }

    /// The task of the scan pressed on this page last: what a Clean waiting on a quit awaits when the quit's own scan started first.
    @ObservationIgnored private var ownScanTask: Task<Void, Never>?

    /// The folders to leave alone changed and core dropped the page's scan: the page is as before a scan. Never while an
    /// Undo stands (`AppState.browsersUndoHold`): its button is on the list's result line.
    func forgetList() {
        guard !ownScanRunning, phase != .scanning, !cleaning else { return }
        report = nil
        scannedAt = nil
        cacheScanFailure = nil
        detail = nil
        ticks = BrowserTicks()
        session = BrowsersPageModel.Session()
        phase = .idle
        discover()
    }

    /// Stop: both halves of the page's own scan, core's Browsers scan and the page's Clean scan of its categories (IS1).
    func cancel() {
        token?.cancel()
        clean.cancel()
    }

    /// Asks core which browsers its discovery finds, for the hub (SH4): kind, name and bundle id, no profile database opened, no
    /// scan slot held. A failure leaves the list as it was, and the hub draws its globe alone.
    @discardableResult
    func discover() -> Task<Void, Never> {
        Task {
            guard let listed = try? await engine.browsersDiscover() else { return }
            found = listed.map { BrowserFound(name: $0.name, bundleID: $0.bundleId) }
        }
    }

    // MARK: A running browser quits (B12)

    /// How long a quit browser's helpers get to end before the page scans again: core refuses while any process of it runs.
    @ObservationIgnored var quitSettle: Duration = .milliseconds(1500)
    /// The window reads (the app's sampling started): only then does a quit seen by macOS scan again. A scene render never does.
    @ObservationIgnored var watchesQuits = false
    /// Browsers a quit already scanned again for while macOS still lists none of them: core still counts one of their processes (an
    /// edition, a helper), so they are not scanned again until macOS lists them running again. Keeps a page visit from scanning each time.
    @ObservationIgnored private(set) var quitScanned: Set<String> = []

    /// The bundle ids of the browsers the last scan found running, or could not tell.
    var runningBundleIDs: Set<String> { Set(page.groups.map(\.browser).filter(\.isRunning).map(\.bundleID)) }

    /// The browsers shown as running that a bundle id belongs to: the browser's own, or an edition named after it
    /// (`com.google.Chrome.beta` is Chrome's, as core counts it).
    func shownRunning(owning bundleID: String) -> Set<String> {
        runningBundleIDs.filter { bundleID == $0 || bundleID.hasPrefix($0 + ".") }
    }

    /// macOS said an app quit (whoever quit it). When it is a browser the page shows as running, the page scans again once its helpers
    /// have had time to end, so its parts can be ticked. A scan the page holds (one under way, a Clean, Undo offered) runs when
    /// the hold ends (`scanIfQuit`, from the page).
    @discardableResult
    func browserQuit(_ bundleID: String, stillRunning: @escaping (String) -> Bool) async -> Task<Void, Never>? {
        let owners = shownRunning(owning: bundleID)
        guard watchesQuits, !owners.isEmpty else { return nil }
        quitScanned.subtract(owners)
        try? await Task.sleep(for: quitSettle)
        return scanIfQuit(stillRunning: stillRunning)
    }

    /// The window is on screen again: a quit it missed gets the same time for its helpers to end, since it may have been a moment ago.
    @discardableResult
    func windowReturned(stillRunning: (String) -> Bool) async -> Task<Void, Never>? {
        guard watchesQuits else { return nil }
        // A browser back since its last quit no longer counts as scanned for, whether or not another one quit.
        quitScanned = quitScanned.filter { !stillRunning($0) }
        guard runningBundleIDs.contains(where: { !stillRunning($0) }) else { return nil }
        try? await Task.sleep(for: quitSettle)
        return scanIfQuit(stillRunning: stillRunning)
    }

    /// Scans again when a browser shown as running is no longer listed by macOS (`stillRunning` answers for the browser's bundle id
    /// and its editions): on a quit, on showing the page again (`windowReturned`), and when a hold on scanning ends. Never while an Undo that failed can
    /// still be tried again (a scan ends core's record; Scan Again says so), and once per quit.
    @discardableResult
    func scanIfQuit(stillRunning: (String) -> Bool) -> Task<Void, Never>? {
        guard watchesQuits, !unfinishedUndo else { return nil }
        quitScanned = quitScanned.filter { !stillRunning($0) }
        let quit = runningBundleIDs.filter { !stillRunning($0) }.subtracting(quitScanned)
        guard !quit.isEmpty, let task = scan() else { return nil }
        quitScanned.formUnion(quit)
        return task
    }

    /// The notice offers Undo: a scan would end it (B25), so none starts until the notice closes.
    var offersUndo: Bool { !(notice?.undo.isEmpty ?? true) }

    /// An Undo stands that can still be pressed: not one whose backup is gone (the board's sheet offers none then).
    var undoStands: Bool { offersUndo && notice?.backupGone != true }

    /// The notice offers `Try Undo again`: core keeps the record of a profile that may be half put back.
    var offersUndoRetry: Bool { undoStands && notice?.retry == true }

    /// The Trash was emptied from the result line (widget-board D92). The backups a privacy write's Undo restores from were moved to
    /// the Trash by core, so Undo ends with them, and nothing is left to offer Empty Trash for.
    func trashEmptied() {
        guard !cleaning, var emptied = notice else { return }
        emptied.undo = []
        emptied.retry = false
        emptied.backupGone = false
        emptied.trashed = 0
        notice = emptied
    }

    /// Empty Trash on this sheet emptied the Trash. The sheet then says what that freed, so a Clean that left nothing
    /// to explain ends its own line; a warning keeps it.
    func trashEmptiedHere() {
        if let notice, notice.mark == .ok, !offersUndo { dismissNotice() }
    }

    /// The run a Clean started, until it ends: what checks and scenes wait on.
    @ObservationIgnored private(set) var running: Task<Void, Never>?

    private func receive(_ update: FfiProgress, for id: UUID) {
        guard operation == id, phase == .scanning else { return }
        scanning = update.message
        if !update.message.isEmpty { reading = update.message }
    }

    // MARK: Selection and ticks

    /// Opens the detail panel on a profile.
    func openDetail(_ key: BrowserProfileKey) { detail = key }

    func closeDetail() { detail = nil }

    /// The part counts toward Clean: ticked, and the profile can be cleaned (B12).
    func isTicked(_ part: BrowserPart, of profile: BrowserProfileModel) -> Bool {
        ticks.isTicked(part, of: profile.key) && profile.canTick(part)
    }

    func toggle(_ part: BrowserPart, of key: BrowserProfileKey) {
        guard !isWorking, let profile = page.profile(key), profile.canTick(part) else { return }
        ticks.set(part, of: key, to: !ticks.isTicked(part, of: key))
    }

    /// The table row's mark (D1): on when every cleanable part of Space and Privacy is ticked, mixed when some, off when none.
    func rowMark(of profile: BrowserProfileModel) -> SmartCleanCard.Mark { profile.rowMark(ticks) }

    /// A press on the table row's tick (D1): off ticks every part of Space and Privacy that can be cleaned; on or mixed unticks both,
    /// so a part that cannot be cleaned now (a running browser's Space before its quit) does not come back ticked after a rescan.
    func toggleRow(_ key: BrowserProfileKey) {
        guard !isWorking, let profile = page.profile(key), profile.rowTickable else { return }
        let on = profile.rowMark(ticks) == .off
        for part in BrowserProfileModel.rowParts where !on || profile.canTick(part) { ticks.set(part, of: key, to: on) }
    }

    // MARK: Clean

    /// Asks a running browser to quit through the app's own Quit (`AppQuitControl`: its confirmation, guard and notice), answering
    /// once the question is answered and, when confirmed, once the quit has ended. The page passes its own; checks pass a fake.
    typealias QuitBrowser = @MainActor (BrowserIdentity) async -> AppQuitResult
    typealias Present = @MainActor (ConfirmationCopy, @escaping @MainActor (Bool) -> Void) -> Void

    /// A Clean pressed while its plan held a running browser (D2): that browser is being asked to quit, or has quit and the page scans
    /// again; then the same Clean is asked for, on the plan the scan left.
    struct QuitThenClean: Equatable {
        let profile: BrowserProfileKey?
        let browser: BrowserIdentity
    }

    /// The quit and rescan a Clean waits on (D2), until it ends: what checks wait on.
    @ObservationIgnored private(set) var quitting: Task<Void, Never>?

    /// A Clean (B28): one profile's own (`profile`) or Clean All's (nil). `present` shows the confirmation and answers once. Ticked
    /// caches go through Clean's own preview and confirmation, whose copy names the cookies when Privacy is ticked too; Privacy alone
    /// asks in the same dialog. A plan holding a running browser (D2, table page) first asks `quit` to quit it, one browser at a time;
    /// core refuses every write while a process of the browser runs, so nothing is written before. Once it has quit, the page scans
    /// again (ticks survive by key) and this Clean is asked for again on the new plan; declined or still open, nothing cleans and
    /// nothing waits.
    @discardableResult
    func requestClean(profile: BrowserProfileKey? = nil, quit: QuitBrowser? = nil, present: @escaping Present) -> CleanStart {
        startClean(profile: profile, quit: quit, present: present, quitSoFar: [])
    }

    /// `requestClean`, with the browsers this same press has already quit: if it then cleans nothing, the notice names them.
    private func startClean(profile: BrowserProfileKey?, quit: QuitBrowser?, present: @escaping Present, quitSoFar: [String]) -> CleanStart {
        guard !isWorking, !isScanning, cleanHeld(profile) == nil else { return .busy }
        let plan = page.plan(profile)
        guard !plan.isEmpty else { return .nothing }
        if let browser = plan.quitFirst.first {
            // Only the table page ticks a running browser, and it always passes its quit.
            guard let quit else { return .busy }
            cleanStartedFrom = profile
            quitThenClean = QuitThenClean(profile: profile, browser: browser)
            quitting = Task { await quitThenContinue(browser, profile: profile, quit: quit, present: present, quitSoFar: quitSoFar) }
            return .asking
        }
        cleanStartedFrom = profile
        let generation = report?.generation ?? 0
        guard !plan.itemIDs.isEmpty else {
            confirming = true
            present(BrowsersCopy.confirmation(nil, plan: plan)) { [weak self] confirmed in
                self?.confirming = false
                if confirmed { self?.run(plan, generation: generation, caches: nil) }
            }
            return .asking
        }
        var hooks = CleanRowsHooks()
        hooks.restoresTicksWithoutRun = true
        hooks.cleanConfirmed = { [weak self] confirmed in self?.run(plan, generation: generation, caches: confirmed.run) }
        // No confirmation came (the preview failed): nothing was staged, and the page says so rather than nothing.
        hooks.noConfirmation = { [weak self] in self?.nothingRan() }
        var operations = cacheOperations(hooks)
        operations.showConfirmation = { [weak self] _, copy, _, decide in
            present(plan.privacy.isEmpty ? copy : BrowsersCopy.confirmation(copy, plan: plan)) { confirmed in
                decide(confirmed)
                // Confirmed, yet Clean's path held the run back (a scan started elsewhere while the dialog was open): no part ran.
                if confirmed, let self, !self.cleaning { self.nothingRan() }
            }
        }
        operations.requestClean(cacheScope(plan), rowID: nil, busy: actions.isRunning)
        return .asking
    }

    /// D2's state machine: quit `browser`, scan again once it has, then ask for the same Clean. Anything but a quit that ended with the
    /// browser gone (declined, refused, still open, blocked) leaves nothing pending and cleans nothing; the Quit's own notice says why.
    /// A press that has already quit a browser and ends with nothing to clean says so.
    private func quitThenContinue(_ browser: BrowserIdentity, profile: BrowserProfileKey?, quit: @escaping QuitBrowser,
                                  present: @escaping Present, quitSoFar: [String]) async {
        let result = await quit(browser)
        guard quitThenClean?.browser == browser else { return }
        guard result.appIsGone else {
            quitThenClean = nil
            if !quitSoFar.isEmpty { quitButNothingRan(quitSoFar) }
            return
        }
        // The browser's helpers end after it: core refuses a write while any of them runs (`browserQuit` waits the same).
        try? await Task.sleep(for: quitSettle)
        // The quit seen by macOS may have started the scan already (`browserQuit`): this Clean waits for that one.
        let rescan = scan() ?? (ownScanRunning ? ownScanTask : nil)
        await rescan?.value
        quitThenClean = nil
        guard rescan != nil else {
            notice = BrowsersNotice(mark: .warning, title: BrowsersCopy.cleaned(bytes: 0, cookies: 0),
                                    detail: scanWaitsFor.map(RunningScan.waitFor) ?? ActionCopy.busy.text)
            return
        }
        if page.groups.contains(where: { $0.browser.kind == browser.kind && $0.browser.isRunning }) {
            // Core still counts a process of it: the quit line says so, and no Clean is asked for that would only be refused.
            quitScanned.insert(browser.bundleID)
            notice = BrowsersNotice(mark: .warning, title: BrowsersCopy.cleaned(bytes: 0, cookies: 0),
                                    detail: BrowsersCopy.quitLeftover(browser.shortName))
            return
        }
        let quitNow = quitSoFar + [browser.shortName]
        switch startClean(profile: profile, quit: quit, present: present, quitSoFar: quitNow) {
        case .busy: nothingRan()
        case .nothing: quitButNothingRan(quitNow)
        case .asking: break
        }
    }

    private func quitButNothingRan(_ names: [String]) {
        notice = BrowsersNotice(mark: .warning, title: BrowsersCopy.cleaned(bytes: 0, cookies: 0),
                                detail: BrowsersCopy.quitButNothingCleaned(names))
    }

    /// Why Clean cannot start now, as its tooltip says; nil when it can. Ticked caches ask exactly what Clean's own path refuses on
    /// (`CleanCardsOperations.blocker`), so a press never does nothing; Privacy alone waits only for what holds every write.
    var cleanHeld: String? { cleanHeld(nil) }

    /// `cleanHeld` for one profile's own Clean, or Clean All's when `profile` is nil.
    func cleanHeld(_ profile: BrowserProfileKey?) -> String? {
        let plan = page.plan(profile)
        // A running browser in the plan is quit and the page scanned again first (D2): whatever holds that scan holds the Clean.
        if let browser = plan.quitFirst.first {
            if offersUndo { return BrowsersCopy.quitEndsUndo(browser.shortName) }
            if let write = writeElsewhere() { return RunningScan.waitFor(write) }
        }
        guard !plan.itemIDs.isEmpty else { return CleanCardsOperations.writeBlocker(clean: clean, busy: actions.isRunning) }
        return cacheOperations(CleanRowsHooks()).blocker(cacheScope(plan), busy: actions.isRunning)
    }

    private func cacheOperations(_ hooks: CleanRowsHooks) -> CleanCardsOperations {
        var operations = CleanCardsOperations(clean: clean, navigation: navigation, screen: .cachesLogs, hooks: hooks)
        operations.screenScoped = false
        return operations
    }

    private func cacheScope(_ plan: BrowsersCleanPlan) -> CleanControlScope {
        let removal = clean.cachedHeadroomBasis.selection(plan.itemIDs, in: Set(BrowsersPageModel.categoryIDs)).whole
        return CleanControlScope(name: scopeName(plan), removal: removal)
    }

    /// A Clean that was asked for ran no part: the notice says why, so nothing is dropped without a word.
    private func nothingRan() {
        let reason = clean.scanElsewhere().map(ActionCopy.waitsForScan) ?? clean.error?.message ?? ActionCopy.busy.text
        notice = BrowsersNotice(mark: .warning, title: BrowsersCopy.cleaned(bytes: 0, cookies: 0), detail: reason)
    }

    private func scopeName(_ plan: BrowsersCleanPlan) -> String {
        let profiles = page.profiles
        let space = profiles.contains { !($0.space.bytes?.ids ?? []).isDisjoint(with: plan.itemIDs) }
        let offline = profiles.contains { !($0.offline.bytes?.ids ?? []).isDisjoint(with: plan.itemIDs) }
        switch (space, offline) {
        case (true, true): return "browser caches and offline site data"
        case (false, true): return "offline site data"
        default: return "browser caches"
        }
    }

    /// After the confirmation: the cache run (when there is one) to its end, then each ticked profile's privacy write, then the notice.
    /// When the cache part could not start, the privacy part does not run either: the person confirmed the two together.
    private func run(_ plan: BrowsersCleanPlan, generation: UInt64, caches: Task<Void, Never>?) {
        cleaning = true
        runningClean = true
        stopping = false
        let cachesAsked = !plan.itemIDs.isEmpty
        // Read now: Clean's error says why its run did not start, and putting its ticks back clears it.
        let refused = cachesAsked && caches == nil ? clean.error?.message ?? ActionCopy.busy.text : nil
        running = Task {
            var cleaned = BrowsersCleaned()
            var problem = refused
            if cachesAsked, let caches {
                await caches.value
                if clean.reportRun != nil, let report = clean.report {
                    cleaned.bytes = report.bytesFreed.saturatingAdd(report.bytesMovedToTrash)
                    cleaned.freed = report.bytesFreed
                    cleaned.trashed = report.bytesMovedToTrash
                    cleaned.failed = report.failedCount
                } else {
                    problem = clean.error?.message ?? ActionCopy.busy.text
                }
            }
            var undo: [BrowsersNotice.Undo] = []
            if !plan.privacy.isEmpty, !cachesAsked || caches != nil {
                if stopping {
                    // Stop ends what is left of the Clean: cookies and history confirmed with the caches stay.
                    problem = problem ?? BrowsersCopy.privacyStayed
                } else if let scan = clean.scanElsewhere() {
                    problem = problem ?? ActionCopy.waitsForScan(scan)
                } else {
                    let marker = UUID()
                    if actions.beginTracked(marker, summary: BrowsersCopy.privacySummary(plan.privacy.count)) {
                        writingPrivacy = true
                        undo = await writePrivacy(plan, generation: generation, into: &cleaned, problem: &problem)
                        writingPrivacy = false
                        actions.endTracked(marker)
                    } else {
                        problem = problem ?? actions.notice?.text ?? ActionCopy.busy.text
                    }
                }
            }
            notice = Self.notice(cleaned, undo: undo, problem: problem)
            cleanedAt = now()
            cleaning = false
            runningClean = false
            stopping = false
        }
    }

    /// Stop during the Clean: the cache run ends where it is, and the privacy writes confirmed with it do not start. The writes
    /// themselves are short and end on their own, so the notice's Stop is off while they go.
    func stopClean() {
        guard runningClean, !stopping else { return }
        stopping = true
        if clean.phase == .executing { clean.cancel() }
    }

    /// The floating notice while the Clean runs: its count and Stop (`PageCleanRunNotice`); nil while none runs.
    var runNotice: PageCleanRunNotice? {
        PageCleanRunNotice.of(clean: clean, cleaning: runningClean, stopping: stopping, after: writingPrivacy ? BrowsersCopy.writingPrivacy : nil)
    }

    /// Each ticked profile's privacy write, in core's order; what they took adds to `cleaned`.
    private func writePrivacy(_ plan: BrowsersCleanPlan, generation: UInt64, into cleaned: inout BrowsersCleaned,
                              problem: inout String?) async -> [BrowsersNotice.Undo] {
        var undo: [BrowsersNotice.Undo] = []
        for key in plan.privacy.keys.sorted(by: { ($0.kind.order, $0.profileID) < ($1.kind.order, $1.profileID) }) {
            do {
                let done = try await engine.cleanBrowserPrivacy(generation: generation, kind: key.kind, profileID: key.profileID)
                session.privacyCleaned.insert(key)
                session.privacySpent.insert(key)
                ticks.set(.privacy, of: key, to: false)
                cleaned.cookies = cleaned.cookies.saturatingAdd(done.cookies)
                cleaned.history = cleaned.history.saturatingAdd(done.historyEntries)
                if done.undoID != nil { undo.append(BrowsersNotice.Undo(key: key, run: done)) }
            } catch {
                // Refused before anything changed: the consent stays, and a browser found running shows its quit line (B12).
                if case .BrowserPrivacyRefused(.running(let kind))? = error as? FfiError { session.runningNow.insert(kind) }
                // A write that failed partway spent the consent; what it changed has an Undo.
                if case .BrowserPrivacyFailed(_, let undoID)? = error as? FfiError {
                    session.privacySpent.insert(key)
                    ticks.set(.privacy, of: key, to: false)
                    if let undoID { undo.append(BrowsersNotice.Undo(key: key, run: BrowserPrivacyRun(undoID: undoID, cookies: 0, historyEntries: 0))) }
                }
                problem = problem ?? BrowsersCopy.privacyError(error, browser: page.profile(key)?.browser.shortName ?? "the browser")
            }
        }
        return undo
    }

    /// The notice after a Clean: what the cache run and the privacy writes took. Caches have no Undo of their own (as on every Clean
    /// screen: what went to the Trash is in the Trash), so their line says where they went, in the review's words; only the privacy
    /// writes offer Undo.
    static func notice(_ cleaned: BrowsersCleaned, undo: [BrowsersNotice.Undo], problem: String?) -> BrowsersNotice {
        let took = cleaned.bytes > 0 || cleaned.cookies > 0 || cleaned.history > 0
        if !took, let problem {
            return BrowsersNotice(mark: .warning, title: BrowsersCopy.cleaned(bytes: 0, cookies: 0), detail: problem, undo: undo)
        }
        let settled = [CleanCopy.runRoute(freed: cleaned.freed, trashed: cleaned.trashed), cleaned.cookies > 0 ? "You’re still signed in." : nil]
            .compactMap { $0 }
        let detail = problem ?? (cleaned.failed > 0 ? BrowsersCopy.failed(cleaned.failed) : settled.isEmpty ? nil : settled.joined(separator: ". "))
        let warning = problem != nil || cleaned.failed > 0
        return BrowsersNotice(mark: warning ? .warning : .ok,
                              title: BrowsersCopy.cleaned(bytes: cleaned.bytes, cookies: cleaned.cookies, history: cleaned.history),
                              detail: detail, undo: undo, trashed: cleaned.trashed)
    }

    /// Puts back what the privacy writes changed (B10, B25); core refuses while the browser runs. The consent stays spent: a second
    /// privacy Clean needs a new scan. A failed Undo stays offered unless core says it has ended (`undoEnds`): core restores in stages
    /// and keeps its record, so pressing it again finishes one that stopped partway.
    @discardableResult
    func undo() -> Task<Void, Never>? {
        guard let notice, !notice.undo.isEmpty, !cleaning else { return nil }
        let marker = UUID()
        guard actions.beginTracked(marker, summary: BrowsersCopy.privacyUndoSummary(notice.undo.count)) else {
            self.notice?.detail = actions.notice?.text ?? ActionCopy.busy.text
            return nil
        }
        cleaning = true
        let task = Task {
            defer { actions.endTracked(marker) }
            var back: UInt64 = 0, history: UInt64 = 0
            var problem: String?
            var gone = false
            var left: [BrowsersNotice.Undo] = []
            for item in notice.undo {
                guard let undoID = item.run.undoID else { continue }
                do {
                    try await engine.undoBrowserPrivacy(kind: item.key.kind, profileID: item.key.profileID, undoID: undoID)
                    session.privacyCleaned.remove(item.key)
                    back = back.saturatingAdd(item.run.cookies)
                    history = history.saturatingAdd(item.run.historyEntries)
                } catch {
                    if case .BrowserPrivacyRefused(.running(let kind))? = error as? FfiError { session.runningNow.insert(kind) }
                    if !Self.undoEnds(error) { left.append(item) }
                    if case .BrowserPrivacyRefused(.backup)? = error as? FfiError { gone = true }
                    problem = problem ?? BrowsersCopy.privacyUndoError(error, browser: page.profile(item.key)?.browser.shortName ?? "the browser")
                }
            }
            // An Undo that can be tried again stays offered (the browser quit, the backup or the record readable again, the rest of a
            // partial restore); one core ended goes, with its line.
            self.notice = BrowsersNotice(mark: problem == nil ? .ok : .warning,
                                         title: BrowsersCopy.putBack(cookies: back, history: history) ?? (problem == nil ? "Put back" : "Nothing was put back"),
                                         detail: problem, undo: left, retry: !left.isEmpty, backupGone: gone && !left.isEmpty,
                                         trashed: notice.trashed)
            cleaning = false
        }
        running = task
        return task
    }

    /// Closes the notice. One that offered Undo held the scan back (B25): closing it starts the scan that refreshes the counts. One
    /// whose Undo failed and can be tried again starts none: the scan would end core's record with the profile half put back.
    @discardableResult
    func dismissNotice() -> Task<Void, Never>? {
        guard !cleaning else { return nil }
        // A backup that is gone ends the Undo for good: closing the line is final, with no rescan and no held scan.
        let gone = notice?.backupGone == true
        let retry = notice?.retry == true && !gone
        let rescan = offersUndo && !retry && !gone
        notice = nil
        if retry { unfinishedUndo = true }
        return rescan ? scan() : nil
    }

    /// Core's refusals that end an Undo: nothing left under that ID, a scan since, a clean that never finished, files changed since.
    /// Every other error (a running browser, an unreadable backup or record, a restore that stopped partway) can be tried again.
    static func undoEnds(_ error: any Error) -> Bool {
        guard case .BrowserPrivacyRefused(let refusal)? = error as? FfiError else { return false }
        switch refusal {
        case .nothingToUndo, .expired, .unfinished, .changedSinceClean: return true
        case .running, .runningUnknown, .unsupported, .changed, .backup, .undoStore: return false
        }
    }
}

extension FfiBrowserKind {
    /// Core's order: Chromium browsers first, then Safari and Firefox (B15).
    var order: Int {
        switch self {
        case .chrome: 0
        case .arc: 1
        case .brave: 2
        case .edge: 3
        case .vivaldi: 4
        case .opera: 5
        case .safari: 6
        case .firefox: 7
        }
    }
}

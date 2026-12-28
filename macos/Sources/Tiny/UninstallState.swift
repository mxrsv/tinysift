import Foundation
import Observation
import TinyEngine

/// Whether a review also lists the folders an app keeps under its own name, and says after the run what was left (spec
/// 2026-12-22-uninstall-leftovers-by-name): on in development and canary builds, where the Develop menu turns it off and on; off in
/// a release until the owner says it is on.
enum NamedLeftoversSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.namedLeftovers) }
}

/// Whether an app Homebrew installed can be uninstalled here (D321): on in development and canary builds, where the Develop menu turns it
/// off and on; off in a release until the owner says it is on.
enum HomebrewUninstallSwitch {
    nonisolated(unsafe) static var override: Bool?

    static var isOn: Bool { override ?? DevFlags.shared.isOn(.homebrewUninstall) }
}

/// The uninstall calls the Apps screen needs; `Engine` in the app, a fake in checks.
protocol UninstallEngine: Sendable {
    func uninstallListApps() async throws -> [FfiInstalledApp]
    /// The names-first listing (sizes 0, each app's kind) and one app's size and last use; the Applications table reads them.
    func uninstallListAppNames() async throws -> [FfiNamedApp]
    func uninstallAppDetails(_ appId: String) async throws -> FfiAppDetails
    func uninstallPreview(_ appId: String, byName: Bool, homebrew: Bool) async throws -> FfiUninstallPreview
    func uninstallExecute(_ previewId: String, itemIds: [String], token: CancellationToken,
                          progress: any ProgressListener) async throws -> FfiUninstallReport
    /// Has Homebrew clear the record of the app the last run moved, when that failed.
    func uninstallRetryHomebrew() async throws -> FfiHomebrewRemoval
}

extension Engine: UninstallEngine {}

/// Fakes that predate the names-first listing list with sizes and have no details; `UninstallState` then keeps the listed size.
extension UninstallEngine {
    func uninstallListAppNames() async throws -> [FfiNamedApp] { try await uninstallListApps().map { FfiNamedApp(app: $0, kind: .other) } }
    func uninstallAppDetails(_ appId: String) async throws -> FfiAppDetails { throw FfiError.Io(detail: "no app details") }
    func uninstallRetryHomebrew() async throws -> FfiHomebrewRemoval { throw FfiError.PreviewInvalid(detail: "nothing to try again") }
}

extension FfiInstalledApp {
    /// The row as the switch has it: on, an app Homebrew installed is not refused by its name and carries its cask; off, it is refused as
    /// before and nothing else knows of the cask.
    var withHomebrewSwitch: FfiInstalledApp {
        var row = self
        if !HomebrewUninstallSwitch.isOn {
            row.homebrew = nil
        } else if LookAppSource.engine(blockedReason) == .homebrew {
            row.blockedReason = nil
        }
        return row
    }
}

extension FfiUninstallOwnership {
    /// Kept unless the person ticks it: their data by the app's identifier, or a folder known only by the app's name.
    var isPersonsData: Bool { self == .data || self == .named }
}

extension FfiItemOutcome {
    /// Nothing is at the item's path any more: it moved, it was already gone, or Finder failed and it is not there.
    var leavesNothing: Bool {
        switch self {
        case .movedToTrash: true
        case .skipped(let reason, _): reason == .missing
        case .failed(_, _, let sourceStillPresent): !sourceStillPresent
        case .notAttempted: false
        }
    }
}

extension FfiUninstallReport {
    /// The run moved the app itself, not only some of its leftovers.
    var bundleMoved: Bool { results.contains { $0.kind == .appBundle && $0.outcome == .movedToTrash } }
}

/// List → review one app → confirm → move to the Trash → per-item report. Swift names IDs, never paths.
/// Opening the screen only lists; nothing previews or moves unless asked, and nothing is replayed.
@MainActor @Observable
final class UninstallState {
    enum Listing: Equatable {
        case idle, loading
        /// A write elsewhere holds core's gate alone; the name says which (`otherOperation`), when known. A scan elsewhere does
        /// not hold the list up (PR9).
        case waiting(String?)
        case loaded([FfiInstalledApp])
        case failed(String)
    }

    enum Phase: Equatable { case closed, reviewing, executing, finished }

    /// What a message offers next: nothing, a fresh review, or a fresh app list.
    enum Recovery: Equatable { case none, reviewAgain, listAgain }

    private(set) var listing: Listing = .idle
    private(set) var phase: Phase = .closed
    /// The app under review; set while the sheet is open.
    private(set) var app: FfiInstalledApp?
    private(set) var preview: FfiUninstallPreview?
    private(set) var previewLoading = false
    private(set) var expiresAt: Date?
    /// How long Rust said the last preview stays valid; the expiry message quotes it.
    @ObservationIgnored private var lifetime: UInt64?
    private(set) var selection: Set<String> = []
    private(set) var message: ActionNotice?
    private(set) var recovery: Recovery = .none
    private(set) var progress: FfiProgress?
    /// Stop was pressed and the run is finishing the item it is on.
    private(set) var stopping = false
    private(set) var report: FfiUninstallReport?
    /// Set when the run's result could not be confirmed (a bridge failure); the shared notice keeps it too.
    private(set) var unknownOutcome: String?
    /// The items the last run was asked to move and those it left alone, for the report.
    private(set) var executedItems: [FfiUninstallItem] = []
    private(set) var unselectedCount = 0
    /// The last run's result for the Apps hero, captured when the run finishes. Closing the sheet keeps it; Done
    /// (`dismissPayoff`) or the next review drops it. Only a copy: nothing in it reaches the review or the run.
    private(set) var payoff: UninstallPayoff? {
        didSet {
            payoffTrash = .offered
            homebrew = payoff?.report?.homebrew
        }
    }
    /// What became of that app's Homebrew record; a retry replaces it.
    private(set) var homebrew: FfiHomebrewRemoval?
    /// The run has moved the app and Homebrew is clearing its record: Stop has nothing left to stop.
    var homebrewRuns: Bool { phase == .executing && progress?.operation == "homebrew" }
    /// Homebrew is being run again for it.
    private(set) var retryingHomebrew = false
    /// What became of Empty Trash on that result.
    private(set) var payoffTrash = ProjectsState.TrashFollowUp.offered
    /// Preview ID shown in the open confirmation; it can be confirmed once.
    private(set) var pendingConfirmation: String?
    /// One listing at a time; `.loading` alone cannot say so, because a retry keeps `.waiting`.
    private var listingInFlight = false
    /// During a quiet refresh the rows still carry the previous listing's IDs.
    private var replacingRows = false
    /// The Applications table shows these rows while details are still being read. `listing` stays
    /// `.loading` until every row has its size, so every other reader (Overview, the menu bar) sees what it saw before.
    private(set) var sizing: [FfiInstalledApp]?
    /// Each listed app's kind, by bundle path, read with the names.
    private(set) var kinds: [String: FfiAppKind] = [:]
    /// Each listed app's size and last use, by bundle path (a path outlives the app ids of one listing), from the names-first
    /// listing. A row whose read failed keeps its listed size and has no entry in `details`; `detailsFailed` names it.
    private(set) var details: [String: FfiAppDetails] = [:]
    private(set) var detailsFailed: Set<String> = []
    @ObservationIgnored private var sizingTask: Task<Void, Never>?
    @ObservationIgnored private var automaticListing: Task<Void, Never>?
    @ObservationIgnored private var previewRequest: UUID?
    @ObservationIgnored private var operation: UUID?
    @ObservationIgnored private var token: CancellationToken?
    @ObservationIgnored private let engine: any UninstallEngine
    @ObservationIgnored private let now: () -> Date
    /// Shared guard and notices for every tracked mutation.
    @ObservationIgnored let actions: ActionState
    /// The write that holds core's operation gate, for the waiting line ("Clean"); nil when unknown. Set by `AppState`.
    @ObservationIgnored var otherOperation: @MainActor () -> String? = { nil }
    /// Another feature's running scan, in the words a held-up control shows ("Clean is scanning"); nil when none. A review's
    /// preview and the move are writes, and core refuses a write while any scan runs (PR10). Set by `AppState`.
    @ObservationIgnored var scanElsewhere: @MainActor () -> String? = { nil }

    init(engine: any UninstallEngine, actions: ActionState, now: @escaping () -> Date = Date.init) {
        self.engine = engine
        self.actions = actions
        self.now = now
    }

    var apps: [FfiInstalledApp] { if case .loaded(let apps) = listing { apps } else { [] } }
    var isWaitingToList: Bool { if case .waiting = listing { true } else { false } }
    /// The list read holds core's Apps scan slot: a first load, a refresh, and a retry that still reads Waiting.
    var isListing: Bool { listingInFlight }
    var isReplacingListing: Bool { listingInFlight || replacingRows }
    var isOpen: Bool { phase != .closed }
    var items: [FfiUninstallItem] { preview?.items ?? [] }
    var selectedItems: [FfiUninstallItem] { items.filter { selection.contains($0.itemId) } }
    var selectedBytes: UInt64 { selectedItems.reduce(0) { $0.saturatingAdd($1.sizeBytes) } }
    var bundle: FfiUninstallItem? { items.first { $0.kind == .appBundle } }

    // MARK: Listing

    /// A consumer can request the initial listing or retry while core reports Busy.
    @discardableResult
    func listIfNeeded() -> Task<Void, Never>? { listing == .idle || isWaitingToList ? list() : nil }

    /// The launch job and the review host join one automatic read, including any retry while core is busy.
    func loadAutomatically(retryAfter delay: Duration = .seconds(1)) -> Task<Void, Never> {
        if let automaticListing { return automaticListing }
        let task = Task { [weak self] in
            defer { self?.automaticListing = nil }
            while let self, !Task.isCancelled {
                await self.listIfNeeded()?.value
                guard self.isWaitingToList, (try? await Task.sleep(for: delay)) != nil else { return }
            }
        }
        automaticListing = task
        return task
    }

    /// Read-only, but core drops any preview when it lists, so it never runs while a review is open.
    /// `keepingRows` reads in the background: a loaded list stays on screen until the new one replaces it, and a failed
    /// read leaves it there. Refresh and Try Again show the loading arc instead.
    @discardableResult
    func list(keepingRows: Bool = false) -> Task<Void, Never>? {
        guard phase == .closed, !isReplacingListing else { return nil }
        let quiet = keepingRows && !apps.isEmpty
        listingInFlight = true
        replacingRows = quiet
        sizingTask?.cancel()
        sizingTask = nil
        sizing = nil
        if !quiet && !isWaitingToList { listing = .loading }
        return Task {
            defer { if quiet { replacingRows = false } }
            let named: [FfiNamedApp]
            do {
                named = try await engine.uninstallListAppNames()
            } catch FfiError.Busy {
                listingInFlight = false
                if !quiet { listing = .waiting(otherOperation()) }
                return
            } catch {
                listingInFlight = false
                if !quiet { listing = .failed(UninstallCopy.listError(error)) }
                return
            }
            let names = named.map(\.app.withHomebrewSwitch)
            let newKinds = Dictionary(named.map { ($0.app.path, $0.kind) }, uniquingKeysWith: { first, _ in first })
            // Core releases the Apps slot after reading names. Reviews can use the new IDs while details arrive.
            listingInFlight = false
            if !quiet {
                listing = .loading
                kinds = newKinds
                details = [:]
                detailsFailed = []
                sizing = names
            }
            let task = Task { await readDetails(of: names, kinds: newKinds, quiet: quiet) }
            sizingTask = task
            await task.value
        }
    }

    /// Four reads at a time. Quiet refreshes publish one complete set, so their old rows keep their figures until then.
    private func readDetails(of names: [FfiInstalledApp], kinds newKinds: [String: FfiAppKind], quiet: Bool) async {
        let engine = engine
        var newDetails: [String: FfiAppDetails] = [:]
        var failures: Set<String> = []
        await withTaskGroup(of: (String, FfiAppDetails?).self) { group in
            var pending = names[...]
            func next() {
                guard let app = pending.popFirst() else { return }
                group.addTask { (app.path, try? await engine.uninstallAppDetails(app.appId)) }
            }
            for _ in 0..<4 { next() }
            while let (path, read) = await group.next() {
                guard !Task.isCancelled else { group.cancelAll(); return }
                if let read {
                    newDetails[path] = read
                    if !quiet { details[path] = read }
                } else {
                    failures.insert(path)
                    if !quiet { detailsFailed.insert(path) }
                }
                next()
            }
        }
        guard !Task.isCancelled else { return }
        let rows = quiet ? names : (sizing ?? [])
        let paths = Set(rows.map(\.path))
        kinds = newKinds.filter { paths.contains($0.key) }
        details = newDetails.filter { paths.contains($0.key) }
        detailsFailed = failures.intersection(paths)
        sizing = nil
        sizingTask = nil
        listing = .loaded(rows.map(sized))
    }

    /// The row with the size and last use its details read; a failed read keeps the listed row.
    private func sized(_ row: FfiInstalledApp) -> FfiInstalledApp {
        guard let read = details[row.path] else { return row }
        var row = row
        row.sizeBytes = read.sizeBytes
        row.lastUsedDays = read.lastUsedAt.map { UInt64(max(0, (now().timeIntervalSince1970 - Double($0)) / 86_400)) }
        return row
    }

    // MARK: Review

    /// Opens the sheet for a listed app and asks Rust for its preview.
    @discardableResult
    func openReview(_ app: FfiInstalledApp) -> Task<Void, Never>? {
        // A background read in flight would drop the preview when it lands (core replaces it on every list).
        let listed = apps.contains(app) || sizing?.contains { $0.appId == app.appId } == true
        guard phase == .closed, !isReplacingListing, listed, app.blockedReason == nil, app.homebrew?.refusal == nil,
              scanElsewhere() == nil else { return nil }
        self.app = app
        phase = .reviewing
        payoff = nil
        clearRun()
        return requestPreview()
    }

    /// A fresh preview for the app under review (Check Again, Review Again, or after a refusal).
    /// `keepingMessage` leaves the reason for the rebuild on screen.
    @discardableResult
    func requestPreview(keepingMessage: Bool = false) -> Task<Void, Never>? {
        guard phase == .reviewing, let app, !previewLoading else { return nil }
        let request = UUID()
        // Expiry counts from the request: a slow answer has less time left, never more.
        let askedAt = now()
        dropPreview()
        if !keepingMessage { setMessage(nil) }
        previewRequest = request
        previewLoading = true
        let engine = engine, byName = NamedLeftoversSwitch.isOn, homebrew = HomebrewUninstallSwitch.isOn
        return Task {
            do {
                let result = try await engine.uninstallPreview(app.appId, byName: byName, homebrew: homebrew)
                guard previewRequest == request, phase == .reviewing else { return }
                previewRequest = nil
                previewLoading = false
                preview = result
                selection = Self.preselected(result)
                expiresAt = askedAt.addingTimeInterval(TimeInterval(result.expiresInSeconds))
                lifetime = result.expiresInSeconds
            } catch {
                guard previewRequest == request, phase == .reviewing else { return }
                previewRequest = nil
                previewLoading = false
                let failure = UninstallCopy.previewError(error)
                // A rebuild after a refusal keeps the refusal: its failure is added, never swapped in.
                let kept = keepingMessage ? message.map { $0.text + " " } ?? "" : ""
                setMessage(ActionNotice(tone: .warning, text: kept + failure.text), failure.listAgain ? .listAgain : .reviewAgain)
            }
        }
    }

    /// The app bundle and rebuilt caches start selected; data and a folder found by name never do, and an item Rust marks
    /// unselectable (shared, unverified, held by a kept path) is never in the selection.
    static func preselected(_ preview: FfiUninstallPreview) -> Set<String> {
        Set(preview.items.filter { $0.selectable && ($0.ownership == .app || $0.ownership == .cache) }.map(\.itemId))
    }

    /// The app bundle is always part of an uninstall, so only selectable leftovers toggle.
    func toggle(_ itemId: String) {
        guard phase == .reviewing, pendingConfirmation == nil,
              let item = items.first(where: { $0.itemId == itemId }), item.selectable, item.kind != .appBundle else { return }
        if selection.remove(itemId) == nil { selection.insert(itemId) }
    }

    /// Why Move is unavailable for the current preview, or nil when it may be offered.
    var moveBlockedReason: String? {
        guard let preview, let app else { return nil }
        if let scan = scanElsewhere() { return ActionCopy.waitsForScan(scan) }
        switch preview.runState {
        case .running: return UninstallCopy.running(app.name)
        case .unknown(let detail): return UninstallCopy.runStateUnknown(app.name, detail: detail)
        case .notRunning: break
        }
        if let cask = preview.homebrew, let refusal = cask.refusal { return UninstallCopy.homebrewRefusal(refusal, app: app.name).title }
        guard let bundle else { return "This review lists no app to move." }
        guard bundle.selectable else { return UninstallCopy.appNotSelectable(bundle) }
        guard selection.contains(bundle.itemId) else { return "Select the app to uninstall it." }
        return nil
    }

    var canMove: Bool {
        phase == .reviewing && preview != nil && !previewLoading && moveBlockedReason == nil && !actions.isRunning
    }

    /// Opens the final confirmation for the current preview, or explains why not.
    func requestMove() -> ConfirmationCopy? {
        guard !actions.isRunning else { setMessage(ActionNotice(tone: .warning, text: UninstallCopy.busy)); return nil }
        guard canMove, let preview, let app else { return nil }
        guard !isExpired else { expire(); return nil }
        pendingConfirmation = preview.previewId
        let chosen = selectedItems
        return UninstallCopy.confirmation(app: app.name, names: chosen.map { ($0.path as NSString).lastPathComponent },
                                          bytes: selectedBytes, dataCount: chosen.filter(\.ownership.isPersonsData).count)
    }

    /// Maps the confirmation once: only a confirmed, still-pending preview executes.
    @discardableResult
    func finishConfirmation(_ confirmed: Bool, previewId: String) -> Task<Void, Never>? {
        guard pendingConfirmation == previewId else { return nil }
        pendingConfirmation = nil
        guard confirmed, phase == .reviewing, let preview, preview.previewId == previewId else { return nil }
        guard !isExpired else { expire(); return nil }
        return execute(preview)
    }

    /// No window could show the confirmation: nothing runs, and the sheet says why.
    func confirmationUnavailable(_ previewId: String) {
        if pendingConfirmation == previewId { pendingConfirmation = nil }
        setMessage(UninstallCopy.confirmationUnavailable)
    }

    /// Stops a run after the current item; the rest are reported as not attempted. `stopping` says the press was heard until the
    /// item under way ends.
    func stop() {
        guard phase == .executing, !stopping else { return }
        stopping = true
        token?.cancel()
    }

    /// Closes the sheet. Nothing closes it mid-run. After a run the app's row goes when its bundle reached the Trash; no
    /// other row changed, so nothing is read again. Only a run whose result is unknown reads the list again, in the
    /// background. The payoff stays for the hero. The Apps screen closes the sheet itself when a run finishes.
    @discardableResult
    func close() -> Task<Void, Never>? {
        guard phase != .executing else { return nil }
        let ran = phase == .finished, closing = app, result = report
        phase = .closed
        app = nil
        dropPreview()
        setMessage(nil)
        clearRun()
        guard ran, let closing else { return nil }
        guard let result else { return list(keepingRows: true) }
        if result.bundleMoved, case .loaded(let current) = listing {
            listing = .loaded(current.filter { $0.appId != closing.appId })
        }
        if result.bundleMoved { sizing = sizing?.filter { $0.appId != closing.appId } }
        return nil
    }

    /// Done on the hero: the payoff goes and the hero shows the installed apps again. Nothing else changes.
    func dismissPayoff() { payoff = nil }

    func noteTrashEmptied() { payoffTrash = .emptied }
    func noteEmptyTrashRefused() { payoffTrash = .refused }
    /// Empty Trash on the Applications sheet emptied the Trash: a result that left nothing on the Mac to explain ends; any other stays.
    func trashEmptiedHere() {
        noteTrashEmptied()
        // The step still open is Homebrew's.
        if let homebrew, homebrew.outcome != .removed { return }
        if let payoff, payoff.leftBytes == 0, payoff.figures?.notMoved.count == 0 { dismissPayoff() }
    }

    private var isExpired: Bool { expiresAt.map { now() >= $0 } ?? false }

    private func expire() {
        dropPreview()
        setMessage(ActionNotice(tone: .warning, text: UninstallCopy.expired(after: lifetime)), .reviewAgain)
    }

    // MARK: Execute

    private func execute(_ preview: FfiUninstallPreview) -> Task<Void, Never>? {
        guard let app else { return nil }
        let chosen = selectedItems
        let summary = UninstallCopy.summary(app: app.name, count: chosen.count, bytes: selectedBytes)
        let marker = UUID()
        guard actions.beginTracked(marker, summary: summary) else {
            setMessage(ActionNotice(tone: .warning, text: actions.notice?.text ?? UninstallCopy.busy))
            return nil
        }
        let id = UUID(), token = CancellationToken()
        operation = id
        self.token = token
        phase = .executing
        stopping = false
        progress = nil
        setMessage(nil)
        executedItems = chosen
        unselectedCount = preview.items.count - chosen.count
        let relay = ProgressRelay { update in Task { @MainActor [weak self] in self?.receive(update, for: id) } }
        let engine = engine
        return Task {
            defer {
                actions.endTracked(marker)
                operation = nil
                self.token = nil
                progress = nil
                stopping = false
            }
            do {
                let result = try await engine.uninstallExecute(preview.previewId, itemIds: chosen.map(\.itemId), token: token, progress: relay)
                report = result
                payoff = UninstallPayoff(app: app, report: result, items: preview.items, chosen: chosen, unknownDetail: nil)
                actions.onRemoved(BoardRemoval(tile: BoardApps.applicationsID, moved: result.bytesMovedToTrash))
                phase = .finished
            } catch let error as FfiError {
                refused(error)
            } catch {
                // A Rust panic or bridge failure: items may or may not have moved. Never retried.
                actions.post(UninstallCopy.unknownOutcome(summary))
                unknownOutcome = UninstallCopy.unknownDetail
                payoff = UninstallPayoff(app: app, report: nil, items: preview.items, chosen: chosen, unknownDetail: UninstallCopy.unknownDetail)
                phase = .finished
            }
        }
    }

    /// `Try Again` on a result whose app is in the Trash and still on Homebrew's list.
    @discardableResult
    func retryHomebrew() -> Task<Void, Never>? {
        guard phase == .closed, !retryingHomebrew, let payoff, let homebrew, homebrew.outcome != .removed else { return nil }
        if let scan = scanElsewhere() {
            actions.post(ActionNotice(tone: .warning, text: ActionCopy.waitsForScan(scan)))
            return nil
        }
        let marker = UUID(), summary = UninstallCopy.homebrewSummary(payoff.appName), run = payoff.id
        guard actions.beginTracked(marker, summary: summary) else { return nil }
        retryingHomebrew = true
        let engine = engine
        return Task {
            defer {
                actions.endTracked(marker)
                retryingHomebrew = false
            }
            do {
                let result = try await engine.uninstallRetryHomebrew()
                if self.payoff?.id == run { self.homebrew = result }
            } catch {
                actions.post(ActionNotice(tone: .warning, text: UninstallCopy.homebrewRetryFailed(payoff.appName, error)))
            }
        }
    }

    /// Execution was refused before anything moved. Refusals Rust raises before spending the preview keep
    /// it and the selection; the rest spent or dropped it, so a fresh read-only preview replaces it.
    private func refused(_ error: FfiError) {
        phase = .reviewing
        executedItems = []
        setMessage(ActionNotice(tone: .warning, text: UninstallCopy.executeError(error)))
        switch error {
        case .Busy, .InvalidInput, .UntrustedHome, .ProtectionUnavailable: break
        default: requestPreview(keepingMessage: true)
        }
    }

    private func receive(_ update: FfiProgress, for id: UUID) {
        guard operation == id else { return }
        if let current = progress, update.completed < current.completed { return }
        progress = update
    }

    // MARK: Helpers

    private func setMessage(_ notice: ActionNotice?, _ next: Recovery = .none) {
        message = notice
        recovery = notice == nil ? .none : next
    }

    /// Drops the preview, its selection, an open confirmation and any request in flight.
    private func dropPreview() {
        preview = nil
        selection = []
        expiresAt = nil
        pendingConfirmation = nil
        previewRequest = nil
        previewLoading = false
    }

    private func clearRun() {
        report = nil
        unknownOutcome = nil
        executedItems = []
        unselectedCount = 0
        progress = nil
    }
}

/// What one finished run leaves for the Apps hero and its Show Details: names, sizes and outcomes only. It is a value
/// with no IDs that could be confirmed again and no reference to the state, so reading it never reaches the review,
/// the run, consent, the shared action state or the in-flight markers.
struct UninstallPayoff: Equatable, Identifiable {
    /// A new run is a new payoff, so the hero counts up again.
    let id = UUID()
    let appName: String
    let appPath: String
    /// `nil` when the result could not be confirmed; then there is no moved amount.
    let report: FfiUninstallReport?
    let figures: HeroFigures.Uninstall?
    /// The person's data in the review that was not asked to move: unticked, or held by an Always keep rule. Empty while
    /// `NamedLeftoversSwitch` is off, and `leftBytes` is then 0.
    let left: [Left]
    /// The person's data that is still on the Mac: `left`, and what was asked to move, did not, and is still in its place.
    let leftBytes: UInt64
    /// Items of the review that were not asked to move.
    let unselectedCount: Int
    let unknownDetail: String?

    struct Left: Equatable, Identifiable {
        let path: String
        let sizeBytes: UInt64
        /// Why it stayed, in the words of the review's own row.
        let status: String
        var id: String { path }
    }

    init(app: FfiInstalledApp, report: FfiUninstallReport?, items: [FfiUninstallItem], chosen: [FfiUninstallItem],
         unknownDetail: String?) {
        let ids = Set(chosen.map(\.itemId))
        appName = app.name
        appPath = app.path
        self.report = report
        figures = report.map { HeroFigures.Uninstall($0, items: items, chosen: ids) }
        let unselected = items.filter { !ids.contains($0.itemId) }
        unselectedCount = unselected.count
        let data = NamedLeftoversSwitch.isOn ? items.filter(\.ownership.isPersonsData) : []
        left = data.filter { !ids.contains($0.itemId) }.map {
            Left(path: $0.path, sizeBytes: $0.sizeBytes, status: $0.heldBy.map(CleanCopy.protectionPill) ?? "Not selected")
        }
        let gone = Set((report?.results ?? []).filter(\.outcome.leavesNothing).map(\.itemId))
        leftBytes = data.filter { !gone.contains($0.itemId) }.reduce(0) { $0.saturatingAdd($1.sizeBytes) }
        self.unknownDetail = unknownDetail
    }
}

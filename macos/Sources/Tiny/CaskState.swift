import Foundation
import Observation

/// Homebrew status → the curated list or the outdated list → review one install or one batch of updates → run → report.
/// Swift names cask tokens, never paths, and runs no `brew`: the engine does, behind a core preview that is used once and expires.
/// Opening a screen only reads; nothing previews or runs unless asked, and nothing is replayed at launch.
@MainActor @Observable
final class CaskState {
    enum Listing<Item: Equatable & Sendable>: Equatable {
        case idle, loading
        case loaded([Item])
        case failed(String)

        var items: [Item] { if case .loaded(let items) = self { items } else { [] } }
    }

    /// What the open sheet is about: one app to install, or a batch of tokens to update.
    enum Subject: Equatable { case install(CaskApp), updates([String]) }

    /// One sheet at a time, so an install and an update can never overlap. The preview sits in `installPreview` or
    /// `updatePreview`: it is nil while it loads or after it failed (see `message`).
    enum Flow: Equatable {
        case idle
        case reviewing(Subject)
        case executing(Subject, CaskStage)
        case finished(Subject, CaskRunReport)
    }

    /// What a message offers next: nothing, a fresh review, or a fresh list.
    enum Recovery: Equatable { case none, reviewAgain, listAgain }

    /// Nil until the first list load asks. Every load asks again, so Check Again is just a reload.
    private(set) var homebrew: HomebrewStatus?
    private(set) var catalogue: Listing<CaskApp> = .idle
    private(set) var outdated: Listing<CaskUpdate> = .idle
    private(set) var flow: Flow = .idle
    /// The cask `brew` is on while a run executes (a batch runs one at a time), nil outside a run and until the first report.
    private(set) var currentToken: String?
    private(set) var installPreview: CaskInstallPreview?
    private(set) var updatePreview: CaskUpdatePreview?
    private(set) var previewLoading = false
    private(set) var expiresAt: Date?
    /// The update tokens ticked in the review.
    private(set) var selection: Set<String> = []
    private(set) var message: ActionNotice?
    private(set) var recovery: Recovery = .none
    /// How long the core said the last preview stays valid; the expiry message quotes it.
    @ObservationIgnored private var lifetime: UInt64?
    @ObservationIgnored private var previewRequest: UUID?
    @ObservationIgnored private var operation: UUID?
    @ObservationIgnored private var run: Task<Void, Never>?
    /// Preview calls the engine has not answered yet. Closing a review drops its answer, not the call: core holds its gate until `brew`
    /// answers, so a scan started before then would be refused as busy.
    private(set) var previewCalls = 0
    @ObservationIgnored private var previewCall: Task<Void, Never>?
    /// Stop was pressed during a run: core lets the cask it is installing finish and starts no other (status-display SR5).
    private(set) var stopping = false
    /// The background check's `brew update` runs (UP2). It holds core's cask slot, so the lists
    /// and a review wait for it; nothing cancels it.
    private(set) var refreshing = false
    @ObservationIgnored private let engine: any CaskEngine
    @ObservationIgnored private let now: () -> Date
    /// Shared guard and notices for every tracked mutation.
    @ObservationIgnored let actions: ActionState
    /// Another feature's running scan, in the words a held-up control shows ("Clean is scanning"); nil when none. A preview and
    /// a run are writes, and core refuses a write while any scan runs. Set by `AppState`.
    @ObservationIgnored var scanElsewhere: @MainActor () -> String? = { nil }
    /// Told when a run ends with a report, so the Installed list can be read again (UP3). Set by `AppState` behind the app updates switch.
    @ObservationIgnored var onRunFinished: @MainActor (CaskRunReport) -> Void = { _ in }

    init(engine: any CaskEngine, actions: ActionState, now: @escaping () -> Date = Date.init) {
        self.engine = engine
        self.actions = actions
        self.now = now
    }

    var apps: [CaskApp] { catalogue.items }
    var updates: [CaskUpdate] { outdated.items }
    var isOpen: Bool { flow != .idle }
    /// A review or a run is open. A finished run waiting for Done is not: its preview is spent and nothing can run from it.
    var holdsReview: Bool {
        switch flow {
        case .reviewing, .executing: true
        case .idle, .finished: false
        }
    }
    var isExecuting: Bool { stage != nil }
    /// A preview or a run holds core's gate, a preview whose review was closed included.
    var holdsGate: Bool { isExecuting || previewLoading || previewCalls > 0 }
    /// A list read, or the background refresh, holds core's cask scan slot.
    var isLoadingLists: Bool { catalogue == .loading || outdated == .loading || refreshing }
    /// Why a review cannot open now, in the words a held-up control shows; nil when it can.
    var waitReason: String? { refreshing ? CaskStateCopy.refreshing : scanElsewhere() }
    var subject: Subject? {
        switch flow {
        case .idle: nil
        case .reviewing(let subject), .executing(let subject, _), .finished(let subject, _): subject
        }
    }
    var installApp: CaskApp? { if case .install(let app)? = subject { app } else { nil } }
    var stage: CaskStage? { if case .executing(_, let stage) = flow { stage } else { nil } }
    var report: CaskRunReport? { if case .finished(_, let report) = flow { report } else { nil } }

    // MARK: Lists

    @discardableResult
    func loadCatalogueIfNeeded() -> Task<Void, Never>? { catalogue == .idle && homebrew != .missing ? loadCatalogue() : nil }

    @discardableResult
    func loadOutdatedIfNeeded() -> Task<Void, Never>? { outdated == .idle && homebrew != .missing ? loadOutdated() : nil }

    /// Read-only, but never while a sheet is open: the lists change under it when a run finishes, and `close()` reloads them.
    @discardableResult
    func loadCatalogue() -> Task<Void, Never>? {
        guard flow == .idle, catalogue != .loading, !refreshing else { return nil }
        catalogue = .loading
        let engine = engine
        return Task {
            guard await hasHomebrew(engine) else { catalogue = .idle; return }
            do {
                catalogue = .loaded(try await engine.catalogue())
            } catch {
                catalogue = .failed(CaskStateCopy.listError(error))
            }
        }
    }

    /// During the background refresh it starts nothing: the job reads the list itself once the refresh ends (UP4). `quietBusy`
    /// is the background's read: when another operation holds core's gate it keeps the list it had, so contention is never shown as
    /// a failure (UP2).
    @discardableResult
    func loadOutdated(quietBusy: Bool = false) -> Task<Void, Never>? {
        guard flow == .idle, outdated != .loading, !refreshing else { return nil }
        let previous = outdated
        outdated = .loading
        let engine = engine
        return Task {
            guard await hasHomebrew(engine) else { outdated = .idle; return }
            do {
                outdated = .loaded(try await engine.outdated())
            } catch CaskEngineError.busy where quietBusy {
                outdated = previous
            } catch {
                outdated = .failed(CaskStateCopy.listError(error))
            }
        }
    }

    /// Asks whether the Mac has Homebrew and keeps the answer, for the background check (UP6).
    func checkHomebrew() async -> HomebrewStatus {
        let status = await engine.homebrewStatus()
        homebrew = status
        return status
    }

    /// `brew update` for the background check (UP2). Nil when it cannot start now (a review or run is open, a list is loading, no
    /// Homebrew, or it already runs): that attempt does not count. A bridge failure counts as `ended`.
    @discardableResult
    func refreshIndex() -> Task<IndexRefreshOutcome, Never>? {
        guard !holdsReview, !isLoadingLists, homebrew == .present else { return nil }
        refreshing = true
        let engine = engine
        return Task {
            defer { refreshing = false }
            return (try? await engine.refreshIndex()) ?? .ended
        }
    }

    private func hasHomebrew(_ engine: any CaskEngine) async -> Bool {
        let status = await engine.homebrewStatus()
        homebrew = status
        return status == .present
    }

    // MARK: Review

    /// Opens the sheet for an app the Mac does not have yet and asks the core for its preview.
    @discardableResult
    func openInstall(_ app: CaskApp) -> Task<Void, Never>? {
        guard flow == .idle, homebrew == .present, app.availability == .available, !app.hasStaleHomebrewRecord, apps.contains(app),
              waitReason == nil else { return nil }
        flow = .reviewing(.install(app))
        return requestPreview()
    }

    /// Opens the sheet for these listed tokens (Update All passes every one). A running app, one the core would refuse and one whose
    /// app TinySift could not find start unticked; the last two can still be ticked.
    @discardableResult
    func openUpdate(_ tokens: [String]) -> Task<Void, Never>? {
        let listed = Set(updates.map(\.id))
        guard flow == .idle, homebrew == .present, !tokens.isEmpty, tokens.allSatisfy(listed.contains), waitReason == nil else { return nil }
        flow = .reviewing(.updates(tokens))
        return requestPreview()
    }

    /// A fresh preview for the open review (Check Again, Review Again).
    /// An update review that is still on screen keeps the person's ticks: an app they unticked stays unticked, and one they ticked
    /// stays ticked once it may be (it was running and has quit). An expired review has no ticks left to keep and starts as a first one.
    @discardableResult
    func reviewAgain() -> Task<Void, Never>? { requestPreview(keepingTicks: true) }

    /// `keepingMessage` leaves the reason for the rebuild on screen. `keepingTicks`: the new review starts from the ticks of the one
    /// it replaces, less what may no longer be ticked, in place of every app that may be.
    @discardableResult
    private func requestPreview(keepingMessage: Bool = false, keepingTicks: Bool = false) -> Task<Void, Never>? {
        guard case .reviewing(let subject) = flow, !previewLoading else { return nil }
        let ticked = keepingTicks && updatePreview != nil ? selection : nil
        let request = UUID()
        // Expiry counts from the request: a slow answer has less time left, never more.
        let askedAt = now()
        dropPreview()
        if !keepingMessage { setMessage(nil) }
        previewRequest = request
        previewLoading = true
        let engine = engine
        // One at a time in core: a closed review's call ends first, and one closed while it waited is never sent.
        let earlier = previewCall
        previewCalls += 1
        let task = Task {
            defer { previewCalls -= 1 }
            await earlier?.value
            guard previewRequest == request else { return }
            do {
                switch subject {
                case .install(let app):
                    let result = try await engine.installPreview(app)
                    guard settle(request) else { return }
                    installPreview = result
                    arm(seconds: result.lifetime, askedAt: askedAt)
                case .updates(let tokens):
                    let result = try await engine.updatePreview(tokens)
                    guard settle(request) else { return }
                    updatePreview = result
                    // A first review ticks every app that may start. Kept ticks stay on every app that may run: an app whose bundle is
                    // gone starts unticked but may be ticked, so a tick the person gave it is kept too.
                    let mayRun = result.updates.filter { !$0.isRunning && $0.refusal == nil }
                    selection = ticked.map { Set(mayRun.map(\.id)).intersection($0) } ?? Set(mayRun.filter { !$0.appMissing }.map(\.id))
                    arm(seconds: result.lifetime, askedAt: askedAt)
                }
            } catch {
                guard settle(request) else { return }
                let failure = CaskStateCopy.previewError(error)
                // A rebuild after a refusal keeps the refusal: its failure is added, never swapped in.
                let kept = keepingMessage ? message.map { $0.text + " " } ?? "" : ""
                setMessage(ActionNotice(tone: .warning, text: kept + failure.text), failure.listAgain ? .listAgain : .reviewAgain)
            }
        }
        previewCall = task
        return task
    }

    /// True only for the newest request while its review is still open; a late answer after Close is dropped.
    private func settle(_ request: UUID) -> Bool {
        guard previewRequest == request, case .reviewing = flow else { return false }
        previewRequest = nil
        previewLoading = false
        return true
    }

    private func arm(seconds: UInt64, askedAt: Date) {
        expiresAt = askedAt.addingTimeInterval(TimeInterval(seconds))
        lifetime = seconds
    }

    /// Ticks one app of an update review.
    func toggle(_ token: String) {
        guard case .reviewing(.updates) = flow, let preview = updatePreview, preview.updates.contains(where: { $0.id == token }) else { return }
        if selection.remove(token) == nil { selection.insert(token) }
    }

    // MARK: Run

    /// Why the forward button is unavailable for the current install preview, or nil when it may be offered. The password case
    /// has Swift's own words (they name the command to run in Terminal); any other refusal keeps the core's.
    var installBlockedReason: String? {
        guard let preview = installPreview else { return nil }
        if let scan = scanElsewhere() { return ActionCopy.waitsForScan(scan) }
        if preview.needsAdministrator { return CaskStateCopy.needsAdministrator(preview.app.name, command: preview.command) }
        return preview.refusal.map { CaskStateCopy.refusal($0) }
    }

    /// Why Update is unavailable: a ticked app the core would refuse, a ticked app that is running (core cannot replace it,
    /// and Swift has no quit target for a token), or nothing ticked.
    var updateBlockedReason: String? {
        guard let preview = updatePreview else { return nil }
        if let scan = scanElsewhere() { return ActionCopy.waitsForScan(scan) }
        let ticked = preview.updates.filter { selection.contains($0.id) }
        for update in ticked {
            if let refusal = update.refusal { return CaskStateCopy.refusal(refusal, named: update.name) }
        }
        let running = ticked.filter(\.isRunning)
        if !running.isEmpty { return CaskStateCopy.quitFirst(running.map(\.name)) }
        return selection.isEmpty ? CaskStateCopy.nothingTicked : nil
    }

    /// `updateBlockedReason` is a ticked app still running: quitting it is the fix, and a fresh review is what sees it gone.
    var updateBlockedByRunning: Bool {
        guard let preview = updatePreview, scanElsewhere() == nil else { return false }
        let ticked = preview.updates.filter { selection.contains($0.id) }
        return !ticked.contains { $0.refusal != nil } && ticked.contains(where: \.isRunning)
    }

    var canInstall: Bool {
        guard case .reviewing(.install) = flow else { return false }
        return installPreview != nil && !previewLoading && installBlockedReason == nil && !actions.isRunning
    }

    var canUpdate: Bool {
        guard case .reviewing(.updates) = flow else { return false }
        return updatePreview != nil && !previewLoading && updateBlockedReason == nil && !actions.isRunning
    }

    /// The sheet's forward button, the only one: there is no second alert. The preview runs once.
    @discardableResult
    func install() -> Task<Void, Never>? {
        guard case .reviewing(.install(let app)) = flow, let preview = installPreview, !previewLoading else { return nil }
        if let reason = installBlockedReason { setMessage(ActionNotice(tone: .warning, text: reason)); return nil }
        guard !isExpired else { expire(); return nil }
        return execute(.install(app), tokens: [app.id], summary: CaskStateCopy.installSummary(app.name)) { engine, progress in
            try await engine.installExecute(preview.previewId, token: app.id, progress: progress)
        }
    }

    @discardableResult
    func update() -> Task<Void, Never>? {
        guard case .reviewing(let subject) = flow, case .updates = subject, let preview = updatePreview, !previewLoading else { return nil }
        if let reason = updateBlockedReason { setMessage(ActionNotice(tone: .warning, text: reason)); return nil }
        guard !isExpired else { expire(); return nil }
        let tokens = preview.updates.filter { selection.contains($0.id) }.map(\.id)
        return execute(subject, tokens: tokens, summary: CaskStateCopy.updateSummary(tokens)) { engine, progress in
            try await engine.updateExecute(preview.previewId, tokens: tokens, progress: progress)
        }
    }

    /// Stops a run: Task cancellation, which the engine turns into the FFI cancellation token. A cask still downloading stops;
    /// one `brew` is installing finishes first (core's `cask.rs`, Cancel), and the casks after it are not attempted.
    func cancel() {
        guard isExecuting, !stopping else { return }
        stopping = true
        run?.cancel()
    }

    /// Closes the sheet. Nothing closes it mid-run. After a run the list it changed is read again.
    @discardableResult
    func close() -> Task<Void, Never>? {
        guard !isExecuting else { return nil }
        let ran = report != nil
        let closing = subject
        flow = .idle
        dropPreview()
        setMessage(nil)
        guard ran, let closing else { return nil }
        if case .install = closing { return loadCatalogue() }
        return loadOutdated()
    }

    private var isExpired: Bool { expiresAt.map { now() >= $0 } ?? false }

    private func expire() {
        dropPreview()
        setMessage(ActionNotice(tone: .warning, text: CaskStateCopy.expired(after: lifetime)), .reviewAgain)
    }

    /// Claims the shared guard and its marker, then runs `call` once. Progress arrives through an `AsyncStream`, so it
    /// reaches the main actor in the order the engine sent it, and every report is drained before the run concludes.
    private func execute(
        _ subject: Subject, tokens: [String], summary: String,
        call: @escaping @Sendable (any CaskEngine, @escaping @Sendable (CaskProgress) -> Void) async throws -> CaskRunReport
    ) -> Task<Void, Never>? {
        let marker = UUID()
        guard actions.beginTracked(marker, summary: summary) else {
            setMessage(ActionNotice(tone: .warning, text: actions.notice?.text ?? CaskStateCopy.busy))
            return nil
        }
        let id = UUID()
        operation = id
        flow = .executing(subject, .working)
        currentToken = nil
        stopping = false
        setMessage(nil)
        let (reports, relay) = AsyncStream.makeStream(of: CaskProgress.self)
        let engine = engine
        let task = Task {
            let watcher = Task { for await progress in reports { receive(progress, for: id) } }
            let outcome: Result<CaskRunReport, any Error>
            do {
                outcome = .success(try await call(engine, { relay.yield($0) }))
            } catch {
                outcome = .failure(error)
            }
            relay.finish()
            await watcher.value
            actions.endTracked(marker)
            operation = nil
            run = nil
            conclude(outcome, subject: subject, tokens: tokens, summary: summary)
        }
        run = task
        return task
    }

    private func conclude(_ outcome: Result<CaskRunReport, any Error>, subject: Subject, tokens: [String], summary: String) {
        currentToken = nil
        stopping = false
        let installing: Bool = if case .install = subject { true } else { false }
        switch outcome {
        case .success(let report):
            flow = .finished(subject, report)
            onRunFinished(report)
        case .failure(is CancellationError):
            flow = .finished(subject, CaskRunReport(done: [], failed: CaskStateCopy.stopped(tokens, installing: installing), skipped: []))
        case .failure(let error as CaskEngineError):
            refused(error, subject: subject)
        case .failure:
            // A bridge failure: `brew` may or may not have run. Never retried.
            actions.post(CaskStateCopy.unknownOutcome(summary))
            flow = .finished(subject, CaskRunReport(done: [], failed: CaskStateCopy.unconfirmed(tokens, installing: installing), skipped: []))
        }
    }

    /// The run was refused before anything ran. A refusal the core raises before spending the preview keeps it and the
    /// ticks; the rest spent or dropped it, so a fresh read-only preview replaces it.
    private func refused(_ error: CaskEngineError, subject: Subject) {
        flow = .reviewing(subject)
        setMessage(ActionNotice(tone: .warning, text: CaskStateCopy.executeError(error)))
        if error != .busy { requestPreview(keepingMessage: true) }
    }

    private func receive(_ progress: CaskProgress, for id: UUID) {
        guard operation == id, case .executing(let subject, _) = flow else { return }
        currentToken = progress.token
        flow = .executing(subject, progress.stage)
    }

    // MARK: Helpers

    private func setMessage(_ notice: ActionNotice?, _ next: Recovery = .none) {
        message = notice
        recovery = notice == nil ? .none : next
    }

    /// Drops the previews, their ticks and any request in flight; the open sheet stays.
    private func dropPreview() {
        installPreview = nil
        updatePreview = nil
        selection = []
        expiresAt = nil
        previewRequest = nil
        previewLoading = false
    }
}

import Foundation

/// Scripted Homebrew engine for checks; it never runs `brew`, never installs or updates anything, and never touches the filesystem.
actor FakeCaskEngine: CaskEngine {
    struct Execution: Equatable, Sendable {
        let previewId: String
        let tokens: [String]
    }

    /// Calls in the order Swift made them, e.g. ["homebrew", "catalogue", "installPreview", "installExecute"].
    private(set) var calls: [String] = []
    private(set) var executions: [Execution] = []
    private(set) var markersDuringExecute: [String] = []
    private(set) var cancelled = false
    private var status = HomebrewStatus.present
    private var apps = CaskTests.apps()
    private var updates = CaskTests.updates()
    private var listError: (any Error)?
    private var previewError: (any Error)?
    private var executeError: (any Error)?
    private var panics = false
    private var administrator = false
    private var refusal: CaskRefusal?
    private var nextReport: CaskRunReport?
    private var previewCalls = 0
    private var holdingExecute = false
    private var heldExecute: CheckedContinuation<CaskRunReport, any Error>?
    private var holdingPreview = false
    private var heldPreview: CheckedContinuation<Void, Never>?
    private var progressSink: (@Sendable (CaskProgress) -> Void)?
    private var refreshOutcome = IndexRefreshOutcome.refreshed
    private var holdingRefresh = false
    private var heldRefresh: CheckedContinuation<Void, Never>?
    private let marker: InFlightMarker

    init(marker: InFlightMarker) { self.marker = marker }

    var executeCount: Int { executions.count }
    var previewCount: Int { previewCalls }
    var heldCount: Int { heldExecute == nil ? 0 : 1 }
    var heldPreviewCount: Int { heldPreview == nil ? 0 : 1 }

    func useStatus(_ status: HomebrewStatus) { self.status = status }
    func useUpdates(_ updates: [CaskUpdate]) { self.updates = updates }
    func useApps(_ apps: [CaskApp]) { self.apps = apps }
    func failList(with error: (any Error)?) { listError = error }
    func failPreview(with error: (any Error)?) { previewError = error }
    func failExecute(with error: (any Error)?) { executeError = error }
    func panicExecute() { panics = true }
    func requireAdministrator() { administrator = true }
    func refuseInstall(with refusal: CaskRefusal?) { self.refusal = refusal }
    func useReport(_ report: CaskRunReport) { nextReport = report }
    func holdExecute() { holdingExecute = true }
    func holdPreview() { holdingPreview = true }
    func useRefresh(_ outcome: IndexRefreshOutcome) { refreshOutcome = outcome }
    func holdRefresh() { holdingRefresh = true }
    var heldRefreshCount: Int { heldRefresh == nil ? 0 : 1 }
    func releaseRefresh() {
        holdingRefresh = false
        heldRefresh?.resume()
        heldRefresh = nil
    }
    /// Sends a stage to the state while a run is held, as `brew` output lines would arrive. `token` defaults to the run's first.
    func emit(_ stage: CaskStage, token: String? = nil) {
        let tokens = executions.last?.tokens ?? []
        let current = token ?? tokens.first ?? ""
        progressSink?(CaskProgress(token: current, stage: stage, position: tokens.firstIndex(of: current) ?? 0, total: max(tokens.count, 1)))
    }
    func release(report: CaskRunReport) {
        holdingExecute = false
        heldExecute?.resume(returning: report)
        heldExecute = nil
    }
    func releasePreview() {
        holdingPreview = false
        heldPreview?.resume()
        heldPreview = nil
    }

    func homebrewStatus() async -> HomebrewStatus {
        calls.append("homebrew")
        return status
    }

    func catalogue() async throws -> [CaskApp] {
        calls.append("catalogue")
        if let listError { throw listError }
        return apps
    }

    func outdated() async throws -> [CaskUpdate] {
        calls.append("outdated")
        if let listError { throw listError }
        return updates
    }

    func refreshIndex() async throws -> IndexRefreshOutcome {
        calls.append("refresh")
        if holdingRefresh { await withCheckedContinuation { heldRefresh = $0 } }
        return refreshOutcome
    }

    func installPreview(_ app: CaskApp) async throws -> CaskInstallPreview {
        calls.append("installPreview")
        previewCalls += 1
        let id = "ip\(previewCalls)", failure = previewError
        if holdingPreview { await withCheckedContinuation { heldPreview = $0 } }
        if let failure { throw failure }
        guard let known = apps.first(where: { $0.id == app.id }) else { throw CaskEngineError.previewInvalid }
        return CaskInstallPreview(previewId: id, app: known, version: "1.2.0", downloadHost: "github.com",
                                  command: "brew install --cask \(app.id)", needsAdministrator: administrator, lifetime: 900, refusal: refusal)
    }

    func updatePreview(_ tokens: [String]) async throws -> CaskUpdatePreview {
        calls.append("updatePreview")
        previewCalls += 1
        let id = "up\(previewCalls)", failure = previewError
        if holdingPreview { await withCheckedContinuation { heldPreview = $0 } }
        if let failure { throw failure }
        return CaskUpdatePreview(previewId: id, updates: updates.filter { tokens.contains($0.id) }, lifetime: 900)
    }

    func installExecute(_ previewId: String, token: String, progress: @escaping @Sendable (CaskProgress) -> Void) async throws -> CaskRunReport {
        try await run("installExecute", previewId: previewId, tokens: [token], progress: progress)
    }

    func updateExecute(_ previewId: String, tokens: [String], progress: @escaping @Sendable (CaskProgress) -> Void) async throws -> CaskRunReport {
        try await run("updateExecute", previewId: previewId, tokens: tokens, progress: progress)
    }

    private func run(_ call: String, previewId: String, tokens: [String],
                     progress: @escaping @Sendable (CaskProgress) -> Void) async throws -> CaskRunReport {
        calls.append(call)
        executions.append(Execution(previewId: previewId, tokens: tokens))
        markersDuringExecute += marker.pending.map(\.summary)
        progressSink = progress
        if panics { throw NSError(domain: "bridge", code: 1) }
        if let executeError { throw executeError }
        if holdingExecute { return try await park() }
        return nextReport ?? CaskRunReport(done: tokens, failed: [], skipped: [])
    }

    /// Waits until released; Task cancellation wakes it with `CancellationError`, as a real run's cancelled token would.
    private func park() async throws -> CaskRunReport {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { held in heldExecute = held }
        } onCancel: {
            Task { await self.cancelHeld() }
        }
    }

    private func cancelHeld() {
        cancelled = true
        heldExecute?.resume(throwing: CancellationError())
        heldExecute = nil
    }
}

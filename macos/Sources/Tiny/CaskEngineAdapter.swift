import Foundation
import TinyEngine

/// Hands the core's progress records to a closure. Rust calls it on the thread that runs `brew`.
private final class CaskProgressRelay: CaskProgressListener {
    private let deliver: @Sendable (FfiCaskProgress) -> Void
    init(_ deliver: @escaping @Sendable (FfiCaskProgress) -> Void) { self.deliver = deliver }
    func onProgress(progress: FfiCaskProgress) { deliver(progress) }
}

/// The Homebrew calls the Apps screen needs, over the FFI session. Every method is `nonisolated`: none of them may queue
/// behind the sampling on the `Engine` actor. The mapping and the error rules live in `CaskMapping`.
///
/// A run the core refuses before it starts leaves its preview unspent, while `CaskState` treats any refusal but `busy`
/// as needing a fresh review. That is compatible: the new preview replaces the unspent one in the core, and the review
/// shows what changed (an app was opened).
extension Engine: CaskEngine {
    nonisolated func homebrewStatus() async -> HomebrewStatus {
        CaskMapping.status(await caskHomebrewStatus())
    }

    nonisolated func catalogue() async throws -> [CaskApp] {
        try await CaskMapping.translated { CaskMapping.catalogue(try await caskCatalogue()) }
    }

    nonisolated func installPreview(_ app: CaskApp) async throws -> CaskInstallPreview {
        try await CaskMapping.translated { try CaskMapping.installPreview(try await caskInstallPreview(app.id), app: app) }
    }

    nonisolated func installExecute(_ previewId: String, token: String, progress: @escaping @Sendable (CaskProgress) -> Void) async throws -> CaskRunReport {
        try await runCasks(previewId, tokens: [token], progress: progress)
    }

    nonisolated func outdated() async throws -> [CaskUpdate] {
        try await CaskMapping.translated { CaskMapping.outdated(try await caskOutdated()) }
    }

    nonisolated func refreshIndex() async throws -> IndexRefreshOutcome {
        try await CaskMapping.translated { CaskMapping.refresh(try await caskRefreshIndex()) }
    }

    nonisolated func updatePreview(_ tokens: [String]) async throws -> CaskUpdatePreview {
        try await CaskMapping.translated { try CaskMapping.updatePreview(try await caskUpdatePreview(tokens)) }
    }

    nonisolated func updateExecute(_ previewId: String, tokens: [String], progress: @escaping @Sendable (CaskProgress) -> Void) async throws -> CaskRunReport {
        try await runCasks(previewId, tokens: tokens, progress: progress)
    }

    /// Cancelling the calling task cancels the core's token, which stops `brew` and leaves the later casks unattempted.
    private nonisolated func runCasks(_ previewId: String, tokens: [String], progress: @escaping @Sendable (CaskProgress) -> Void) async throws -> CaskRunReport {
        let cancel = CancellationToken()
        let relay = CaskProgressRelay { progress(CaskMapping.progress($0)) }
        return try await CaskMapping.translated {
            try await withTaskCancellationHandler {
                CaskMapping.report(try await caskExecute(previewId, tokens: tokens, token: cancel, progress: relay))
            } onCancel: {
                cancel.cancel()
            }
        }
    }
}

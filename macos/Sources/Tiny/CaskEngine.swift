import Foundation

/// The Homebrew calls the Apps screen needs; an adapter over the core FFI in the app, a fake in checks. Swift names cask
/// tokens, never paths, and runs no `brew` itself. Cancellation is Swift Task cancellation: a cancelled run throws
/// `CancellationError`, or returns the report so far with the cask it stopped in `failed` and the ones it did not reach
/// in `skipped`.
protocol CaskEngine: Sendable {
    func homebrewStatus() async -> HomebrewStatus
    /// The curated list, with `availability` already set from what the Mac has.
    func catalogue() async throws -> [CaskApp]
    /// Takes the whole app, not its token: the preview wraps it, and the core's record does not carry its blurb or group.
    func installPreview(_ app: CaskApp) async throws -> CaskInstallPreview
    /// `progress` is `@escaping` because an adapter hands it to a callback object that outlives the call.
    func installExecute(_ previewId: String, token: String, progress: @escaping @Sendable (CaskProgress) -> Void) async throws -> CaskRunReport
    func outdated() async throws -> [CaskUpdate]
    /// `brew update`, for the background check only. Throws only when there is no Homebrew or the bridge failed.
    func refreshIndex() async throws -> IndexRefreshOutcome
    func updatePreview(_ tokens: [String]) async throws -> CaskUpdatePreview
    func updateExecute(_ previewId: String, tokens: [String], progress: @escaping @Sendable (CaskProgress) -> Void) async throws -> CaskRunReport
}

/// What an engine throws when it refused before `brew` ran anything, so the review can come back. Any other error from
/// an execute means the outcome is unknown, and nothing is retried. The core leaves its preview unspent on a refusal, but
/// the state asks for a fresh review anyway: a refusal is a changed fact (an app was opened), and the new review shows it.
enum CaskEngineError: Error, Equatable, Sendable {
    /// Another operation holds the session; the preview is unspent.
    case busy
    /// The preview was used, expired or is unknown to the core.
    case previewInvalid
    /// Refused with the core's own words: what is wrong, and what to do about it.
    case refused(problem: String, recovery: String)
}

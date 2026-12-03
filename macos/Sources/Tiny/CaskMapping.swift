import Foundation
import TinyEngine

/// The core's answer to a call that does not fit the plain values (a malformed record, or an unexpected failure), in words
/// the list and review errors can show. In an execute it is a bridge failure like any other: the outcome is unknown.
struct CaskBridgeError: LocalizedError, Equatable {
    let detail: String
    var errorDescription: String? { detail }
}

/// Pure mapping from the core's cask records to the plain values the Apps screens draw. It holds no state and makes no call;
/// `Engine`'s `CaskEngine` conformance wires it to the FFI session.
enum CaskMapping {
    /// Shown when the core knows no download host. The views may replace it.
    static let unknownHost = "an unknown host"

    static func status(_ status: FfiHomebrewStatus) -> HomebrewStatus {
        switch status {
        case .present: .present
        case .missing: .missing
        }
    }

    /// An app Homebrew still lists but whose bundle is gone stays `available` and carries `trackedByHomebrew`: `onThisMac` is not
    /// claimed for an app the Mac does not have, and the list says why it has no Install button (`hasStaleHomebrewRecord`).
    static func catalogue(_ apps: [FfiCaskCatalogueApp]) -> [CaskApp] {
        apps.map {
            CaskApp(id: $0.token, name: $0.name, blurb: $0.blurb, group: $0.group == .recommended ? .recommended : .more,
                    availability: $0.onThisMac ? .onThisMac : .available, trackedByHomebrew: $0.trackedByHomebrew, bundleId: $0.bundleId)
        }
    }

    /// `appIsPresent` answers whether a core path names an installed bundle; the real check by default, so only the edge that reads
    /// the Mac passes nothing and the checks pass their own. A cask with no path (an installer with no app) is never taken for missing.
    /// An outdated cask whose app is not on the Mac is left out (owner, 2026-11-12): Updates lists the apps this Mac has, and an app
    /// removed by hand has no icon to show and nothing to update. The review still flags an app that went missing after the list was read.
    static func outdated(_ casks: [FfiOutdatedCask], appIsPresent: (String) -> Bool = { InstalledBundle.accepts(path: $0) }) -> [CaskUpdate] {
        // ponytail: the core's path comes from the cask's newest definition, so a cask that renamed its bundle (evkey: EVKey.app, now
        // EVKeyMac.app) is left out while the old bundle is still installed. Fix in the core: name the installed version's target.
        casks.filter { !isMissing($0.appPath, appIsPresent) }.map { cask in
            CaskUpdate(id: cask.token, name: cask.name, from: cask.fromVersion, to: cask.version, isRunning: isRunning(cask.runState),
                       refusal: cask.refusal.map(refusal), appPath: cask.appPath)
        }
    }

    /// The background refresh's ending; why it ended is the core's business, the person sees none of it.
    static func refresh(_ outcome: FfiIndexRefresh) -> IndexRefreshOutcome {
        switch outcome {
        case .refreshed: .refreshed
        case .deferred: .deferred
        case .ended(let failure): failure.kind == .network ? .offline : .ended
        }
    }

    /// The preview of one install of `app`. The password case sets `needsAdministrator` and nothing else: Swift's own words
    /// name the command to run in Terminal. Every other refusal travels in `refusal` with the core's text.
    static func installPreview(_ preview: FfiCaskPreview, app: CaskApp) throws -> CaskInstallPreview {
        guard preview.action == .install, preview.items.count == 1, let item = preview.items.first, item.token == app.id else {
            throw CaskBridgeError(detail: "The core's review of \(app.name) did not match the app that was asked for.")
        }
        let needsAdministrator = item.refusal?.kind == .needsAdministrator
        return CaskInstallPreview(previewId: preview.previewId, app: app, version: item.version, downloadHost: item.downloadHost ?? unknownHost,
                                  command: item.command, needsAdministrator: needsAdministrator, lifetime: preview.expiresInSeconds,
                                  refusal: needsAdministrator ? nil : item.refusal.map(refusal), warnings: preview.warnings.map(envWarning))
    }

    static func updatePreview(_ preview: FfiCaskPreview, appIsPresent: (String) -> Bool = { InstalledBundle.accepts(path: $0) }) throws -> CaskUpdatePreview {
        guard preview.action == .update else { throw CaskBridgeError(detail: "The core's review was not for an update.") }
        let updates = try preview.items.map { item in
            guard let from = item.fromVersion else {
                throw CaskBridgeError(detail: "The core's review of \(item.name) did not say which version is installed.")
            }
            return CaskUpdate(id: item.token, name: item.name, from: from, to: item.version, isRunning: isRunning(item.runState),
                              refusal: item.refusal.map(refusal), appPath: item.appPath, appMissing: isMissing(item.appPath, appIsPresent))
        }
        return CaskUpdatePreview(previewId: preview.previewId, updates: updates, lifetime: preview.expiresInSeconds,
                                 warnings: preview.warnings.map(envWarning))
    }

    static func progress(_ progress: FfiCaskProgress) -> CaskProgress {
        let stage: CaskStage =
            switch progress.stage {
            case .downloading: .downloading
            case .installing: .installing
            case .working: .working
            }
        return CaskProgress(token: progress.token, stage: stage, position: Int(clamping: progress.position), total: Int(clamping: progress.total))
    }

    /// `done` and `skipped` are the tokens as the core ran them. A cask that was running when the user stopped the run is a
    /// failure with the state's own "Stopped before it finished" words, not a skip: `brew` may have left it half done.
    /// Only casks the run never reached are skipped.
    static func report(_ report: FfiCaskReport) -> CaskRunReport {
        let installing = report.action == .install
        let failed = report.results.flatMap { item -> [CaskRunReport.Failure] in
            switch item.outcome {
            case .failed(let failure): [CaskRunReport.Failure(token: item.token, problem: failure.problem, recovery: failure.recovery)]
            case .cancelled: CaskStateCopy.stopped([item.token], installing: installing)
            case .done, .notAttempted: []
            }
        }
        return CaskRunReport(done: report.results.filter { $0.outcome == .done }.map(\.token), failed: failed,
                             skipped: report.results.filter { $0.outcome == .notAttempted }.map(\.token))
    }

    /// What `CaskState` should see. `Failed` and `InvalidInput` are refusals before `brew` ran, with the core's own words
    /// (Swift words for `InvalidInput`, which carries only a diagnostic). A cancelled token means nothing started, so it is
    /// the plain Swift cancellation, not an unknown outcome. `Operation` is an unexpected failure: it stays outside
    /// `CaskEngineError`, so an execute reports it as unconfirmed and never retries.
    static func error(_ error: FfiCaskError) -> any Error {
        switch error {
        case .Busy: CaskEngineError.busy
        case .Cancelled: CancellationError()
        case .PreviewInvalid: CaskEngineError.previewInvalid
        case .InvalidInput(let detail):
            CaskEngineError.refused(problem: "TinySift's request did not match this review (\(detail)).", recovery: "Nothing was run. Review it again.")
        case .Failed(let failure): CaskEngineError.refused(problem: failure.problem, recovery: failure.recovery)
        case .Operation(let detail): CaskBridgeError(detail: detail)
        }
    }

    /// Runs one FFI call and rethrows its cask errors as `error(_:)`; any other error passes through untouched.
    static func translated<Value>(_ call: () async throws -> Value) async throws -> Value {
        do {
            return try await call()
        } catch let error as FfiCaskError {
            throw Self.error(error)
        }
    }

    /// An app that is open, or whose state the core could not read: its update run would be refused (`AppCheckFailed`),
    /// so `unknown` is treated as running and the row asks the user to quit it. Never "not running" on a guess.
    private static func isRunning(_ state: FfiAppRunState) -> Bool {
        switch state {
        case .notRunning: false
        case .running, .unknown: true
        }
    }

    private static func isMissing(_ path: String?, _ appIsPresent: (String) -> Bool) -> Bool {
        guard let path else { return false }
        return !appIsPresent(path)
    }

    private static func envWarning(_ warning: FfiBrewEnvWarning) -> CaskEnvWarning {
        CaskEnvWarning(file: warning.file, variable: warning.variable)
    }

    private static func refusal(_ failure: FfiCaskFailure) -> CaskRefusal {
        CaskRefusal(problem: failure.problem, recovery: failure.recovery)
    }
}

import AppKit
import Sparkle

/// Replaces one app with the newest version its own Sparkle feed offers (D322). Sparkle downloads it, checks the developer's signature
/// against the key in the installed app and swaps the bundle; this class only answers its questions. It never quits an app: an open one is
/// refused before the download, and again right before the swap.
@MainActor final class SparkleAppUpdate: NSObject, SPUUserDriver, SPUUpdaterDelegate {
    private let path: String
    private let isOpen: @MainActor () -> Bool
    private let onStage: @MainActor (CaskStage) -> Void
    private var updater: SPUUpdater?
    private var answer: CheckedContinuation<AppReplaceOutcome, Never>?
    private var cancelDownload: (() -> Void)?
    private var stopped = false
    private var installed = false
    /// What this class refused itself; it says more than the error Sparkle ends with.
    private var refusal: AppReplaceOutcome?

    init(path: String, isOpen: @escaping @MainActor () -> Bool, onStage: @escaping @MainActor (CaskStage) -> Void) {
        self.path = path
        self.isOpen = isOpen
        self.onStage = onStage
    }

    func run() async -> AppReplaceOutcome {
        guard !isOpen() else { return .open }
        guard let bundle = Bundle(url: URL(fileURLWithPath: path)) else { return .failed("The app could not be read.") }
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                answer = continuation
                let updater = SPUUpdater(hostBundle: bundle, applicationBundle: bundle, userDriver: self, delegate: self)
                self.updater = updater
                do {
                    try updater.start()
                    updater.checkForUpdates()
                } catch {
                    end(.failed(error.localizedDescription))
                }
            }
        } onCancel: {
            Task { @MainActor in self.stop() }
        }
    }

    /// Ends a download; a swap under way finishes.
    private func stop() {
        stopped = true
        cancelDownload?()
    }

    private func end(_ outcome: AppReplaceOutcome) {
        let answer = answer
        self.answer = nil
        updater = nil
        answer?.resume(returning: outcome)
    }

    // MARK: Delegate

    /// Only the check this class started: never the app's own background check, which could install without being asked.
    func updater(_ updater: SPUUpdater, mayPerform updateCheck: SPUUpdateCheck) throws {
        guard updateCheck == .updates, answer != nil else { throw CocoaError(.userCancelled) }
    }

    func updaterShouldPromptForPermissionToCheck(forUpdates updater: SPUUpdater) -> Bool { false }
    /// Nothing about the person's Mac goes with the request, whatever the app's own settings say.
    func allowedSystemProfileKeys(for updater: SPUUpdater) -> [String]? { [] }
    func updaterShouldRelaunchApplication(_ updater: SPUUpdater) -> Bool { false }

    func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: (any Error)?) {
        if installed { return end(.replaced) }
        if let refusal { return end(refusal) }
        if stopped { return end(.stopped) }
        end(.failed(error?.localizedDescription ?? "Its developer offers no newer version for this Mac."))
    }

    // MARK: User driver

    func show(_ request: SPUUpdatePermissionRequest, reply: @escaping (SUUpdatePermissionResponse) -> Void) {
        reply(SUUpdatePermissionResponse(automaticUpdateChecks: false, sendSystemProfile: false))
    }

    func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {
        cancelDownload = cancellation
        onStage(.working)
        if stopped { cancellation() }
    }

    func showUpdateFound(with item: SUAppcastItem, state: SPUUserUpdateState, reply: @escaping (SPUUserUpdateChoice) -> Void) {
        if stopped { return reply(.dismiss) }
        // A page to read, or an installer package, which asks for a password and does more than replace the app.
        guard !item.isInformationOnlyUpdate, item.installationType == "application" else {
            refusal = .failed("Its developer offers this version as a separate download.")
            return reply(.dismiss)
        }
        reply(.install)
    }

    func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {}
    func showUpdateReleaseNotesFailedToDownloadWithError(_ error: any Error) {}

    func showUpdateNotFoundWithError(_ error: any Error, acknowledgement: @escaping () -> Void) { acknowledgement() }
    func showUpdaterError(_ error: any Error, acknowledgement: @escaping () -> Void) { acknowledgement() }

    func showDownloadInitiated(cancellation: @escaping () -> Void) {
        cancelDownload = cancellation
        onStage(.downloading)
        if stopped { cancellation() }
    }

    func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength: UInt64) {}
    func showDownloadDidReceiveData(ofLength length: UInt64) {}

    func showDownloadDidStartExtractingUpdate() {
        cancelDownload = nil
        onStage(.installing)
    }

    func showExtractionReceivedProgress(_ progress: Double) {}

    /// Not asked when the app is closed: Sparkle then goes on by itself. Skip cancels this update and does not mark the version as skipped.
    func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
        if stopped { return reply(.skip) }
        guard !isOpen() else {
            refusal = .open
            return reply(.skip)
        }
        reply(.install)
    }

    func showInstallingUpdate(withApplicationTerminated applicationTerminated: Bool, retryTerminatingApplication: @escaping () -> Void) {
        onStage(.installing)
    }

    func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) {
        installed = true
        acknowledgement()
    }

    func dismissUpdateInstallation() {}
    func showUpdateInFocus() {}
}

extension AppReleasesState.Services {
    /// The running app's: the network, the apps on this Mac and Sparkle.
    @MainActor static var live: Self {
        Self(fetcher: WebReleaseFetcher(), facts: { AppBundleFacts.read(path: $0, name: $1) }, isOpen: { BoardApplicationsSheet.isRunning(path: $0) },
             replace: { path, onStage in
                 await SparkleAppUpdate(path: path, isOpen: { BoardApplicationsSheet.isRunning(path: path) }, onStage: onStage).run()
             })
    }
}

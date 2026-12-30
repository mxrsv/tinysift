import AppKit
import Sparkle

/// Replaces one app with the newest version its own Sparkle feed offers (D322). Sparkle downloads it, checks the developer's signature
/// against the key in the installed app and swaps the bundle; this class only answers its questions. An open app is refused before the
/// download, and again once it is ready. One opened after that, in the moment before the swap, Sparkle asks to quit.
@MainActor final class SparkleAppUpdate: NSObject, SPUUserDriver, SPUUpdaterDelegate {
    private let release: AppRelease
    private let isOpen: @MainActor () -> Bool
    private let onStage: @MainActor (CaskStage) -> Void
    private var updater: SPUUpdater?
    private var answer: CheckedContinuation<AppReplaceOutcome, Never>?
    private var cancelDownload: (() -> Void)?
    private var stopped = false
    private var installed = false
    /// What this class refused itself; it says more than the error Sparkle ends with.
    private var refusal: AppReplaceOutcome?

    init(_ release: AppRelease, isOpen: @escaping @MainActor () -> Bool, onStage: @escaping @MainActor (CaskStage) -> Void) {
        self.release = release
        self.isOpen = isOpen
        self.onStage = onStage
    }

    func run() async -> AppReplaceOutcome {
        guard !isOpen() else { return .open }
        guard let bundle = Bundle(url: URL(fileURLWithPath: release.path)) else { return .failed("The app could not be read.") }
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
        // What to do about it, such as allowing TinySift to change apps in System Settings, is in the suggestion.
        let told = [error?.localizedDescription, (error as NSError?)?.localizedRecoverySuggestion].compactMap { $0 }
        end(.failed(!told.isEmpty ? told.joined(separator: " ") : "Its developer offers no newer version for this Mac."))
    }

    /// The feed the version was read from: an app can keep another one in its settings, such as a beta's.
    func feedURLString(for updater: SPUUpdater) -> String? { release.feed?.absoluteString }

    /// The version the person agreed to, not another the feed holds.
    func bestValidUpdate(in appcast: SUAppcast, for updater: SPUUpdater) -> SUAppcastItem? {
        appcast.items.first { agreed($0) } ?? SUAppcastItem.empty()
    }

    private func agreed(_ item: SUAppcastItem) -> Bool {
        item.versionString.trimmingCharacters(in: .whitespacesAndNewlines) == release.offered && item.channel == nil
    }

    private static let another = AppReplaceOutcome.failed("Its developer offers another version now. Check for updates again.")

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
        guard state.stage != .installing else {
            refusal = .failed("It is already installing its own update.")
            return reply(.dismiss)
        }
        guard agreed(item), !item.isMajorUpgrade else {
            refusal = Self.another
            return reply(.dismiss)
        }
        // A page to read, or an installer package, which asks for a password and does more than replace the app.
        guard !item.isInformationOnlyUpdate, item.installationType == "application" else {
            refusal = .failed("Its developer offers this version as a separate download.")
            return reply(.dismiss)
        }
        reply(.install)
    }

    func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {}
    func showUpdateReleaseNotesFailedToDownloadWithError(_ error: any Error) {}

    /// The agreed version left the feed since the check. Sparkle would say the app is up to date, which it is not.
    func showUpdateNotFoundWithError(_ error: any Error, acknowledgement: @escaping () -> Void) {
        if !stopped { refusal = Self.another }
        acknowledgement()
    }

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

    /// Asked only for an app that was open when its installer started, by the installer's own look at what runs. Skip cancels it and does not
    /// mark the version as skipped; any other answer leaves an installer that replaces the app whenever it quits.
    func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
        if !stopped { refusal = .open }
        reply(.skip)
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
    /// The running app's: the network, the apps on this Mac, Sparkle and, for an Electron app, `ElectronAppUpdate`.
    @MainActor static var live: Self {
        Self(fetcher: WebReleaseFetcher(), facts: { AppBundleFacts.read(path: $0, name: $1) }, isOpen: isOpen,
             replace: { release, onStage in
                 if release.download != nil {
                     return await ElectronAppUpdate(release: release, services: .live(isOpen: isOpen), onStage: onStage).run()
                 }
                 return await SparkleAppUpdate(release, isOpen: { isOpen(release.path) }, onStage: onStage).run()
             })
    }

    /// The app at `path` runs, from there, through a link, or from the hidden copy macOS runs a downloaded app from.
    @MainActor private static func isOpen(_ path: String) -> Bool {
        let own = URL(fileURLWithPath: path).resolvingSymlinksInPath()
        return NSWorkspace.shared.runningApplications.contains { app in
            guard !app.isTerminated, let url = app.bundleURL?.resolvingSymlinksInPath() else { return false }
            return url.path == own.path || url.path.contains("/AppTranslocation/") && url.lastPathComponent == own.lastPathComponent
        }
    }
}

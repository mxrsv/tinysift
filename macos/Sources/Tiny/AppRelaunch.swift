import AppKit

/// UR-G5: Settings › Permissions' `Quit & Reopen TinySift`. macOS asks for a restart after Full Disk Access changes and the app cannot
/// see the change until then, so the row offers one. This file decides whether the app may relaunch now and drives the relaunch through
/// a small protocol, so a check never starts or quits anything.
enum AppRelaunch {
    static let title = "Quit & Reopen TinySift"
    /// Said under the row when a new copy could not be started; this copy stays open.
    static let failedNote = "TinySift could not start a new copy, so it stays open. Quit it and open it again yourself."
    /// Said under the row when work began while the new copy was starting: this copy stays so that work is not cut off.
    static let secondCopyNote = "A second copy of TinySift is open. This one stays until its work ends; then quit it."

    /// What is running that a restart would cut off, as the Settings pages can read it.
    struct Activity: Equatable {
        /// A tracked write or action (`ActionState.isRunning`): a Large Files move, an app Quit, a worktree move, an Undo.
        var actionRunning = false
        /// Clean is scanning, deleting or saving a rule.
        var cleanBusy = false
        /// A write on another screen (`CleanState.writeElsewhere`).
        var writeElsewhere = false
        /// The scan of another feature, by its own words (`RunningScan.holdsUp`).
        var scanElsewhere: String?
    }

    /// Why the app may not relaunch now, or nil when it may.
    static func blockedReason(_ activity: Activity) -> String? {
        if activity.cleanBusy { return wait("Clean is working") }
        if let scan = activity.scanElsewhere { return wait(scan) }
        if activity.actionRunning || activity.writeElsewhere { return wait("An operation is running") }
        return nil
    }

    private static func wait(_ what: String) -> String { "\(what). Wait for it to finish." }

    /// Whether the row offers the button: Full Disk Access does not read as granted. `Checking…` is not an answer yet, so it draws none.
    static func offered(for observation: PermissionObservation) -> Bool {
        switch observation {
        case .blocked, .notVerified: true
        case .checking, .observed: false
        }
    }

    enum Outcome: Equatable {
        case blocked(String)
        case relaunching
        case couldNotStart
        /// Work began while the new copy was starting: both copies are open and this one stays until that work ends.
        case secondCopyOpen
    }

    /// Starts the new copy first and quits this one only once that has succeeded; a refusal or a failed start leaves the app open. The
    /// activity is read twice, before the start and again once it returned (the start takes a moment, and a scan or a move may begin in
    /// it): work that began meanwhile keeps this copy open.
    @MainActor static func perform(_ activity: @MainActor () -> Activity, using launcher: some AppRelauncher) async -> Outcome {
        if let reason = blockedReason(activity()) { return .blocked(reason) }
        guard await launcher.startNewInstance() else { return .couldNotStart }
        if blockedReason(activity()) != nil { return .secondCopyOpen }
        launcher.quitThisInstance()
        return .relaunching
    }
}

/// The two steps of a relaunch, apart so a check can count them.
@MainActor protocol AppRelauncher {
    /// Starts another instance of this same bundle; true once the system reports it launched.
    func startNewInstance() async -> Bool
    func quitThisInstance()
}

struct SystemAppRelauncher: AppRelauncher {
    func startNewInstance() async -> Bool {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        do {
            _ = try await NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration)
            return true
        } catch {
            return false
        }
    }

    func quitThisInstance() { NSApp.terminate(nil) }
}

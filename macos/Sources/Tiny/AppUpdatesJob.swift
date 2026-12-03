import Foundation

/// Feature switch for background app update checks.
enum AppUpdatesSwitch {
    /// On in every build since 2026-11-26: the owner turned every development switch on for release.
    static let built = true
}

/// The background check for app updates (P1). After launch it reads the Installed list once, retrying while a write holds it up
/// (UP3), and Homebrew's outdated list, after refreshing Homebrew's index when a refresh is due (UP1, UP2); the hourly tick refreshes
/// again when due and then reads the list. One run at a time: a second ask joins the running one (UP4). It never asks for a preview
/// and never runs an update (UP7), and without Homebrew it spawns nothing (UP6).
@MainActor
final class AppUpdatesJob {
    /// How long the Installed list waits before asking again while a write holds core's gate.
    var installedRetry: Duration = .seconds(2)

    private let cask: CaskState
    private let uninstall: UninstallState
    private let store: AppUpdatesStore
    private let now: () -> Date
    private var running: Task<Void, Never>?
    private var ticker: Task<Void, Never>?
    private var installed: Task<Void, Never>?
    /// Told when a run ends, so the row's outcome can count as seen when Applications is on screen.
    var onFinish: @MainActor () -> Void = {}
    /// Another feature has a review open or a write running. `brew update` holds core's cask slot, and core refuses every write
    /// while a scan slot is held, so the refresh waits rather than hold up a Clean or Uninstall the person is about to confirm.
    var otherWorkOpen: @MainActor () -> Bool = { false }

    init(cask: CaskState, uninstall: UninstallState, defaults: UserDefaults, now: @escaping () -> Date) {
        self.cask = cask
        self.uninstall = uninstall
        store = AppUpdatesStore(defaults: defaults)
        self.now = now
    }

    var isRunning: Bool { running != nil }
    var schedule: UpdateCheckSchedule { store.schedule }
    var seenUpdates: String? { store.seenUpdates }
    func saveSeen(_ id: String) { store.saveSeen(id) }

    /// At launch: the Installed list, the check, and then the hourly tick (`nil` in checks, which step the tick themselves).
    @discardableResult
    func start(tick: Duration? = UpdateCheckSchedule.tick) -> Task<Void, Never>? {
        guard installed == nil, ticker == nil else { return running }
        installed = listInstalled()
        if let tick {
            ticker = Task { [weak self] in
                while (try? await Task.sleep(for: tick)) != nil {
                    self?.check(launch: false)
                }
            }
        }
        return check(launch: true)
    }

    /// The Installed list, read once; while a write holds the gate it stays Waiting and is asked again until it loads or fails.
    func listInstalled() -> Task<Void, Never> {
        Task { [weak self] in
            while let self {
                await self.uninstall.list()?.value
                guard self.uninstall.isWaitingToList, (try? await Task.sleep(for: self.installedRetry)) != nil else { return }
            }
        }
    }

    /// One check. A launch always reads the outdated list (no network: `brew outdated` is local); a tick reads it only after a
    /// refresh that ran. A check asked while one runs is that one.
    @discardableResult
    func check(launch: Bool) -> Task<Void, Never> {
        if let running { return running }
        let task = Task { [weak self] in
            guard let self else { return }
            await self.run(launch: launch)
            self.running = nil
            self.onFinish()
        }
        running = task
        return task
    }

    private func run(launch: Bool) async {
        guard await cask.checkHomebrew() == .present else { return }
        var ranRefresh = false
        if store.schedule.refreshDue(at: now()) {
            let outcome = otherWorkOpen() ? nil : await cask.refreshIndex()?.value
            store.save(store.schedule.recording(outcome, at: now()))
            ranRefresh = outcome == .refreshed || outcome == .ended
        }
        guard launch || ranRefresh, let read = cask.loadOutdated(quietBusy: true) else { return }
        await read.value
        if case .loaded = cask.outdated { store.save(store.schedule.recordingListRead(at: now())) }
    }
}

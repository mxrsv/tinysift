import Foundation
import Observation
import TinyEngine

/// `LowSpaceMemory` and the last notice's place, across launches.
struct LowSpaceStore {
    static let handledKey = "lowSpace.handledAt"
    static let triedKey = "lowSpace.triedAt"
    static let placeKey = "lowSpace.place"
    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    var memory: LowSpaceMemory {
        get { LowSpaceMemory(handledAt: date(Self.handledKey), triedAt: date(Self.triedKey)) }
        nonmutating set {
            set(newValue.handledAt, Self.handledKey)
            set(newValue.triedAt, Self.triedKey)
        }
    }

    /// Where a click on the last notice opens: every low-space notice replaces the one before it, so there is one to remember.
    var place: LowSpacePlace {
        get { defaults.string(forKey: Self.placeKey).flatMap(LowSpacePlace.init(rawValue:)) ?? .review }
        nonmutating set { defaults.set(newValue.rawValue, forKey: Self.placeKey) }
    }

    private func date(_ key: String) -> Date? { (defaults.object(forKey: key) as? Double).map(Date.init(timeIntervalSince1970:)) }

    private func set(_ date: Date?, _ key: String) {
        if let date { defaults.set(date.timeIntervalSince1970, forKey: key) } else { defaults.removeObject(forKey: key) }
    }
}

/// `When space runs low` at work: once a minute it looks at the startup disk's reading the app already takes, and when `LowSpaceRule` says
/// so starts the same read-only scan the schedule starts. It holds no engine; what follows the scan is `AppState.lowSpaceScanFinished`.
@MainActor final class LowSpaceWatch {
    static let checkEvery: Duration = .seconds(60)

    private let settings: AppSettings
    private let state: AppState
    private let store: LowSpaceStore
    /// The app's own background reading of the startup disk; nil before the first one.
    private let free: () -> UInt64?
    private let now: () -> Date
    /// Since when every check has found the disk below the level.
    private var lowSince: Date?
    private var running: Task<Void, Never>?
    /// The choice or the level changed during the running scan: that scan answers nothing, and the new choice starts afresh.
    private var changedSinceStart = false
    private var timer: Task<Void, Never>?
    private var action: LowSpaceAction
    private var levelGB: Int
    var onFinished: @MainActor (_ found: LowSpaceFound) async -> Void = { _ in }

    init(settings: AppSettings, state: AppState, store: LowSpaceStore, free: @escaping () -> UInt64?, now: @escaping () -> Date = Date.init) {
        self.settings = settings
        self.state = state
        self.store = store
        self.free = free
        self.now = now
        action = settings.lowSpaceAction
        levelGB = settings.lowSpaceLevelGB
    }

    private var chosen: LowSpaceAction { LowSpaceSwitch.isOn ? settings.lowSpaceAction : .off }

    func verdict() -> LowSpaceRule.Verdict {
        LowSpaceRule.verdict(action: chosen, free: free(), levelGB: settings.lowSpaceLevelGB, lowSince: lowSince, memory: store.memory, now: now(),
                             waitsForFirstScan: state.lowSpaceWaitsForFirstScan, quiet: state.isQuietForScheduledScan)
    }

    /// One look. The returned task ends when the scan it started, and what followed, have.
    @discardableResult
    func check() -> Task<Void, Never>? {
        guard chosen != .off, let free = free() else { return nil }
        guard LowSpaceRule.isLow(free: free, levelGB: settings.lowSpaceLevelGB) else {
            // The dip is over; the next one is answered anew.
            lowSince = nil
            if running == nil, store.memory.handledAt != nil { store.memory.handledAt = nil }
            return nil
        }
        if lowSince.map({ $0 > now() }) ?? true { lowSince = now() }
        guard running == nil, verdict() == .start, let scan = state.startScheduledCleanScan() else { return nil }
        let started = now()
        store.memory.triedAt = started
        changedSinceStart = false
        let task = Task { [weak self] in
            await scan.value
            await self?.finish(startedAt: started)
        }
        running = task
        return task
    }

    /// A scan that failed answers nothing: the next try is a day later. One the person stopped answers this dip.
    private func finish(startedAt started: Date) async {
        defer { running = nil }
        state.showDeferredStartIfOpen()
        guard !changedSinceStart else { return }
        guard let found = state.clean.lastScan, found.finishedAt >= started else {
            if state.clean.scanCancelled { store.memory.handledAt = now() }
            return
        }
        store.memory.handledAt = now()
        await onFinished(LowSpaceFound(bytes: found.bytes, isLowerBound: found.isLowerBound, isUpperBound: found.isUpperBound == true))
    }

    func start() {
        syncTimer()
        observe()
    }

    func stop() {
        timer?.cancel()
        timer = nil
    }

    private func syncTimer() {
        guard chosen != .off else { return stop() }
        guard timer == nil else { return }
        timer = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.checkEvery, tolerance: .seconds(10))
                guard !Task.isCancelled else { return }
                self?.check()
            }
        }
    }

    private func observe() {
        withObservationTracking {
            _ = settings.lowSpaceAction
            _ = settings.lowSpaceLevelGB
            _ = LowSpaceSwitch.isOn
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.changed()
                self.observe()
            }
        }
    }

    /// A new choice or level starts afresh: the disk has to stay low for the whole hold again, and what an earlier choice answered does not
    /// silence it. Leaving `Clean for me` ends its run before the next item; Off also stops the scan.
    func changed() {
        let action = chosen, levelGB = settings.lowSpaceLevelGB
        guard action != self.action || levelGB != self.levelGB else { return syncTimer() }
        self.action = action
        self.levelGB = levelGB
        lowSince = nil
        store.memory = LowSpaceMemory()
        changedSinceStart = true
        if action != .clean { state.clean.stopUnattendedRun(of: .lowSpace) }
        if action == .off, running != nil, state.clean.phase == .scanning {
            state.clean.cancelKeepingQueue()
        }
        syncTimer()
    }
}

extension AppState {
    /// The first scan still asks about Full Disk Access: it stays the person's, as for the schedule.
    var lowSpaceWaitsForFirstScan: Bool {
        ScheduledScanRule.waitsForFirstScan(asksAccess: permissions.asksBeforeScan, lastFinished: clean.lastScan?.finishedAt)
    }

    /// The startup disk's free space from the app's own record, taken about once a minute; nil before the first reading or when it is odd.
    var freeSpaceLastRead: UInt64? {
        Self.free(on: machine?.disk)
    }

    private static func free(on disk: FfiDiskCapacity?) -> UInt64? {
        disk.flatMap { StorageState.usedBytes($0) == nil ? nil : $0.availableBytes }
    }

    /// What follows a finished scan for low space: one notice, after `Clean for me`'s own run when the person chose it. A run's words are also
    /// shown in the app until dismissed, since files went and macOS may not be allowed to say so.
    func lowSpaceScanFinished(_ found: LowSpaceFound, say: @escaping (LowSpaceNotice) async -> Void) async {
        let action = { LowSpaceSwitch.isOn ? self.settings.lowSpaceAction : .off }
        let isQuiet = { self.isQuietForScheduledScan }
        await LowSpaceFlow(
            action: action,
            levelGB: { self.settings.lowSpaceLevelGB },
            isQuiet: isQuiet,
            free: { await self.readFreeSpace() },
            clean: {
                let outcome = await self.clean.cleanUnattended(for: .lowSpace, stillWanted: { action() == .clean && isQuiet() })
                self.showDeferredStartIfOpen()
                return switch outcome {
                case .nothing: .nothing
                case .unknown: .unknown
                case .done(_, let items, let stayed, let stopped):
                    .done(freed: self.clean.report?.bytesFreed ?? 0, isUpperBound: self.clean.report?.bytesFreedIsUpperBound ?? false,
                          items: items, stayed: stayed, stopped: stopped)
                }
            },
            say: { notice, cleaned in
                // A run that broke off has its own notice already (`CleanState.execute`).
                if cleaned, notice != LowSpaceCopy.unknown {
                    self.actions.post(ActionNotice(tone: .info, text: notice.inApp, staysUntilDismissed: true))
                }
                await say(notice)
            },
            amount: { ResourceFormat.diskSize($0) }
        ).scanFinished(found)
    }

    /// The startup disk's free space, read now; nil when it cannot be read.
    private func readFreeSpace() async -> UInt64? {
        Self.free(on: await storage.capacityNow())
    }

    /// A click on the last low-space notice: the run's result while it stands, else the review, or Large Files when the disk is still low.
    func openLowSpaceNotice(_ place: LowSpacePlace, at now: Date = Date()) {
        screen = .overview
        switch place {
        case .largeFiles: openOnBoard(.largeFiles)
        case .result where boardResult(now: now) != nil:
            boardAfterDisk = nil
            boardTrail = []
            boardSheet = .result
        case .result, .review: openReviewSheet(.top)
        }
    }
}

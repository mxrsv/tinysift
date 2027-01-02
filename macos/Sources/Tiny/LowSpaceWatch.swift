import Foundation
import Observation
import TinyEngine

/// `LowSpaceMemory` and the last notice's place, across launches.
struct LowSpaceStore {
    static let handledKey = "lowSpace.handledAt"
    static let triedKey = "lowSpace.triedAt"
    static let placeKey = "lowSpace.place"
    static let scannedKey = "lowSpace.scannedAt"
    static let scanBeforeKey = "lowSpace.scanBefore"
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

    /// A scan for low space became Clean's last one; `before` is the one it replaced.
    func scanned(at date: Date, before: Date?) {
        set(byTheScheduleOrHand(before), Self.scanBeforeKey)
        set(date, Self.scannedKey)
    }

    /// `lastScan`, or the scan before it when a low disk started that one.
    func byTheScheduleOrHand(_ lastScan: Date?) -> Date? {
        guard let lastScan, let mine = date(Self.scannedKey), abs(lastScan.timeIntervalSince(mine)) < 1 else { return lastScan }
        return date(Self.scanBeforeKey)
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
    /// The last check that found it low. A gap (the Mac slept) starts the hold again.
    private var lastLowCheck: Date?
    private var running: Task<Void, Never>?
    /// The choice changed during the running scan: that scan answers nothing, and the new choice starts afresh.
    private var changedSinceStart = false
    /// The level moved during the running scan, also when it is back where it was: that scan asks and never cleans.
    private var levelMovedSinceStart = false
    /// The level it started under.
    private var startLevelGB = 0
    private var timer: Task<Void, Never>?
    private var action: LowSpaceAction
    private var levelGB: Int
    /// False when nothing was answered: the disk could not be read after the scan, or its space had come back.
    var onFinished: @MainActor (_ found: LowSpaceFound) async -> Bool = { _ in true }

    init(settings: AppSettings, state: AppState, store: LowSpaceStore, free: @escaping () -> UInt64?, now: @escaping () -> Date = Date.init) {
        self.settings = settings
        self.state = state
        self.store = store
        self.free = free
        self.now = now
        action = settings.lowSpaceAction
        levelGB = settings.lowSpaceLevelGB
    }

    func verdict() -> LowSpaceRule.Verdict {
        LowSpaceRule.verdict(action: settings.lowSpaceAction, free: free(), levelGB: settings.lowSpaceLevelGB, lowSince: lowSince,
                             memory: store.memory, now: now(), waitsForFirstScan: state.lowSpaceWaitsForFirstScan, quiet: state.isQuietForLowSpace)
    }

    /// One look. The returned task ends when the scan it started, and what followed, have.
    @discardableResult
    func check() -> Task<Void, Never>? {
        guard settings.lowSpaceAction != .off, let free = free() else { return nil }
        guard LowSpaceRule.isLow(free: free, levelGB: settings.lowSpaceLevelGB) else {
            lowSince = nil
            // Clearly over the level the dip is over; the next one is answered anew.
            if LowSpaceRule.isOver(free: free, levelGB: settings.lowSpaceLevelGB), running == nil, store.memory.handledAt != nil { store.memory.handledAt = nil }
            return nil
        }
        let gap = lastLowCheck.map { now().timeIntervalSince($0) } ?? 0
        if lowSince == nil || gap < 0 || gap > LowSpaceRule.holds { lowSince = now() }
        lastLowCheck = now()
        guard running == nil, verdict() == .start, let scan = state.startLowSpaceScan() else { return nil }
        let started = now(), before = state.clean.lastScan?.finishedAt
        store.memory.triedAt = started
        changedSinceStart = false
        levelMovedSinceStart = false
        startLevelGB = settings.lowSpaceLevelGB
        let task = Task { [weak self] in
            await scan.value
            await self?.finish(startedAt: started, before: before)
        }
        running = task
        return task
    }

    /// A scan that failed answers nothing: the next try is a day later. One the person stopped answers this dip.
    private func finish(startedAt started: Date, before: Date?) async {
        defer { running = nil }
        state.showDeferredStartIfOpen()
        if let found = state.clean.lastScan, found.finishedAt >= started { store.scanned(at: found.finishedAt, before: before) }
        guard !changedSinceStart else { return }
        guard let found = [state.clean.lastScan, state.clean.firstLookRecord].compactMap({ $0 }).first(where: { $0.finishedAt >= started }) else {
            if state.clean.scanCancelled { store.memory.handledAt = now() }
            return
        }
        store.memory.handledAt = now()
        let needsALook = (found.cards ?? []).contains { $0.found > 0 }
        // A first look skipped places on purpose, so its "nothing" is not the whole Mac's.
        let isPartial = found.isLowerBound || state.clean.protection.status != .available || found == state.clean.firstLookRecord
        let answered = await onFinished(LowSpaceFound(bytes: found.bytes, isLowerBound: found.isLowerBound, isUpperBound: found.isUpperBound == true,
                                                      found: found.found, needsALook: needsALook, isPartial: isPartial,
                                                      asksOnly: levelMovedSinceStart || settings.lowSpaceLevelGB != startLevelGB))
        if !answered { store.memory.handledAt = nil }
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
        guard settings.lowSpaceAction != .off else { return stop() }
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
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.changed()
                self.observe()
            }
        }
    }

    /// A new choice or level starts afresh: the disk has to stay low for the whole hold again, and what an earlier one answered does not
    /// silence it. A new level alone still waits the day after the last scan, so moving it never cleans twice in a day. Leaving `Clean for me` ends its run before the next item; Off also stops the scan.
    func changed() {
        let action = settings.lowSpaceAction, levelGB = settings.lowSpaceLevelGB
        guard action != self.action || levelGB != self.levelGB else { return syncTimer() }
        // A new level alone lets a running scan answer: what follows it reads the level then.
        if action != self.action { changedSinceStart = true }
        if levelGB != self.levelGB { levelMovedSinceStart = true }
        store.memory = LowSpaceMemory(triedAt: action == self.action ? store.memory.triedAt : nil)
        self.action = action
        self.levelGB = levelGB
        lowSince = nil
        if action != .clean { state.clean.stopUnattendedRun(of: .lowSpace) }
        if action == .off, running != nil, state.clean.phase == .scanning {
            state.clean.cancelKeepingQueue()
        }
        syncTimer()
    }
}

extension AppState {
    /// The first scan still asks about Full Disk Access: it stays the person's, as for the schedule. After a clean in the welcome `Ask me`
    /// does not wait: it looks where that first look did (`startLowSpaceScan`).
    var lowSpaceWaitsForFirstScan: Bool { wholeScanWaits && !(firstClean.hasCleaned && settings.lowSpaceAction == .ask) }

    /// Reads only what macOS asks nothing about while the whole scan is still the person's to start.
    func startLowSpaceScan() -> Task<Void, Never>? { wholeScanWaits ? clean.firstLookScan(selecting: false) : startScheduledCleanScan() }

    private var wholeScanWaits: Bool {
        ScheduledScanRule.waitsForFirstScan(asksAccess: permissions.asksBeforeScan, lastFinished: clean.lastScan?.finishedAt)
    }

    /// Quiet as for the schedule, and nobody is in the app: this scan can start at any minute, and `Clean for me` deletes after it. Nor does
    /// it take the result from under the welcome's card.
    var isQuietForLowSpace: Bool { isQuietForScheduledScan && !personIsHere && firstCleanStage == nil }

    /// The startup disk's free space from the app's own record, taken about once a minute; nil before the first reading or when it is odd.
    var freeSpaceLastRead: UInt64? {
        Self.free(on: machine?.disk)
    }

    private static func free(on disk: FfiDiskCapacity?) -> UInt64? {
        disk.flatMap { StorageState.usedBytes($0) == nil ? nil : $0.availableBytes }
    }

    /// What follows a finished scan for low space: one notice, after `Clean for me`'s own run when the person chose it. A run's words are also
    /// shown in the app until dismissed, since files went and macOS may not be allowed to say so.
    /// `say` answers whether macOS shows it; where it does not, the app does.
    func lowSpaceScanFinished(_ found: LowSpaceFound, say: @escaping (LowSpaceNotice) async -> Bool) async -> Bool {
        let action = { self.settings.lowSpaceAction }
        let isQuiet = { self.isQuietForLowSpace }
        // A level moved while core builds the preview, or folders to leave alone that core does not have yet: asked instead.
        let level = settings.lowSpaceLevelGB
        let stands = { action() == .clean && self.settings.lowSpaceLevelGB == level && self.leftOutFoldersStand }
        return await LowSpaceFlow(
            action: action,
            levelGB: { self.settings.lowSpaceLevelGB },
            isQuiet: isQuiet,
            free: { await self.readFreeSpace() },
            clean: {
                let outcome = await self.clean.cleanUnattended(for: .lowSpace, stillWanted: { stands() && isQuiet() })
                self.showDeferredStartIfOpen()
                return switch outcome {
                case .nothing: .nothing
                case .refused: .refused
                case .unknown: .unknown
                case .done(_, let items, let stayed, let stopped):
                    .done(freed: self.clean.report?.bytesFreed ?? 0, isUpperBound: self.clean.report?.bytesFreedIsUpperBound ?? false,
                          items: items, stayed: stayed, stopped: stopped)
                }
            },
            settle: { try? await Task.sleep(for: self.clean.runRecorder.settleDelay) },
            say: { notice, cleaned in
                let shown = await say(notice)
                // A run that broke off has its own notice already (`CleanState.execute`).
                if cleaned || !shown, notice != LowSpaceCopy.unknown {
                    self.actions.post(ActionNotice(tone: .info, text: notice.inApp, staysUntilDismissed: true))
                }
            },
            amount: LowSpaceAmounts(free: { ResourceFormat.diskSize($0) }, removed: CleanCopy.bytes)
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
        case .result where clean.resultIsLowSpaceRun && boardResult(now: now) != nil:
            boardAfterDisk = nil
            boardTrail = []
            boardSheet = .result
        case .result, .review: openReviewSheet(.top)
        }
    }
}

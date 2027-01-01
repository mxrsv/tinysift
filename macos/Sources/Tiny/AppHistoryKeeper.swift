import AppKit
import Observation
import TinyEngine

/// One write at a time, and never an older record over a newer one: a Quit can come while a write is under way.
final class AppHistoryWriter: @unchecked Sendable {
    private let store: AppHistoryStore
    private let lock = NSLock()
    /// Read and set under `lock`.
    private var written: UInt64 = 0

    init(_ store: AppHistoryStore) { self.store = store }

    func write(_ record: AppHistoryRecord, revision: UInt64) {
        lock.withLock {
            guard revision > written, store.save(record) else { return }
            written = revision
        }
    }
}

/// Keeps `AppHistoryRecord` while the app runs (D371). The open window's and the popover's process reads feed it at no cost of their own; with
/// both shut it takes one process read a minute, which is less than half of what the open window takes, and none while the Mac sleeps.
@MainActor @Observable
final class AppHistoryKeeper {
    /// One background read for each tick of the machine record that finds the last read this old.
    static let backgroundPace: TimeInterval = 55
    /// Slots between two writes of the file; a sleep and a Quit write what is left.
    static let saveEvery = 15

    private(set) var record: AppHistoryRecord
    /// Moves with every slot, so the file never goes back to an older record.
    @ObservationIgnored private var revision: UInt64 = 0
    @ObservationIgnored private var lastList: Date?
    @ObservationIgnored private var collector = AppHistoryCollector()
    @ObservationIgnored private let writer: AppHistoryWriter?
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let readEnergy: @Sendable () -> EnergySnapshot
    @ObservationIgnored private var unsaved = 0
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var background: Task<Void, Never>?
    /// When the last background read began: one that failed waits its minute too.
    @ObservationIgnored private var lastAttempt: Date?
    @ObservationIgnored private var observers: [any NSObjectProtocol] = []

    init(store: AppHistoryStore?, now: @escaping () -> Date = Date.init,
         readEnergy: @escaping @Sendable () -> EnergySnapshot = { ProcessEnergyReader.snapshot() }) {
        writer = store.map(AppHistoryWriter.init)
        self.now = now
        self.readEnergy = readEnergy
        record = store?.load(now: now()) ?? AppHistoryRecord()
    }

    /// The Mac going to sleep and the app quitting write what the file does not hold yet.
    func followSleepAndQuit() {
        guard observers.isEmpty else { return }
        observers = [
            NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.slept() }
            },
            NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.saveNow() }
            },
        ]
    }

    /// The switch was turned off: what is recorded is written, and nothing listens any more.
    func stop() {
        saveNow()
        for observer in observers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            NotificationCenter.default.removeObserver(observer)
        }
        observers = []
    }

    /// Told each process list as it comes back; returns the seconds since the one before, which its CPU figures cover.
    func listed() -> TimeInterval? {
        let at = now()
        defer { lastList = at }
        return lastList.map { at.timeIntervalSince($0) }
    }

    func slept() {
        collector.reset()
        save()
    }

    /// One process read, joined to the energy counters read right after it. `machine` is nil where the background record is (a check).
    func add(groups: [AppGroup], sessions: [AgentSession], cores: Int, machine: MachineRecorder?, over: TimeInterval? = nil) async {
        let at = now()
        let rows = Self.rows(groups: groups, sessions: sessions, cores: cores)
        // Energy matters on a Mac with a battery only.
        let counts = BatteryPage.isListed(machine?.battery)
        let read = readEnergy
        let energy = counts ? await Task.detached(priority: .utility) { read() }.value : nil
        guard let slot = collector.add(rows, at: at, over: over, energy: energy, machine: machine?.record.samples ?? []) else { return }
        record.append(slot)
        revision &+= 1
        unsaved += 1
        if unsaved >= Self.saveEvery { save() }
    }

    /// Takes the minute's own read when nothing else has: `read` does the work and ends in `add`.
    func tick(_ read: @escaping @MainActor () async -> Void) {
        let at = now()
        func recent(_ date: Date?) -> Bool { date.map { (0..<Self.backgroundPace).contains(at.timeIntervalSince($0)) } ?? false }
        guard background == nil, !recent(collector.lastRead), !recent(lastAttempt) else { return }
        lastAttempt = at
        background = Task { [weak self] in
            await read()
            self?.background = nil
        }
    }

    /// Waits for the background read and the write under way; for the checks.
    func settle() async {
        await background?.value
        await saving?.value
    }

    private func save() {
        guard let writer, unsaved > 0 else { return }
        unsaved = 0
        let snapshot = record, revision = revision, previous = saving
        saving = Task.detached(priority: .utility) {
            await previous?.value
            writer.write(snapshot, revision: revision)
        }
    }

    /// The app is about to end, so the write is not left to a task, nor to one under way.
    private func saveNow() {
        unsaved = 0
        writer?.write(record, revision: revision)
    }

    /// The rows of the app's CPU and Memory lists: an agent session apart from the app it was started in, background processes by name.
    static func rows(groups: [AppGroup], sessions: [AgentSession], cores: Int) -> [AppHistoryCollector.Row] {
        let owners = Dictionary(sessions.map { ($0.usage.id, $0) }, uniquingKeysWith: { first, _ in first })
        return LookTableRows.ranked(groups: groups, sessions: sessions).map { group in
            let session = owners[group.id]
            let app = AppHistoryApp(id: group.id, name: session.map { "\($0.tool.displayName) · \($0.label)" } ?? group.name, bundle: group.bundlePath,
                                    toolID: session?.tool.rawValue)
            return AppHistoryCollector.Row(app: app, cpu: LookTableRows.macShare(group.cpuPercent, cores: cores), memory: group.memoryBytes,
                                           members: group.members.map(\.identity))
        }
    }
}

extension AppState {
    /// On each reading of the background record: starts the history when its switch is on, and takes the minute's read while nothing is open.
    func appHistoryTick() {
        guard AppHistorySwitch.isOn else {
            if let appHistory {
                appHistory.stop()
                self.appHistory = nil
            }
            return
        }
        if appHistory == nil {
            let keeper = AppHistoryKeeper(store: appHistoryStore)
            keeper.followSleepAndQuit()
            appHistory = keeper
        }
        guard let appHistory, !reading, !asleep else { return }
        appHistory.tick { [weak self] in await self?.readAppsInBackground() }
    }

    /// The range control of a popover; nil while the history is off, which leaves the popover as it is without one.
    func appHistoryRanges(_ picked: AppHistoryRange) -> AppHistoryRanges? {
        guard AppHistorySwitch.isOn, let appHistory else { return nil }
        return AppHistoryRanges(picked, machine: machine?.lookHistory().covered ?? 0, week: appHistory.record.weekCovered)
    }

    /// A range's line of CPU or memory: the Mac's own record up to a day, the history's quarters over the week.
    func appHistoryLane(_ range: AppHistoryRange, of kind: BoardPopoverKind) -> (line: LookLine, span: TimeInterval) {
        guard let step = range.look else {
            guard let record = appHistory?.record else { return (.empty, 0) }
            return switch kind {
            case .cpu: record.weekLine(ceiling: 100, \.cpu)
            case .memory: record.weekLine(ceiling: Double(memoryTotalBytes)) { $0.memory.map { Double($0) } }
            }
        }
        return switch kind {
        case .cpu: machine?.cpuLane(range: step) ?? (.empty, 0)
        case .memory: machine?.memoryLane(range: step, totalBytes: memoryTotalBytes) ?? (.empty, 0)
        }
    }

    /// The open window's or popover's own process read joins the history.
    func keepInAppHistory(over: TimeInterval?) async {
        guard AppHistorySwitch.isOn, let appHistory else { return }
        await appHistory.add(groups: groups, sessions: readsAgents ? agentSessions : [], cores: logicalCores, machine: machine, over: over)
    }
}

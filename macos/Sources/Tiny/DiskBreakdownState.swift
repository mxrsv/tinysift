import Foundation
import Observation
import TinyEngine

/// Measures the startup disk on request. The last finished result can be restored with `keep(in:)`.
/// Failed and stopped measurements preserve that result. Opening Storage never starts a measurement; `DiskMeasureSchedule` may, once a day.
@MainActor @Observable
final class DiskBreakdownState {
    enum Phase: Equatable {
        case idle
        case measuring
        case failed(message: String)
    }

    /// A finished measurement and what it can say about Full Disk Access.
    struct Result: Equatable {
        let report: FfiDiskBreakdown
        let at: Date
        /// Full Disk Access was observed when this measurement started: a privacy refusal in it is one access does not lift.
        var measuredWithAccess = false
        /// Folders macOS's privacy protection refused during this measurement (WF12): its fact, kept after access is granted.
        var privacyClosed: Bool { report.refused.contains { $0.refusal == .privacy && $0.count > 0 } }
    }

    /// What a held control says it waits for (`RunningScan.waitFor`).
    static let measurementName = "the disk measurement"
    static let folderScanName = "the folder scan"
    static let busyMessage = "Another operation is running, so nothing was measured. Measure again when it finishes."
    static let failurePrefix = "Measuring failed. Nothing was changed. "
    static let saveFailedMessage = "This measurement is available until you quit TinySift."

    private(set) var phase: Phase = .idle
    private(set) var result: Result?
    /// Entries walked so far and the Data volume's file count, while measuring.
    private(set) var progress: FfiProgress?
    /// A failure of Measure Again over an earlier result: the result stays on screen and this is the toast's text (WF13).
    private(set) var toast: String?
    /// Storage Explorer's level (D9, WF9): the disk's groups, or a folder `StorageState` holds.
    var showsDisk = true

    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var token: CancellationToken?
    @ObservationIgnored private var inFlight: Task<Void, Never>?
    @ObservationIgnored private let engine: any StorageEngine
    @ObservationIgnored private let now: () -> Date
    /// Where a finished measurement is saved (A16); nil keeps results for the run only, as checks and scenes do.
    @ObservationIgnored private var store: DiskBreakdownStore?
    /// The last week's measurements, one a day, for What Changed (D313); empty until `keepHistory(in:isOn:)`.
    private(set) var history = DiskGrowthHistory()
    @ObservationIgnored private var historyStore: DiskGrowthStore?
    @ObservationIgnored private var keepsHistory: () -> Bool = { false }
    @ObservationIgnored private var startedAt = Date.distantPast
    @ObservationIgnored private var asked = true
    /// Something else holds Storage's scan slot or core's gate (a folder scan, a write elsewhere): measuring waits. Set by `AppState`.
    @ObservationIgnored var heldBy: () -> String? = { nil }

    init(engine: any StorageEngine, now: @escaping () -> Date = Date.init) {
        self.engine = engine
        self.now = now
    }

    /// Saves every finished measurement in `store` from now on, and shows the saved one when nothing was measured yet in this run (A16).
    /// Nothing is measured: opening Storage still never measures (D7).
    func keep(in store: DiskBreakdownStore) {
        self.store = store
        if result == nil, !isMeasuring, let saved = store.load(now: now()) { result = saved }
    }

    /// Adds every finished measurement to the history in `store` from now on, whoever started it, while `isOn`.
    func keepHistory(in store: DiskGrowthStore, isOn: @escaping () -> Bool = { DiskGrowthSwitch.isOn }) {
        historyStore = store
        keepsHistory = isOn
        if isOn() { history = store.load(now: now()) }
    }

    var isMeasuring: Bool { phase == .measuring }
    /// The walk still holds Storage's scan slot in core: measuring, or a stopped walk not yet unwound (a folder scan started in that
    /// gap would be refused as busy).
    private(set) var holdsSlot = false
    /// Whether Full Disk Access is observed now; read when a measurement starts. Set by `AppState`.
    @ObservationIgnored var accessObserved: () -> Bool = { false }
    @ObservationIgnored private var startedWithAccess = false
    /// Measure is off, and a request ignored, while something else holds the slot.
    var blocked: Bool { heldBy() != nil }
    var heldReason: String? { heldBy().map(RunningScan.waitFor) }

    /// The walk's share done, for the bar; nil until the volume's file count is known.
    var fraction: Double? {
        guard let progress, let total = progress.total, total > 0 else { return nil }
        return min(1, Double(progress.completed) / Double(total))
    }

    /// Starts measuring the startup disk and shows the disk's level. Ignored while measuring or held. One nobody `asked` for
    /// (`DiskMeasureSchedule`) moves nothing on screen, and says nothing when it fails.
    @discardableResult
    func measure(asked: Bool = true) -> Task<Void, Never>? {
        if asked { showsDisk = true }
        guard !isMeasuring, !blocked else { return nil }
        generation += 1
        let id = generation
        let token = CancellationToken()
        self.token = token
        self.asked = asked
        if asked { toast = nil }
        progress = nil
        phase = .measuring
        holdsSlot = true
        startedWithAccess = accessObserved()
        startedAt = now()
        let previous = inFlight
        let engine = engine
        let relay = ProgressRelay { update in Task { @MainActor [weak self] in self?.receive(update, for: id) } }
        let task = Task {
            await previous?.value
            defer { if generation == id || !isMeasuring { holdsSlot = isMeasuring } }
            guard generation == id else { return }
            do {
                let report = try await engine.diskBreakdown(token: token, progress: relay)
                guard generation == id else { return }
                finish(report)
            } catch {
                guard generation == id else { return }
                fail(error)
            }
        }
        inFlight = task
        return task
    }

    /// Stops the walk at once. Nothing partial is kept; the earlier result, if any, shows again (WF13).
    func cancel() {
        guard isMeasuring else { return }
        supersede()
        phase = .idle
    }

    func dismissToast() { toast = nil }

    private func supersede() {
        generation += 1
        token?.cancel()
        token = nil
        progress = nil
    }

    private func finish(_ report: FfiDiskBreakdown) {
        let result = Result(report: report, at: now(), measuredWithAccess: startedWithAccess)
        self.result = result
        if store?.save(result) == false, asked { toast = Self.saveFailedMessage }
        if let historyStore, keepsHistory() {
            // Read again when it was off at launch: what the file holds is not lost to the first measurement after.
            if history.entries.isEmpty { history = historyStore.load(now: result.at) }
            history.append(DiskGrowthEntry(result, seconds: result.at.timeIntervalSince(startedAt)))
            historyStore.save(history)
        }
        phase = .idle
        token = nil
        progress = nil
    }

    private func fail(_ error: any Error) {
        token = nil
        progress = nil
        guard asked else {
            phase = .idle
            return
        }
        let message: String
        switch error as? FfiError {
        case .Cancelled?:
            phase = .idle
            return
        case .Busy?: message = Self.busyMessage
        case .some(let ffi): message = Self.failurePrefix + ActionCopy.describe(ffi)
        case nil: message = Self.failurePrefix + error.localizedDescription
        }
        if result != nil {
            phase = .idle
            toast = message
        } else {
            phase = .failed(message: message)
        }
    }

    private func receive(_ update: FfiProgress, for id: Int) {
        guard generation == id, isMeasuring else { return }
        if let current = progress, update.completed < current.completed { return }
        progress = update
    }

    /// Core's own message of a failure, without the prefix the failed card's title already says.
    static func failureDetail(_ message: String) -> String {
        message.hasPrefix(failurePrefix) ? String(message.dropFirst(failurePrefix.count)) : message
    }
}

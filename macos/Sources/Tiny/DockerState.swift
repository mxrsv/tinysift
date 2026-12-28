import Foundation
import Observation
import TinyEngine

/// What the Docker page asks of core. `Engine` conforms; fixtures and checks stand in.
protocol DockerEngine: Sendable {
    func dockerScan() async throws -> FfiDockerScan
    func dockerRemove(generation: UInt64, objects: [FfiDockerObject], token: CancellationToken,
                      listener: any DockerRemovalListener) async throws -> FfiDockerRemoval
}

extension Engine: DockerEngine {}

/// The Docker page's scan, ticks and removal. A removal takes the scan's generation and the ticked rows' objects, nothing else.
@Observable @MainActor
final class DockerState {
    enum Phase: Equatable {
        case idle, scanning
        case ready(FfiDockerReport)
        case unavailable(FfiDockerScan)
        case failed(String)
    }

    /// One object's turn in a run.
    enum Mark: Equatable {
        case waiting, removing, removed
        case kept(String)
    }

    struct Done: Equatable {
        let freed: UInt64?
        let diskBefore: UInt64?
        let diskAfter: UInt64?
        let kept: Int
    }

    private(set) var phase = Phase.idle
    private(set) var ticks: Set<String> = []
    private(set) var cleaning = false
    private(set) var stopping = false
    private(set) var marks: [FfiDockerObject: Mark] = [:]
    private(set) var done: Done?
    private(set) var problem: String?
    /// When the last scan of this session finished with a report; nil before one. The board sheet's `scanned <age>`.
    private(set) var scannedAt: Date?

    /// A removal failed after the dialog, which spends core's scan: only a new scan opens Clean again.
    private(set) var spent = false
    /// Clean's dialog is up: a queued scan waits for its answer.
    private(set) var confirming = false

    @ObservationIgnored var writeElsewhere: () -> String? = { nil }
    /// The one write that runs is Homebrew's, which this scan may run beside (`AppState.scansBesideHomebrew`). A removal still waits for it.
    @ObservationIgnored var runsBesideWrite: () -> Bool = { false }
    @ObservationIgnored var scanElsewhere: () -> String? = { nil }
    /// Picks a run never reached, ticked again on the next scan of the same engine. Objects, not rows: a row of many objects can hold
    /// others by then.
    @ObservationIgnored private var carried: (engine: String, objects: Set<FfiDockerObject>)?
    @ObservationIgnored private let engine: any DockerEngine
    @ObservationIgnored private let actions: ActionState
    @ObservationIgnored private var token: CancellationToken?

    init(engine: any DockerEngine, actions: ActionState) {
        self.engine = engine
        self.actions = actions
    }

    var report: FfiDockerReport? {
        if case .ready(let report) = phase { report } else if isScanning { kept } else { nil }
    }

    var isScanning: Bool { phase == .scanning }
    /// The report the running scan will replace, to look at only (D291); nil with `RunningStatesSwitch` off and over no list.
    private var kept: FfiDockerReport?
    var keepsList: Bool { isScanning && kept != nil }

    /// Why Scan Again is off.
    var scanHeld: String? {
        if isScanning { return "Scanning…" }
        if cleaning { return "Wait for the removal to finish." }
        return runsBesideWrite() ? nil : writeElsewhere().map(RunningScan.waitFor)
    }

    /// Why Clean is off, apart from having nothing ticked.
    var cleanHeld: String? {
        if isScanning { return CleanCopy.waitForScan }
        if done != nil || spent { return "Scan again to remove more" }
        if actions.isRunning { return CleanCopy.waitForAction }
        return writeElsewhere().map(RunningScan.waitFor) ?? scanElsewhere()
    }

    var frozen: Bool { cleaning || done != nil || spent }
    /// A frozen list, or one a running scan is about to replace.
    var ticksLocked: Bool { frozen || isScanning }

    var rows: [DockerModel.Row] { report.map { DockerModel.rows($0, ticks: ticks) } ?? [] }

    var removed: Set<FfiDockerObject> { Set(marks.filter { $0.value == .removed }.keys) }

    var picked: [DockerModel.Row] { DockerModel.picked(rows, ticks: ticks) }

    /// A row of many objects shows the worst of them, then what is still going.
    func mark(of row: DockerModel.Row) -> Mark? {
        let found = row.objects.compactMap { marks[$0] }
        if let kept = found.first(where: { if case .kept = $0 { true } else { false } }) { return kept }
        if found.contains(.removing) { return .removing }
        if found.contains(.waiting) { return .waiting }
        return found.first
    }

    @discardableResult
    func scan() -> Task<Void, Never>? {
        guard scanHeld == nil else { return nil }
        kept = RunningStatesSwitch.isOn ? report : nil
        phase = .scanning
        problem = nil
        if kept == nil { clearList() }
        return Task { await read() }
    }

    private func clearList() {
        kept = nil
        scannedAt = nil
        marks = [:]
        done = nil
        spent = false
        ticks = []
    }

    private func read() async {
        do {
            let scan = try await engine.dockerScan()
            clearList()
            if case .ready(let report) = scan {
                ticks = DockerModel.settled(DockerModel.startingTicks(report).union(carriedRows(report)), in: report)
                carried = nil
                scannedAt = Date()
                phase = .ready(report)
            } else {
                phase = .unavailable(scan)
            }
        } catch {
            if let earlier = kept {
                // Core keeps its report until a scan answers, so the list is still the one a removal names.
                kept = nil
                phase = .ready(earlier)
                problem = LargeFilesState.rescanFailed(ActionCopy.describe(error))
            } else {
                phase = .failed(ActionCopy.describe(error))
            }
        }
    }

    /// The rows whose every object was picked before.
    private func carriedRows(_ report: FfiDockerReport) -> Set<String> {
        guard let carried, carried.engine == report.engine else { return [] }
        return Set(DockerModel.rows(report, ticks: []).filter { !$0.objects.isEmpty && carried.objects.isSuperset(of: $0.objects) }.map(\.id))
    }

    func toggle(_ id: String) {
        guard !ticksLocked, let report, rows.contains(where: { $0.id == id && $0.lock == nil }) else { return }
        ticks = DockerModel.settled(ticks.symmetricDifference([id]), in: report)
    }

    /// The kind's header tick: all its open rows, or none. Volumes have none (DK4).
    func toggle(kind: DockerModel.Kind) {
        guard !ticksLocked, let report, kind != .volumes else { return }
        let open = Set(rows.filter { $0.kind == kind && $0.lock == nil }.map(\.id))
        ticks = DockerModel.settled(open.isSubset(of: ticks) ? ticks.subtracting(open) : ticks.union(open), in: report)
    }

    /// `Select All` over the old images: all of them, or none.
    func toggleOldImages() {
        guard !ticksLocked, let report else { return }
        let open = Set(rows.filter { $0.old && $0.lock == nil }.map(\.id))
        ticks = DockerModel.settled(open.isSubset(of: ticks) ? ticks.subtracting(open) : ticks.union(open), in: report)
    }

    /// Asks, then removes exactly what is ticked.
    func requestClean(confirm: (ConfirmationCopy, @escaping @MainActor (Bool) -> Void) -> Void) {
        let picked = picked
        guard cleanHeld == nil, !cleaning, let report, !picked.isEmpty else { return }
        confirming = true
        confirm(DockerModel.confirmation(picked)) { [weak self] yes in
            self?.confirming = false
            if yes { self?.remove(picked, generation: report.generation) }
        }
    }

    @discardableResult
    func remove(_ picked: [DockerModel.Row], generation: UInt64) -> Task<Void, Never>? {
        // The scan may have been replaced while the dialog was up.
        guard !ticksLocked, scanElsewhere() == nil, report?.generation == generation else { return nil }
        let objects = picked.flatMap(\.objects)
        let marker = UUID()
        let summary = "Remove \(objects.count) items from Docker"
        guard actions.beginTracked(marker, summary: summary) else {
            problem = actions.notice?.text ?? ActionCopy.busy.text
            return nil
        }
        cleaning = true
        stopping = false
        problem = nil
        marks = Dictionary(objects.map { ($0, Mark.waiting) }, uniquingKeysWith: { first, _ in first })
        let token = CancellationToken()
        self.token = token
        let relay = DockerRelay { [weak self] object, mark in
            // A late callback must not overwrite the run's own results.
            Task { @MainActor in
                guard let self, self.cleaning, self.done == nil else { return }
                self.marks[object] = mark
            }
        }
        return Task {
            defer { actions.endTracked(marker); cleaning = false; stopping = false; self.token = nil }
            do {
                let removal = try await engine.dockerRemove(generation: generation, objects: objects, token: token, listener: relay)
                for result in removal.results { marks[result.object] = DockerRelay.mark(result.outcome) }
                done = Done(freed: removal.freedBytes, diskBefore: removal.diskBeforeBytes, diskAfter: removal.diskAfterBytes,
                            kept: removal.results.filter { $0.outcome != .removed }.count)
                let unreached = Set(removal.results.filter { $0.outcome == .notAttempted }.map(\.object))
                let left = picked.filter { $0.objects.contains(where: unreached.contains) }
                carry(left)
                ticks = Set(left.map(\.id))
            } catch {
                marks = [:]
                carry(picked)
                // Busy is refused before the scan is taken.
                spent = (error as? FfiError) != .Busy
                problem = ActionCopy.describe(error) + (spent ? " Scan again." : "")
            }
        }
    }

    private func carry(_ rows: [DockerModel.Row]) {
        carried = report.map { ($0.engine, Set(rows.flatMap(\.objects))) }
    }

    func confirmationUnavailable() {
        confirming = false
        problem = ActionCopy.confirmationUnavailable.text
    }

    func stop() {
        guard cleaning else { return }
        stopping = true
        token?.cancel()
    }
}

/// Core calls this on the thread that removes.
final class DockerRelay: DockerRemovalListener, Sendable {
    private let hear: @Sendable (FfiDockerObject, DockerState.Mark) -> Void

    init(_ hear: @escaping @Sendable (FfiDockerObject, DockerState.Mark) -> Void) {
        self.hear = hear
    }

    static func mark(_ outcome: FfiDockerOutcome) -> DockerState.Mark {
        switch outcome {
        case .removed: .removed
        case .failed(let reason): .kept(reason)
        case .changed: .kept("Changed since the scan")
        case .notAttempted: .kept("Not attempted")
        }
    }

    func onStarted(object: FfiDockerObject) { hear(object, .removing) }

    func onFinished(object: FfiDockerObject, outcome: FfiDockerOutcome) { hear(object, Self.mark(outcome)) }
}

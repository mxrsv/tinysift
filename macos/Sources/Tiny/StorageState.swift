import Foundation
import Observation
import TinyEngine

/// The storage calls the screen needs; `Engine` in the app, a fake in checks.
protocol StorageEngine: Sendable {
    func storageScan(_ root: String, token: CancellationToken, progress: any ProgressListener) async throws -> FfiStorageReport
    /// nil means no trustworthy sample, never zero bytes.
    func diskCapacity() async -> FfiDiskCapacity?
    /// What the home's Trash holds now; read-only (`TrashTileState`).
    func trashReading() async -> FfiTrashReading
    /// Why the startup disk is full (`DiskBreakdownState`).
    func diskBreakdown(token: CancellationToken, progress: any ProgressListener) async throws -> FfiDiskBreakdown
    /// What the home's Trash holds that arrived before `date`; nil when it cannot be read. Read-only.
    func trashOlder(than date: Date) async -> FfiTrashOlder?
}

extension StorageEngine {
    /// A fake with no Trash of its own never reads this Mac's.
    func trashReading() async -> FfiTrashReading { .unreadable }

    /// A fake reads no Trash; only `Engine` does.
    func trashOlder(than date: Date) async -> FfiTrashOlder? { nil }

    /// A fake that does not measure the disk says so; only `Engine` walks it.
    func diskBreakdown(token: CancellationToken, progress: any ProgressListener) async throws -> FfiDiskBreakdown {
        throw FfiError.Unsupported(detail: "This engine does not measure the disk.")
    }
}

extension Engine: StorageEngine {}

/// Read-only Storage: one explicit scan at a time and a separately refreshed startup-disk capacity.
/// Nothing scans on init or navigation, and a cancelled scan leaves no result. The Folders tab never moves a file; Large Files
/// has its own state (`LargeFilesState`).
@MainActor @Observable
final class StorageState {
    enum Phase: Equatable {
        case idle
        case scanning(path: String)
        case loaded(report: FfiStorageReport, path: String)
        case failed(message: String)
        case cancelled
    }

    enum Capacity: Equatable {
        /// Not read yet.
        case unknown
        case available(FfiDiskCapacity)
        /// Read, and no trustworthy sample exists. Shown as unavailable, never as zero.
        case unavailable
    }

    static let busyMessage = "Another operation is running, so nothing was scanned. Scan again when it finishes."
    /// How a failure from core begins; the failed stage shows only what follows (`failureDetail`).
    static let failurePrefix = "Scan failed. Nothing was changed. "
    /// How often the startup-disk capacity is read while it is on screen. One `statfs`, so it can follow a disk that fills by
    /// gigabytes a minute (a virtual machine being installed).
    static let capacityInterval: Duration = .seconds(10)

    private(set) var phase: Phase = .idle
    private(set) var capacity: Capacity = .unknown
    /// Progress of the scan in flight only; cleared when it ends.
    private(set) var progress: FfiProgress?
    /// The finished entries of the scan in flight, for the dial. A failed scan keeps them, so its ring shows how far it
    /// got; the next scan, a cancel or a result clears them.
    private(set) var dial: StorageDial?
    /// The folder the user chose to start from (Home or Choose Folder). Drill-down and ancestor rescans keep it.
    private(set) var scanRoot: String?
    /// The folder last asked for; it outlives a cancelled or failed scan, so "Scan Again" knows what to scan.
    private(set) var lastRequestedPath: String?
    /// When the scan behind the shown report finished. Sizes are a snapshot from then, never live.
    private(set) var scannedAt: Date?
    /// Every finished scan under the current root, by folder, so opening a folder they already hold (and going back up)
    /// shows it at once instead of scanning again. A new root clears it.
    @ObservationIgnored private var scans: [String: (report: FfiStorageReport, at: Date)] = [:]
    /// The folder still on screen while a folder inside it is opened by a scan: the list stays, its row shows the
    /// progress, and a cancel returns to it. Nil for any other scan, which shows the scanning stage.
    private(set) var opening: Shown?

    struct Shown: Equatable {
        let report: FfiStorageReport
        let path: String
        let at: Date?
    }
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var token: CancellationToken?
    /// The previous scan's call may still be unwinding in Rust after cancel; the next one waits so it is not refused as busy.
    @ObservationIgnored private var inFlight: Task<Void, Never>?
    private var inFlightScan: Int?
    var holdsSlot: Bool { inFlightScan != nil }
    /// A write on another screen (a Clean, a Kept rule, a Large Files move, an uninstall, a Homebrew run) holds core's gate alone
    /// and refuses this scan as busy. Another feature's scan does not (PR8). Set by `AppState`.
    @ObservationIgnored var writeElsewhere: () -> Bool = { false }
    /// Scan buttons are off, and a scan request is ignored, while a write elsewhere holds core's operation gate.
    var scanBlocked: Bool { writeElsewhere() }
    /// The write on another screen holding the scan up, by name (`AppState.runningWrite`).
    @ObservationIgnored var heldBy: () -> String? = { nil }
    /// A folder is asked for (a scan starts, or a kept scan opens): look v2's Storage Explorer leaves the disk's level for it. Set by `AppState`.
    @ObservationIgnored var onFolder: () -> Void = {}
    @ObservationIgnored var onScanSettled: () -> Void = {}
    /// A held Scan says why in its tooltip (SR6).
    var scanHeldReason: String? { heldBy().map(RunningScan.waitFor) }
    /// Told of every capacity read, nil when it failed: the menu bar's record takes each good one. Set by `AppState`.
    @ObservationIgnored var onCapacity: (FfiDiskCapacity?) -> Void = { _ in }
    /// A clean runs or its dots are in the air: the figure changes as they land (D277), or when the run ends with none, so neither the
    /// watch nor a reading made elsewhere moves it before. `refreshCapacity`, which both ends call, always does.
    @ObservationIgnored var holdsCapacity: () -> Bool = { false }
    @ObservationIgnored private var capacityGeneration = 0
    @ObservationIgnored private let engine: any StorageEngine

    /// A disk/folder comparison is shown only when native volume identities agree.
    private(set) var reportSharesStartupVolume = false
    @ObservationIgnored private let sameVolume: (String, String) -> Bool

    init(engine: any StorageEngine, sameVolume: @escaping (String, String) -> Bool = StorageState.sameVolume) {
        self.engine = engine
        self.sameVolume = sameVolume
    }

    nonisolated static func sameVolume(_ folder: String, _ mount: String) -> Bool {
        let keys: Set<URLResourceKey> = [.volumeIdentifierKey]
        guard let folderID = try? URL(fileURLWithPath: folder).resourceValues(forKeys: keys).volumeIdentifier,
              let mountID = try? URL(fileURLWithPath: mount).resourceValues(forKeys: keys).volumeIdentifier,
              let left = folderID as? NSObject, let right = mountID as? NSObject else { return false }
        return left.isEqual(right)
    }

    private func updateVolumeComparison() {
        guard let report, let disk = diskCapacity else { reportSharesStartupVolume = false; return }
        reportSharesStartupVolume = sameVolume(report.root.path, disk.mountPoint)
    }

    var isScanning: Bool { if case .scanning = phase { true } else { false } }
    var report: FfiStorageReport? { if case .loaded(let report, _) = phase { report } else { nil } }
    /// The folder shown or being scanned.
    var path: String? {
        switch phase {
        case .scanning(let path), .loaded(_, let path): path
        default: nil
        }
    }
    var diskCapacity: FfiDiskCapacity? { if case .available(let disk) = capacity { disk } else { nil } }

    // MARK: Chart data (no presentation)

    var children: [FfiSpaceNode] { report?.root.children ?? [] }
    var totalBytes: UInt64? { report?.root.bytes }
    var omittedCount: UInt64 { report?.root.omittedCount ?? 0 }
    var omittedBytes: UInt64 { report?.root.omittedBytes ?? 0 }
    /// Some size is a lower bound (unreadable or depth-limited).
    var skippedCount: UInt64 { report?.skippedCount ?? 0 }
    var depthLimitedCount: UInt64 { report?.depthLimitedCount ?? 0 }
    var otherVolumeCount: UInt64 { report?.otherVolumeCount ?? 0 }

    // MARK: Scan

    /// Starts an explicit scan of `path` as a new root. A scan already running is cancelled and replaced.
    @discardableResult
    func scan(_ path: String) -> Task<Void, Never>? {
        scans = [:]
        return start(path, root: path)
    }

    /// Opens a folder the loaded report listed: at once when a finished scan kept what is inside it, otherwise as a new
    /// explicit scan (core keeps only one level below the scanned folder's entries).
    @discardableResult
    func drillDown(into node: FfiSpaceNode) -> Task<Void, Never>? {
        guard node.isDirectory, children.contains(where: { $0.path == node.path }) else { return nil }
        guard let root = scanRoot else { return start(node.path, root: self.path ?? node.path) }
        return open(node.path, root: root)
    }

    /// A breadcrumb: the root or a folder between it and the last request, shown from a finished scan when one holds
    /// it, otherwise scanned again. The root stays.
    @discardableResult
    func reopen(_ path: String) -> Task<Void, Never>? {
        guard let root = scanRoot, let last = lastRequestedPath,
              Self.contains(root, path), Self.contains(path, last) else { return nil }
        return open(path, root: root)
    }

    /// A folder item of the disk's breakdown starts its own navigation root, even when a finished scan kept its contents.
    @discardableResult
    func openFolder(_ path: String) -> Task<Void, Never>? {
        if retained(path) != nil { return open(path, root: path) }
        return scan(path)
    }

    /// Whether opening `node` needs a scan: true unless a finished scan kept its entries.
    func needsScan(_ node: FfiSpaceNode) -> Bool { retained(node.path) == nil }

    private func open(_ path: String, root: String) -> Task<Void, Never>? {
        guard let held = retained(path) else {
            let shown = report.flatMap { report in self.path.map { Shown(report: report, path: $0, at: scannedAt) } }
            let task = start(path, root: root)
            if isScanning { opening = shown }
            return task
        }
        supersede()
        scanRoot = root
        onFolder()
        lastRequestedPath = path
        scannedAt = held.at
        phase = .loaded(report: held.report, path: path)
        updateVolumeComparison()
        return nil
    }

    /// `path` as a finished scan holds it: that scan itself, or one of its entries whose own entries it kept.
    private func retained(_ path: String) -> (report: FfiStorageReport, at: Date)? {
        if let scan = scans[path] { return scan }
        for scan in scans.values {
            guard let node = scan.report.root.children.first(where: { $0.path == path }), node.isDirectory, !node.children.isEmpty
            else { continue }
            let skipped = scan.report.skippedPaths.filter { Self.contains(path, $0) }
            // Only part of a scan: its file count and mounted volumes are not known for this folder alone.
            let report = FfiStorageReport(root: node, filesScanned: 0, skippedPaths: skipped, skippedCount: UInt64(skipped.count),
                                          depthLimitedCount: UInt64(node.children.filter(\.depthLimited).count), otherVolumeCount: 0,
                                          incomplete: node.unreadable || node.depthLimited)
            return (report, scan.at)
        }
        return nil
    }

    /// Rescans the root or a folder between it and the last request, keeping the root. Scan Again uses it.
    @discardableResult
    func rescan(_ path: String) -> Task<Void, Never>? {
        guard let root = scanRoot, let last = lastRequestedPath,
              Self.contains(root, path), Self.contains(path, last) else { return nil }
        return start(path, root: root)
    }

    /// Scans the last requested folder again, for Scan Again and after a cancelled or failed scan.
    @discardableResult
    func scanAgain() -> Task<Void, Never>? { lastRequestedPath.flatMap(rescan) }

    /// The root, then each folder down to the last request: what the breadcrumb shows.
    var crumbs: [(name: String, path: String)] {
        guard let root = scanRoot, let last = lastRequestedPath, Self.contains(root, last) else { return [] }
        var path = root
        var result = [(name: Self.displayName(root), path: root)]
        for part in last.dropFirst(root.count).split(separator: "/") {
            path = path == "/" ? "/\(part)" : "\(path)/\(part)"
            result.append((String(part), path))
        }
        return result
    }

    /// `path` is `ancestor` or inside it, compared by whole components.
    nonisolated static func contains(_ ancestor: String, _ path: String) -> Bool {
        path == ancestor || path.hasPrefix(ancestor == "/" ? "/" : ancestor + "/")
    }

    /// "Home" for the user's home folder, otherwise the last component.
    nonisolated static func displayName(_ path: String, home: String = NSHomeDirectory()) -> String {
        path == home ? "Home" : path == "/" ? "/" : (path as NSString).lastPathComponent
    }

    private func start(_ path: String, root: String) -> Task<Void, Never>? {
        guard !scanBlocked else { return nil }
        guard path.hasPrefix("/") else {
            supersede()
            phase = .failed(message: "Storage can only scan an absolute folder path.")
            return nil
        }
        supersede()
        onFolder()
        scanRoot = root
        lastRequestedPath = path
        let id = generation
        let token = CancellationToken()
        self.token = token
        phase = .scanning(path: path)
        dial = StorageDial(root: path)
        let previous = inFlight
        let engine = engine
        let relay = ProgressRelay { update in Task { @MainActor [weak self] in self?.receive(update, for: id) } }
        inFlightScan = id
        let task = Task {
            await previous?.value
            defer { if inFlightScan == id { inFlightScan = nil } }
            guard generation == id else { return }
            do {
                let report = try await engine.storageScan(path, token: token, progress: relay)
                guard generation == id else { return }
                finish(.loaded(report: report, path: path))
            } catch {
                guard generation == id else { return }
                finish(Self.failure(error))
            }
        }
        inFlight = task
        return task
    }

    /// Stops the running scan and releases the busy state at once. No result is kept: opening a folder goes back to the
    /// one on screen, any other scan ends cancelled.
    func cancel() {
        guard isScanning else { return }
        let shown = opening
        supersede()
        if let shown {
            lastRequestedPath = shown.path
            scannedAt = shown.at
            phase = .loaded(report: shown.report, path: shown.path)
        } else {
            phase = .cancelled
        }
        onScanSettled()
    }

    /// Invalidates whatever is running: its late answer can no longer apply.
    private func supersede() {
        generation += 1
        token?.cancel()
        token = nil
        progress = nil
        dial = nil
        opening = nil
    }

    private func finish(_ next: Phase) {
        opening = nil
        if case .loaded(let report, let path) = next {
            let at = Date()
            scannedAt = at
            scans[path] = (report, at)
        }
        // Only a failure keeps the dial: its ring stops where the scan did.
        if case .failed = next {} else { dial = nil }
        phase = next
        updateVolumeComparison()
        token = nil
        progress = nil
        onScanSettled()
    }

    private func receive(_ update: FfiProgress, for id: Int) {
        guard generation == id, isScanning else { return }
        // Every finished entry counts for the dial, even one that lands after a later one.
        dial?.record(completed: update.completed, total: update.total, message: update.message)
        if let current = progress, update.completed < current.completed { return }
        progress = update
    }

    private static func failure(_ error: any Error) -> Phase {
        switch error as? FfiError {
        case .Cancelled?: return .cancelled
        case .Busy?: return .failed(message: busyMessage)
        case .some(let ffi): return .failed(message: failurePrefix + ActionCopy.describe(ffi))
        case nil: return .failed(message: "Scan failed unexpectedly. Nothing was changed. \(error.localizedDescription)")
        }
    }

    /// Core's own message of a failure, without the prefix the failed stage's title already says.
    static func failureDetail(_ message: String) -> String {
        message.hasPrefix(failurePrefix) ? String(message.dropFirst(failurePrefix.count)) : message
    }

    // MARK: Capacity

    /// Reads the startup-disk capacity. Independent of the scan; a failed read is unavailable, never zero.
    @discardableResult
    func refreshCapacity() -> Task<Void, Never> { readCapacity(watching: false) }

    /// `watching`: the watch's own read, dropped when a hold began while it was under way.
    private func readCapacity(watching: Bool) -> Task<Void, Never> {
        capacityGeneration += 1
        let id = capacityGeneration
        let engine = engine
        return Task {
            let disk = await engine.diskCapacity()
            guard capacityGeneration == id, !(watching && holdsCapacity()) else { return }
            capacity = disk.map(Capacity.available) ?? .unavailable
            updateVolumeComparison()
            onCapacity(disk)
        }
    }

    /// A reading the menu bar's recorder made, which goes on while the window is covered and this watch stands still. A failed one keeps
    /// the last figure, and a read of this state's own still under way replaces it, since that one may follow a clean.
    func adopt(capacity reading: FfiDiskCapacity?) {
        guard let reading, !holdsCapacity() else { return }
        capacity = .available(reading)
        updateVolumeComparison()
    }
    /// The startup disk read now, for a caller that needs this very answer: `refreshCapacity` drops a read a newer one overtook.
    func capacityNow() async -> FfiDiskCapacity? { await engine.diskCapacity() }

    /// What the home's Trash held before `date` (`AppState.readOlderTrash`).
    func trashOlder(than date: Date) async -> FfiTrashOlder? { await engine.trashOlder(than: date) }

    /// Used bytes, or nil when the sample cannot be shown honestly (no total, or more free than total).
    nonisolated static func usedBytes(_ disk: FfiDiskCapacity) -> UInt64? {
        disk.totalBytes > 0 && disk.availableBytes <= disk.totalBytes ? disk.totalBytes - disk.availableBytes : nil
    }

    /// The volume's name without the data-volume suffix ("Macintosh HD - Data" → "Macintosh HD");
    /// a bare "Data" or an empty name reads "Startup disk".
    nonisolated static func diskTitle(_ disk: FfiDiskCapacity) -> String {
        var name = disk.name.trimmingCharacters(in: .whitespaces)
        if name.hasSuffix(" - Data") { name.removeLast(" - Data".count) }
        return name.isEmpty || name == "Data" ? "Startup disk" : name
    }

    /// Reads the capacity now and then every `interval` until the calling task is cancelled
    /// (the Overview tile leaving the screen, or the window hiding).
    func watchCapacity(every interval: Duration = capacityInterval) async {
        while !Task.isCancelled {
            if !holdsCapacity() { await readCapacity(watching: true).value }
            do { try await Task.sleep(for: interval) } catch { return }
        }
    }
}

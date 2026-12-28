import Foundation
import TinyEngine

/// Storage state against a fake engine. Storage Explorer is read-only; nothing here touches the filesystem.
@MainActor enum StorageTests {
    static func run() async throws {
        try await noScanOnInit()
        try await scanLoadsReport()
        try await lateCompletionIsIgnored()
        try await cancelYieldsNoResult()
        try await engineCancellationIsCancelled()
        try await errorsBecomeFailures()
        try await drillDownRescansChild()
        try await keptFoldersOpenWithoutScanning()
        try await openingKeepsTheListAndCancelReturns()
        try await capacityUnavailableIsNotZero()
        try await capacityIsIndependentOfScan()
        try await rootAndCrumbsSurviveDrillDown()
        try await rescanStaysInsideTheRoot()
        try await scanAgainAfterCancel()
        try await scansWaitForTheOtherScreen()
        try await capacityWatchRefreshesAndStops()
        try await everyWriteReadsTheDiskForTheMenuBarToo()
        try await theMenuBarKeepsTheNewestDiskReading()
        try await theRecordersDiskReadingReachesTheWindow()
        try await aFlightHoldsTheDiskFigure()
        try diskFiguresNeverInventZero()
        try heroFiguresSplitTheDisk()
        try await volumeComparisonRequiresNativeEvidence()
        try dialKeepsFinishOrder()
        try dialTicksAndNames()
        try await dialBelongsToOneScan()
        print("PASS: 25 storage checks (no scan on init, loaded report, late completion, cancel, engine cancel, errors/busy, drill-down, kept folders open at once, opening keeps the list, unavailable capacity, capacity independence, root and crumbs, ancestor rescan, scan again, scans wait for the other screen, capacity watch, a write's end reads the disk for the window and the menu bar, the menu bar keeps the newest disk reading, the recorder's disk reading reaches the window, a flight holds the disk figure, disk figures, hero figures and copy, dial finish order, dial ticks and names, dial per scan and failed stop point)")
    }

    private static func noScanOnInit() async throws {
        let engine = FakeStorageEngine()
        let state = StorageState(engine: engine)
        await Task.yield()
        try check(state.phase == .idle && state.capacity == .unknown, "a new state is idle and unread")
        let scanned = await engine.scanned
        try check(scanned.isEmpty, "nothing scans on init or navigation")
    }

    private static func scanLoadsReport() async throws {
        let engine = FakeStorageEngine()
        await engine.use("/Users/a", report: report("/Users/a", children: [dir("/Users/a/Docs", 70), dir("/Users/a/Pics", 30)],
                                                   omittedCount: 4, omittedBytes: 9, incomplete: true))
        let state = StorageState(engine: engine)
        let task = state.scan("/Users/a")
        try check(state.phase == .scanning(path: "/Users/a") && state.isScanning, "scan shows scanning at once")
        await task?.value
        try check(state.path == "/Users/a" && state.children.map(\.path) == ["/Users/a/Docs", "/Users/a/Pics"], "loaded children")
        try check(state.omittedCount == 4 && state.omittedBytes == 9 && state.report?.incomplete == true, "omitted entries and incompleteness exposed")
        try check(state.skippedCount == 2 && state.depthLimitedCount == 1 && state.otherVolumeCount == 3, "skipped, depth-limited and other-volume counts exposed")
        try check(state.progress == nil, "progress cleared when the scan ends")
    }

    /// An earlier scan finishing after a newer one started must not replace the newer result.
    private static func lateCompletionIsIgnored() async throws {
        let engine = FakeStorageEngine()
        await engine.use("/a", report: report("/a", children: []))
        await engine.use("/b", report: report("/b", children: []))
        await engine.hold("/a")
        let state = StorageState(engine: engine)
        let first = state.scan("/a")
        try await waitFor { await engine.heldCount == 1 }
        let second = state.scan("/b")
        await engine.release("/a")
        await first?.value
        try check(state.phase == .scanning(path: "/b") || state.path == "/b", "the stale /a answer does not replace the newer scan")
        await second?.value
        try check(state.path == "/b" && state.report?.root.path == "/b", "newer scan result stands")
        let order = await engine.scanned
        try check(order == ["/a", "/b"], "the replaced scan finished before the next one started")
    }

    private static func cancelYieldsNoResult() async throws {
        let engine = FakeStorageEngine()
        await engine.use("/a", report: report("/a", children: [dir("/a/x", 5)]))
        await engine.hold("/a")
        let state = StorageState(engine: engine)
        let task = state.scan("/a")
        try await waitFor { await engine.heldCount == 1 }
        state.cancel()
        try check(state.phase == .cancelled && !state.isScanning && state.report == nil, "cancel releases busy at once with no report")
        let cancelled = await engine.lastToken?.isCancelled()
        try check(cancelled == true, "the engine token is cancelled")
        await engine.release("/a")
        await task?.value
        try check(state.phase == .cancelled && state.report == nil, "a late success after cancel is dropped")
        state.cancel()
        try check(state.phase == .cancelled, "cancel with nothing running changes nothing")
        let again = state.scan("/a")
        await again?.value
        try check(state.report != nil, "a new explicit scan works after cancel")
    }

    private static func engineCancellationIsCancelled() async throws {
        let engine = FakeStorageEngine()
        await engine.fail("/a", with: .Cancelled)
        let state = StorageState(engine: engine)
        await state.scan("/a")?.value
        try check(state.phase == .cancelled && state.report == nil, "Cancelled from the engine is cancelled, not failed")
    }

    private static func errorsBecomeFailures() async throws {
        let engine = FakeStorageEngine()
        await engine.fail("/a", with: .Busy)
        await engine.fail("/b", with: .Io(detail: "denied"))
        let state = StorageState(engine: engine)
        await state.scan("/a")?.value
        try check(state.phase == .failed(message: StorageState.busyMessage) && state.report == nil, "busy is a failed outcome")
        await state.scan("/b")?.value
        guard case .failed(let message) = state.phase else { throw CheckFailure(message: "io error should fail") }
        try check(message.hasPrefix("Scan failed") && state.report == nil, "other errors fail without a report")
        try check(message == "Scan failed. Nothing was changed. denied", "the error reads as Rust's detail, not a Swift dump: \(message)")
        let before = await engine.scanned.count
        try check(state.scan("relative/path") == nil, "a relative path is refused")
        guard case .failed = state.phase else { throw CheckFailure(message: "relative path should fail") }
        let after = await engine.scanned.count
        try check(after == before, "a refused path never reaches the engine")
    }

    private static func drillDownRescansChild() async throws {
        let engine = FakeStorageEngine()
        await engine.use("/a", report: report("/a", children: [dir("/a/x", 5), file("/a/f", 1)]))
        await engine.use("/a/x", report: report("/a/x", children: [dir("/a/x/y", 2)]))
        let state = StorageState(engine: engine)
        await state.scan("/a")?.value
        try check(state.drillDown(into: file("/a/f", 1)) == nil, "a file cannot be drilled into")
        try check(state.drillDown(into: dir("/elsewhere", 1)) == nil, "a folder the report did not list cannot be scanned")
        await state.drillDown(into: dir("/a/x", 5))?.value
        try check(state.path == "/a/x" && state.children.map(\.path) == ["/a/x/y"], "drill-down is a new scan of the child")
        let calls = await engine.scanned
        try check(calls == ["/a", "/a/x"], "exactly two explicit scans")
    }

    /// Core keeps one level below the scanned folder's entries: opening such an entry, and going back up, needs no scan.
    private static func keptFoldersOpenWithoutScanning() async throws {
        var library = node("/h/Library", 7, directory: true, children: [dir("/h/Library/Caches", 4), dir("/h/Library/Mail", 0)])
        library.unreadable = true
        let engine = FakeStorageEngine()
        var home = report("/h", children: [library, dir("/h/Empty", 0)])
        home.skippedPaths = ["/h/Library/Mail", "/h/Other"]
        await engine.use("/h", report: home)
        await engine.use("/h/Library/Caches", report: report("/h/Library/Caches", children: [dir("/h/Library/Caches/pip", 4)]))
        let state = StorageState(engine: engine)
        await state.scan("/h")?.value
        let at = state.scannedAt
        try check(!state.needsScan(library) && state.needsScan(dir("/h/Empty", 0)), "an entry whose entries were kept opens at once")
        try check(state.drillDown(into: library) == nil && state.path == "/h/Library" && state.children.map(\.name) == ["Caches", "Mail"],
                  "opening a kept folder shows it without a scan")
        try check(state.report?.skippedPaths == ["/h/Library/Mail"] && state.report?.incomplete == true && state.scannedAt == at,
                  "the folder keeps its own unreadable paths, its lower bound and the scan's time")
        try check(state.crumbs.map(\.path) == ["/h", "/h/Library"], "the path shows the opened folder")
        await state.drillDown(into: dir("/h/Library/Caches", 4))?.value
        try check(state.path == "/h/Library/Caches" && state.children.map(\.name) == ["pip"], "a folder past what was kept is scanned")
        try check(state.reopen("/h") == nil && state.path == "/h" && state.children.count == 2, "going back up shows the finished scan")
        try check(state.crumbs.count == 1 && state.drillDown(into: library) == nil && state.path == "/h/Library",
                  "the path shortens, and the kept folder opens at once again")
        let calls = await engine.scanned
        try check(calls == ["/h", "/h/Library/Caches"], "only the root and the folder past what was kept were scanned")
        await state.scan("/h/Library/Caches")?.value
        try check(state.reopen("/h") == nil && state.path == "/h/Library/Caches", "a new root forgets the scans under the old one")
    }

    /// A folder past what was kept is a scan, but the list stays on screen and a cancel goes back to it.
    private static func openingKeepsTheListAndCancelReturns() async throws {
        let engine = FakeStorageEngine()
        await engine.use("/a", report: report("/a", children: [dir("/a/x", 5)]))
        await engine.use("/a/x", report: report("/a/x", children: [dir("/a/x/y", 2)]))
        let state = StorageState(engine: engine)
        await state.scan("/a")?.value
        await engine.hold("/a/x")
        let held = state.drillDown(into: dir("/a/x", 5))
        try check(state.isScanning && state.opening?.path == "/a" && state.opening?.report.root.path == "/a",
                  "opening a folder keeps the one on screen")
        try await waitFor { await engine.heldCount == 1 }
        state.cancel()
        try check(state.path == "/a" && state.report?.root.path == "/a" && state.lastRequestedPath == "/a" && state.opening == nil,
                  "a cancel goes back to the folder on screen, not to a cancelled stage")
        await engine.release("/a/x")
        await held?.value
        await state.drillDown(into: dir("/a/x", 5))?.value
        try check(state.path == "/a/x" && state.opening == nil, "a finished opening shows the new folder")
        await engine.hold("/a/x")
        let again = state.scanAgain()
        try check(state.isScanning && state.opening == nil, "Scan Again shows the scanning stage")
        state.cancel()
        try check(state.phase == .cancelled, "and its cancel ends cancelled")
        await engine.release("/a/x")
        await again?.value
    }

    private static func capacityUnavailableIsNotZero() async throws {
        let engine = FakeStorageEngine()
        let state = StorageState(engine: engine)
        await state.refreshCapacity().value
        try check(state.capacity == .unavailable && state.diskCapacity == nil, "no sample stays unavailable, never zero")
        let disk = FfiDiskCapacity(name: "Data", mountPoint: "/System/Volumes/Data", totalBytes: 100, availableBytes: 40)
        await engine.use(capacity: disk)
        await state.refreshCapacity().value
        try check(state.diskCapacity == disk, "a trustworthy sample is shown")
        await engine.use(capacity: nil)
        await state.refreshCapacity().value
        try check(state.diskCapacity == nil && state.capacity == .unavailable, "a later missing sample drops the old value")
    }

    private static func capacityIsIndependentOfScan() async throws {
        let engine = FakeStorageEngine()
        await engine.use(capacity: FfiDiskCapacity(name: "Data", mountPoint: "/", totalBytes: 10, availableBytes: 5))
        await engine.use("/a", report: report("/a", children: []))
        await engine.hold("/a")
        let state = StorageState(engine: engine)
        let scan = state.scan("/a")
        try await waitFor { await engine.heldCount == 1 }
        await state.refreshCapacity().value
        try check(state.diskCapacity != nil && state.isScanning, "capacity refreshes while a scan runs")
        state.cancel()
        try check(state.diskCapacity != nil, "cancelling a scan keeps the capacity")
        await engine.release("/a")
        await scan?.value
        await state.scan("/a")?.value
        try check(state.diskCapacity != nil && state.report != nil, "scan results never alter capacity")
    }

    private static func rootAndCrumbsSurviveDrillDown() async throws {
        let engine = FakeStorageEngine()
        await engine.use("/u/me", report: report("/u/me", children: [dir("/u/me/Library", 9)]))
        await engine.use("/u/me/Library", report: report("/u/me/Library", children: [dir("/u/me/Library/Caches", 4)]))
        let state = StorageState(engine: engine)
        try check(state.crumbs.isEmpty && state.scannedAt == nil, "nothing to show before a scan")
        await state.scan("/u/me")?.value
        let first = state.scannedAt
        try check(first != nil && state.scanRoot == "/u/me", "a loaded scan records its root and time")
        await state.drillDown(into: dir("/u/me/Library", 9))?.value
        try check(state.scanRoot == "/u/me" && state.crumbs.map(\.path) == ["/u/me", "/u/me/Library"], "drill-down keeps the root")
        try check(state.crumbs.map(\.name) == ["me", "Library"], "crumb names are path components")
        try check(StorageState.displayName("/Users/x", home: "/Users/x") == "Home" && StorageState.displayName("/") == "/", "home and root names")
        try check(StorageState.contains("/a", "/a/b") && !StorageState.contains("/a", "/ab") && StorageState.contains("/", "/x"),
                  "containment is by whole components")
    }

    private static func rescanStaysInsideTheRoot() async throws {
        let engine = FakeStorageEngine()
        await engine.use("/r", report: report("/r", children: [dir("/r/a", 5)]))
        await engine.use("/r/a", report: report("/r/a", children: [dir("/r/a/b", 2)]))
        await engine.use("/r/a/b", report: report("/r/a/b", children: []))
        let state = StorageState(engine: engine)
        try check(state.rescan("/r") == nil, "no ancestor rescan before a root exists")
        await state.scan("/r")?.value
        await state.drillDown(into: dir("/r/a", 5))?.value
        await state.drillDown(into: dir("/r/a/b", 2))?.value
        try check(state.rescan("/elsewhere") == nil && state.rescan("/r/a/c") == nil, "only the root or a folder on the current path")
        await state.rescan("/r/a")?.value
        try check(state.path == "/r/a" && state.scanRoot == "/r" && state.crumbs.count == 2, "an ancestor rescans and the crumbs shorten")
        let calls = await engine.scanned
        try check(calls == ["/r", "/r/a", "/r/a/b", "/r/a"], "every move is one explicit scan")
    }

    private static func scanAgainAfterCancel() async throws {
        let engine = FakeStorageEngine()
        await engine.use("/a", report: report("/a", children: [dir("/a/x", 1)]))
        await engine.hold("/a")
        let state = StorageState(engine: engine)
        try check(state.scanAgain() == nil, "nothing to scan again yet")
        let held = state.scan("/a")
        try await waitFor { await engine.heldCount == 1 }
        state.cancel()
        try check(state.lastRequestedPath == "/a" && state.path == nil, "a cancelled scan remembers what was asked")
        await engine.release("/a")
        await held?.value
        await state.scanAgain()?.value
        try check(state.report?.root.path == "/a" && state.scanRoot == "/a", "Scan Again repeats the request")
    }

    /// A write elsewhere holds core's gate alone: a scan is not started, and its buttons are off, until it ends. Another screen's scan
    /// holds nothing up (PR8; `ParallelScansTests` has the rest).
    private static func scansWaitForTheOtherScreen() async throws {
        let engine = FakeStorageEngine()
        await engine.use("/a", report: report("/a", children: []))
        let blocked = StorageState(engine: engine)
        blocked.writeElsewhere = { true }
        try check(blocked.scanBlocked && blocked.scan("/a") == nil && blocked.phase == .idle, "a Storage scan is ignored while a write elsewhere holds the gate")
        let untouched = await engine.scanned
        try check(untouched.isEmpty, "the refused scan never reached core")

        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-gate-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let held = FakeStorageEngine()
        await held.use("/a", report: report("/a", children: []))
        await held.hold("/a")
        let state = AppState(storageEngine: held, markerDirectory: directory)
        try check(!state.clean.scanBlocked && !state.storage.scanBlocked, "nothing runs, so neither screen is blocked")
        let running = state.storage.scan("/a")
        try await waitFor { await held.heldCount == 1 }
        try check(!state.clean.scanBlocked && state.clean.scanElsewhere() == "Storage is scanning",
                  "a Storage scan leaves Clean's scan free and holds only Clean's writes up")
        await held.release("/a")
        await running?.value
        try check(state.clean.scanElsewhere() == nil, "Clean's writes are free again once the Storage scan finishes")
    }

    /// A machine whose disk read can be overtaken: `whileReading` runs before the read returns.
    private struct StillMachine: MachineEngine {
        var capacity: FfiDiskCapacity?
        var whileReading: @MainActor @Sendable () -> Void = {}
        func machineUsage() async -> FfiSystemUsage {
            FfiSystemUsage(cpuPercent: nil, cpuWarmingUp: true, memoryUsedBytes: nil, memoryTotalBytes: nil, memoryAppsBytes: nil, memoryWiredBytes: nil,
                           memoryCompressedBytes: nil, cpuCores: [], cpuBrand: nil, logicalCores: nil, loadAverage: nil, swapUsedBytes: nil,
                           swapTotalBytes: nil, memoryPressure: nil)
        }
        func diskCapacity() async -> FfiDiskCapacity? {
            await whileReading()
            return capacity
        }
    }

    @MainActor private final class RecorderBox { var recorder: MachineRecorder? }

    private static func theMenuBarKeepsTheNewestDiskReading() async throws {
        @Sendable func disk(free: UInt64) -> FfiDiskCapacity { FfiDiskCapacity(name: "Data", mountPoint: "/", totalBytes: 1_000, availableBytes: free) }
        let box = RecorderBox()
        let recorder = MachineRecorder(engine: StillMachine(capacity: disk(free: 100), whileReading: { box.recorder?.adopt(disk: disk(free: 300)) }),
                                       battery: { .absent }, regions: [])
        await recorder.sampleOnce()
        try check(recorder.disk?.availableBytes == 100, "the recorder's own read shows when nothing newer came")
        recorder.adopt(disk: nil)
        try check(recorder.disk?.availableBytes == 100, "a failed read elsewhere keeps the last figure")
        let overtaken = MachineRecorder(engine: StillMachine(capacity: disk(free: 100), whileReading: { box.recorder?.adopt(disk: disk(free: 300)) }),
                                        battery: { .absent }, regions: [])
        box.recorder = overtaken
        await overtaken.sampleOnce()
        try check(overtaken.disk?.availableBytes == 300, "a read begun before a clean ended never replaces the one made after it")
    }

    /// A tracked write that ends, whichever feature ran it and whatever its result, reads the disk at once, and the menu bar's record takes
    /// the same reading instead of waiting up to a minute for its own tick.
    private static func everyWriteReadsTheDiskForTheMenuBarToo() async throws {
        @Sendable func disk(free: UInt64) -> FfiDiskCapacity { FfiDiskCapacity(name: "Data", mountPoint: "/", totalBytes: 1_000, availableBytes: free) }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-storage-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let engine = FakeStorageEngine()
        await engine.use(capacity: disk(free: 100))
        let state = AppState(storageEngine: engine, markerDirectory: directory)
        let recorder = MachineRecorder(engine: StillMachine(), battery: { .absent }, regions: [])
        state.machine = recorder
        await state.storage.refreshCapacity().value
        try check(state.storage.diskCapacity?.availableBytes == 100 && recorder.disk?.availableBytes == 100, "the window's own read reaches the menu bar")

        let write = UUID()
        try check(state.actions.beginTracked(write, summary: "Clean Docker"), "the write starts")
        await engine.use(capacity: disk(free: 300))
        let running = await engine.capacityReads
        try check(running == 1, "nothing is read while it runs")
        state.actions.endTracked(write)
        for _ in 0..<400 where recorder.disk?.availableBytes != 300 { try await Task.sleep(for: .milliseconds(5)) }
        try check(state.storage.diskCapacity?.availableBytes == 300 && recorder.disk?.availableBytes == 300, "both show what the write freed")
        let ended = await engine.capacityReads
        try check(ended == 2, "one read serves both")
        state.actions.endTracked(write)
        await Task.yield()
        let later = await engine.capacityReads
        try check(later == 2, "a write that already ended reads nothing")
    }

    /// The window's own watch stands still while the window is covered; the menu bar's record goes on, and the Disk tile shows its reading
    /// instead of the last one from before.
    private static func theRecordersDiskReadingReachesTheWindow() async throws {
        @Sendable func disk(free: UInt64) -> FfiDiskCapacity { FfiDiskCapacity(name: "Data", mountPoint: "/", totalBytes: 1_000, availableBytes: free) }
        let engine = FakeStorageEngine()
        await engine.use(capacity: disk(free: 600))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-storage-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let state = AppState(storageEngine: engine, markerDirectory: directory)
        await state.storage.refreshCapacity().value
        state.machine = MachineRecorder(engine: StillMachine(capacity: disk(free: 100)), battery: { .absent }, regions: [])
        await state.machine?.sampleOnce()
        try check(state.storage.diskCapacity?.availableBytes == 100, "the tile follows a disk that fills with the window covered")
        let reads = await engine.capacityReads
        try check(reads == 1, "with no read of the window's own")
        state.machine = MachineRecorder(engine: StillMachine(), battery: { .absent }, regions: [])
        await state.machine?.sampleOnce()
        try check(state.storage.diskCapacity?.availableBytes == 100, "a failed read of the recorder's keeps the last figure")
        try check(StorageState.capacityInterval <= .seconds(10), "on screen the figure is seconds old, not a minute")
    }

    /// The Disk figure changes as a clean's dots land on its tile (D277), so nothing else moves it while they fly.
    private static func aFlightHoldsTheDiskFigure() async throws {
        @Sendable func disk(free: UInt64) -> FfiDiskCapacity { FfiDiskCapacity(name: "Data", mountPoint: "/", totalBytes: 1_000, availableBytes: free) }
        let engine = FakeStorageEngine()
        await engine.use(capacity: disk(free: 100))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-storage-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let state = AppState(storageEngine: engine, markerDirectory: directory)
        await state.storage.refreshCapacity().value
        await engine.use(capacity: disk(free: 300))
        state.boardFlight = BoardFlight.make(BoardRemoval(tile: BoardClean.smartCleanID, freed: BoardFlight.least), at: Date())
        try check(state.boardFlight != nil, "the dots fly")
        let watch = Task { await state.storage.watchCapacity(every: .milliseconds(5)) }
        state.storage.adopt(capacity: disk(free: 300))
        try await Task.sleep(for: .milliseconds(50))
        let held = await engine.capacityReads
        try check(held == 1 && state.storage.diskCapacity?.availableBytes == 100, "neither the watch nor the recorder moves the figure")
        state.boardFlight = nil
        for _ in 0..<400 where state.storage.diskCapacity?.availableBytes != 300 { try await Task.sleep(for: .milliseconds(5)) }
        try check(state.storage.diskCapacity?.availableBytes == 300, "and the watch goes on once they landed")
        watch.cancel()
        await watch.value
    }

    private static func capacityWatchRefreshesAndStops() async throws {
        let engine = FakeStorageEngine()
        await engine.use(capacity: FfiDiskCapacity(name: "Data", mountPoint: "/", totalBytes: 10, availableBytes: 4))
        let state = StorageState(engine: engine)
        let watch = Task { await state.watchCapacity(every: .milliseconds(5)) }
        for _ in 0..<400 where await engine.capacityReads < 3 { try await Task.sleep(for: .milliseconds(5)) }
        try check(state.diskCapacity?.availableBytes == 4, "the watch reads the capacity at once and again later")
        watch.cancel()
        await watch.value
        let stopped = await engine.capacityReads
        try await Task.sleep(for: .milliseconds(30))
        let later = await engine.capacityReads
        try check(later == stopped, "a cancelled watch reads nothing more")
        let scanned = await engine.scanned
        try check(scanned.isEmpty, "the capacity watch never scans")
    }

    private static func diskFiguresNeverInventZero() throws {
        let disk = { (name: String, total: UInt64, free: UInt64) in FfiDiskCapacity(name: name, mountPoint: "/", totalBytes: total, availableBytes: free) }
        try check(StorageState.usedBytes(disk("x", 100, 40)) == 60, "used is total minus free")
        try check(StorageState.usedBytes(disk("x", 0, 0)) == nil && StorageState.usedBytes(disk("x", 10, 20)) == nil, "an impossible sample shows no figure")
        try check(StorageState.diskTitle(disk("Macintosh HD - Data", 1, 0)) == "Macintosh HD", "the data-volume suffix is dropped")
        try check(StorageState.diskTitle(disk("Data", 1, 0)) == "Startup disk" && StorageState.diskTitle(disk(" ", 1, 0)) == "Startup disk",
                  "a bare data volume reads as the startup disk")
    }

    /// The Storage hero: the folder's total and counts, and a disk bar only from a usable reading.
    private static func heroFiguresSplitTheDisk() throws {
        let disk = { (total: UInt64, free: UInt64) in FfiDiskCapacity(name: "Macintosh HD", mountPoint: "/", totalBytes: total, availableBytes: free) }
        let home = report("/Users/a", children: [dir("/Users/a/Docs", 70), dir("/Users/a/Pics", 30)], omittedCount: 4, omittedBytes: 9, incomplete: true)
        let figures = HeroFigures.Storage(home, disk: disk(1_000, 300), home: "/Users/a", sameVolume: true)
        try check(figures.folderName == "Home" && figures.folderBytes == 109 && figures.isLowerBound, "the home folder reads Home, at least its total")
        try check(figures.disk == HeroFigures.Storage.Disk(folderBytes: 109, otherUsedBytes: 591, freeBytes: 300, totalBytes: 1_000),
                  "the disk splits into the folder, the rest of the used space and free space")
        let docs = HeroFigures.Storage(report("/Users/a/Docs", children: [dir("/Users/a/Docs/x", 900)]), disk: disk(1_000, 400), home: "/Users/a", sameVolume: true)
        try check(docs.folderName == "Docs" && !docs.isLowerBound, "another folder reads its own name")
        try check(docs.disk == HeroFigures.Storage.Disk(folderBytes: 600, otherUsedBytes: 0, freeBytes: 400, totalBytes: 1_000),
                  "a folder larger than the used space fills the used part, never more")
        try check(HeroFigures.Storage(home, disk: nil).disk == nil && HeroFigures.Storage(home, disk: disk(10, 20), sameVolume: true).disk == nil,
                  "no reading, or an impossible one, draws no disk bar")
    }

    private static func volumeComparisonRequiresNativeEvidence() async throws {
        let report = report("/external/project", children: [dir("/external/project/build", 900)])
        let disk = FfiDiskCapacity(name: "Startup", mountPoint: "/", totalBytes: 1_000, availableBytes: 300)
        try check(HeroFigures.Storage(report, disk: disk).disk == nil,
                  "unknown volume identity cannot turn an external scan into part of the startup disk")
        let engine = FakeStorageEngine()
        await engine.use(capacity: disk)
        await engine.use(report.root.path, report: report)
        for matches in [false, true] {
            let storage = StorageState(engine: engine, sameVolume: { folder, mount in
                matches && folder == "/external/project" && mount == "/"
            })
            await storage.refreshCapacity().value
            try check(!storage.reportSharesStartupVolume, "capacity alone proves no folder/disk relationship")
            await storage.scan(report.root.path)?.value
            try check(storage.reportSharesStartupVolume == matches,
                      "the loaded report uses positive volume evidence, never path spelling")
            await engine.use(capacity: nil)
            await storage.refreshCapacity().value
            try check(!storage.reportSharesStartupVolume, "losing capacity invalidates a previous comparison")
            await engine.use(capacity: disk)
        }
        try check(!StorageState.sameVolume("/tinysift-missing-volume-proof", "/"), "unreadable native identity is unknown")
        try check(StorageState.sameVolume(NSHomeDirectory(), NSHomeDirectory()), "the native identity agrees for one existing volume")
        try check(HeroFigures.Storage(report, disk: disk, sameVolume: false).disk == nil
                  && HeroFigures.Storage(report, disk: disk, sameVolume: true).disk != nil,
                  "only positive same-volume evidence enables portion arithmetic")
    }

    /// Core reports finished entries from parallel threads, so they can land out of order or twice.
    private static func dialKeepsFinishOrder() throws {
        var dial = StorageDial(root: "/r")
        try check(dial.total == nil && dial.ticks == nil && dial.newest == nil && dial.fraction == 0, "no total before core's first event")
        dial.record(completed: 0, total: 32, message: "Reading directory sizes")
        try check(dial.total == 32 && dial.completed == 0 && dial.finished.isEmpty && dial.newest == nil, "the status line is not an entry")
        dial.record(completed: 3, total: 32, message: "/r/c")
        dial.record(completed: 1, total: 32, message: "/r/a")
        try check(dial.completed == 3 && dial.newest == "c", "a late entry never moves the newest back")
        dial.record(completed: 2, total: 32, message: "/r/b")
        dial.record(completed: 3, total: 32, message: "/r/c")
        try check(dial.finished == [1: "/r/a", 2: "/r/b", 3: "/r/c"] && dial.completed == 3, "a gap fills in its own slot; a duplicate changes nothing")
        try check(dial.ticks == 32 && dial.fraction == 3.0 / 32, "one tick per entry, filled to the highest finished slot")
    }

    private static func dialTicksAndNames() throws {
        let dial = { (total: UInt64) in
            var dial = StorageDial(root: "/r")
            dial.record(completed: 0, total: total, message: "Reading directory sizes")
            return dial
        }
        try check(dial(StorageDial.tickCap).ticks == 60 && dial(61).ticks == nil, "ticks up to 60 entries, a continuous ring above")
        try check(dial(0).ticks == 0 && dial(0).fraction == 0, "an empty folder divides by nothing")
        try check(StorageDial.name("/Users/me/Library", root: "/Users/me", home: "/Users/me") == "~/Library", "home entries read ~/name")
        try check(StorageDial.name("/Users/me/Library/Caches", root: "/Users/me/Library", home: "/Users/me") == "Caches", "elsewhere the entry's own name")
        let long = StorageDial.name("/r/com.apple.bluetooth.services.cloud", root: "/r", home: "/Users/me")
        try check(long.count == StorageDial.nameLimit && long.hasPrefix("com.apple.blue…") && long.hasSuffix("ervices.cloud"),
                  "a long name loses its middle: \(long)")
    }

    /// The dial shows only the scan in flight, and a failed scan keeps how far it got until the next scan.
    private static func dialBelongsToOneScan() async throws {
        let engine = FakeStorageEngine()
        let events = [FfiProgress(operation: "space-lens", completed: 0, total: 32, message: "Reading directory sizes"),
                      FfiProgress(operation: "space-lens", completed: 2, total: 32, message: "/a/y"),
                      FfiProgress(operation: "space-lens", completed: 1, total: 32, message: "/a/x")]
        await engine.send("/a", events)
        await engine.fail("/a", with: .Io(detail: "gone"))
        await engine.hold("/a")
        let state = StorageState(engine: engine)
        let failing = state.scan("/a")
        try check(state.dial == StorageDial(root: "/a"), "a new scan starts an empty dial")
        try await waitFor { state.dial?.finished.count == 2 }
        try check(state.dial?.completed == 2 && state.dial?.newest == "y" && state.dial?.total == 32, "events land in their slots")
        await engine.release("/a")
        await failing?.value
        guard case .failed(let message) = state.phase else { throw CheckFailure(message: "the scan should fail") }
        try check(state.dial?.completed == 2 && state.dial?.fraction == 2.0 / 32, "a failed scan keeps where it stopped")
        try check(StorageState.failureDetail(message) == "gone" && StorageState.failureDetail(StorageState.busyMessage) == StorageState.busyMessage,
                  "the failed stage shows core's own message")
        await engine.use("/b", report: report("/b", children: []))
        await engine.hold("/b")
        let next = state.scan("/b")
        try check(state.dial?.root == "/b" && state.dial?.finished.isEmpty == true && state.dial?.total == nil, "nothing from the failed scan shows")
        try await waitFor { await engine.heldCount == 1 }
        state.cancel()
        try check(state.dial == nil, "cancel clears the dial")
        await engine.release("/b")
        await next?.value
        await state.scan("/b")?.value
        try check(state.report != nil && state.dial == nil, "a result clears the dial")
    }

    // MARK: Fixtures

    private static func waitFor(_ condition: @escaping () async -> Bool) async throws {
        for _ in 0..<2_000 where !(await condition()) { await Task.yield() }
        let reached = await condition()
        try check(reached, "condition reached")
    }

    nonisolated static func node(_ path: String, _ bytes: UInt64, directory: Bool, children: [FfiSpaceNode] = [],
                                 omittedCount: UInt64 = 0, omittedBytes: UInt64 = 0) -> FfiSpaceNode {
        FfiSpaceNode(name: (path as NSString).lastPathComponent, path: path, bytes: bytes, allocatedBytes: bytes, ageSeconds: 0,
                     isDirectory: directory, children: children, omittedCount: omittedCount, omittedBytes: omittedBytes,
                     unreadable: false, depthLimited: false)
    }
    nonisolated static func dir(_ path: String, _ bytes: UInt64) -> FfiSpaceNode { node(path, bytes, directory: true) }
    nonisolated static func file(_ path: String, _ bytes: UInt64) -> FfiSpaceNode { node(path, bytes, directory: false) }

    nonisolated static func report(_ root: String, children: [FfiSpaceNode], omittedCount: UInt64 = 0, omittedBytes: UInt64 = 0,
                                   incomplete: Bool = false) -> FfiStorageReport {
        let total = children.reduce(omittedBytes) { $0 + $1.bytes }
        return FfiStorageReport(root: node(root, total, directory: true, children: children, omittedCount: omittedCount, omittedBytes: omittedBytes),
                                filesScanned: 10, skippedPaths: ["/denied"], skippedCount: 2, depthLimitedCount: 1,
                                otherVolumeCount: 3, incomplete: incomplete)
    }
}

/// Scripted storage engine for checks; a held scan answers only when released.
actor FakeStorageEngine: StorageEngine {
    private var reports: [String: FfiStorageReport] = [:]
    private var failures: [String: FfiError] = [:]
    private var events: [String: [FfiProgress]] = [:]
    private var capacity: FfiDiskCapacity?
    private var holding: Set<String> = []
    private var held: [String: CheckedContinuation<Void, Never>] = [:]
    private(set) var scanned: [String] = []
    private(set) var lastToken: CancellationToken?

    var heldCount: Int { held.count }
    func use(_ root: String, report: FfiStorageReport) { reports[root] = report }
    func fail(_ root: String, with error: FfiError) { failures[root] = error }
    /// Progress events `root`'s scan sends, in this order, instead of the default one.
    func send(_ root: String, _ events: [FfiProgress]) { self.events[root] = events }
    func use(capacity: FfiDiskCapacity?) { self.capacity = capacity }
    func hold(_ root: String) { holding.insert(root) }
    func release(_ root: String) {
        holding.remove(root)
        held.removeValue(forKey: root)?.resume()
    }

    func storageScan(_ root: String, token: CancellationToken, progress: any ProgressListener) async throws -> FfiStorageReport {
        scanned.append(root)
        lastToken = token
        for event in events[root] ?? [FfiProgress(operation: "storage", completed: 1, total: nil, message: "fixture")] {
            progress.onProgress(progress: event)
        }
        if holding.contains(root) { await withCheckedContinuation { held[root] = $0 } }
        if let error = failures[root] { throw error }
        return reports[root] ?? StorageTests.report(root, children: [])
    }

    private var trash = FfiTrashReading.unreadable
    private(set) var trashReads = 0
    private var trashHolds = false
    private var trashHeld: CheckedContinuation<Void, Never>?
    var holdsTrash: Bool { trashHeld != nil }
    func use(trash: FfiTrashReading) { self.trash = trash }
    /// The next reading waits for `releaseTrash`, with what the Trash held when it began.
    func holdTrash() { trashHolds = true }
    func releaseTrash() {
        trashHolds = false
        trashHeld?.resume()
        trashHeld = nil
    }

    func trashReading() async -> FfiTrashReading {
        trashReads += 1
        let seen = trash
        if trashHolds { await withCheckedContinuation { trashHeld = $0 } }
        return seen
    }

    private(set) var capacityReads = 0

    func diskCapacity() async -> FfiDiskCapacity? {
        capacityReads += 1
        return capacity
    }
}

import Foundation
import TinyEngine

/// Why the disk is full: the measurement's life (WF8, WF13, A4), the rows and strip that add up to
/// the used space (WF10), an app's containers folded into one item (WF4, WF5), the `Not measured` card's causes and action (WF7, WF12), the
/// summary bar, and the disk's crumb (D9).
@MainActor enum DiskBreakdownTests {
    static func run() async throws {
        try await openingNeverMeasures()
        try await measuringLoadsAResult()
        try await stoppingKeepsTheEarlierResult()
        try await aFailureOverAResultIsAToast()
        try await aHeldMeasurementIsIgnored()
        try rowsAddUpAndTheGapIsLast()
        try measuringRowsKeepTheirOrder()
        try containersFoldIntoTheirApp()
        try theGapNamesItsCausesAndOneAction()
        try theBarIsTheGroupsThenWhatIsAvailable()
        try theDisksCrumbOpens()
        try await aStoppedWalkHoldsTheSlotUntilItUnwinds()
        try await measuringHoldsWritesElsewhere()
        try aResultMeasuredWithAccessAsksNothing()
        try await aSavedResultShowsAfterARelaunch()
        try await aFailedOrStoppedMeasurementKeepsTheSavedResult()
        try anUnreadableFileIsNoResult()
        try await anUnwritableStoreKeepsTheResultForThisRun()
        print("PASS: 18 disk breakdown checks (a saved result shows after a relaunch, a failed or stopped measurement keeps the saved one, an unreadable file is no result, a stopped walk holds the slot until it unwinds, measuring holds writes elsewhere, a result measured with access asks nothing, opening never measures, a result loads, Stop keeps the last result, a failure over a result is a toast, held is ignored, rows add up with the gap last, measuring rows keep WF3's order, containers fold into their app, the gap's causes and action, the bar, the disk's crumb)")
    }

    static let gigabyte: UInt64 = 1_000_000_000

    static func group(_ group: FfiDiskGroup, _ items: [FfiDiskItem], smaller: UInt64 = 0, smallerBytes: UInt64 = 0) -> FfiDiskGroupReport {
        FfiDiskGroupReport(group: group, bytes: items.reduce(smallerBytes) { $0 + $1.bytes }, items: items, smallerCount: smaller, smallerBytes: smallerBytes)
    }

    static func item(_ name: String, _ gb: Double, _ kind: FfiDiskItemKind = .folder, path: String? = nil) -> FfiDiskItem {
        FfiDiskItem(name: name, path: kind == .volume ? nil : (path ?? "/x/\(name)"), bytes: UInt64(gb * Double(gigabyte)), kind: kind)
    }

    /// The owner's Mac on 2026-11-24 without Full Disk Access, shortened: 424.9 GB used, 101.2 GB not measured.
    static func report(privacy: Bool = true, notMeasuredGB: Double = 101.2, inexact: Bool = false) -> FfiDiskBreakdown {
        let groups = [
            group(.applications, [item("Cursor", 1.6, .app), item("UTM", 0.3, .app)], smaller: 84, smallerBytes: UInt64(16.5 * Double(gigabyte))),
            group(.documents, [item("~/Downloads", 14.2), item("~/Developer", 57.0)]),
            group(.developer, [item("~/Library/Developer", 41.2), item("~/.cargo", 55.1)]),
            group(.iCloudDrive, [item("iCloud Drive", 2.1)]),
            group(.otherUsers, [item("/Users/Shared", 0.4)]),
            group(.macOs, [item("System volume", 13.8, .volume), item("Preboot", 11.2, .volume), item("Recovery and other volumes", 1.8, .volume)]),
            group(.systemData, [item("/private/var", 23.4), item("Swap (VM volume)", 5.4, .volume), item("~/Library/Caches", 79.7)]),
        ]
        let measured = groups.reduce(UInt64(0)) { $0 + $1.bytes }
        let notMeasured = UInt64(notMeasuredGB * Double(gigabyte))
        let refused = [
            privacy ? FfiDiskRefusedPaths(refusal: .privacy, count: 655, paths: ["~/Library/Containers", "~/Library/Group Containers", "~/.Trash"]) : nil,
            FfiDiskRefusedPaths(refusal: .otherAccount, count: 20, paths: ["/Users/dev", "/Users/Guest"]),
            FfiDiskRefusedPaths(refusal: .system, count: 258, paths: ["/.Spotlight-V100", "/private/var/db"]),
        ].compactMap { $0 }
        return FfiDiskBreakdown(containerBytes: 494_400_000_000, availableBytes: 494_400_000_000 - measured - notMeasured, usedBytes: measured + notMeasured,
                                measuredBytes: measured, notMeasuredBytes: notMeasured, inexact: inexact, entriesWalked: 6_800_000, groups: groups,
                                refused: refused)
    }

    // MARK: State

    private static func openingNeverMeasures() async throws {
        let engine = FakeDiskEngine()
        let state = DiskBreakdownState(engine: engine)
        try check(state.phase == .idle && state.result == nil && state.showsDisk, "a new state shows the disk's level and has measured nothing")
        let suite = "DiskBreakdownTests.\(UUID().uuidString)"
        let markers = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer {
            try? FileManager.default.removeItem(at: markers)
            UserDefaults.standard.removePersistentDomain(forName: suite)
        }
        let app = AppState(storageEngine: engine, markerDirectory: markers, cleanDefaults: UserDefaults(suiteName: suite)!)
        try check(app.breakdown.phase == .idle && app.breakdown.result == nil, "the app's state starts without measuring (A4)")
        let calls = await engine.measured
        try check(calls == 0, "nothing reached the engine")
    }

    private static func measuringLoadsAResult() async throws {
        let engine = FakeDiskEngine()
        await engine.use(report())
        let state = DiskBreakdownState(engine: engine, now: { Date(timeIntervalSince1970: 100) })
        let task = state.measure()
        try check(state.isMeasuring, "the click starts measuring")
        await task?.value
        try check(state.phase == .idle && state.result?.report.notMeasuredBytes == UInt64(101.2 * Double(gigabyte)), "the result is kept")
        try check(state.result?.privacyClosed == true, "the result knows macOS's privacy protection refused folders")
        try check(state.result?.at == Date(timeIntervalSince1970: 100), "with the time it finished")
    }

    private static func stoppingKeepsTheEarlierResult() async throws {
        let engine = FakeDiskEngine()
        await engine.use(report())
        let state = DiskBreakdownState(engine: engine)
        await state.measure()?.value
        await engine.hold()
        let task = state.measure()
        try await waitUntil { await engine.holding }
        state.cancel()
        try check(state.phase == .idle && state.result != nil, "Stop leaves the earlier result on screen")
        let cancelled = await engine.lastToken?.isCancelled()
        try check(cancelled == true, "and cancels the walk")
        await engine.release()
        await task?.value
        try check(state.phase == .idle, "a late answer after Stop changes nothing")
    }

    private static func aFailureOverAResultIsAToast() async throws {
        let engine = FakeDiskEngine()
        let state = DiskBreakdownState(engine: engine)
        await engine.fail(.Busy)
        await state.measure()?.value
        try check(state.phase == .failed(message: DiskBreakdownState.busyMessage) && state.toast == nil, "with no result a failure takes the list")
        await engine.fail(nil)
        await engine.use(report())
        await state.measure()?.value
        await engine.fail(.Io(detail: "Input/output error"))
        await state.measure()?.value
        try check(state.phase == .idle && state.result != nil, "Measure Again failing keeps the result")
        try check(state.toast?.contains("Input/output error") == true, "and says why in a toast (WF13)")
        state.dismissToast()
        try check(state.toast == nil, "the toast closes")
    }

    private static func aHeldMeasurementIsIgnored() async throws {
        let engine = FakeDiskEngine()
        let state = DiskBreakdownState(engine: engine)
        state.heldBy = { DiskBreakdownState.folderScanName }
        try check(state.measure() == nil && !state.isMeasuring, "a folder scan holds the slot: Measure does nothing")
        try check(state.heldReason == "Wait for the folder scan to finish.", "and says what it waits for")
        let calls = await engine.measured
        try check(calls == 0, "nothing reached the engine")
    }

    // MARK: Saved across launches

    private static func temporaryStore() -> DiskBreakdownStore {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("DiskBreakdownStore.\(UUID().uuidString)")
        return DiskBreakdownStore(file: folder.appendingPathComponent(DiskBreakdownStore.fileName))
    }

    private static func aSavedResultShowsAfterARelaunch() async throws {
        let store = temporaryStore()
        defer { try? FileManager.default.removeItem(at: store.file.deletingLastPathComponent()) }
        let engine = FakeDiskEngine()
        let measuredAt = Date(timeIntervalSince1970: 1_000_000)
        await engine.use(report())
        let first = DiskBreakdownState(engine: engine, now: { measuredAt })
        first.keep(in: store)
        try check(first.result == nil, "with nothing saved there is no result")
        await first.measure()?.value
        try check(FileManager.default.fileExists(atPath: store.file.path), "a finished measurement is saved")

        let relaunch = FakeDiskEngine()
        let second = DiskBreakdownState(engine: relaunch, now: { measuredAt.addingTimeInterval(2 * 86_400) })
        second.keep(in: store)
        try check(second.result == first.result, "the next launch shows the same result, with its time and access")
        try check(second.phase == .idle, "and is not measuring")
        let sampled = FfiDiskCapacity(name: "Macintosh HD", mountPoint: "/", totalBytes: 800, availableBytes: 300)
        let capacity = LookDiskBar.capacity(second.result?.report, fallback: .available(sampled))
        if case .available(let disk) = capacity, let saved = second.result?.report {
            try check(disk.totalBytes == saved.containerBytes && disk.availableBytes == saved.availableBytes,
                      "a restored report supplies both capacity figures even when the live sample differs")
        } else {
            throw CheckFailure(message: "the restored report has capacity")
        }
        let calls = await relaunch.measured
        try check(calls == 0, "showing the saved result measures nothing (D7)")
        try check(LookDiskRows.age(of: second.result!.at, at: measuredAt.addingTimeInterval(2 * 86_400 + 60)) == "2 days ago",
                  "its header reads how old it is")
    }

    private static func anUnwritableStoreKeepsTheResultForThisRun() async throws {
        let store = temporaryStore()
        let path = store.file.deletingLastPathComponent()
        defer { try? FileManager.default.removeItem(at: path) }
        try Data().write(to: path)
        let engine = FakeDiskEngine()
        await engine.use(report())
        let state = DiskBreakdownState(engine: engine)
        state.keep(in: store)
        await state.measure()?.value
        try check(state.result?.report == report() && state.toast == DiskBreakdownState.saveFailedMessage,
                  "a completed walk stays visible when the file cannot be saved, with a notice")
        try check(store.load() == nil, "a failed write does not persist an incomplete result")
    }

    private static func aFailedOrStoppedMeasurementKeepsTheSavedResult() async throws {
        let store = temporaryStore()
        defer { try? FileManager.default.removeItem(at: store.file.deletingLastPathComponent()) }
        let saved = DiskBreakdownState.Result(report: report(), at: Date(timeIntervalSince1970: 500), measuredWithAccess: true)
        try check(store.save(saved), "the store writes")
        let engine = FakeDiskEngine()
        let state = DiskBreakdownState(engine: engine)
        state.keep(in: store)
        await engine.fail(.Io(detail: "Input/output error"))
        await state.measure()?.value
        try check(state.result == saved && state.toast != nil, "Measure Again failing keeps the saved result and says why")
        try check(store.load() == saved, "and leaves the file as it was")
        await engine.fail(nil)
        await engine.use(report(notMeasuredGB: 3))
        await engine.hold()
        let task = state.measure()
        try await waitUntil { await engine.holding }
        state.cancel()
        await engine.release()
        await task?.value
        try check(state.result == saved && store.load() == saved, "Stop keeps the saved result, on screen and on disk")
    }

    private static func anUnreadableFileIsNoResult() throws {
        let store = temporaryStore()
        let folder = store.file.deletingLastPathComponent()
        defer { try? FileManager.default.removeItem(at: folder) }
        try check(store.load() == nil, "a missing file is no result")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("{not json".utf8).write(to: store.file)
        try check(store.load() == nil, "a corrupt file is no result")
        let now = Date(timeIntervalSince1970: 10_000)
        store.save(DiskBreakdownState.Result(report: report(), at: now.addingTimeInterval(3_600)))
        try check(store.load(now: now)?.at == now, "a finish dated after now reads as now")
        var json = try String(contentsOf: store.file, encoding: .utf8)
        json = json.replacingOccurrences(of: "\"version\":\(DiskBreakdownStore.version)", with: "\"version\":\(DiskBreakdownStore.version + 1)")
        try json.write(to: store.file, atomically: true, encoding: .utf8)
        try check(store.load(now: now) == nil, "a file of another version is not read")
        store.save(DiskBreakdownState.Result(report: report(), at: now))
        json = try String(contentsOf: store.file, encoding: .utf8).replacingOccurrences(of: "\"systemData\"", with: "\"someNewGroup\"")
        try json.write(to: store.file, atomically: true, encoding: .utf8)
        try check(store.load(now: now) == nil, "a group this build does not know leaves the file unread")
    }

    // MARK: Model

    private static func rowsAddUpAndTheGapIsLast() throws {
        let breakdown = report()
        let rows = LookDiskRows.rows(breakdown, measuring: false)
        try check(rows.last?.kind == .gap && rows.last?.warning == true, "Not measured is last, in the warning state while privacy refused folders")
        try check(rows.dropLast().map(\.bytes!) == rows.dropLast().map(\.bytes!).sorted(by: >), "groups by size")
        try check(rows.reduce(UInt64(0)) { $0 + ($1.bytes ?? 0) } == breakdown.usedBytes, "the rows add up to the used space (D1)")
        try check(rows.first?.rank == 0 && rows.dropLast().last?.rank == rows.count - 2, "each group keeps its size rank for its hue")
        try check(LookDiskRows.defaultPick(rows) == LookDiskRows.gapID, "the breakdown opens on Not measured while privacy refused folders (WF9)")
        let open = LookDiskRows.rows(report(privacy: false), measuring: false)
        try check(open.last?.warning == false, "no privacy refusal: Not measured is neutral")
        try check(LookDiskRows.defaultPick(open) == open.first?.id, "and the largest group is picked")
        let strip = LookDiskRows.strip(breakdown, measuring: false, used: nil)
        try check(strip.used == breakdown.usedBytes && strip.measured == breakdown.measuredBytes && strip.notMeasured == breakdown.notMeasuredBytes,
                  "the strip is Used, Measured and Not measured")
        try check(LookDiskRows.strip(report(inexact: true), measuring: false, used: nil).atLeast, "an inexact walk marks Measured as a floor")
    }

    private static func measuringRowsKeepTheirOrder() throws {
        let rows = LookDiskRows.rows(report(), measuring: true)
        try check(rows.map(\.name) == LookDiskGroups.order.map(LookDiskGroups.name) + ["Not measured"], "WF3's order while measuring")
        try check(rows.allSatisfy(\.pending), "every figure waits")
        let strip = LookDiskRows.strip(nil, measuring: true, used: 7)
        try check(strip.used == 7 && strip.measured == nil && strip.notMeasured == nil, "the strip shows the disk's used space and waits for the rest")
        let walked = LookDiskRows.walked(FfiProgress(operation: "disk-breakdown", completed: 1_300_000, total: 9_500_000, message: "", foundBytes: nil,
                                                     category: nil, currentCategory: nil))
        // The figures follow the Mac's locale (`1.3M`, `1,3M`); the shape does not.
        try check(walked.hasPrefix("1") && walked.contains("3M of 9") && walked.hasSuffix("5M files"), "progress counts files: \(walked)")
    }

    private static func containersFoldIntoTheirApp() throws {
        let apps = LookDiskApps { id in ["ru.keepcoder.Telegram": "/Applications/Telegram.app", "com.utmapp.UTM": "/Applications/UTM.app"][id] }
        try check(apps.app(for: "6N38VWS5BX.ru.keepcoder.Telegram") == "/Applications/Telegram.app", "a team-prefixed group container is its app's")
        try check(apps.app(for: "ru.keepcoder.Telegram.TelegramShare") == "/Applications/Telegram.app", "an extension's container is its app's")
        try check(apps.app(for: "group.com.utmapp.UTM") == "/Applications/UTM.app", "a group. container is its app's")
        try check(apps.app(for: "1C989124-A596-4874-98AE-E96369D06A7B") == nil, "a UUID names no app")
        let system = group(.systemData, [
            item("com.utmapp.UTM", 41.2, .container), item("6N38VWS5BX.ru.keepcoder.Telegram", 7.6, .container),
            item("ru.keepcoder.Telegram", 5.0, .container), item("1C989124-A596-4874-98AE-E96369D06A7B", 0.5, .container),
        ] + (1...12).map { item("~/Library/F\($0)", Double($0) / 10) })
        let items = LookDiskItems.items(of: system, apps: apps)
        try check(items.first?.name == "UTM" && items.first?.picture == .app("/Applications/UTM.app"), "a container shows its app's name and logo")
        let telegram = items.first { $0.name == "Telegram" }
        try check(telegram?.bytes == UInt64(12.6 * Double(gigabyte)), "an app's containers add up to one item (WF5)")
        try check(items.contains { $0.name == "Unnamed container" && $0.picture == .unknownApp }, "a UUID container is unnamed")
        try check(items.count == LookDiskItems.shown + 1 && items.last?.name == "5 smaller items", "ten items, then the smaller ones")
        try check(items.prefix(4).allSatisfy { $0.slot != nil } && items.dropFirst(4).allSatisfy { $0.slot == nil }, "the first four take a hue")
        let applications = LookDiskItems.items(of: report().groups[0], apps: apps)
        try check(applications.last?.name == "84 smaller apps", "Applications folds into smaller apps")
        try check(items.first { $0.name == "~/Library/F12" }?.opensFolder == true, "a folder opens in Storage Explorer")
    }

    private static func theGapNamesItsCausesAndOneAction() throws {
        let closed = LookDiskGap(report: report(), accessObserved: false)
        try check(closed.causes.map(\.title) == ["Closed by macOS privacy", "Other accounts", "Only macOS can read"], "the causes, privacy first (WF7)")
        try check(closed.causes[0].paths.first == "~/Library/Containers" && closed.causes[0].more == 652, "named paths and the rest counted")
        try check(closed.causes[1].more == 0, "an account is named once")
        try check(closed.warning && closed.action == .grantAccess, "no Full Disk Access: Grant Full Disk Access (D2)")
        let granted = LookDiskGap(report: report(), accessObserved: true)
        try check(granted.warning && granted.action == .measureAgain, "access granted after this result: it stays orange, Measure Again (WF12)")
        let open = LookDiskGap(report: report(privacy: false, notMeasuredGB: 6.8), accessObserved: true)
        try check(!open.warning && open.action == nil && open.line == LookDiskGap.snapshotsLine, "measured with access: neutral, no action")
        let none = LookDiskGap(report: report(privacy: false, notMeasuredGB: 0), accessObserved: true)
        try check(none.line == LookDiskGap.completeLine, "nothing left: everything was measured")
    }

    private static func theBarIsTheGroupsThenWhatIsAvailable() throws {
        let breakdown = report()
        let capacity = LookCapacity(capacity: .unknown, report: nil, cells: [], sameVolume: false)
        let bar = LookDiskBar.bar(breakdown, measuring: false, capacity: capacity)
        try check(abs(bar.whole - Double(breakdown.containerBytes)) < 1, "the parts add up to the disk")
        try check(bar.parts.last?.name == "Available" && bar.parts.dropLast().last?.hatched == true, "Not measured hatched, then what is available")
        try check(bar.legend.map(\.name) == ["Available"], "only what has no row is in the legend")
    }

    private static func theDisksCrumbOpens() throws {
        let home = "/Users/me"
        let crumbs = LookCrumb.trail(root: home, current: "\(home)/Downloads", disk: "Macintosh HD", diskOpens: true, home: home)
        try check(crumbs.first?.kind == .disk && crumbs.first?.opens == true, "in look v2 the disk's crumb brings the breakdown back (D9)")
        let today = LookCrumb.trail(root: home, current: "\(home)/Downloads", disk: "Macintosh HD", home: home)
        try check(today.first?.opens == false, "today's look keeps it closed")
    }

    private static func aStoppedWalkHoldsTheSlotUntilItUnwinds() async throws {
        let engine = FakeDiskEngine()
        await engine.use(report())
        await engine.hold()
        let state = DiskBreakdownState(engine: engine)
        let task = state.measure()
        try await waitUntil { await engine.holding }
        state.cancel()
        try check(!state.isMeasuring && state.holdsSlot, "after Stop core still holds Storage's slot until the walk unwinds")
        await engine.release()
        await task?.value
        try check(!state.holdsSlot, "then it is free")
    }

    private static func measuringHoldsWritesElsewhere() async throws {
        let engine = FakeDiskEngine()
        await engine.use(report())
        await engine.hold()
        let suite = "DiskBreakdownTests.\(UUID().uuidString)"
        let markers = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        defer {
            try? FileManager.default.removeItem(at: markers)
            UserDefaults.standard.removePersistentDomain(forName: suite)
        }
        let app = AppState(storageEngine: engine, markerDirectory: markers, cleanDefaults: UserDefaults(suiteName: suite)!)
        let task = app.breakdown.measure()
        try await waitUntil { await engine.holding }
        try check(app.runningScans.contains(.storage), "a measurement is a running Storage scan, so writes elsewhere wait (PR10)")
        try check(app.storage.scanBlocked && app.storage.scanHeldReason == "Wait for the disk measurement to finish.", "a folder scan waits too")
        try check(app.storage.scan("/Users") == nil, "and is not started")
        app.breakdown.cancel()
        await engine.release()
        await task?.value
        try check(!app.runningScans.contains(.storage) && !app.storage.scanBlocked, "Stop frees both once the walk unwinds")
    }

    private static func aResultMeasuredWithAccessAsksNothing() throws {
        let gap = LookDiskGap(report: report(), accessObserved: true, measuredWithAccess: true)
        try check(!gap.warning && gap.action == nil, "refusals Full Disk Access did not lift: named, neutral, no button")
        try check(gap.causes.first?.title == "Closed by macOS privacy" && gap.causes.first?.warning == false, "still named")
        let rows = LookDiskRows.rows(report(), measuring: false, measuredWithAccess: true)
        try check(rows.last?.warning == false && LookDiskRows.defaultPick(rows) == rows.first?.id, "the row is neutral and the largest group is picked")
    }

    private static func waitUntil(_ condition: () async -> Bool) async throws {
        for _ in 0..<200 {
            if await condition() { return }
            try await Task.sleep(for: .milliseconds(5))
        }
        throw CheckFailure(message: "timed out")
    }
}

/// A storage engine whose disk measurement is scripted: a report, an error, or held until released.
actor FakeDiskEngine: StorageEngine {
    private var report: FfiDiskBreakdown?
    private var error: FfiError?
    private var shouldHold = false
    private var held: CheckedContinuation<Void, Never>?
    private(set) var measured = 0
    private(set) var lastToken: CancellationToken?

    var holding: Bool { held != nil }
    func use(_ report: FfiDiskBreakdown) { self.report = report }
    func fail(_ error: FfiError?) { self.error = error }
    func hold() { shouldHold = true }
    func release() {
        shouldHold = false
        held?.resume()
        held = nil
    }

    func storageScan(_ root: String, token: CancellationToken, progress: any ProgressListener) async throws -> FfiStorageReport {
        StorageTests.report(root, children: [])
    }

    func diskCapacity() async -> FfiDiskCapacity? { nil }

    func diskBreakdown(token: CancellationToken, progress: any ProgressListener) async throws -> FfiDiskBreakdown {
        measured += 1
        lastToken = token
        if shouldHold { await withCheckedContinuation { held = $0 } }
        if let error { throw error }
        guard let report else { throw FfiError.Operation(detail: "no report") }
        return report
    }
}

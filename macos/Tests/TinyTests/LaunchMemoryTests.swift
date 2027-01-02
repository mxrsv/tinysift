import Foundation
import TinyEngine

/// What the board says before its first readings, and the sheets that scan again as they open (spec 2026-12-13-widget-board, D376), over a
/// temporary folder and fake engines: nothing on this Mac is read, moved or cleaned.
@MainActor enum LaunchMemoryTests {
    private typealias T = CleanTests
    private typealias Screen = AppState.Screen
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)

    static func run() async throws {
        ReadyAtLaunchSwitch.override = true
        defer { ReadyAtLaunchSwitch.override = nil }
        try theLastFigureStandsOnlyWhereAReadingIsOnItsWay()
        try theTrashKeepsItsSizeAndOffersNothing()
        try eachReadingAgesOnItsOwn()
        try theFileIsThePersonsAloneAndADamagedOneGoes()
        try await theBoardSaysWhatItReadLastAfterARelaunch()
        try await aSheetScannedBeforeScansAgainOnceAsItOpens()
        try await aSheetScansNothingByItselfWhereItMustNot()
        try await aSmartCleanScanKeepsTheLastGroupsOnScreen()
        try await theFirstFiguresDoNotWaitForCPU()
        print("PASS: 9 launch memory checks (a last figure stands gray only where a reading is on its way, the Trash's offers nothing to press, each reading ages on its own and drops icons of apps "
              + "that are gone, the file is the person's alone, a relaunch says what was read last and Reset forgets it, a sheet scanned before scans again once as it opens, never without Full Disk "
              + "Access, a last scan, the switch or after a stop, Smart Clean's last groups stay while it scans, and "
              + "the first list's figures do not wait for CPU)")
    }

    private static func dated<Value>(_ value: Value, _ at: Date = now) -> LaunchMemory.Dated<Value> { .init(value: value, at: at) }

    private static var memory: LaunchMemory {
        var memory = LaunchMemory()
        memory.apps = dated(.init(count: 128, icons: ["/Applications/Big.app", "/Applications/Small.app"]))
        memory.updates = dated(.init(count: 3, partly: true, marks: ["/Applications/Big.app"], total: 3))
        memory.loginItemsOn = dated(9)
        memory.trash = dated(.init(bytes: 5_200_000_000, items: 12, mark: .exact))
        return memory
    }

    private static func require<Value>(_ value: Value?, _ message: String) throws -> Value {
        guard let value else { throw CheckFailure(message: message) }
        return value
    }

    private static func tile(_ id: String, in apps: BoardApps) throws -> BoardTileContent { try require(apps.tiles.first { $0.id == id }, id) }

    // MARK: Tiles

    private static func theLastFigureStandsOnlyWhereAReadingIsOnItsWay() throws {
        let waiting = BoardApps(installed: .reading, updates: nil, loginItemsOn: .reading)
        let kept = waiting.remembering(memory)
        let applications = try tile(BoardApps.applicationsID, in: kept)
        try check(applications.figure == "128 apps" && applications.dimmed && !applications.loads, "the last count, gray: \(applications)")
        try check(applications.spoken == "Applications, last 128 apps", "VoiceOver hears that it is the last one: \(applications.spoken)")
        let updates = try tile(BoardApps.updatesID, in: kept)
        try check(updates.figure == "3+ ready" && updates.dimmed && updates.marks?.marks == [.app("/Applications/Big.app")], "the updates with their icons: \(updates)")
        let items = try tile(BoardApps.loginItemsID, in: kept)
        try check(items.figure == "9 on" && items.dimmed, "the login items")
        let drawn = try require(BoardGrid.place(BoardGrid.apps(kept, icons: [])).map(\.tile).first { $0.id == BoardApps.updatesID }, "the placed Updates")
        try check(drawn.shownMarks?.marks == [.app("/Applications/Big.app")] && drawn.figureWaits, "the tile draws those icons, gray: \(drawn)")
        try check(waiting.remembering(nil) == waiting, "nothing kept, nothing said")

        let read = BoardApps(installed: .count(130), updates: 1, loginItemsOn: .failed, outdated: .count(1))
        try check(read.remembering(memory) == read, "a figure that was read and a list that failed are left as they are")

        // The names are counted before the sizes that order the icons: the last icons stand until then.
        let sizing = BoardGrid.apps(BoardApps(installed: .count(130), updates: nil, loginItemsOn: .reading), icons: ["/Applications/Big.app"], sizing: true)
        try check(sizing.first { $0.id == BoardApps.applicationsID }.map { !$0.awaitsDetail && $0.detail == .apps(["/Applications/Big.app"]) } == true, "the icons: \(sizing)")
    }

    /// A launch shows what its first list tells while CPU is still being measured, and claims nothing that is not: no sample, no idle session.
    private static func theFirstFiguresDoNotWaitForCPU() async throws {
        let usage = FfiSystemUsage(cpuPercent: nil, cpuWarmingUp: true, memoryUsedBytes: 500, memoryTotalBytes: 1_000, memoryAppsBytes: nil,
                                   memoryWiredBytes: nil, memoryCompressedBytes: nil, cpuCores: [], cpuBrand: nil, logicalCores: nil,
                                   loadAverage: nil, swapUsedBytes: nil, swapTotalBytes: nil, memoryPressure: nil)
        let agent = FfiProcessInfo(pid: 7, name: "claude", user: "me", isCurrentUser: true, parentPid: nil, startTime: 1, cpuPercent: nil,
                                   cpuMeasured: false, memoryBytes: 1, executablePath: nil, refusal: nil)
        for on in [true, false] {
            ReadyAtLaunchSwitch.override = on
            let engine = ScriptedProcessEngine()
            let state = AppState(processEngine: engine)
            state.readsAgents = true
            await engine.next(.success(FfiProcessSnapshot(processes: [agent], sampledAt: 10, cpuMeasured: false, systemUsage: usage)))
            await engine.hold(call: 2)
            state.requestRefresh()
            await engine.waitForCall(2)
            // The look at the ports runs beside the list, so it may start a moment after it.
            for _ in 0..<100 where on { if await engine.listenerCalls > 0 { break }; try await Task.sleep(for: .milliseconds(5)) }
            let probes = await engine.listenerCalls
            try check((state.systemUsage?.memoryUsedBytes == 500) == on && (state.openingSessions?.count == 1) == on && probes == (on ? 1 : 0),
                      "switch \(on): the first list shows memory, the open sessions and the ports")
            try check(state.sampledAt == nil && !state.sessionsRead && state.processes.isEmpty, "switch \(on): and is no sample yet")
            let tile = BoardMonitor.sessions(nil, opening: state.openingSessions?.map(\.tool), sampling: true)
            try check(on ? tile.figure == "1 open" && tile.caption == nil : tile.state == .warming, "who works is not said: \(tile)")
            await engine.release(call: 2)
            await state.waitForRefresh()
            let after = await engine.listenerCalls
            try check(state.sampledAt != nil && state.sessionsRead && state.openingSessions == nil && after == 1, "then the sample, and one look at the ports")
            state.stop()
        }
        ReadyAtLaunchSwitch.override = true

        // A slow look at the ports holds no list back, and a launch that fails or is hidden before its sample leaves no figure behind.
        for end in ["slow ports", "failed", "hidden"] {
            let engine = ScriptedProcessEngine()
            let state = AppState(processEngine: engine)
            state.readsAgents = true
            await engine.next(.success(FfiProcessSnapshot(processes: [agent], sampledAt: 10, cpuMeasured: false, systemUsage: usage)))
            if end == "slow ports" { await engine.delayProbe(detail: false, fails: false, process: agent) }
            await engine.hold(call: 1)
            await engine.hold(call: 2)
            state.requestRefresh()
            await engine.waitForCall(1)
            if end == "failed" { await engine.next(.failure(CocoaError(.fileReadUnknown))) }
            await engine.release(call: 1)
            await engine.waitForCall(2)
            try check(state.systemUsage != nil && state.openingSessions?.count == 1, "\(end): memory and the open sessions show first")
            if end == "hidden" {
                state.visible = false
                try check(state.openingSessions == nil, "the count leaves with the window")
            }
            await engine.release(call: 2)
            if end == "slow ports" {
                for _ in 0..<200 where state.sampledAt == nil { try await Task.sleep(for: .milliseconds(5)) }
                try check(state.sampledAt != nil, "the sample does not wait for the ports")
                await engine.releaseProbe()
            }
            await state.waitForRefresh()
            if end != "slow ports" { try check(state.sampledAt == nil && state.systemUsage == nil && state.openingSessions == nil, "\(end): no figure stays") }
            state.stop()
        }
    }

    private static func theTrashKeepsItsSizeAndOffersNothing() throws {
        let last = try require(memory.trash?.value, "the Trash")
        let tile = BoardTrash.tile(.reading, last: last)
        try check(tile.figure == "5.2 GB" && tile.dimmed && !tile.loads && tile.target == nil && tile.caption == BoardTrash.reading, "gray, with no way to empty it: \(tile)")
        try check(BoardTrash.tile(.reading, last: .init(bytes: 0, items: 0, mark: .exact)).loads, "an empty one is only read")
        try check(BoardTrash.tile(.holds(bytes: 0, items: 0, mark: .exact), last: last).caption == BoardTrash.empty, "this launch's reading wins")
        try check(BoardTrash.tile(.needsAccess, last: last).figure == nil, "a refused folder says so")
    }

    // MARK: The file

    private static func eachReadingAgesOnItsOwn() throws {
        var mixed = memory
        mixed.updates = mixed.updates.map { dated($0.value, now.addingTimeInterval(-CleanLastScan.freshFor)) }
        let left = mixed.standing(at: now, gone: { _ in ["/Applications/Small.app"] })
        try check(left.updates == nil && left.loginItemsOn?.value == 9, "updates not read for 7 days go, the rest stays: \(left)")
        try check(left.apps?.value.icons == ["/Applications/Big.app"] && left.apps?.value.count == 128, "an app that is gone has no icon")
        let first = dated(9)
        try check(LaunchMemory.take(nil, over: first, now: now) == first, "no reading keeps the last")
        try check(LaunchMemory.take(9, over: first, now: now.addingTimeInterval(60)) == first, "the same one writes nothing for a day")
        try check(LaunchMemory.take(9, over: first, now: now.addingTimeInterval(86_400))?.at == now.addingTimeInterval(86_400), "and is then dated again")
        try check(LaunchMemory.take(8, over: first, now: now)?.value == 8, "a new one takes its place")
    }

    private static func theFileIsThePersonsAloneAndADamagedOneGoes() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-launch-memory-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = KeptListStore(directory: folder)
        var bare = memory
        bare.apps = dated(.init(count: 1, icons: []))
        bare.updates = nil
        try store.saveMemory(bare)
        try check(store.loadMemory(now: now) == bare, "what was written is read")
        let mode = try FileManager.default.attributesOfItem(atPath: store.memoryFile.path)[.posixPermissions] as? Int
        try check(mode == 0o600, "the person's alone: \(String(describing: mode))")
        try check(!AppState.foundScreens.map(store.file).contains(store.memoryFile), "no tool's list has its name")
        var other = bare
        other.version += 1
        for (data, why) in [(Data("{".utf8), "damaged"), (try JSONEncoder().encode(other), "another version's")] {
            try data.write(to: store.memoryFile)
            try check(store.loadMemory(now: now) == nil && !FileManager.default.fileExists(atPath: store.memoryFile.path), "\(why) goes")
        }
    }

    // MARK: Launches

    private final class Access: @unchecked Sendable {
        var granted = true
    }

    /// One Mac: its preferences and its folder outlive each `launch`, as they do the app.
    @MainActor private final class Rig {
        let suite = "tinysift-launch-memory-\(UUID().uuidString)"
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tiny-launch-memory-\(UUID().uuidString)")
        let clean = FakeCleanEngine(), largeFiles = FakeLargeFilesEngine(), access = Access()
        let defaults: UserDefaults
        var store: KeptListStore { KeptListStore(directory: folder.appendingPathComponent(KeptListStore.folderName)) }

        init() { defaults = UserDefaults(suiteName: suite)! }

        func launch() async -> AppState {
            let permissions = PermissionsState(
                defaults: defaults,
                probes: PermissionProbes(fullDiskAccess: { [access] in access.granted ? .observed("read") : .blocked("blocked") }, finderAutomation: { .observed("allowed") }),
                open: { _ in true })
            await permissions.refresh([.fullDiskAccess]).value
            let state = AppState(cleanEngine: clean, largeFilesEngine: largeFiles, markerDirectory: folder.appendingPathComponent("markers"),
                                 permissions: permissions, cleanDefaults: defaults, now: { LaunchMemoryTests.now }, settings: AppSettings(defaults: defaults))
            state.keepLists(in: store)
            state.keepMemory()
            return state
        }

        func useFiles() async {
            await largeFiles.use([FfiLargeFile(id: "l1-old", path: "/Users/alice/Downloads/old.dmg", name: "old.dmg", group: "installers", reason: "not changed for 90 days",
                                               freesBytes: 900_000_000, freesIsExact: true, matchedAppPath: nil)])
        }

        func end() {
            try? FileManager.default.removeItem(at: folder)
            UserDefaults.standard.removePersistentDomain(forName: suite)
        }
    }

    private static func theBoardSaysWhatItReadLastAfterARelaunch() async throws {
        let rig = Rig()
        defer { rig.end() }
        var kept = memory
        kept.apps = dated(.init(count: 128, icons: []))
        kept.updates = nil
        try rig.store.saveMemory(kept)
        let state = await rig.launch()
        try check(state.boardMemory == kept, "read at launch: \(String(describing: state.boardMemory))")
        state.recordMemory()
        try check(state.launchMemory == kept, "a list not read yet takes nothing away")
        ReadyAtLaunchSwitch.override = false
        try check(state.boardMemory == nil && state.boardAppIcons.isEmpty, "the switch off shows none of it")
        ReadyAtLaunchSwitch.override = true
        state.forgetKeptLists()
        try check(state.launchMemory == kept, "the folders left alone change no tile's figure")
        state.forgetMemory()
        try check(state.launchMemory == nil && !FileManager.default.fileExists(atPath: rig.store.memoryFile.path), "Reset all settings forgets it")
    }

    // MARK: Scanning as a sheet opens

    private static func aSheetScannedBeforeScansAgainOnceAsItOpens() async throws {
        let rig = Rig()
        defer { rig.end() }
        await rig.useFiles()
        let first = await rig.launch()
        try check(first.rescanOnOpen(.largeFiles) == nil && first.largeFiles.phase == .idle, "a tool never scanned waits for its button (D94)")
        await first.largeFiles.scan()?.value
        first.recordFound()
        try check(first.rescanOnOpen(.largeFiles) == nil, "this launch's own list is not scanned over")

        let second = await rig.launch()
        let scan = try require(second.rescanOnOpen(.largeFiles), "the sheet scans as it opens")
        try check(second.largeFiles.isScanning && second.keptList(.largeFiles, now: now) != nil, "the last list stands meanwhile")
        second.recordFound()
        second.largeFiles.cancel()
        await scan.value
        second.recordFound()
        try check(second.rescanOnOpen(.largeFiles) == nil && !second.largeFiles.isScanning, "one that was stopped does not start again")

        // Nothing found last time: no list to open onto, and a stop must not turn `Nothing to clean` into never scanned.
        await rig.largeFiles.use([])
        await second.largeFiles.scan()?.value
        second.recordFound()
        let third = await rig.launch()
        let empty = try require(third.rescanOnOpen(.largeFiles), "a tool that found nothing scans too")
        third.recordFound()
        third.largeFiles.cancel()
        await empty.value
        third.recordFound()
        try check(third.foundTotals[Screen.largeFiles.rawValue]?.bytes == 0, "its figure stays after a stop")
    }

    private static func aSheetScansNothingByItselfWhereItMustNot() async throws {
        let rig = Rig()
        defer { rig.end() }
        await rig.useFiles()
        let first = await rig.launch()
        await first.largeFiles.scan()?.value
        first.recordFound()

        rig.access.granted = false
        let refused = await rig.launch()
        try check(refused.rescanOnOpen(.largeFiles) == nil && refused.largeFiles.phase == .idle, "without Full Disk Access macOS would ask for folders")
        rig.access.granted = true
        ReadyAtLaunchSwitch.override = false
        let off = await rig.launch()
        try check(off.rescanOnOpen(.largeFiles) == nil, "the switch is off")
        ReadyAtLaunchSwitch.override = true
        let state = await rig.launch()
        try check(state.rescanOnOpen(.duplicates) == nil && state.rescanOnOpen(.clean) == nil && state.rescanOnOpen(.docker) == nil, "only the tool that was scanned")
        // A scan the person started and stopped in this launch.
        let scan = state.largeFiles.scan()
        state.recordFound()
        state.largeFiles.cancel()
        await scan?.value
        state.recordFound()
        try check(state.rescanOnOpen(.largeFiles) == nil, "nor over a stop")
    }

    private static func aSmartCleanScanKeepsTheLastGroupsOnScreen() async throws {
        let rig = Rig()
        defer { rig.end() }
        await rig.clean.useCategories([T.category("user-logs", candidates: [T.candidate("lg-1", size: 300_000_000, path: "/l/lg-1")])])
        let first = await rig.launch()
        await first.clean.scan(categoryIDs: first.clean.smartScanIDs)?.value
        let state = await rig.launch()
        func review() -> BoardReview { BoardReview.make(clean: state.clean, busy: false, now: Date(), xcode: .absent) }
        let before = review()
        try check(before.body == .kept && !before.scanning && before.lastScanAge != nil, "the last scan under its banner: \(before.body)")
        let scan = try require(state.rescanOnOpen(.clean), "the sheet scans as it opens")
        let during = review()
        try check(during.body == .kept && during.scanning && during.rows.map(\.id) == before.rows.map(\.id), "its groups stand while it scans: \(during.body)")
        try check(during.lastScanAge == nil && during.footerWords == KeptList.scanningNote && during.rows.allSatisfy { $0.check == nil }, "no banner, no tick, and the footer says why: \(during.footerWords)")
        ReadyAtLaunchSwitch.override = false
        try check(review().body == .scanning, "as before with the switch off")
        ReadyAtLaunchSwitch.override = true
        await scan.value
        try check(review().body == .groups, "the new groups take their place")
        try check(state.rescanOnOpen(.clean) == nil, "and are not scanned over")

        let stopped = await rig.launch()
        let byHand = stopped.clean.scan(categoryIDs: stopped.clean.smartScanIDs)
        stopped.clean.cancel()
        await byHand?.value
        stopped.clean.setTrashesRebuilt(!stopped.clean.trashesRebuilt)
        try check(stopped.rescanOnOpen(.clean) == nil, "nor does one the person stopped start again, whatever clears its message")
    }
}

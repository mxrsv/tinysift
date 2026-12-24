import Foundation
import TinyEngine

/// The Applications sheet's Leftovers list (`LeftoversState`, `LeftoversCopy`): containers are read only with Full Disk Access and again
/// once it comes, a write elsewhere holds the scan, Stop ends it without a new one starting, a failure waits for a press, a closed sheet forgets its list, the list exists
/// only behind its switch, a running scan holds the writes elsewhere, and a row's words.
@MainActor enum LeftoversTests {
    static func run() async throws {
        try await containersWaitForFullDiskAccess()
        try await aWriteElsewhereHoldsTheScan()
        try await stopEndsTheScanAndNoneFollows()
        try await aFailureWaitsForAPress()
        try await aClosedSheetForgetsTheList()
        try await theListIsBehindItsSwitch()
        try await aRunningScanHoldsWritesElsewhere()
        try theWordsOfARow()
        print("PASS: 8 leftovers checks (containers only with Full Disk Access and again once it comes, held by a write, Stop with no new scan, a failure kept until a press, a closed sheet forgetting its list, the switch and the counts, a running scan named to other writes, a row's words)")
    }

    private static let app = FfiGoneApp(bundleId: "com.acme.Paint", paths: ["/Users/a/Library/Containers/com.acme.Paint"], sizeBytes: 2_000_000,
                                        lastChangedAt: 1_773_446_400)

    private static func containersWaitForFullDiskAccess() async throws {
        let engine = FakeLeftoversEngine(.success([app])), state = LeftoversState(engine: engine)
        var access = false
        state.readsContainers = { access }
        try check(state.needsScan && state.found == nil, "the list scans on its own the first time")
        await state.scan()?.value
        var asked = await engine.asked
        try check(asked == [false] && state.found?.apps == [app], "no container is read without Full Disk Access")
        try check(!state.needsScan, "and the same scan is not repeated")
        access = true
        try check(state.needsScan, "Full Disk Access calls for another scan")
        await state.scan()?.value
        asked = await engine.asked
        try check(asked == [false, true] && !state.needsScan, "which reads the containers, once")
    }

    private static func aWriteElsewhereHoldsTheScan() async throws {
        let engine = FakeLeftoversEngine(.success([])), state = LeftoversState(engine: engine)
        var write: String? = "Clean"
        state.writeElsewhere = { write }
        try check(state.scan() == nil && !state.needsScan && state.scanHeld == RunningScan.waitFor("Clean"), "held, and it says by what")
        write = nil
        try check(state.needsScan, "it scans once the write is over")
    }

    private static func stopEndsTheScanAndNoneFollows() async throws {
        let engine = FakeLeftoversEngine(.waitsForStop), state = LeftoversState(engine: engine)
        let task = state.scan()
        try check(state.isScanning && state.scan() == nil, "one scan at a time")
        state.stop()
        await task?.value
        try check(state.phase == .stopped && !state.needsScan && state.scanHeld == nil, "stopped until Scan Again: \(state.phase)")
    }

    private static func aFailureWaitsForAPress() async throws {
        let state = LeftoversState(engine: FakeLeftoversEngine(.failure(.Operation(detail: "Spotlight lists no apps"))))
        await state.scan()?.value
        guard case .failed = state.phase else { throw CheckFailure(message: "the failure shows: \(state.phase)") }
        try check(!state.needsScan && state.found == nil, "no list and no retry on its own")
    }

    private static func aClosedSheetForgetsTheList() async throws {
        let state = LeftoversState(engine: FakeLeftoversEngine(.success([app])))
        await state.scan()?.value
        state.leave()
        try check(state.found == nil && state.needsScan, "the next sheet scans again")
        let running = LeftoversState(engine: FakeLeftoversEngine(.waitsForStop)), task = running.scan()
        running.leave()
        await task?.value
        try check(running.phase == .idle && running.needsScan, "a scan nobody waits for ends, and the next sheet starts its own")
    }

    private static func theListIsBehindItsSwitch() async throws {
        defer { LeftoversSwitch.override = nil }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-leftovers-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let marker = InFlightMarker(directory: directory), actions = ActionState(terminate: { _, _ in .exited }, quitApp: { _ in .exited }, marker: marker)
        let leftovers = LeftoversState(engine: FakeLeftoversEngine(.success([app])))
        let sheet = BoardApplicationsSheet(uninstall: UninstallState(engine: FakeUninstallEngine(marker: marker), actions: actions),
                                           cask: CaskState(engine: FakeCaskEngine(marker: marker), actions: actions), actions: actions,
                                           leftovers: leftovers, measuring: { false }, resolveQuit: { _, _ in .unavailable("no quit here") })
        sheet.segment = .leftovers
        LeftoversSwitch.override = false
        try check(!sheet.offersLeftovers && sheet.shownLeftovers == nil, "a release has no Leftovers list")
        LeftoversSwitch.override = true
        try check(sheet.shownLeftovers === leftovers && sheet.count(.leftovers) == nil && sheet.count(.installed) == nil, "no count before a list")
        await leftovers.scan()?.value
        await sheet.uninstall.list()?.value
        try check(sheet.count(.leftovers) == 1 && sheet.count(.installed) == 2, "each segment counts its own list")
    }

    private static func aRunningScanHoldsWritesElsewhere() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-leftovers-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: directory) }
        let state = AppState(leftoversEngine: FakeLeftoversEngine(.waitsForStop), markerDirectory: directory)
        let task = state.leftovers.scan()
        try check(state.runningScans == [.leftovers] && state.uninstall.scanElsewhere() == RunningScan.leftovers.holdsUp,
                  "an uninstall waits for it by name")
        state.leftovers.stop()
        await task?.value
        try check(state.runningScans.isEmpty, "and is free once it ends")
    }

    private static func theWordsOfARow() throws {
        try check(LeftoversCopy.reason(app).hasPrefix("1 item · last changed "), "one item")
        var two = app
        two.paths.append("/Users/a/Library/Preferences/com.acme.Paint.plist")
        try check(LeftoversCopy.reason(two).hasPrefix("2 items · "), "a preference file is an item, not a folder")
        try check(LeftoversCopy.unidentified(["Odd"]).hasPrefix("“Odd” could not") && LeftoversCopy.unidentified(["Odd", "Old"]).hasPrefix("2 installed apps"),
                  "an app with no identifier is named")
        try check(LeftoversCopy.place(two.paths[1]) == "Preferences/com.acme.Paint.plist", "a path is named by its place")
    }
}

private actor FakeLeftoversEngine: LeftoversEngine {
    enum Answer { case success([FfiGoneApp]), failure(FfiError), waitsForStop }

    private(set) var asked: [Bool] = []
    private let answer: Answer

    init(_ answer: Answer) { self.answer = answer }

    func uninstallGoneApps(withContainers: Bool, token: CancellationToken) async throws -> FfiGoneApps {
        asked.append(withContainers)
        switch answer {
        case .success(let apps): return FfiGoneApps(apps: apps, unreadPlaces: [], unidentifiedApps: [])
        case .failure(let error): throw error
        case .waitsForStop:
            while !token.isCancelled() { try await Task.sleep(for: .milliseconds(2)) }
            throw FfiError.Cancelled
        }
    }
}

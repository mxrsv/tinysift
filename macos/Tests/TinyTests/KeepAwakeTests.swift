import Foundation
import TinyEngine

/// What keeps the Mac awake (`KeepAwake`), over scripted engines and a counted activity: nothing is scanned, moved or held here.
@MainActor enum KeepAwakeTests {
    static func run() async throws {
        try await aScanThePersonStartedHoldsTheMacAwake()
        try await aScheduledScanDoesNot()
        try await onlyAnAskedMeasurementDoes()
        try await aProjectsScanHoldsItWhileItReadsGit()
        try await everyChangeToTheMacDoes()
        print("PASS: 5 keep-awake checks (a scan by hand until it ends, a scheduled one only with a press waiting behind it, a measurement asked for, Projects to its last step, every tracked change)")
    }

    private final class Held: NSObject {}

    /// Counts the activities taken and given back, and follows one app.
    @MainActor private final class Rig {
        let state: AppState
        let clean = FakeCleanEngine()
        let disk = FakeDiskEngine()
        private(set) var begun = 0
        private(set) var ended = 0
        private var keeper: KeepAwake?
        private let suite = "tinysift-keep-awake-\(UUID().uuidString)"
        private let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-keep-awake-\(UUID().uuidString)")

        init() {
            state = AppState(cleanEngine: clean, storageEngine: disk, markerDirectory: directory, cleanDefaults: UserDefaults(suiteName: suite)!)
            let keeper = KeepAwake(
                isWanted: { [state] in state.holdsMacAwake },
                begin: { [weak self] in
                    self?.begun += 1
                    return Held()
                },
                end: { [weak self] _ in self?.ended += 1 })
            keeper.start()
            self.keeper = keeper
        }

        /// Activities held now: never more than one.
        var held: Int { begun - ended }

        func cleanup() {
            try? FileManager.default.removeItem(at: directory)
            UserDefaults.standard.removePersistentDomain(forName: suite)
        }
    }

    private static func waitFor(_ what: String, _ condition: () async -> Bool) async throws {
        for _ in 0..<2_000 where !(await condition()) { try await Task.sleep(for: .milliseconds(1)) }
        let reached = await condition()
        try check(reached, "timed out waiting for \(what)")
    }

    /// Lets the keeper's next turn run, for a check that nothing changed.
    private static func settle() async throws { try await Task.sleep(for: .milliseconds(20)) }

    private static func aScanThePersonStartedHoldsTheMacAwake() async throws {
        let rig = Rig()
        defer { rig.cleanup() }
        try check(rig.held == 0, "an app at rest lets the Mac sleep")
        await rig.clean.holdDiscovery()
        let scan = rig.state.findSpaceToClean()
        try await waitFor("the scan to hold the Mac awake") { rig.held == 1 }
        await rig.clean.releaseDiscovery()
        await scan?.value
        try await waitFor("the Mac to sleep again") { rig.held == 0 }
        try check(rig.begun == 1, "one scan takes one activity")

        await rig.clean.holdDiscovery()
        let stopped = rig.state.clean.scan()
        try await waitFor("the next scan to hold it") { rig.held == 1 }
        rig.state.clean.cancel()
        await rig.clean.releaseDiscovery()
        await stopped?.value
        try await waitFor("a stopped scan to let it go once it has ended") { rig.held == 0 }
    }

    private static func aScheduledScanDoesNot() async throws {
        let rig = Rig()
        defer { rig.cleanup() }
        await rig.clean.holdDiscovery()
        let scan = rig.state.startScheduledCleanScan()
        try await waitFor("the scheduled scan to start") { rig.state.clean.phase == .scanning }
        try await settle()
        try check(rig.begun == 0 && !rig.state.clean.scanIsAsked, "a scan nobody asked for lets the Mac sleep")
        try check(rig.state.clean.scan(categoryIDs: [SmartCleanPlaces.scanIDs[0]]) == nil, "a press meanwhile waits behind it")
        try await waitFor("the waiting press to hold the Mac awake") { rig.held == 1 }
        rig.state.clean.cancel()
        await rig.clean.releaseDiscovery()
        await scan?.value
        try await waitFor("Stop to let it go") { rig.held == 0 }
        await rig.clean.holdDiscovery()
        let byHand = rig.state.clean.scan()
        try await waitFor("a scan by hand after it to hold the Mac") { rig.held == 1 }
        await rig.clean.releaseDiscovery()
        await byHand?.value
        try await waitFor("that scan to end") { rig.held == 0 }
    }

    private static func onlyAnAskedMeasurementDoes() async throws {
        let rig = Rig()
        defer { rig.cleanup() }
        await rig.disk.use(DiskBreakdownTests.report())
        for asked in [false, true] {
            await rig.disk.hold()
            let measurement = rig.state.breakdown.measure(asked: asked)
            try await waitFor("the measurement to reach its engine") { await rig.disk.holding }
            try await settle()
            try check(rig.held == (asked ? 1 : 0), asked ? "a measurement asked for holds the Mac awake" : "the daily one does not")
            await rig.disk.release()
            await measurement?.value
            try await waitFor("the measurement to let go") { rig.held == 0 }
        }
    }

    private static func aProjectsScanHoldsItWhileItReadsGit() async throws {
        let rig = Rig()
        defer { rig.cleanup() }
        await rig.clean.holdProjects(true)
        let scan = rig.state.projects.scan()
        try await waitFor("the scan to group its folders") { await rig.clean.callLog.contains("projects") }
        try await settle()
        try check(rig.state.runningScans.isEmpty && rig.state.projects.isScanning && rig.held == 1, "its last step still holds the Mac awake")
        rig.state.projects.cancel()
        await scan?.value
        try await waitFor("its end to let go") { rig.held == 0 }
    }

    /// Every clean, move, Undo, uninstall and update takes the shared guard, so the guard is what holds the Mac.
    private static func everyChangeToTheMacDoes() async throws {
        let rig = Rig()
        defer { rig.cleanup() }
        let id = UUID()
        try check(rig.state.actions.beginTracked(id, summary: "Move 1 item to the Trash"), "the guard is free")
        try await waitFor("the change to hold the Mac awake") { rig.held == 1 }
        rig.state.actions.endTracked(id)
        try await waitFor("its end to let go") { rig.held == 0 }
    }
}

import Foundation
import TinyEngine

/// Smart Clean's model against the fake engine (SM1–SM4, SM3a, SN6, CR6, AC11, AC14):
/// what it scans, which state it is in, how its scan line and bar read core's progress, and that every figure equals what its
/// Clean removes. Nothing is removed.
@MainActor enum SmartCleanTests {
    private typealias T = CleanTests
    private typealias C = CleanCatalog

    static func run() async throws {
        try places()
        try tracker()
        try foundBytes()
        try disk()
        try await statusFollowsTheLedger()
        try await trashBoundBytesAreNotFreedSpace()
        print("PASS: 6 SmartClean checks (places and labels, scan line and bar, disk, status and waiting, Trash-bound headroom); the cards are SmartCleanCardsTests")
    }

    // MARK: Fixtures

    private static func item(_ id: String, _ size: UInt64, _ path: String, risk: FfiRisk = .safe) -> FfiCleanCandidate {
        T.candidate(id, risk: risk, size: size, path: path)
    }

    /// One or two groups on every screen: App Caches (round button), Downloaded packages (round), Project build files (own Clean only,
    /// an active project left out), Xcode & Simulators (DerivedData is in the round button), Old Downloads and Trash (never).
    private static func universe() -> [FfiCleanCategory] {
        [
            T.category("user-caches", candidates: [item("uc-1", 100, "/c/a/one"), item("uc-2", 200, "/c/a/two")]),
            T.category("cargo", candidates: [item("cargo-1", 300, "/d/cargo")]),
            T.category("node-modules", risk: .review, candidates: [item("nm-idle", 500, "/p/idle/node_modules"),
                                                                  item("nm-active", 700, "/p/active/node_modules", risk: .review)]),
            T.category("xcode-derived", candidates: [item("dd-1", 900, "/x/dd")]),
            T.category("system-simulator-caches", desktop: .reportOnly(reason: .notPerPathTrash), candidates: [item("ssc-1", 5000, "/v/sim")]),
            T.category("downloads-old", risk: .review, candidates: [item("dl-1", 2000, "/u/dl", risk: .review)], comesBack: .trashOnly),
            T.category("trash", risk: .destructive, desktop: .emptyTrash, candidates: [item("trash-1", 3000, "/u/.Trash")], comesBack: .notRecoverable),
        ]
    }

    private static func make(_ categories: [FfiCleanCategory]? = nil) async -> (CleanState, FakeCleanEngine, () -> Void) {
        let (clean, engine, _, cleanup) = T.make()
        if let categories { await engine.useCategories(categories) }
        return (clean, engine, cleanup)
    }

    private static func smart(_ clean: CleanState, disk: SmartCleanDisk? = nil) -> SmartCleanResults {
        SmartCleanResults.make(clean: clean, basis: clean.headroomBasis, disk: disk)
    }

    // MARK: Checks

    private static func places() throws {
        let scan = SmartCleanPlaces.scanIDs
        try check(!scan.isEmpty && Set(scan).count == scan.count && scan == C.offeredIDs.filter { !ProjectsPageSwitch.categoryIDs.contains($0) },
                  "one scan names every offered category but Projects' once, never an empty list")
        try check(!scan.contains { C.neverOffered.contains($0) }, "SC1: nothing the cards never offer")
        try check(SmartCleanPlaces.placeCount == scan.count && SmartCleanPlaces.idleLine == "\(scan.count) places · read-only",
                  "idle and scanning count the same places: \(SmartCleanPlaces.idleLine)")
    }

    private static func tracker() throws {
        func progress(_ done: UInt64, _ total: UInt64?, _ label: String, _ id: String? = nil) -> FfiProgress {
            FfiProgress(operation: "scan", completed: done, total: total, message: label, foundBytes: nil, category: nil, currentCategory: id)
        }
        var tracker = SmartCleanScanTracker()
        try check(tracker.total == SmartCleanPlaces.placeCount && tracker.completed == 0 && tracker.segments.isEmpty && tracker.fraction == 0,
                  "before the first update nothing is checked")
        tracker.observe(progress(0, 4, "Cargo cache", "cargo"))
        try check(tracker.total == 4 && tracker.line.lead == "Developer" && tracker.line.rest == "Cargo cache · 0 of 4 places"
                  && tracker.segments.isEmpty, "the line names the screen, the place and the count: \(tracker.line.rest)")
        tracker.observe(progress(1, 4, "Browser caches", "browser-caches"))
        tracker.observe(progress(2, 4, "Hugging Face models", "huggingface"))
        try check(tracker.line.lead == "Developer" && tracker.line.count == "2 of 4 places" && tracker.fraction == 0.5, "the ring is places over total")
        try check(tracker.segments.isEmpty, "no bytes found: the bar is empty")
        tracker.observe(progress(3, 4, "Something new", "something-new"))
        try check(tracker.line.lead == "Developer" && tracker.line.place == "Something new", "an unknown category ID keeps the last screen and shows core's label")
        tracker.observe(progress(3, 4, "Renamed by core", "user-caches"))
        try check(tracker.line.screen == .cachesLogs, "the screen follows the category ID, whatever the label says")
        tracker.observe(progress(9, nil, ""))
        try check(tracker.completed == 4 && tracker.fraction == 1 && tracker.line.place == "Renamed by core", "never past the total; an empty label keeps the place")
        try check(SmartCleanScanLine(screen: nil, place: nil, completed: 0, total: 5).rest == "0 of 5 places", "without a place the line is the count")
    }

    private static func foundBytes() throws {
        func progress(_ done: UInt64, _ label: String, found: UInt64?, _ category: String?, on current: String? = nil) -> FfiProgress {
            FfiProgress(operation: "scan", completed: done, total: 4, message: label, foundBytes: found, category: category, currentCategory: current)
        }
        var tracker = SmartCleanScanTracker()
        tracker.observe(progress(0, "Browser caches", found: 0, nil, on: "browser-caches"))
        try check(tracker.foundBytes == nil, "nothing found yet: the sphere keeps its magnifier")
        tracker.observe(progress(1, "Cargo cache", found: 600, "browser-caches", on: "cargo"))
        try check(tracker.foundBytes == 600, "the centre counts what core says was found")
        try check(tracker.segments.map(\.screen) == [.cachesLogs] && tracker.segments[0].fraction == 0.25,
                  "the bar's part is the share of the places checked: \(tracker.segments)")
        tracker.observe(progress(2, "Hugging Face models", found: 1_000, "cargo", on: "huggingface"))
        let parts = tracker.segments
        try check(tracker.foundBytes == 1_000 && parts.map(\.screen) == [.cachesLogs, .developer], "a new category adds its screen: \(parts)")
        try check(abs(parts[0].fraction - 0.3) < 1e-9 && abs(parts[1].fraction - 0.2) < 1e-9, "each screen takes its bytes' share of the half checked: \(parts)")
        tracker.observe(progress(3, "User Trash", found: 900, "huggingface", on: "trash"))
        try check(tracker.foundBytes == 1_000, "a total never goes down")
        tracker.observe(progress(4, "Discovery complete", found: 1_000, "trash"))
        try check(abs(tracker.segments.map(\.fraction).reduce(0, +) - 1) < 1e-9, "all places checked: the parts fill the bar")
        tracker.observe(progress(4, "Discovery complete", found: 1_500, "mystery"))
        try check(tracker.foundBytes == 1_500 && tracker.segments.map(\.screen).contains(.filesTrash),
                  "bytes of a category the catalogue lacks go to the screen last finished")
    }

    private static func disk() throws {
        try check(SmartCleanDisk(nil) == nil && SmartCleanDisk(FfiDiskCapacity(name: "x", mountPoint: "/", totalBytes: 0, availableBytes: 0)) == nil,
                  "no disk, no reading")
        let read = SmartCleanDisk(FfiDiskCapacity(name: "x", mountPoint: "/", totalBytes: 100, availableBytes: 30))
        try check(read == SmartCleanDisk(FfiDiskCapacity(name: "y", mountPoint: "/", totalBytes: 100, availableBytes: 30)) && read?.capacity == 100 && read?.free == 30,
                  "capacity and free space as signed bytes")
    }

    private static func statusFollowsTheLedger() async throws {
        let (clean, engine, cleanup) = await make(universe())
        defer { cleanup() }
        try check(SmartCleanStatus.of(clean) == SmartCleanStatus(mode: .idle, isWaiting: false, inertReason: nil), "before any scan: idle")
        await engine.holdDiscovery()
        let scan = clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)
        var status = SmartCleanStatus.of(clean)
        try check(status.mode == .scanning && !status.isWaiting && status.inertReason == "A scan is running", "a full scan: scanning, Clean inert with its reason")
        try check(clean.scan(categoryIDs: SmartCleanPlaces.scanIDs) == nil && SmartCleanStatus.of(clean).mode == .scanning,
                  "a press during it queues and changes nothing on screen")
        try check(!clean.queuedScanIDs.isEmpty, "the press waits in the queue")
        clean.cancel()
        try check(clean.queuedScanIDs.isEmpty, "Stop empties the queue")
        await engine.releaseDiscovery()
        await scan?.value
        status = SmartCleanStatus.of(clean)
        try check(status.mode == .results && !status.isWaiting && status.inertReason == nil, "every category has a result: results")

        // A clean running keeps Clean inert, with its own reason (SN6), and frees it again when the run ends.
        await engine.holdRemoval()
        for id in clean.selection.symmetricDifference(["uc-1"]) { clean.toggle(candidate: id) }
        await clean.requestPreview()?.value
        guard let preview = clean.preview, clean.requestMove() != nil, let run = clean.finishConfirmation(true, previewId: preview.previewId) else {
            throw CheckFailure(message: "a clean to run")
        }
        while !(await engine.removalHeld) { await Task.yield() }
        status = SmartCleanStatus.of(clean)
        try check(clean.phase == .executing && status.inertReason == "A clean is running", "a clean running: Clean inert with its reason: \(String(describing: status.inertReason))")
        await engine.releaseRemoval()
        await run.value
        try check(clean.phase == .ready && SmartCleanStatus.of(clean).inertReason == nil, "the run ended: Clean is available again")

        // A scan of one screen is not Smart Clean's scan: it stays idle, and its own press waits for the running one.
        let other = await make(universe())
        defer { other.2() }
        await other.0.scan(screen: .developer, requesting: ["cargo"])?.value
        try check(SmartCleanStatus.of(other.0).mode == .idle, "one screen scanned is not Smart Clean's results")
        await other.1.holdDiscovery()
        let partial = other.0.scan(screen: .developer, requesting: ["cargo", "node-modules"])
        status = SmartCleanStatus.of(other.0)
        try check(status.mode == .idle && status.inertReason == "A scan is running", "another screen's scan: Smart Clean keeps its state")
        try check(other.0.scan(categoryIDs: SmartCleanPlaces.scanIDs) == nil, "its press is queued")
        status = SmartCleanStatus.of(other.0)
        try check(status.mode == .idle && status.isWaiting, "the sphere reads Waiting")
        other.0.cancel()
        await other.1.releaseDiscovery()
        await partial?.value
        try check(!SmartCleanStatus.of(other.0).isWaiting, "Stop empties the queue")
    }

    /// AC14/SM3a: with the Settings switch on, the round button's bytes are still used, and the reading says so.
    private static func trashBoundBytesAreNotFreedSpace() async throws {
        let (clean, _, cleanup) = await make(universe())
        defer { cleanup() }
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        clean.setTrashesRebuilt(true)
        let disk = SmartCleanDisk(FfiDiskCapacity(name: "x", mountPoint: "/", totalBytes: 20_000, availableBytes: 4000))
        let reading = smart(clean, disk: disk).reading
        // The start selection: App Caches 300 and Cargo 300 (600 total); DerivedData and the projects belong to the Projects page.
        try check(reading?.freeAfterClean == 4000 && reading?.freeAfterEmptyingTrash == 4600, "Free after Clean ignores Trash-bound bytes; the Trash mark has them")
        let button = smart(clean, disk: disk).button
        try check(button == .clean(CleanFigure(bytes: 600)) && button.isClean,
                  "HC32: the button is the selected cards added up, Trash-bound included; Free after Clean is not: \(button)")
    }
}

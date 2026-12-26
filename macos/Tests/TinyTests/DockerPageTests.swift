import Foundation
import TinyEngine

/// The Docker page (spec tiny-cli 2026-12-04-docker-page, AC3 and AC4): what starts ticked, what can be ticked, what the
/// confirmation names and that a removal sends only the ticked objects. `DockerFixture` stands in for core.
@MainActor enum DockerPageTests {
    private static var report: FfiDockerReport { DockerFixture.report() }

    static func run() async throws {
        try startsWithUntaggedImagesAndOldCacheOnly()
        try locksWhatSomethingUses()
        try keepsTheUntaggedRowWhenThereIsNone()
        try namesEveryVolumeInTheConfirmation()
        try await removesOnlyWhatIsTickedAfterAYes()
        try saysWhatItDoesNotKnow()
        try setsOldImagesApart()
        try listsEveryBuildersCacheAsCache()
        try await ticksAgainOnlyWhatWasPicked()
        try await aRescanKeepsTheListToLookAt()
        print("PASS: 10 Docker page checks (starting ticks, locks, the empty untagged row, volumes named, only ticked objects after a yes, unsized and ceiling figures, old images by their last pull or build, builders' caches under Build cache, only picked objects ticked again after a failed run, a rescan keeps the list to look at)")
    }

    private static func row(_ id: String, _ ticks: Set<String> = []) -> DockerModel.Row? {
        DockerModel.rows(report, ticks: ticks).first { $0.id == id }
    }

    private static func startsWithUntaggedImagesAndOldCacheOnly() throws {
        let ticks = DockerModel.startingTicks(report)
        try check(ticks == [DockerModel.untaggedID, "cache"], "only untagged images and the old cache start ticked: \(ticks)")
        try check(row(DockerModel.untaggedID)?.objects.count == 2, "both untagged images are taken by the one row")
    }

    private static func locksWhatSomethingUses() throws {
        try check(row("c:storefront-web-1")?.lock == .running("storefront-web-1"), "a running container cannot be ticked")
        try check(row("i:sha256:web")?.lock == .running("storefront-web-1"), "nor its image")
        try check(row("i:sha256:api")?.lock == .needs("storefront-api-1"), "a stopped container holds its image")
        let box: Set = ["c:storefront-api-1"]
        try check(row("i:sha256:api", box)?.lock == nil, "ticking the container opens the image")
        let both = box.union(["i:sha256:api"])
        try check(DockerModel.settled(both, in: report) == both, "and the pair stays ticked")
        try check(DockerModel.settled(["i:sha256:api"], in: report).isEmpty, "unticking the container takes the image's tick")
    }

    private static func keepsTheUntaggedRowWhenThereIsNone() throws {
        var none = report
        none.images.removeAll { $0.tags.isEmpty }
        let row = DockerModel.rows(none, ticks: []).first { $0.id == DockerModel.untaggedID }
        try check(row?.status == "None listed by Docker" && row?.lock == .stays && row?.bytes == 0, "the row stays, empty (DK9)")
    }

    private static func namesEveryVolumeInTheConfirmation() throws {
        let ticks: Set = ["v:es-data", "i:sha256:python"]
        let copy = DockerModel.confirmation(DockerModel.picked(DockerModel.rows(report, ticks: ticks), ticks: ticks))
        try check(copy.message.contains("Volume es-data, ") && copy.message.contains("1 image"), "volumes by name: \(copy.message)")
        try check(copy.title == "Remove 2 items from Docker?" && copy.isDestructive, "a red, counted removal: \(copy.title)")
    }

    private static func saysWhatItDoesNotKnow() throws {
        var unsized = report
        unsized.volumes = [FfiDockerVolume(name: "blob", bytes: nil, anonymous: false, containers: [], role: .data)]
        let ticks: Set = ["v:blob", "cache"]
        let picked = DockerModel.picked(DockerModel.rows(unsized, ticks: ticks), ticks: ticks)
        try check(DockerModel.confirmation(picked).message.contains("Volume blob, size unknown"), "no size is not 0 KB")
        try check(DockerModel.mark(picked) == .both, "a prune is a ceiling, an unsized volume a floor")
        try check(!DockerModel.isEmpty(unsized), "an unsized volume still lists")
    }

    private static func setsOldImagesApart() throws {
        let old = DockerModel.rows(report, ticks: []).filter(\.old)
        try check(old.map(\.id) == ["i:sha256:dev", "i:sha256:python"] && old.allSatisfy { $0.lock == nil }, "unused for 30 days: \(old.map(\.id))")
        try check(old.first?.status == "No container uses it · pulled or built 3 months ago", "its age is this Mac's: \(old.first?.status ?? "")")
        var unknown = report
        unknown.images = [DockerFixture.image("x", ["x:1"], 1, taggedDays: nil)]
        let row = DockerModel.rows(unknown, ticks: []).first { $0.id == "i:sha256:x" }
        try check(row?.status == "No container uses it · created 8 months ago" && row?.old == false, "with no such date the publisher's shows, and the image is not old")
        let words: [(UInt64, String)] = [(0, "today"), (1, "yesterday"), (13, "13 days ago"), (30, "4 weeks ago"), (60, "2 months ago"), (800, "2 years ago")]
        for (days, said) in words { try check(DockerModel.ago(days: days) == said, "\(days) days: \(DockerModel.ago(days: days))") }
    }

    private static func listsEveryBuildersCacheAsCache() throws {
        let rows = DockerModel.rows(report, ticks: [])
        try check(rows.filter { $0.kind == .volumes }.map(\.name) == ["shop_pgdata", "es-data", "node_modules"], "no builder's cache under Volumes")
        try check(DockerModel.count(.volumes, in: report, removed: []) == 3, "nor in their count")
        let old = rows.first { $0.id == "cache" }
        try check(old?.objects == [.buildCache, .builder(name: "multi")] && old?.bytes == 13_200_000_000 && old?.status == "Docker and builder multi", "one row for all builders: \(String(describing: old))")
        let left = rows.first { $0.id == DockerModel.leftoverID }
        try check(left?.objects == [.volume(name: "buildx_buildkit_old0_state")] && left?.lock == nil && left?.name == "Left by a removed builder", "a removed builder's cache can be ticked: \(String(describing: left))")
        try check(DockerModel.confirmation([old].compactMap { $0 }).message.contains("Build cache unused for 7 days or more: Docker and builder multi"), "the question names the builder")
        var quiet = report
        quiet.cache.staleRecords = 0
        let only = DockerModel.rows(quiet, ticks: []).first { $0.id == "cache" }
        try check(only?.objects == [.builder(name: "multi")] && only?.status == "Only builder multi", "Docker is not named when it gives nothing: \(String(describing: only))")
        try check(DockerModel.confirmation([only].compactMap { $0 }).message.contains("Build cache unused for 7 days or more: Only builder multi"), "nor in the question")
        quiet = report
        quiet.builders[0].cache.staleRecords = 0
        let own = DockerModel.rows(quiet, ticks: []).first { $0.id == "cache" }
        try check(own?.objects == [.buildCache] && own?.status == "No build used it this week", "nor a builder that gives nothing: \(String(describing: own))")
        let copy = DockerModel.confirmation([left].compactMap { $0 })
        try check(copy.message.contains("Build cache left by a removed builder, ") && !copy.confirmLabel.contains("up to"), "and is named with its exact size: \(copy.message)")
        var stopped = report
        stopped.builders = []
        stopped.containers.append(DockerFixture.container("buildx_buildkit_off0", running: false))
        stopped.volumes = [FfiDockerVolume(name: "buildx_buildkit_off0_state", bytes: 1, anonymous: false, containers: ["buildx_buildkit_off0"], role: .unlistedCache)]
        let held = DockerModel.rows(stopped, ticks: []).first { $0.id == "b:buildx_buildkit_off0_state" }
        try check(held?.kind == .cache && held?.detail == "off0" && held?.lock == .needs("buildx_buildkit_off0"), "a stopped builder's cache waits for its container: \(String(describing: held))")
    }

    private static func ticksAgainOnlyWhatWasPicked() async throws {
        let markers = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: markers) }
        /// Picks the leftover cache and a volume, fails the run, and scans what Docker holds by then.
        func ticks(after change: (inout FfiDockerReport) -> Void) async throws -> Set<String> {
            var next = report
            change(&next)
            let actions = ActionState(terminate: { _, _ in throw CancellationError() }, quitApp: { _ in fatalError() },
                                      marker: InFlightMarker(directory: markers))
            let state = DockerState(engine: ScansThenFails([report, next]), actions: actions)
            await state.scan()?.value
            state.toggle(DockerModel.leftoverID)
            state.toggle("v:es-data")
            await state.remove(state.picked, generation: 1)?.value
            try check(state.spent, "the run failed")
            await state.scan()?.value
            return state.ticks
        }
        let start = DockerModel.startingTicks(report)
        let same = try await ticks { _ in }
        try check(same == start.union([DockerModel.leftoverID, "v:es-data"]), "the same objects are ticked again: \(same)")
        let grown = try await ticks {
            $0.volumes.append(FfiDockerVolume(name: "buildx_buildkit_new0_state", bytes: 1, anonymous: false, containers: [], role: .leftoverCache))
        }
        try check(grown == start.union(["v:es-data"]), "a row that holds more than was picked is not: \(grown)")
        let other = try await ticks { $0.engine = "another" }
        try check(other == start, "nor anything on another engine: \(other)")
    }

    /// D283: Scan Again keeps the list with its ticks until the engine answers, and nothing can be ticked or removed meanwhile.
    private static func aRescanKeepsTheListToLookAt() async throws {
        RunningStatesSwitch.override = true
        defer { RunningStatesSwitch.override = nil }
        let markers = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: markers) }
        let actions = ActionState(terminate: { _, _ in throw CancellationError() }, quitApp: { _ in fatalError() },
                                  marker: InFlightMarker(directory: markers))
        let state = DockerState(engine: ScansThenFails([report]), actions: actions)
        let first = state.scan()
        try check(!state.keepsList && state.report == nil, "a first scan has no list to keep")
        await first?.value
        let ticks = state.ticks, scannedAt = state.scannedAt
        let rescan = state.scan()
        state.toggle("v:es-data")
        state.toggle(kind: .images)
        try check(state.keepsList && state.report != nil && state.ticks == ticks && state.scannedAt == scannedAt, "the list, its ticks and its date stay")
        let sheet = BoardDockerSheet.make(docker: state, now: Date())
        guard case .list(let list) = sheet.body else { throw CheckFailure(message: "the sheet keeps its list") }
        try check(sheet.caption.contains("scanned") && list.footer.words == CleanCopy.waitForScan && !list.footer.enabled, "dated, and the footer waits: \(sheet.caption)")
        try check(state.remove(state.picked, generation: 1) == nil, "a dialog left open removes nothing")
        await rescan?.value
        try check(!state.keepsList && state.ticks == ticks && state.cleanHeld == nil, "the new list takes over")
    }

    private static func removesOnlyWhatIsTickedAfterAYes() async throws {
        let markers = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: markers) }
        let actions = ActionState(terminate: { _, _ in throw CancellationError() }, quitApp: { _ in fatalError() },
                                  marker: InFlightMarker(directory: markers))
        let state = DockerState(engine: DockerFixture(refuses: []), actions: actions)
        await state.scan()?.value
        var asked = 0
        state.requestClean { _, decide in asked += 1; decide(false) }
        try check(asked == 1 && !state.cleaning && state.done == nil, "a no removes nothing")
        let picked = state.picked
        await state.remove(picked, generation: 1)?.value
        let expected: Set<FfiDockerObject> = [.image(id: "sha256:old1"), .image(id: "sha256:old2"), .buildCache, .builder(name: "multi")]
        try check(Set(state.marks.keys) == expected, "exactly the ticked objects: \(state.marks.keys)")
        try check(state.done != nil && state.ticks.isEmpty, "the run ends done, with nothing ticked")
        try check(state.rows.filter { DockerModel.isGone($0, removed: state.removed) }.map(\.id) == [DockerModel.untaggedID, "cache"],
                  "what was removed leaves the list")
        try check(DockerModel.count(.images, in: report, removed: state.removed) == 4, "and its kind's count")
        try check(state.remove(picked, generation: 2) == nil, "another scan's removal is refused")
    }
}

/// Answers each scan with the next report and fails every removal.
private actor ScansThenFails: DockerEngine {
    private var reports: [FfiDockerReport]

    init(_ reports: [FfiDockerReport]) { self.reports = reports }

    func dockerScan() async throws -> FfiDockerScan { .ready(report: reports.count > 1 ? reports.removeFirst() : reports[0]) }

    func dockerRemove(generation: UInt64, objects: [FfiDockerObject], token: CancellationToken,
                      listener: any DockerRemovalListener) async throws -> FfiDockerRemoval {
        throw FfiError.Operation(detail: "The engine went away.")
    }
}

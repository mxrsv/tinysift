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
        print("PASS: 6 Docker page checks (starting ticks, locks, the empty untagged row, volumes named, only ticked objects after a yes, unsized and ceiling figures)")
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
        unsized.volumes = [FfiDockerVolume(name: "blob", bytes: nil, anonymous: false, containers: [])]
        let ticks: Set = ["v:blob", "cache"]
        let picked = DockerModel.picked(DockerModel.rows(unsized, ticks: ticks), ticks: ticks)
        try check(DockerModel.confirmation(picked).message.contains("Volume blob, size unknown"), "no size is not 0 KB")
        try check(DockerModel.mark(picked) == .both, "a prune is a ceiling, an unsized volume a floor")
        try check(!DockerModel.isEmpty(unsized), "an unsized volume still lists")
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
        let expected: Set<FfiDockerObject> = [.image(id: "sha256:old1"), .image(id: "sha256:old2"), .buildCache]
        try check(Set(state.marks.keys) == expected, "exactly the ticked objects: \(state.marks.keys)")
        try check(state.done != nil && state.ticks.isEmpty, "the run ends done, with nothing ticked")
        try check(state.rows.filter { DockerModel.isGone($0, removed: state.removed) }.map(\.id) == [DockerModel.untaggedID, "cache"],
                  "what was removed leaves the list")
        try check(DockerModel.count(.images, in: report, removed: state.removed) == 4, "and its kind's count")
        try check(state.remove(picked, generation: 2) == nil, "another scan's removal is refused")
    }
}

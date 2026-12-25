import Foundation
import TinyEngine

/// The board's Docker sheet (spec 2026-12-13-widget-board, D94, D108, D111, D117 to D119, D200; `BoardDockerSheet`): the card holds what
/// Docker holds and the selection's size, the footer counts tickable rows and its button names the size, a removal sends only the ticked
/// objects and leaves Scan Again with the removed rows gone, and each state with no list says the page's words. `DockerFixture` stands in
/// for core: nothing is removed.
@MainActor enum BoardDockerSheetTests {
    static func run() async throws {
        try await theCardHoldsTheTotalAndTheFooterCounts()
        try await theKindsCarryTheirTicksLocksAndWords()
        try await aCeilingSaysUpTo()
        try await aRemovalLeavesScanAgainAndTheRowsGo()
        try await aRunUnderWayOffersStop()
        try await aFailedRemovalSpendsTheScan()
        try await theStatesWithNoListSayThePagesWords()
        try theRuntimeAppAndIcon()
        try await theTileOpensTheSheetOnlyWhileThePageIsOn()
        try await theSheetFollowsThePagesSwitch()
        try await theTileReadsTheCardsFigure()
        try await untaggedImagesLeadTheSheetAndNotThePage()
        try await oldImagesHaveTheirOwnSelectAll()
        print("PASS: 13 board Docker sheet checks (the card's total, disk line and the footer's count over tickable rows, kind ticks with none on Volumes and lock reasons, `up to` with build cache, a removal's result line with the rows gone and Scan Again in the footer, Stop while removing, a failed removal spending the scan, the words with no list and nothing scanned on opening, the runtime's app for Open and the icon, the tile opening the sheet behind the page's switch, the sheet closing with that switch, the tile reading the card's figure, Untagged images first on the sheet only, the old images' heading and its Select All)")
    }

    private static func make(_ engine: DockerFixture = DockerFixture(), scanned: Bool = true) async -> (DockerState, URL) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-board-docker-\(UUID().uuidString)")
        let actions = ActionState(terminate: { _, _ in .exited }, quitApp: { _ in .exited }, marker: InFlightMarker(directory: folder))
        let docker = DockerState(engine: engine, actions: actions)
        if scanned { await docker.scan()?.value }
        return (docker, folder)
    }

    private static func list(_ docker: DockerState) throws -> BoardDockerSheet.List {
        guard case .list(let list) = BoardDockerSheet.make(docker: docker, now: Date()).body else { throw CheckFailure(message: "no list") }
        return list
    }

    private static func theCardHoldsTheTotalAndTheFooterCounts() async throws {
        let (docker, folder) = await make()
        defer { try? FileManager.default.removeItem(at: folder) }
        let report = try unwrap(docker.report, "a report")
        let sheet = BoardDockerSheet.make(docker: docker, now: Date().addingTimeInterval(125))
        try check(sheet.caption == "OrbStack · scanned 2 minutes ago", "the caption names the runtime and the age: \(sheet.caption)")
        let found = try list(docker)
        try check(found.summary.lead == "Docker holds" && found.summary.figure == CleanFigure.sizeText(DockerModel.total(report)), "the card's words are the code's")
        try check(found.summary.disk == "OrbStack’s disk on this Mac \(CleanFigure.sizeText(64_000_000_000))" && found.summary.showsBar, "the disk line under the bar: \(String(describing: found.summary.disk))")
        let open = docker.rows.filter { $0.lock == nil }.count
        try check(found.footer.words == "2 of \(open) selected" && !found.footer.words.contains("GB"), "the footer counts tickable rows and holds no size: \(found.footer.words)")
        docker.toggle(DockerModel.untaggedID)
        docker.toggle("cache")
        let none = try list(docker)
        try check(none.summary.legend == "Nothing selected" && none.summary.share == 0, "nothing selected: \(none.summary.legend)")
        try check(none.footer.words == "Nothing selected" && none.footer.title == "Clean…" && !none.footer.enabled, "Clean waits for a tick")
        docker.toggle("i:sha256:python")
        let one = try list(docker)
        try check(one.footer.title == "Clean \(CleanFigure.sizeText(1_020_000_000))…" && one.footer.enabled && !one.footer.scansAgain, "the button names its size: \(one.footer.title)")
        try check(one.summary.legend == "\(CleanFigure.sizeText(1_020_000_000)) selected", "the legend holds the selection's size: \(one.summary.legend)")
    }

    private static func theKindsCarryTheirTicksLocksAndWords() async throws {
        let (docker, folder) = await make()
        defer { try? FileManager.default.removeItem(at: folder) }
        var found = try list(docker)
        try check(found.groups.map(\.kind) == [.images, .containers, .volumes, .cache], "four kinds in the page's order")
        try check(found.groups.map(\.count) == ["6", "2", "3", "3"], "each kind's count, the cache's its rows: \(found.groups.map(\.count))")
        let volumes = try unwrap(found.groups.first { $0.kind == .volumes }, "volumes")
        try check(volumes.tick == nil && volumes.warns, "Volumes have no tick-all and carry the warning triangle")
        try check(found.groups.first { $0.kind == .cache }?.tick == .mixed, "a removed builder's cache starts unticked beside the old cache")
        try check(found.groups.first { $0.kind == .images }?.tick == .mixed, "images start partly ticked")
        func row(_ id: String) throws -> BoardDockerSheet.Row {
            try unwrap(found.groups.flatMap(\.rows).first { $0.id == id }, id)
        }
        let api = try row("i:sha256:api"), web = try row("c:storefront-web-1"), shared = try row("shared")
        let untagged = try row(DockerModel.untaggedID), volume = try row("v:es-data")
        try check(api.control == .mark(.locked) && api.words == "Select storefront-api-1 first", "a stopped container holds its image")
        try check(web.control == .mark(.locked) && web.words == "Running", "a running container is locked")
        try check(shared.control == BoardDockerSheet.Row.Control.none && !shared.counted, "shared layers only inform")
        try check(untagged.control == .tick(on: true, locked: false), "untagged images start ticked")
        try check(volume.control == .tick(on: false, locked: false), "an unused volume can be ticked on its own row")
        try check(volume.badge == "Can’t undo" && untagged.badge == nil, "and says it cannot be undone")
        docker.toggle("c:storefront-api-1")
        found = try list(docker)
        let opened = try row("i:sha256:api")
        try check(opened.control == .tick(on: false, locked: false), "ticking the container opens its image")
        docker.toggle(kind: .volumes)
        try check(!docker.ticks.contains("v:es-data"), "no kind tick reaches a volume")
    }

    private static func aCeilingSaysUpTo() async throws {
        let (docker, folder) = await make()
        defer { try? FileManager.default.removeItem(at: folder) }
        let size = CleanFigure.sizeText(DockerModel.bytes(docker.picked))
        let found = try list(docker)
        try check(found.summary.legend == "up to \(size) selected", "a selection with build cache is a ceiling: \(found.summary.legend)")
        try check(found.footer.title == "Clean up to \(size)…", "and so is the button: \(found.footer.title)")
    }

    private static func aRemovalLeavesScanAgainAndTheRowsGo() async throws {
        let (docker, folder) = await make()
        defer { try? FileManager.default.removeItem(at: folder) }
        docker.toggle("i:sha256:python")
        docker.toggle("v:es-data")
        var asked: ConfirmationCopy?
        docker.requestClean { copy, decide in asked = copy; decide(false) }
        try check(asked?.isDestructive == true && asked?.message.contains("This can’t be undone. Docker has no Trash.") == true, "the page's red confirmation")
        try check(!docker.cleaning && docker.done == nil, "a no removes nothing")
        let picked = docker.picked
        await docker.remove(picked, generation: 1)?.value
        try check(Set(docker.marks.keys) == Set(picked.flatMap(\.objects)), "only the ticked objects: \(docker.marks.keys)")
        let found = try list(docker)
        let ids = found.groups.flatMap(\.rows).map(\.id)
        try check(!ids.contains(DockerModel.untaggedID) && !ids.contains("cache") && !ids.contains("i:sha256:python"), "removed rows leave the list: \(ids)")
        try check(found.groups.first { $0.kind == .images }?.count == "3", "each kind recounts")
        try check(found.groups.allSatisfy { $0.tick == nil }, "the list is locked")
        let kept = try unwrap(found.groups.flatMap(\.rows).first { $0.id == "v:es-data" }, "the refused volume")
        try check(kept.control == .mark(.warning) && kept.words == "Not removed: volume is in use", "a refused object says why: \(kept.words)")
        let result = try unwrap(found.result, "the result line")
        let expected = "\(CleanFigure.sizeText(8_100_000_000)) freed inside Docker · 1 not removed · disk on this Mac \(CleanFigure.sizeText(64_000_000_000)) → \(CleanFigure.sizeText(56_000_000_000)), it can shrink late"
        let left = DockerModel.total(try unwrap(docker.report, "the report")) - 8_100_000_000
        try check(found.summary.figure == CleanFigure.sizeText(left), "the card is the total less what was freed: \(found.summary.figure)")
        try check(result.title == expected && result.mark == .warning && result.stopping == nil, "the result line holds freed, kept and the disk: \(result.title)")
        try check(!found.summary.showsBar && found.summary.disk == nil, "the bar and the disk line go")
        try check(found.footer.scansAgain && found.footer.title == "Scan Again" && found.footer.enabled && found.footer.words == "Scan again to remove more", "the footer's one button is Scan Again: \(found.footer)")
        await docker.scan()?.value
        let again = try list(docker)
        try check(again.result == nil && again.summary.showsBar && !again.footer.scansAgain, "the next scan ends the result line")
    }

    private static func aRunUnderWayOffersStop() async throws {
        let (docker, folder) = await make(DockerFixture(stallsAfter: 1, refuses: []))
        defer { try? FileManager.default.removeItem(at: folder) }
        let task = docker.remove(docker.picked, generation: 1)
        for _ in 0..<100 where !docker.marks.values.contains(.removed) { try await Task.sleep(for: .milliseconds(10)) }
        let found = try list(docker)
        let result = try unwrap(found.result, "the running line")
        try check(result.mark == .running && result.title.hasPrefix("Removed so far ") && result.stopping == false, "the line says what went so far, with Stop: \(result)")
        try check(result.detail?.hasSuffix(" selected") == true, "of what was selected: \(String(describing: result.detail))")
        try check(!found.footer.enabled && !found.footer.scansAgain && found.footer.words == "Wait for the removal to finish.", "Clean waits and says why: \(found.footer)")
        docker.stop()
        let stopped = try list(docker)
        try check(stopped.result?.stopping == true, "Stop was pressed")
        task?.cancel()
        await task?.value
    }

    private static func aFailedRemovalSpendsTheScan() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-board-docker-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let actions = ActionState(terminate: { _, _ in .exited }, quitApp: { _ in .exited }, marker: InFlightMarker(directory: folder))
        let docker = DockerState(engine: ThrowingDocker(), actions: actions)
        await docker.scan()?.value
        await docker.remove(docker.picked, generation: 1)?.value
        let found = try list(docker)
        try check(docker.spent && found.problem == "The engine went away. Scan again.", "the failure shows in words: \(String(describing: found.problem))")
        try check(found.footer.scansAgain && found.footer.title == "Scan Again" && found.footer.words == "Scan again to remove more", "a spent scan leaves Scan Again: \(found.footer)")
        try check(found.groups.allSatisfy { $0.tick == nil }, "and nothing more to tick")
    }

    private static func theStatesWithNoListSayThePagesWords() async throws {
        let (idle, folder) = await make(scanned: false)
        defer { try? FileManager.default.removeItem(at: folder) }
        let first = BoardDockerSheet.make(docker: idle, now: Date())
        try check(idle.phase == .idle, "making the sheet scans nothing")
        try check(first.caption == "Not scanned yet", "before a scan: \(first.caption)")
        try check(first.body == .message(.init(title: "See what Docker holds", text: "Lists images, containers, volumes and build cache. Nothing is removed until you ask.", button: .scan)), "what it looks at, with Scan")
        let scanning = BoardDockerSheet.message(.scanning)
        try check(scanning.spinning && scanning.button == nil, "a scan has no Stop")
        let (down, downFolder) = await make(DockerFixture(down: true, runtime: .dockerDesktop))
        defer { try? FileManager.default.removeItem(at: downFolder) }
        let off = BoardDockerSheet.make(docker: down, now: Date())
        try check(off.caption == "Docker Desktop", "the caption names the runtime alone: \(off.caption)")
        try check(off.body == .message(.init(title: "Docker Desktop isn’t running", text: "Open it to see what can go.", button: .scanAgain, runtime: .dockerDesktop,
                                               disk: .init(figure: CleanFigure.sizeText(21_000_000_000), caption: "used by Docker Desktop on this Mac"),
                                               others: [.init(id: 0, name: "OrbStack", detail: "", words: "Also on this Mac · not running", size: CleanFigure.sizeText(14_000_000_000))])),
                  "not running: what its disk takes, and the other runtime's")
        let bare = BoardDockerSheet.message(.unavailable(.notRunning(runtime: .colima(profile: "default"), diskBytes: nil,
                                                                     others: [FfiDockerDisk(runtime: .colima(profile: "work"), bytes: 1_000_000_000, running: true)])))
        try check(bare.disk == nil && bare.text == "TinySift reads Docker through its engine. Start it, then scan again.", "no disk, no figure")
        try check(bare.others.first?.detail == "work" && bare.others.first?.words == "Also on this Mac · running", "a Colima profile by name: \(bare.others)")
        let (empty, emptyFolder) = await make(DockerFixture(empty: true))
        defer { try? FileManager.default.removeItem(at: emptyFolder) }
        try check(BoardDockerSheet.make(docker: empty, now: Date()).body == .message(.init(title: "Docker holds nothing on this Mac", text: "No image, container, volume or build cache.", button: .scanAgain)), "nothing in Docker")
        let (failed, failedFolder) = await make(DockerFixture(fails: true))
        defer { try? FileManager.default.removeItem(at: failedFolder) }
        let broken = BoardDockerSheet.make(docker: failed, now: Date())
        try check(broken.caption == "Scan failed" && broken.body == .message(.init(title: "Docker could not be read", text: "The Docker engine did not answer.", button: .scanAgain)), "a scan that threw")
        try check(BoardDockerSheet.message(.unavailable(.notInstalled(diskBytes: nil))) == .init(title: "Docker isn’t on this Mac", text: "No docker command was found.", button: .scanAgain), "not installed")
        try check(BoardDockerSheet.message(.unavailable(.notInstalled(diskBytes: 8_000_000_000))).text == "A Docker disk of \(CleanFigure.sizeText(8_000_000_000)) is still on this Mac.", "a leftover disk")
        try check(BoardDockerSheet.message(.unavailable(.remote(host: "build.example"))) == .init(title: "Docker points at build.example, not this Mac", text: "Nothing was read or changed.", button: .scanAgain), "remote")
        try check(BoardDockerSheet.message(.unavailable(.error(reason: "permission denied"))) == .init(title: "Docker could not be read", text: "permission denied", button: .scanAgain), "an engine's error")
    }

    private static func theRuntimeAppAndIcon() throws {
        try check(BoardDockerSheet.openableBundleID(.dockerDesktop) == "com.docker.docker" && BoardDockerSheet.openableBundleID(.colima(profile: "default")) == nil
                    && BoardDockerSheet.openableBundleID(.other) == nil, "Open only for a runtime with an app")
        try check(BoardDockerSheet.iconBundleID(nil) == "com.docker.docker" && BoardDockerSheet.iconBundleID(.orbStack) == nil, "Docker's icon; another runtime keeps the symbol")
        let tiles = BoardTools(listed: [.docker], found: [:], docker: .idle, dockerApp: "com.docker.docker", largeFilesFloor: "100 MB", now: Date()).tiles
        try check(tiles.first?.glyph == .app(bundleID: "com.docker.docker", fallback: AppState.Screen.docker.icon), "the tile takes the app's icon")
    }

    private static func theTileOpensTheSheetOnlyWhileThePageIsOn() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-board-docker-\(UUID().uuidString)")
        let suite = "tinysift-board-docker-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let page = DockerPageSwitch.override
        defer {
            DockerPageSwitch.override = page
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: folder)
        }
        DockerPageSwitch.override = true
        let state = AppState(dockerEngine: DockerFixture(), markerDirectory: folder, cleanDefaults: defaults)
        state.boardTrail = [.disk]
        state.screen = .docker
        try check(state.screen == .overview && state.boardSheet == .docker && state.boardTrail.isEmpty, "the tile opens the sheet as a new trail")
        try check(state.docker.phase == .idle, "and scans nothing")
        state.boardSheet = .disk
        state.boardFollow(.docker)
        try check(state.boardSheet == .docker && state.boardCrumb(now: Date()).count == 1, "a link from another sheet keeps the way back")
        state.boardSheet = nil
        state.boardTrail = []
        DockerPageSwitch.override = false
        state.screen = .docker
        try check(state.boardSheet == nil && state.actions.notice == BoardNotYet.notice(.docker), "with the page off there is no sheet")
    }

    private static func theSheetFollowsThePagesSwitch() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-board-docker-\(UUID().uuidString)")
        let suite = "tinysift-board-docker-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let page = DockerPageSwitch.override
        defer {
            DockerPageSwitch.override = page
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: folder)
        }
        DockerPageSwitch.override = true
        let state = AppState(dockerEngine: DockerFixture(), markerDirectory: folder, cleanDefaults: defaults)
        state.boardSheet = .docker
        DockerPageSwitch.override = false
        state.devFlagsChanged()
        try check(state.boardSheet == nil, "an open Docker sheet closes when the switch goes off")
        state.boardSheet = .disk
        state.boardFollow(.docker)
        try check(state.boardSheet == .disk && state.boardTrail.isEmpty, "a link to Docker refuses while the switch is off")
        DockerPageSwitch.override = true
        state.boardSheet = .disk
        state.boardFollow(.docker)
        state.boardFollow(.largeFiles)
        try check(state.boardTrail.contains { $0.kind == .docker }, "Docker waits in the trail")
        DockerPageSwitch.override = false
        state.devFlagsChanged()
        try check(!state.boardTrail.contains { $0.kind == .docker } && state.boardSheet == .largeFiles, "it leaves the trail and the open sheet stays")
    }

    private static func theTileReadsTheCardsFigure() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-board-docker-\(UUID().uuidString)")
        let suite = "tinysift-board-docker-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        let page = DockerPageSwitch.override
        defer {
            DockerPageSwitch.override = page
            defaults.removePersistentDomain(forName: suite)
            try? FileManager.default.removeItem(at: folder)
        }
        DockerPageSwitch.override = true
        let state = AppState(dockerEngine: DockerFixture(), markerDirectory: folder, cleanDefaults: defaults)
        await state.docker.scan()?.value
        let report = try unwrap(state.docker.report, "a report")
        guard case .found(let before, _) = BoardDockerSheet.tile(state.docker) else { throw CheckFailure(message: "no tile figure") }
        try check(before == DockerModel.total(report), "before a removal the tile holds the scan's total")
        state.docker.toggle("i:sha256:python")
        state.docker.toggle("v:es-data")
        await state.docker.remove(state.docker.picked, generation: 1)?.value
        guard case .found(let after, _) = BoardDockerSheet.tile(state.docker) else { throw CheckFailure(message: "no tile figure") }
        try check(after == before - 8_100_000_000, "after a removal the tile holds the total less what was freed: \(after) of \(before)")
        let card = try list(state.docker).summary.figure
        try check(card == CleanFigure.sizeText(after), "and it is the card's figure")
    }

    private static func untaggedImagesLeadTheSheetAndNotThePage() async throws {
        let (docker, folder) = await make()
        defer { try? FileManager.default.removeItem(at: folder) }
        let images = try unwrap(try list(docker).groups.first { $0.kind == .images }, "images")
        try check(images.rows.first?.id == DockerModel.untaggedID, "the sheet lists Untagged images first: \(images.rows.map(\.id))")
        try check(docker.rows.filter { $0.kind == .images }.first?.id != DockerModel.untaggedID, "the page's order is unchanged")
    }

    private static func oldImagesHaveTheirOwnSelectAll() async throws {
        let (docker, folder) = await make()
        defer { try? FileManager.default.removeItem(at: folder) }
        func images() throws -> BoardDockerSheet.Group { try unwrap(try list(docker).groups.first { $0.kind == .images }, "images") }
        let first = try images()
        try check(first.old == .init(rest: "Recent or in use", note: "2 · \(CleanFigure.sizeText(3_920_000_000))", button: "Select All"), "the heading counts and sizes them: \(String(describing: first.old))")
        try check(first.rows.map(\.id).prefix(3) == [DockerModel.untaggedID, "i:sha256:dev", "i:sha256:python"], "they follow the untagged row: \(first.rows.map(\.id))")
        try check(first.rows.filter(\.old).allSatisfy { !$0.ticked }, "none starts ticked")
        let undated = try await oneUndatedImage()
        try check(undated == "Other images", "an image the engine does not date is not called recent: \(undated)")
        let before = docker.ticks
        docker.toggleOldImages()
        try check(docker.ticks == before.union(["i:sha256:dev", "i:sha256:python"]), "Select All takes those and nothing else: \(docker.ticks)")
        let all = try images()
        try check(all.old?.button == "Deselect All", "and turns into its opposite")
        docker.toggleOldImages()
        try check(docker.ticks == before, "which gives the ticks back")
        await docker.remove(docker.picked, generation: 1)?.value
        let locked = try images()
        try check(locked.old?.button == nil, "a locked list offers neither")
    }

    private static func oneUndatedImage() async throws -> String {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-board-docker-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let actions = ActionState(terminate: { _, _ in .exited }, quitApp: { _ in .exited }, marker: InFlightMarker(directory: folder))
        let docker = DockerState(engine: UndatedDocker(), actions: actions)
        await docker.scan()?.value
        return try unwrap(try list(docker).groups.first { $0.kind == .images }?.old?.rest, "the second heading")
    }

    private static func unwrap<T>(_ value: T?, _ what: String) throws -> T {
        guard let value else { throw CheckFailure(message: "missing \(what)") }
        return value
    }
}

/// A scan that lists the fixture's objects and a removal that fails after the dialog.
private final class ThrowingDocker: DockerEngine {
    func dockerScan() async throws -> FfiDockerScan { .ready(report: await DockerFixture.report()) }

    func dockerRemove(generation: UInt64, objects: [FfiDockerObject], token: CancellationToken,
                      listener: any DockerRemovalListener) async throws -> FfiDockerRemoval {
        throw FfiError.Operation(detail: "The engine went away.")
    }
}

/// The fixture's objects and one more image with no date.
private final class UndatedDocker: DockerEngine {
    func dockerScan() async throws -> FfiDockerScan {
        var report = await DockerFixture.report()
        report.images.append(await DockerFixture.image("undated", ["postgres:15"], 400_000_000, taggedDays: nil))
        return .ready(report: report)
    }

    func dockerRemove(generation: UInt64, objects: [FfiDockerObject], token: CancellationToken,
                      listener: any DockerRemovalListener) async throws -> FfiDockerRemoval {
        throw FfiError.Operation(detail: "The engine went away.")
    }
}

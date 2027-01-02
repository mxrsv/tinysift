import Foundation
import TinyEngine

/// A file that sits in several tools' lists (`FilesMoved`): what one tool moves leaves the other lists, their figures and Scan Everything's
/// total, and its Undo brings it back. Fakes answer; nothing touches this Mac's files.
@MainActor enum FilesMovedTests {
    private static let gb: UInt64 = 1_000_000_000

    static func run() async throws {
        try pathsHoldWhatIsInside()
        try await aLargeFilesMoveReachesDuplicatesAndTheTotal()
        try await aDuplicatesMoveReachesLargeFiles()
        try await aFoldersMoveReachesTheHomesLists()
        try await aKeeperThatIsGoneHandsOver()
        try await theSuggestionIsBackWhenAPickIsGone()
        try await clonesWaitForTheNextScan()
        try await aFolderThatLostAFileIsNoCopy()
        try await aCopyLeavesWithItsOriginal()
        try await aCopyLeavesWithAnOriginalThisPageMoves()
        try await twoUndosKeepEachOthersCopiesOut()
        try await aNewScanForgetsWhatWasTaken()
        print("PASS: 12 files moved checks (paths inside a folder, a Large Files move leaves Duplicates and the total and Undo brings it back, a "
              + "Duplicates move leaves Large Files, a folder's move leaves the home's lists, another copy stays when the keeper is gone, clones wait, "
              + "a folder that lost a file, a copy whose original is gone, moved elsewhere or here, two Undos, a new scan)")
    }

    private static func pathsHoldWhatIsInside() throws {
        var set = PathSet(["/Users/alice/Movies/", "/Users/alice/a.mov"])
        try check(set.holds("/Users/alice/Movies") && set.holds("/Users/alice/Movies/x/y.mov") && set.holds("/Users/alice/a.mov"), "itself and what is inside")
        try check(!set.holds("/Users/alice") && !set.holds("/Users/alice/Movies 2/x") && !set.holds("/Users/alice/a.mov2"), "never a neighbour or a parent")
        set.remove(["/Users/alice/Movies"])
        try check(!set.holds("/Users/alice/Movies/x") && !set.isEmpty, "taken out again")
    }

    // MARK: Fixtures

    private struct Rig {
        let state: AppState
        let largeFiles: FakeLargeFilesEngine
        let duplicates: FakeDuplicatesEngine
        let end: () -> Void
    }

    private static func make(files: [FfiLargeFile], copies: [DuplicatesTests.Spec]) async -> Rig {
        let name = "tinysift-moved-\(UUID().uuidString)"
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        let defaults = UserDefaults(suiteName: name)!
        let permissions = PermissionsState(
            defaults: defaults,
            probes: PermissionProbes(fullDiskAccess: { .observed("read") }, finderAutomation: { .observed("allowed") }),
            open: { _ in true })
        permissions.beginLaunch()
        let largeFiles = FakeLargeFilesEngine(), duplicates = FakeDuplicatesEngine()
        await largeFiles.use(files)
        await duplicates.use(copies)
        let state = AppState(cleanEngine: FakeCleanEngine(), largeFilesEngine: largeFiles, duplicatesEngine: duplicates,
                             worktreeEngine: FakeWorktreeEngine(list: FfiWorktreeList(gitMissing: nil, repos: []), sizes: []),
                             browsersEngine: FakeBrowsersEngine(report: BrowsersPageTests.report()), markerDirectory: directory,
                             permissions: permissions, cleanDefaults: defaults)
        state.browsers.safariData = { .observed("readable") }
        return Rig(state: state, largeFiles: largeFiles, duplicates: duplicates, end: {
            try? FileManager.default.removeItem(at: directory)
            defaults.removePersistentDomain(forName: name)
        })
    }

    private static func file(_ path: String, _ bytes: UInt64, keeper: String? = nil, unpacked: String? = nil) -> FfiLargeFile {
        FfiLargeFile(id: path, path: path, name: (path as NSString).lastPathComponent,
                     group: keeper == nil && unpacked == nil ? "other_large" : "copies", reason: "not changed for 90 days",
                     freesBytes: bytes, freesIsExact: true, matchedAppPath: nil, keeperPath: keeper, extractedPath: unpacked)
    }

    private static func folder(_ name: String) -> String { NSHomeDirectory() + "/" + name }

    private static func spec(_ paths: [String], clones: Set<Int> = []) -> DuplicatesTests.Spec {
        DuplicatesTests.Spec(id: "film", kind: "video", megabytes: 4_000, paths: paths, clones: clones)
    }

    private static func move(_ id: String, in files: LargeFilesState) async throws {
        var preview: String?
        await files.requestMove(only: id) { preview = $1 }?.value
        await files.finishConfirmation(true, previewId: try unwrap(preview))?.value
    }

    private static func moveTicked(in copies: DuplicatesState) async throws -> ConfirmationCopy {
        var shown: (copy: ConfirmationCopy, id: String)?
        await copies.requestMove { shown = ($0, $1) }?.value
        let asked = try unwrap(shown)
        await copies.finishConfirmation(true, previewId: asked.id)?.value
        return asked.copy
    }

    private static func total(_ state: AppState) -> UInt64 {
        ScanEverythingTotals(ScanEverythingTool.allCases.compactMap { state.everythingFound($0, items: true) }).total
    }

    private static func unwrap<T>(_ value: T?) throws -> T {
        guard let value else { throw CheckFailure(message: "expected a value, got nil") }
        return value
    }

    // MARK: Checks

    private static func aLargeFilesMoveReachesDuplicatesAndTheTotal() async throws {
        let kept = folder("Movies/film.mov"), extra = folder("Downloads/film.mov"), other = folder("Movies/other.mov")
        let rig = await make(files: [file(extra, 4 * gb), file(other, 2 * gb)], copies: [spec([kept, extra])]), state = rig.state
        defer { rig.end() }
        await state.scanEverything()?.value
        let before = total(state)
        state.duplicates.toggleGroup("film")
        state.duplicates.openDetails("film")
        try await move(extra, in: state.largeFiles)
        try check(state.duplicates.groups.isEmpty && state.duplicates.phase == .empty && state.duplicates.foundFigure.bytes == 0,
                  "one copy is left, so it is no duplicate: \(state.duplicates.groups)")
        try check(state.duplicates.tickedGroups.isEmpty && state.duplicates.detailsGroup == nil, "nothing of it stays ticked or open")
        try check(before - total(state) == 4 * gb, "the total falls by the file, once: \(before) to \(total(state))")
        await state.largeFiles.undo()?.value
        try check(state.duplicates.foundFigure.bytes == 4 * gb && state.duplicates.phase == .results, "Undo lists the copy again")
        try check(state.duplicates.group("film")?.tick == .off && total(state) == before, "with no tick, and the total is as before: \(total(state))")
    }

    private static func aDuplicatesMoveReachesLargeFiles() async throws {
        let kept = folder("Movies/film.mov"), extra = folder("Downloads/film.mov")
        let rig = await make(files: [file(kept, 4 * gb), file(extra, 4 * gb)], copies: [spec([kept, extra])]), state = rig.state
        defer { rig.end() }
        await state.scanEverything()?.value
        let before = total(state)
        state.largeFiles.toggle(extra)
        state.duplicates.toggleGroup("film")
        _ = try await moveTicked(in: state.duplicates)
        try check(state.largeFiles.found.map(\.path) == [kept] && state.largeFiles.picked.isEmpty, "the copy leaves Large Files and its picks")
        try check(before - total(state) == 4 * gb, "and the total: \(before) to \(total(state))")
        await state.duplicates.undo()?.value
        try check(Set(state.largeFiles.found.map(\.path)) == [kept, extra] && state.largeFiles.picked.isEmpty && total(state) == before,
                  "Undo brings it back, not picked")
    }

    private static func aFoldersMoveReachesTheHomesLists() async throws {
        let kept = folder("Movies/film.mov"), extra = folder("Downloads/film.mov")
        let rig = await make(files: [file(extra, 4 * gb)], copies: [spec([kept, extra])]), state = rig.state
        defer { rig.end() }
        await state.largeFiles.scan(in: nil)?.value
        await state.duplicates.scan(in: nil)?.value
        await state.openLargeFiles(folder: folder("Downloads"), fromStorage: false)?.value
        let files = try unwrap(state.largeFilesFolder?.files)
        try await move(extra, in: files)
        try check(files.found.isEmpty && state.largeFiles.found.isEmpty && state.duplicates.groups.isEmpty, "the home's Large Files and Duplicates drop it too")
        await files.undo()?.value
        try check(files.found.count == 1 && state.largeFiles.found.count == 1 && state.duplicates.groups.count == 1, "and list it again")
    }

    private static func aKeeperThatIsGoneHandsOver() async throws {
        let paths = ["A", "B", "C"].map { folder("Movies/\($0)/film.mov") }
        let film = spec(paths)
        let rig = await make(files: [file(paths[0], 4 * gb)], copies: [film]), state = rig.state
        defer { rig.end() }
        await state.largeFiles.scan(in: nil)?.value
        await state.duplicates.scan(in: nil)?.value
        state.duplicates.toggleGroup("film")
        try await move(paths[0], in: state.largeFiles)
        let group = try unwrap(state.duplicates.group("film"))
        try check(group.keeper == DuplicatesTests.member(film, 1) && group.reason == DuplicatesKeepReason.words("first_by_path"),
                  "the first copy left stays, and says why: \(group.reason)")
        try check(group.tick == .off && group.extra == 4 * gb, "ticks chosen beside the old keeper are gone; one extra copy is left: \(group)")
        state.duplicates.toggleGroup("film")
        try check(state.duplicates.tickedFigure.bytes == 4 * gb, "\(state.duplicates.tickedFigure)")
        let copy = try await moveTicked(in: state.duplicates)
        try check(copy.note == DuplicatesCopy.confirmNote(suggested: 1, picked: 0), "a keeper nobody picked is not called picked: \(copy.note ?? "nil")")
        try check(state.duplicates.groups.isEmpty, "one copy left is no duplicate")
        await state.largeFiles.undo()?.value
        let back = try unwrap(state.duplicates.group("film"))
        try check(back.keeper == DuplicatesTests.member(film, 0) && back.members.count == 2, "core's keeper is back beside the copy that stayed: \(back)")
    }

    private static func clonesWaitForTheNextScan() async throws {
        let paths = ["A", "B", "C"].map { folder("Movies/\($0)/film.mov") }
        // B and C share their space: with A gone, moving one of them would free nothing.
        let rig = await make(files: [file(paths[0], 4 * gb)], copies: [spec(paths, clones: [1, 2])]), state = rig.state
        defer { rig.end() }
        await state.largeFiles.scan(in: nil)?.value
        await state.duplicates.scan(in: nil)?.value
        try check(state.duplicates.groups.count == 1, "the clones free one copy beside A")
        try await move(paths[0], in: state.largeFiles)
        try check(state.duplicates.groups.isEmpty, "no figure is made up for clones: \(state.duplicates.groups)")
        await state.largeFiles.undo()?.value
        try check(state.duplicates.foundFigure.bytes == 4 * gb, "and Undo gives core's back")
        // One clone gone beside a keeper that stays: the other alone frees what only core knows.
        state.duplicates.toggleGroup("film")
        state.duplicates.removedElsewhere(paths: [paths[1]])
        try check(state.duplicates.groups.isEmpty && state.duplicates.tickedFigure.bytes == 0, "half a family waits too: \(state.duplicates.groups)")
        state.duplicates.returnedElsewhere(paths: [paths[1]])
        try check(state.duplicates.group("film")?.tick == .off, "and no half of it comes back ticked: \(state.duplicates.groups)")
        state.duplicates.removedElsewhere(paths: [paths[1], paths[2]])
        try check(state.duplicates.groups.isEmpty, "the whole family gone leaves one copy")
    }

    private static func theSuggestionIsBackWhenAPickIsGone() async throws {
        let paths = ["A", "B", "C"].map { folder("Movies/\($0)/film.mov") }
        let film = DuplicatesTests.Spec(id: "film", kind: "video", megabytes: 4_000, paths: paths, keeper: 1)
        let rig = await make(files: [], copies: [film]), state = rig.state
        defer { rig.end() }
        await state.duplicates.scan(in: nil)?.value
        await state.duplicates.makeKeeper(DuplicatesTests.member(film, 2), in: "film")?.value
        state.duplicates.removedElsewhere(paths: [paths[2]])
        let group = try unwrap(state.duplicates.group("film"))
        try check(group.keeper == DuplicatesTests.member(film, 1) && group.reason == DuplicatesKeepReason.words("oldest_copy"),
                  "core's own pick stays, not the first by path: \(group)")
    }

    private static func aFolderThatLostAFileIsNoCopy() async throws {
        let paths = [folder("Trips"), folder("Backup/Trips")]
        let rig = await make(files: [], copies: [spec(paths)]), state = rig.state
        defer { rig.end() }
        await state.duplicates.scan(in: nil)?.value
        state.duplicates.removedElsewhere(paths: [folder("Trips 2/a.mov")])
        try check(state.duplicates.groups.count == 1, "a neighbour's file is not its own")
        state.duplicates.removedElsewhere(paths: [folder("Trips/a.mov")])
        try check(state.duplicates.groups.isEmpty, "the two folders no longer hold the same")
        state.duplicates.returnedElsewhere(paths: [folder("Trips/a.mov")])
        try check(state.duplicates.groups.count == 1, "and do again after the Undo")
    }

    private static func aCopyLeavesWithItsOriginal() async throws {
        let original = folder("Movies/film.mp4"), copy = folder("Movies/film.mov"), zip = folder("Downloads/set.zip")
        let rig = await make(files: [file(copy, 4 * gb, keeper: original), file(zip, 2 * gb, unpacked: folder("Downloads/set"))], copies: [])
        let files = rig.state.largeFiles
        defer { rig.end() }
        await files.scan(in: nil)?.value
        files.toggle(copy)
        files.removedElsewhere(paths: [original])
        try check(files.found.map(\.path) == [zip] && files.picked.isEmpty, "the last copy is not offered as one: \(files.found)")
        files.removedElsewhere(paths: [folder("Downloads/set/a.txt")])
        try check(files.found.isEmpty, "nor an archive whose folder lost a file")
        files.returnedElsewhere(paths: [folder("Downloads/set/a.txt")])
        try check(files.found.map(\.path) == [zip], "each comes back with its own original: \(files.found)")
        // This page moves the archive, then its folder loses a file: its own Undo does not list the archive beside a folder that is not whole.
        try await move(zip, in: files)
        files.removedElsewhere(paths: [folder("Downloads/set/a.txt")])
        await files.undo()?.value
        try check(files.found.isEmpty, "it waits for the other Undo: \(files.found)")
        files.returnedElsewhere(paths: [folder("Downloads/set/a.txt"), original])
        try check(files.found.map(\.path) == [copy, zip] && files.picked.isEmpty, "then both are listed once: \(files.found)")
    }

    private static func aCopyLeavesWithAnOriginalThisPageMoves() async throws {
        let original = folder("Movies/film.mp4"), copy = folder("Movies/film.mov")
        let rig = await make(files: [file(original, 4 * gb), file(copy, 3 * gb, keeper: original)], copies: [])
        let files = rig.state.largeFiles
        defer { rig.end() }
        await files.scan(in: nil)?.value
        try await move(original, in: files)
        try check(files.found.isEmpty && files.lastMove?.moved == 1, "the copy is the last one now, and only the original moved: \(files.found)")
        await files.undo()?.value
        try check(files.found.map(\.path) == [original, copy] && files.picked.isEmpty, "Undo lists both again, once: \(files.found)")
    }

    private static func twoUndosKeepEachOthersCopiesOut() async throws {
        let paths = ["A", "B", "C", "D"].map { folder("Movies/\($0)/film.mov") }
        let film = spec(paths)
        let rig = await make(files: [file(paths[1], 4 * gb)], copies: [film]), state = rig.state
        defer { rig.end() }
        await state.largeFiles.scan(in: nil)?.value
        await state.duplicates.scan(in: nil)?.value
        func listed() -> [String] { state.duplicates.group("film")?.members.map(\.path) ?? [] }
        state.duplicates.toggleCopy(DuplicatesTests.member(film, 2), in: "film")
        _ = try await moveTicked(in: state.duplicates)
        try await move(paths[1], in: state.largeFiles)
        try check(listed() == [paths[0], paths[3]], "both moves are out: \(listed())")
        await state.duplicates.undo()?.value
        try check(listed() == [paths[0], paths[2], paths[3]], "Duplicates' Undo does not list Large Files' copy: \(listed())")
        await state.largeFiles.undo()?.value
        try check(listed() == paths, "Large Files' Undo does: \(listed())")
    }

    private static func aNewScanForgetsWhatWasTaken() async throws {
        let kept = folder("Movies/film.mov"), extra = folder("Downloads/film.mov")
        let rig = await make(files: [file(kept, 4 * gb), file(extra, 4 * gb)], copies: [spec([kept, extra])]), state = rig.state
        defer { rig.end() }
        await state.largeFiles.scan(in: nil)?.value
        await state.duplicates.scan(in: nil)?.value
        state.duplicates.toggleGroup("film")
        _ = try await moveTicked(in: state.duplicates)
        await rig.largeFiles.use([file(kept, 4 * gb), file(extra, 4 * gb)])
        await state.largeFiles.scan(in: nil)?.value
        try check(state.largeFiles.found.count == 2, "the new list is the scan's own")
        await state.duplicates.undo()?.value
        try check(state.largeFiles.found.count == 2, "and an Undo from before it adds nothing twice: \(state.largeFiles.found.map(\.path))")
    }
}

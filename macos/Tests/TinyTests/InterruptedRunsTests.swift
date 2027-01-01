import Foundation
import TinyEngine

/// Cleaning on a full disk, and the list a run cut short leaves: the marker and its reserve on a temporary folder, with the free space and
/// the write as closures. Nothing outside that folder is written, and nothing is moved.
@MainActor enum InterruptedRunsTests {
    private typealias T = CleanTests

    static func run() async throws {
        try aFullDiskGivesTheReserveBack()
        try aFullDiskWithNoReserveSaysSo()
        try theListNeverStopsARun()
        try lowSpaceGivesTheReserveBackFirst()
        try theReserveNeedsRoom()
        try anEarlierReserveIsReplacedOnlyWithRoom()
        try theListOutlivesTheApp()
        try itemsAreLookedForAgain()
        try aHalfWrittenReserveIsFreedToo()
        try toolsAndTheTrashAreNotGuessedAt()
        try await aCleanLeavesItsListWhileItRuns()
        print("PASS: 11 interrupted-run checks (the reserve goes back on a full disk, a full disk is named, a list that does not fit never stops "
              + "a run, low space gives the reserve back first, no reserve without room, an earlier smaller one stays until a whole one fits, the list outlives the app, what is gone and what is "
              + "still there, a Clean's list lives as long as its run, "
              + "a half-written reserve is freed too, a tool's item and the Trash are never called removed or still there)")
    }

    private static func folder() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("tiny-full-\(UUID().uuidString)") }
    private static func names(_ folder: URL) -> Set<String> { Set((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []) }

    /// A marker whose volume has `free` bytes and refuses every write while `full` says so.
    private static func marker(_ folder: URL, free: Int64 = 1 << 40, full: @escaping @Sendable (Data) -> Bool = { _ in false }) -> InFlightMarker {
        InFlightMarker(directory: folder, freeBytes: { _ in free }, write: { data, times, url in
            if full(data) { throw POSIXError(.ENOSPC) }
            try InFlightMarker.writeSynced(data, times: times, to: url)
        })
    }

    private static func aFullDiskGivesTheReserveBack() throws {
        let folder = folder(), reserve = folder.appendingPathComponent(".reserve").path
        defer { try? FileManager.default.removeItem(at: folder) }
        marker(folder).keepReserve()
        try check(names(folder) == [".reserve"], "the reserve is set aside: \(names(folder))")
        // Full until the reserve's room is free again, as APFS is.
        let full = marker(folder) { _ in FileManager.default.fileExists(atPath: reserve) }
        let id = UUID()
        try full.begin(id, summary: "Clean 2 items", items: [PlannedRemoval(path: "/a", bytes: 5)])
        try check(full.pending == [.init(id: id, summary: "Clean 2 items", items: [PlannedRemoval(path: "/a", bytes: 5)])], "the run starts, its list kept")
        try check(!names(folder).contains(".reserve"), "the reserve was given back")
        full.clear(id)
        try check(names(folder).isEmpty, "nothing is left after it: \(names(folder))")
        marker(folder).keepReserve()
        try check(names(folder) == [".reserve"], "and it is set aside again")
    }

    private static func aFullDiskWithNoReserveSaysSo() throws {
        let folder = folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let actions = ActionState(terminate: { _, _ in .exited }, quitApp: { _ in .exited }, marker: marker(folder) { _ in true })
        try check(!actions.beginTracked(UUID(), summary: "Clean 2 items") && !actions.isRunning, "nothing runs without its marker")
        try check(actions.notice?.tone == .failure && actions.notice?.text.contains("the disk is full") == true, "the reason is said: \(actions.notice?.text ?? "")")
        try check(names(folder).isEmpty, "no file is left to report a run that never was")
        let wrapped = CocoaError(.fileWriteUnknown, userInfo: [NSUnderlyingErrorKey: POSIXError(.ENOSPC) as NSError])
        try check(InFlightMarker.isDiskFull(wrapped) && InFlightMarker.isDiskFull(CocoaError(.fileWriteOutOfSpace)) && InFlightMarker.isDiskFull(POSIXError(.EDQUOT))
                  && !InFlightMarker.isDiskFull(POSIXError(.EACCES)) && !InFlightMarker.isDiskFull(CocoaError(.fileWriteUnknown)), "a full disk, under Cocoa's error too")
    }

    private static func theListNeverStopsARun() throws {
        let folder = folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let tight = marker(folder) { $0.count > 100 }, id = UUID()
        try tight.begin(id, summary: "Clean 9 items", items: (0..<9).map { PlannedRemoval(path: "/Users/alice/Library/Caches/\($0)") })
        try check(tight.pending == [.init(id: id, summary: "Clean 9 items")] && names(folder) == ["\(id.uuidString).marker"], "the marker alone: \(names(folder))")
        let relaunched = ActionState(terminate: { _, _ in .exited }, quitApp: { _ in .exited }, marker: tight)
        try check(relaunched.notice?.offersItems == false && relaunched.interruptedRuns.isEmpty, "no list, none offered")
    }

    private static func lowSpaceGivesTheReserveBackFirst() throws {
        let folder = folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        marker(folder).keepReserve()
        try marker(folder, free: InFlightMarker.lowSpaceBytes).begin(UUID(), summary: "Clean")
        try check(names(folder).contains(".reserve"), "kept with room to spare")
        try marker(folder, free: InFlightMarker.lowSpaceBytes - 1).begin(UUID(), summary: "Quit Notes")
        try check(names(folder).contains(".reserve"), "a Quit needs no room and leaves it")
        try marker(folder, free: InFlightMarker.lowSpaceBytes - 1).begin(UUID(), summary: "Clean", items: [PlannedRemoval(path: "/a")])
        try check(!names(folder).contains(".reserve"), "the moves of a run on a nearly full disk get its room")
    }

    private static func theReserveNeedsRoom() throws {
        let folder = folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        marker(folder, free: InFlightMarker.lowSpaceBytes).keepReserve()
        marker(folder) { _ in true }.keepReserve()
        try check(names(folder).isEmpty, "never taken from a disk that is short of room, nor left half written: \(names(folder))")
    }

    private static func anEarlierReserveIsReplacedOnlyWithRoom() throws {
        let folder = folder(), reserve = folder.appendingPathComponent(".reserve")
        defer { try? FileManager.default.removeItem(at: folder) }
        let size = { (try? Data(contentsOf: reserve, options: .mappedIfSafe))?.count }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(count: 1000).write(to: reserve)
        marker(folder, free: InFlightMarker.lowSpaceBytes).keepReserve()
        try check(size() == 1000, "a smaller one is better than none on a disk short of room")
        marker(folder).keepReserve()
        try check(size() == InFlightMarker.reserveBytes && names(folder) == [".reserve"], "a whole one takes its place: \(size() ?? 0)")
        try Data(count: 1000).write(to: folder.appendingPathComponent("..reserve.tmp"))
        marker(folder).keepReserve()
        try check(size() == InFlightMarker.reserveBytes && names(folder) == [".reserve"], "an unfinished write beside a whole one is cleared")
    }

    private static func theListOutlivesTheApp() throws {
        let folder = folder(), kept = marker(folder)
        defer { try? FileManager.default.removeItem(at: folder) }
        let items = [PlannedRemoval(path: "/a", bytes: 5, toTrash: false), PlannedRemoval(path: "/b")]
        try kept.begin(UUID(), summary: "Clean 2 items", items: items)
        let relaunched = ActionState(terminate: { _, _ in .exited }, quitApp: { _ in .exited }, marker: kept)
        try check(relaunched.notice?.tone == .unknown && relaunched.notice?.offersItems == true
                  && relaunched.interruptedRuns.map(\.items) == [items], "the next launch offers the list")
        // One with no list keeps its warning beside it.
        try kept.begin(UUID(), summary: "Force Quit Notes")
        let both = ActionState(terminate: { _, _ in .exited }, quitApp: { _ in .exited }, marker: kept)
        try check(both.notice?.offersItems == true && both.notice?.text.contains("The result of Force Quit Notes is unknown") == true, both.notice?.text ?? "")
        both.dismissNotice()
        try check(kept.pending.isEmpty && names(folder).isEmpty, "closing the notice forgets the run and its list")
    }

    private static func itemsAreLookedForAgain() throws {
        let gb: UInt64 = 1_000_000_000
        let run = InFlightMarker.Entry(id: UUID(), summary: "Clean 5 items", items: [
            PlannedRemoval(path: "/Users/alice/Library/Caches/gone", bytes: 9 * gb, toTrash: false), PlannedRemoval(path: "/Users/alice/moved", bytes: 8 * gb),
            PlannedRemoval(path: "/Users/alice/small", bytes: gb), PlannedRemoval(path: "/opt/large", bytes: 3 * gb), PlannedRemoval(path: "/Users/alice/hidden"),
        ])
        let sections = InterruptedRuns.sections([run], home: "/Users/alice") { path in
            path.hasSuffix("hidden") ? nil : path.hasSuffix("small") || path.hasSuffix("large")
        }
        let rows = sections[0].rows
        try check(rows.map(\.name) == ["large", "small", "hidden", "gone", "moved"], "what is still there first, largest first: \(rows.map(\.name))")
        try check(rows.map(\.state) == ["Still there", "Still there", "Can’t check", "Removed", "Moved"], "each says where it stands: \(rows.map(\.state))")
        try check(rows.map(\.folder) == ["/opt", "~", "~", "~/Library/Caches", "~"] && rows[2].size == "–" && rows[0].size == CleanCopy.bytes(3 * gb),
                  "its folder and its size: \(rows.map(\.folder))")
        try check(InterruptedRuns.caption(sections) == "2 still there · 2 gone · 1 can’t be checked", InterruptedRuns.caption(sections))
        try check(Set(rows.map(\.id)).count == 5, "each row has its own id")
    }

    private static func aHalfWrittenReserveIsFreedToo() throws {
        let folder = folder(), half = folder.appendingPathComponent("..reserve.tmp")
        defer { try? FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(count: 1000).write(to: half)
        // The app was killed while it wrote the reserve, and the disk filled since.
        let id = UUID()
        try marker(folder) { _ in FileManager.default.fileExists(atPath: half.path) }.begin(id, summary: "Clean")
        try check(names(folder) == ["\(id.uuidString).marker"], "its room goes to the marker: \(names(folder))")
    }

    private static func toolsAndTheTrashAreNotGuessedAt() throws {
        let run = InFlightMarker.Entry(id: UUID(), summary: "Clean 3 items", items: [
            PlannedRemoval(path: "<homebrew:cleanup>", bytes: 3, toTrash: false, name: "Old versions and downloads", pathTells: false),
            PlannedRemoval(path: "/Users/alice/.Trash", bytes: 2, toTrash: false, name: "Trash", pathTells: false),
            PlannedRemoval(path: "/Users/alice/.cache/uv", bytes: 1, toTrash: false, pathTells: false),
        ])
        // As `lstat` answers: a placeholder is no file, the emptied Trash keeps its folder, and uv's cache went whole.
        let rows = InterruptedRuns.sections([run], home: "/Users/alice") { $0.hasSuffix(".Trash") }[0].rows
        try check(rows.map(\.name) == ["Old versions and downloads", "Trash", "uv"], "their names: \(rows.map(\.name))")
        try check(rows.map(\.state) == ["Can’t check", "Can’t check", "Removed"], "neither is guessed at: \(rows.map(\.state))")
        try check(rows[0].folder == InterruptedRuns.byItsTool && InterruptedRuns.placeholderName("<docker:build-cache>") == "Docker build cache",
                  "a placeholder has a name and no folder")
        try check(rows.map(\.opens) == [false, true, false], "a placeholder is not offered in Finder")
    }

    private static func aCleanLeavesItsListWhileItRuns() async throws {
        let (clean, engine, marker, cleanup) = T.make()
        defer { cleanup() }
        await engine.observeMarker(marker)
        await clean.scan()?.value
        await clean.requestPreview()?.value
        guard let preview = clean.preview, clean.requestMove() != nil else { throw CheckFailure(message: "preview and confirmation") }
        let run = clean.finishConfirmation(true, previewId: preview.previewId)
        // The marker is on the disk before the engine is asked.
        try check(marker.pending.map(\.items) == [InterruptedRuns.planned(preview, categories: clean.categories)]
                  && !preview.items.isEmpty, "every item of the confirmed preview is written down first")
        await run?.value
        try check(marker.pending.isEmpty, "a finished run leaves none")
    }
}

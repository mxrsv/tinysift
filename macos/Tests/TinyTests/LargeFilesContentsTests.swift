import Foundation
import TinyEngine

/// Large Files with contents compared (docs/internals/clean.md, "Compared by content"), behind `LargeFilesContentsSwitch`: the scan asks core
/// for it only with the switch on, the page names the file that stays and why, and never says more than the scan looked at.
@MainActor enum LargeFilesContentsTests {
    private static let gigabyte: UInt64 = 1_000_000_000

    static func run() async throws {
        let before = LargeFilesContentsSwitch.override
        defer { LargeFilesContentsSwitch.override = before }
        try await theSwitchDecidesWhatTheScanAsksFor()
        LargeFilesContentsSwitch.override = true
        try await nothingStartsTickedAndTheGroupsSaySo()
        try aCopyNamesTheFileThatStaysAndWhy()
        try aFileWithNoCopySaysOnlyWhatWasFound()
        try await theReadingHasABar()
        print("PASS: 5 Large Files contents checks (off asks for no comparison, the groups and nothing ticked, the file that stays and why, no copy found, the reading's bar)")
    }

    private static func copy(_ path: String, stays: String, rule: String, lens: String = "other", milliseconds: UInt64? = nil) -> FfiLargeFile {
        FfiLargeFile(id: path, path: path, name: URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent, group: "copies",
                     reason: "Same content", freesBytes: 2 * gigabyte, freesIsExact: true, matchedAppPath: nil, keeperPath: stays,
                     keeperBytes: 2 * gigabyte, keepRule: rule, durationMs: milliseconds, keeperDurationMs: milliseconds, lens: lens)
    }

    private static func alone(_ id: String, _ group: LargeFilesGroup = .noCopyFound) -> FfiLargeFile {
        FfiLargeFile(id: id, path: "/Users/alice/Movies/\(id).mov", name: id, group: group.rawValue, reason: "Video · changed 3 days ago",
                     freesBytes: gigabyte, freesIsExact: true, matchedAppPath: nil, lens: "video")
    }

    private static func make(_ files: [FfiLargeFile]) async -> (LargeFilesState, FakeLargeFilesEngine) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-contents-\(UUID().uuidString)")
        let engine = FakeLargeFilesEngine()
        await engine.use(files)
        let actions = ActionState(terminate: { _, _ in .exited }, quitApp: { _ in .exited }, marker: InFlightMarker(directory: folder))
        return (LargeFilesState(engine: engine, actions: actions), engine)
    }

    private static func theSwitchDecidesWhatTheScanAsksFor() async throws {
        for on in [false, true] {
            LargeFilesContentsSwitch.override = on
            let (state, engine) = await make([])
            await state.scan()?.value
            let asked = await engine.scanCompares
            try check(asked == [on], "the scan compares contents only with the switch on: \(asked)")
            try check(LargeFilesGroup.copies.title == (on ? "Has a copy" : "Copies"), "and the group's title follows")
        }
    }

    private static func nothingStartsTickedAndTheGroupsSaySo() async throws {
        let (state, _) = await make([alone("film"), copy("/Users/alice/Downloads/a.zip", stays: "/Users/alice/Documents/b.zip", rule: "original_name", lens: "archive"),
                                     alone("maybe", .onlyCopy)])
        await state.scan()?.value
        try check(state.sections.map(\.group) == [.copies, .noCopyFound, .onlyCopy], "\(state.sections.map(\.group))")
        try check(state.picked.isEmpty, "nothing starts ticked")
        let group = LargeFilesGroup.noCopyFound
        try check(group.title == "No other copy found" && group.detail == "in the folders TinySift searched" && group.canPick && !group.canPickAll,
                  "the title says what was found, the note where, and there is no Pick all")
        try check(alone("film").sizeFilterBytes == gigabyte, "it follows the size filter, as the groups it comes from")
    }

    private static func aCopyNamesTheFileThatStaysAndWhy() throws {
        let video = copy("/Users/alice/Desktop/Demo final.mov", stays: "\(NSHomeDirectory())/Movies/Demo.mov", rule: "not_in_downloads_or_backup", lens: "video",
                         milliseconds: 754_000)
        try check(video.displayReason == "Same as Demo.mov in Movies, which stays", video.displayReason)
        let details = LargeFilesDetails(file: video, modified: nil)
        try check(details.kind == "Video · .mov" && details.stays == "~/Movies/Demo.mov", "\(details.kind), \(String(describing: details.stays))")
        try check(details.whatItIs == "This file and Demo.mov in Movies hold the same contents: 12:34 long. That one stays because it is not in Downloads, Desktop or a backup folder.",
                  details.whatItIs)
        try check(details.ifRemoved == "Demo.mov in Movies stays, so nothing in this file is lost. \(LargeFilesDetails.trashSentence)", details.ifRemoved)
        let beside = copy("/Users/alice/Downloads/set copy.zip", stays: "/Users/alice/Downloads/set.zip", rule: "original_name", lens: "archive")
        try check(beside.displayReason == "Same as set.zip in this folder, which stays" && LargeFilesDetails(file: beside, modified: nil).kind == "Archive · .zip",
                  beside.displayReason)
        let home = copy("/tmp/a.bin", stays: "\(NSHomeDirectory())/a.bin", rule: "something-new")
        let unknown = LargeFilesDetails(file: home, modified: nil)
        try check(home.displayReason == "Same as a.bin in your home folder, which stays" && unknown.kind == "File · .bin", home.displayReason)
        try check(unknown.whatItIs == "This file and a.bin in your home folder hold the same contents. That one stays.", "a rule this build does not know is not explained: \(unknown.whatItIs)")
        let installer = copy("/Users/alice/Archive/Foo.dmg", stays: "/Users/alice/Downloads/Foo.dmg", rule: "installer", lens: "installer")
        try check(LargeFilesDetails(file: installer, modified: nil).whatItIs.hasSuffix("That one stays because it is the installer of an app on this Mac."),
                  "a file with a row of its own says what it is")
        let dump = copy("/Users/alice/Downloads/2026-07-13 11-57-38.sql", stays: "/Users/alice/Documents/2026-07-13 11-57-38.sql", rule: "original_name")
        try check(dump.title == "2026-07-13 11-57-38", "only a video is a recording: \(dump.title)")
        // Paired by name: the released words.
        try check(copy("/a/Backup/x.mov", stays: "/a/Raw/x.mp4", rule: "mp4").displayReason == "Copy of the .mp4 in Raw, which stays", "a pair found by name keeps its words")
    }

    private static func aFileWithNoCopySaysOnlyWhatWasFound() throws {
        let film = alone("film"), maybe = alone("maybe", .onlyCopy)
        try check(LargeFilesDetails(file: film, modified: nil).ifRemoved == "No other copy of it was found. \(LargeFilesDetails.trashSentence)", "one file")
        try check(LargeFilesCopy.onlyCopies([film, alone("b")]) == "No other copy of any of them was found. ", "every file")
        try check(LargeFilesCopy.onlyCopies([film, maybe]) == "No other copy of 1 of them was found. 1 of them may be your only copy. ",
                  "a file nothing was compared with still says it may be the only one: \(LargeFilesCopy.onlyCopies([film, maybe]))")
    }

    private static func theReadingHasABar() async throws {
        let (state, engine) = await make([alone("film")])
        await engine.reads([(0, 4 * gigabyte), (gigabyte, 4 * gigabyte)])
        let scan = state.scan()
        for _ in 0..<200 where state.reading == nil { try await Task.sleep(for: .milliseconds(1)) }
        try check(state.reading?.of == 4 * gigabyte && state.checked == 4_210, "bytes read are never counted as items checked: \(state.checked)")
        await scan?.value
        let body = BoardToolScan.largeFiles(checked: 4_210, folder: nil, reading: .init(done: gigabyte, of: 4 * gigabyte))
        try check(body.title == DuplicatesCopy.stageTitle(.reading) && body.share == 0.25 && body.figure == LargeFilesCopy.count(4_210)
                  && body.detail?.hasSuffix("read") == true, "\(body)")
        let again = state.scan()
        for _ in 0..<200 where state.reading == nil { try await Task.sleep(for: .milliseconds(1)) }
        let reading = state.reading
        try check(reading != nil && state.rescan?.share == reading?.share, "a scan over the kept list has the bar too: \(String(describing: state.rescan))")
        await again?.value
        try check(state.phase == .found, "a second scan starts its count again")
    }
}

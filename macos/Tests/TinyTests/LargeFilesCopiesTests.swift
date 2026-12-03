import Foundation
import TinyEngine

/// Large Files, Copies (GR1 group 1, CP1, RW1, LR1; the app half of AC-L5): the group comes first with
/// Pick all, the row is named by its date and time and framed with its length, and every sentence is built from core's structured facts.
@MainActor enum LargeFilesCopiesTests {
    private static let megabyte: UInt64 = 1_000_000
    private static let set = "/Users/alice/Documents/Creator/01_Livestream"

    private static func copy(_ index: Int, stem: String = "2026-07-13 11-57-38", row: String = "mkv", stays: String = "mp4", rule: String = "mp4",
                             sameFolder: Bool = false, megabytes: UInt64 = 920) -> FfiLargeFile {
        let goes = sameFolder ? "\(set)/Raw" : "\(set)/Backup_MKV"
        return FfiLargeFile(id: "l1-\(index)", path: "\(goes)/\(stem).\(row)", name: stem, group: "copies",
                            reason: "Same length and resolution as \(stem).\(stays)", freesBytes: megabytes * megabyte, freesIsExact: true, matchedAppPath: nil,
                            keeperPath: "\(set)/Raw/\(stem).\(stays)", keeperBytes: 1_000 * megabyte, keepRule: rule, durationMs: 1_195_333,
                            keeperDurationMs: 1_195_300, width: 1920, height: 1080, audioTracks: 1)
    }

    private static func installer() -> FfiLargeFile {
        FfiLargeFile(id: "l1-9", path: "/Users/alice/Downloads/Cap-0.dmg", name: "Cap installer", group: "installers",
                     reason: "Cap is installed in Applications", freesBytes: 600 * megabyte, freesIsExact: true, matchedAppPath: "/Applications/Cap.app")
    }

    static func run() async throws {
        try await theGroupComesFirstWithPickAll()
        try theRowIsNamedByItsDateAndFramedWithItsLength()
        try everySentenceComesFromCoresFacts()
        try await theConfirmationNamesTheRecording()
        print("PASS: 4 Large Files copies checks (Copies first with Pick all; the date-time name from the folder and a real date only; the frame and length, the file that stays framing an MKV; the row's line, panel sentences and both files' lengths from core's facts, .mov and larger-file rules said; the confirmation names the recording)")
    }

    private static func theGroupComesFirstWithPickAll() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-large-copies-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let engine = FakeLargeFilesEngine()
        await engine.use([installer(), copy(0), copy(1, stem: "2026-07-14 12-47-59")])
        let actions = ActionState(terminate: { _, _ in .exited }, quitApp: { _ in .exited }, marker: InFlightMarker(directory: folder))
        let state = LargeFilesState(engine: engine, actions: actions)
        await state.scan()?.value
        try check(state.sections.map(\.group) == [.copies, .installers], "Copies come before Installers: \(state.sections.map(\.group))")
        let group = state.sections[0].group
        try check(group.title == "Copies" && group.detail.isEmpty && group.canPick && group.canPickAll, "title, no note beside it (the rows say why), pick circle and Pick all (GR1)")
        try check(LargeFilesGroup.allCases.map(\.canPickAll) == [true, true, false, false, false], "Pick all on Copies and Installers only")
        state.togglePickAll(.copies)
        try check(state.picked == ["l1-0", "l1-1"], "Pick all picks every Copies row and nothing else: \(state.picked)")
        try check(state.sections[0].allPicked, "with every row picked the same button clears them")
    }

    private static func theRowIsNamedByItsDateAndFramedWithItsLength() throws {
        let gb = Locale(identifier: "en_GB")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        func name(_ stem: String, _ folder: String?) -> String? {
            RecordingName.make(stem: stem, folder: folder, locale: gb, calendar: calendar, home: "/Users/alice")
        }
        try check(name("2026-07-13 11-57-38", set) == "Livestream · 13 Jul, 11:57", "the owner's example: \(String(describing: name("2026-07-13 11-57-38", set)))")
        try check(name("2026-07-13T11-57-38", "/Users/alice/Movies/Talks/05_Conference_Talks") == "Conference Talks · 13 Jul, 11:57", "other separators and a tidied folder")
        try check(name("2026-07-13 11-57-38", "/Users/alice") == "Recording · 13 Jul, 11:57" && name("2026-07-13 11-57-38", "/Users/alice/Movies") == "Recording · 13 Jul, 11:57"
                  && name("2026-07-13 11-57-38", nil) == "Recording · 13 Jul, 11:57", "a folder that says nothing about the content gives Recording")
        try check(name("Day 43 - Vibe Coding", set) == nil && name("2026-13-40 25-61-61", set) == nil && name("2026-02-31 10-00-00", set) == nil
                  && name("clip 2026-07-13 11-57-38", set) == nil, "any other stem, or a date that does not exist, keeps its own name")
        try check(RecordingName.sharedFolder("\(set)/Backup_MKV/x.mkv", "\(set)/Raw/x.mp4") == set, "sibling folders share the folder above them")
        try check(RecordingName.sharedFolder("\(set)/Raw/x.mkv", "\(set)/Raw/x.mp4") == "\(set)/Raw", "files in one folder share it")
        try check(copy(0, stem: "Day 43").title == "Day 43" && installer().title == "Cap installer", "a stem that is not a date stays; other groups keep their name")
        try check(LargeFilesCopiesCopy.length(1_195_300) == "19:55" && LargeFilesCopiesCopy.length(3_723_000) == "1:02:03"
                  && LargeFilesCopiesCopy.length(59_600) == "1:00", "lengths read m:ss, h:mm:ss past an hour, rounded to the second")
        // macOS has no thumbnail for an MKV: the frame is the file that stays (same length and resolution); an app picture wins.
        let mkv = copy(0), mov = copy(1, row: "mov", stays: "mkv", rule: "larger")
        try check(mkv.listIcon == .timed(.thumbnail("\(set)/Raw/2026-07-13 11-57-38.mp4"), length: "19:55"), "an MKV row shows its MP4's frame with the length")
        try check(mov.listIcon == .timed(.thumbnail(mov.path), length: "19:55"), "a row Quick Look can read shows its own frame")
        try check(LargeFilesDetails(file: mkv, modified: nil).file.isCopy && installer().lengthText == nil && !installer().isCopy, "only group 1 carries a length")
        let picture = FfiLargeFile(id: "l1-5", path: "\(set)/Backup_MKV/a.mkv", name: "a", group: "copies", reason: "", freesBytes: 1, freesIsExact: true,
                                   matchedAppPath: nil, previewPath: "/tmp/frame.png", keeperPath: "\(set)/Raw/a.mkv", keepRule: "larger", durationMs: 5_000)
        try check(picture.frameSource == .thumbnail("/tmp/frame.png"), "a picture core gives wins")
    }

    private static func everySentenceComesFromCoresFacts() throws {
        let file = copy(0)
        try check(file.displayReason == "The .mp4 in Raw is the same length and stays", "the row's line: \(file.displayReason)")
        try check(copy(0, sameFolder: true).displayReason == "The .mp4 in this folder is the same length and stays", "files together say so")
        let details = LargeFilesDetails(file: file, modified: nil)
        try check(details.kind == "Video · .mkv", "kind line: \(details.kind)")
        try check(details.whatItIs == "Saved twice: this file and the .mp4 in Raw hold the same recording: 19:55 long, 1920 × 1080, 1 audio track.", details.whatItIs)
        try check(details.ifRemoved == "The .mp4 stays, so the recording is not lost.", details.ifRemoved)
        try check(details.goes == "2026-07-13 11-57-38.mkv · 19:55", "the file that goes: \(String(describing: details.goes))")
        try check(details.stays == "2026-07-13 11-57-38.mp4 · 19:55", "the file that stays, with its own length: \(String(describing: details.stays))")
        let mov = LargeFilesDetails(file: copy(1, row: "mkv", stays: "mov", rule: "mov"), modified: nil)
        try check(mov.whatItIs.hasSuffix("There is no .mp4 in the pair, so the .mov stays.") && mov.ifRemoved.hasPrefix("The .mov stays, so the recording is not lost."),
                  "a non-mp4 pair says which file stays and why: \(mov.whatItIs)")
        let larger = LargeFilesDetails(file: copy(2, row: "mkv", stays: "mkv", rule: "larger"), modified: nil)
        try check(larger.whatItIs.hasSuffix("Both are .mkv, so the larger file stays.") && larger.ifRemoved.hasPrefix("The larger .mkv stays, so the recording is not lost."),
                  "two files of one kind: the larger stays: \(larger.whatItIs) / \(larger.ifRemoved)")
        let bare = FfiLargeFile(id: "l1-7", path: "\(set)/a.mkv", name: "a", group: "copies", reason: "Same length and resolution as a.mp4", freesBytes: 1,
                                freesIsExact: true, matchedAppPath: nil)
        try check(!bare.isCopy && bare.displayReason == bare.reason && LargeFilesDetails(file: bare, modified: nil).goes == nil,
                  "without core's facts no sentence is made up")
        let other = LargeFilesDetails(file: installer(), modified: nil)
        try check(other.goes == nil && other.stays == nil && other.kind == "Installer · .dmg", "other groups gain no group 1 line")
    }

    private static func theConfirmationNamesTheRecording() async throws {
        let copy = copy(0)
        let confirmation = LargeFilesCopy.confirmation([copy])
        let figure = LargeFilesFigure(files: [copy]).text
        try check(confirmation.message.hasPrefix("Livestream · "), "the confirmation lists the recording by its name: \(confirmation.message)")
        try check(confirmation.message.contains(figure), "and what it frees")
        let panel = LargeFilesDetails(file: copy, modified: nil)
        try check(panel.confirmationTitle.hasPrefix("Move “") && panel.confirmationTitle.contains(copy.title), "the panel's question names it: \(panel.confirmationTitle)")
    }
}

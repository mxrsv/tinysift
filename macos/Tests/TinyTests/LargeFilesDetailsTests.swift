import Foundation
import TinyEngine

/// Large Files details modal (DP1, RW1, LR1; RM2, RM3): a
/// row's `›` opens the modal and × closes it, ↑↓ moves the keys with the list, a click's toggle picks the row, the single Move to Trash…
/// goes through one preview, and every sentence in the modal comes from a checked fact. The look is the owner's eye check; a fake engine answers here.
@MainActor enum LargeFilesDetailsTests {
    private static func file(_ index: Int, _ megabytes: UInt64, exact: Bool = true, app: String? = "Cap") -> FfiLargeFile {
        FfiLargeFile(id: "l1-\(index)", path: "/Users/alice/Downloads/Cap-\(index).dmg", name: "Cap \(index) installer", group: "installers",
                     reason: "Cap is installed in Applications", freesBytes: megabytes * 1_000_000, freesIsExact: exact,
                     matchedAppPath: app.map { "/Applications/\($0).app" })
    }

    static func run() async throws {
        try await theChevronOpensAndClosesTheModal()
        try await arrowsMoveTheKeysWithTheList()
        try await aRowClickPicksAndOpensNothing()
        try await theSingleMoveRunsOnePreviewForThatFileOnly()
        try await aCancelledSingleMoveSpendsNothing()
        try detailsAreBuiltFromCheckedFacts()
        print("PASS: 6 Large Files details checks (› opens and × closes the modal, ↑↓ moves the keys, a row click picks and opens nothing, single Move through one preview and cancel spends nothing, copy from checked facts)")
    }

    private static func make(_ files: [FfiLargeFile]) async -> (LargeFilesState, FakeLargeFilesEngine, URL) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-large-details-\(UUID().uuidString)")
        let engine = FakeLargeFilesEngine()
        await engine.use(files)
        let actions = ActionState(terminate: { _, _ in .exited }, quitApp: { _ in .exited },
                                  marker: InFlightMarker(directory: folder.appendingPathComponent("markers")))
        let state = LargeFilesState(engine: engine, actions: actions)
        state.runRecorder.store = CleanRunReportStore(directory: folder.appendingPathComponent("runs"))
        state.runRecorder.readFreeSpace = { 100 }
        state.runRecorder.settleDelay = .milliseconds(1)
        await state.scan()?.value
        return (state, engine, folder)
    }

    private static func theChevronOpensAndClosesTheModal() async throws {
        let (state, _, folder) = await make([file(0, 600), file(1, 300)])
        defer { try? FileManager.default.removeItem(at: folder) }
        try check(state.detailsFile == nil, "no modal before the chevron")
        state.openDetails("l1-1")
        try check(state.detailsFile?.id == "l1-1" && state.focusedID == "l1-1", "the chevron opens the modal on that row and puts the keys on it")
        state.openDetails("l1-0")
        try check(state.detailsFile?.id == "l1-0", "another row's chevron moves the modal")
        state.closeDetails()
        try check(state.detailsFile == nil && state.focusedID == "l1-0", "× closes it and the keys stay on the row")
        state.openDetails("nope")
        try check(state.detailsFile == nil, "an unknown row opens nothing")
    }

    private static func arrowsMoveTheKeysWithTheList() async throws {
        let (state, _, folder) = await make([file(0, 600), file(1, 300), file(2, 100)])
        defer { try? FileManager.default.removeItem(at: folder) }
        state.moveFocus(1)
        try check(state.focusedID == "l1-0" && state.detailsFile == nil, "↓ with nothing focused focuses the first row and opens nothing")
        state.moveFocus(1)
        state.moveFocus(1)
        state.moveFocus(1)
        try check(state.focusedID == "l1-2", "↓ stops at the last row")
        state.moveFocus(-1)
        try check(state.focusedID == "l1-1", "↑ goes back one row")
        state.moveFocus(-1)
        state.moveFocus(-1)
        try check(state.focusedID == "l1-0", "↑ stops at the first row")
        state.openDetails("l1-0")
        state.closeDetails()
        try check(state.detailsFile == nil, "Escape closes the modal")
    }

    private static func aRowClickPicksAndOpensNothing() async throws {
        let (state, _, folder) = await make([file(0, 600), file(1, 300)])
        defer { try? FileManager.default.removeItem(at: folder) }
        state.toggle("l1-1")
        state.focus("l1-1")
        try check(state.isPicked("l1-1") && state.focusedID == "l1-1" && state.detailsFile == nil, "a click picks the row and opens nothing (RM2)")
        state.toggle("l1-1")
        try check(!state.isPicked("l1-1"), "a second click unpicks it")
    }

    private static func theSingleMoveRunsOnePreviewForThatFileOnly() async throws {
        let (state, engine, folder) = await make([file(0, 600), file(1, 300), file(2, 100)])
        defer { try? FileManager.default.removeItem(at: folder) }
        state.toggle("l1-0")
        state.openDetails("l1-1")
        var shown: [(ConfirmationCopy, String)] = []
        await state.requestMove(only: "l1-1") { shown.append(($0, $1)) }?.value
        let previews = await engine.previewRequests
        try check(previews == [["l1-1"]] && shown.count == 1, "one preview, of the modal's file and not the picks: \(previews)")
        await state.finishConfirmation(true, previewId: shown[0].1)?.value
        let moves = await engine.moveRequests
        try check(moves.count == 1 && state.files.map(\.id) == ["l1-0", "l1-2"], "one move through that preview; only that file leaves the list: \(moves)")
        try check(state.picked == ["l1-0"] && state.focusedID == nil && state.detailsFile == nil, "other picks stay; the modal closes with its file")
        try check(state.requestMove(only: "l1-1", present: { _, _ in }) == nil, "a file that already left cannot be moved")
    }

    private static func aCancelledSingleMoveSpendsNothing() async throws {
        let (state, engine, folder) = await make([file(0, 600), file(1, 300)])
        defer { try? FileManager.default.removeItem(at: folder) }
        state.openDetails("l1-0")
        var shown: [(ConfirmationCopy, String)] = []
        await state.requestMove(only: "l1-0") { shown.append(($0, $1)) }?.value
        _ = state.finishConfirmation(false, previewId: shown[0].1)
        let moves = await engine.moveRequests
        try check(moves.isEmpty && state.files.count == 2 && state.detailsFile?.id == "l1-0" && !state.isWorking, "cancel moves nothing and keeps the modal")
    }

    private static func detailsAreBuiltFromCheckedFacts() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let old = now.addingTimeInterval(-86_400 * 150)
        let installer = LargeFilesDetails(file: file(0, 612), modified: old, now: now)
        try check(installer.kind == "Installer · .dmg" && installer.fileName == "Cap-0.dmg" && installer.appName == "Cap",
                  "kind line, file name and the matched app: \(installer.kind)")
        try check(installer.figureNumber == "612" && installer.figureUnit == "MB", "the figure splits into number and unit: \(installer.figureNumber) \(installer.figureUnit)")
        try check(installer.age == "4 months ago", "the age comes from the modification date: \(String(describing: installer.age))")
        try check(installer.whatItIs == "The disk image Cap was installed from.", "what it is: \(installer.whatItIs)")
        var video = file(1, 900)
        video.group = LargeFilesGroup.onlyCopy.rawValue
        let only = LargeFilesDetails(file: video, modified: nil)
        try check(only.ifRemoved.hasPrefix("It is the only copy on this Mac. It goes to the Trash") && only.confirmation.message == only.ifRemoved,
                  "an only copy says so in the panel and in its own confirmation (TR1): \(only.ifRemoved)")
        try check(installer.ifRemoved == "Cap keeps working. It goes to the Trash; Undo or Put Back brings it back until you empty the Trash.",
                  "if you remove it: \(installer.ifRemoved)")
        try check(installer.confirmationTitle == "Move “Cap 0 installer” (612\u{00A0}MB) to the Trash?", installer.confirmationTitle)
        let inexact = LargeFilesDetails(file: file(1, 1200, exact: false), modified: nil, now: now)
        let shown = CleanFigure(bytes: inexact.figure.bytes, mark: .upTo)
        try check(inexact.figureLead == "up to" && inexact.figureNumber == shown.value && inexact.figureUnit == shown.unit && inexact.figureTrail.isEmpty && inexact.age == nil,
                  "an inexact figure keeps its up to before the number and no date means no age: \(inexact.figureLead) \(inexact.figureNumber)")
        try check(installer.figureLead.isEmpty && installer.figureTrail.isEmpty, "an exact figure has no mark")
        let unmatched = LargeFilesDetails(file: file(2, 50, app: nil), modified: nil, now: now)
        try check(unmatched.appName == nil && !unmatched.whatItIs.contains("Cap") && !unmatched.ifRemoved.contains("keeps working"),
                  "without a matched app no sentence names one or promises it keeps working")
    }
}

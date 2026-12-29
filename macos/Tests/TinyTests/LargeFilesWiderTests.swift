import Foundation
import TinyEngine

/// The wider Large Files scan on the page (spec 2026-12-25-large-files-wider-scan): the scan asks core for the
/// media libraries only with Full Disk Access, the age filter hides by change date and never unpicks, the Virtual machines chip shows its size, and the left-out panel names each place.
@MainActor enum LargeFilesWiderTests {
    private static let megabyte: UInt64 = 1_000_000
    private static let day: Int64 = 86_400
    private static let now = Date(timeIntervalSince1970: 1_800_000_000)
    private static let sizes = FfiLargeFilesSizeFilters(floorBytes: 100 * megabyte, choicesBytes: [100 * megabyte, 500 * megabyte],
                                                        defaultBytes: 100 * megabyte)

    static func run() async throws {
        try await theScanReadsTheLibrariesOnlyWithAccess()
        try await theAgeFilterHidesByChangeDateAndKeepsPicks()
        try await theMachinesChipShowsItsSize()
        try theLeftOutPanelNamesUncheckedProjects()
        print("PASS: 4 wider Large Files checks (the libraries only with access, the age filter, the machines' size, the left-out panel)")
    }

    private static func row(_ id: String, _ group: LargeFilesGroup, _ megabytes: UInt64, days: Int64?, lens: String = "other") -> FfiLargeFile {
        FfiLargeFile(id: id, path: "/Users/alice/Documents/\(id).bin", name: id, group: group.rawValue, reason: "reason",
                     freesBytes: megabytes * megabyte, freesIsExact: true, matchedAppPath: nil,
                     kind: group == .elsewhere ? "Virtual machine" : nil,
                     lastChanged: days.map { Int64(now.timeIntervalSince1970) - $0 * day }, lens: lens)
    }

    private static let found = [
        row("new", .otherLarge, 900, days: 6), row("old", .otherLarge, 400, days: 200), row("undated", .onlyCopy, 300, days: nil),
        row("vm", .elsewhere, 12_000, days: 2, lens: "virtual_machine"),
    ]

    private static func scanned(access: Bool = false, unchecked: [String] = []) async -> (LargeFilesState, FakeLargeFilesEngine) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-wider-\(UUID().uuidString)")
        let engine = FakeLargeFilesEngine()
        await engine.use(found)
        await engine.leaveUnchecked(unchecked)
        let actions = ActionState(terminate: { _, _ in .exited }, quitApp: { _ in .exited }, marker: InFlightMarker(directory: folder))
        let state = LargeFilesState(engine: engine, actions: actions, now: { now }, sizes: sizes)
        state.readsMediaLibraries = { access }
        await state.scan()?.value
        return (state, engine)
    }

    private static func theScanReadsTheLibrariesOnlyWithAccess() async throws {
        let (closed, closedEngine) = await scanned(unchecked: ["/Users/alice/code/app"])
        var sheet = BoardLargeFilesSheet.make(files: closed, folder: nil, now: now)
        let closedAsked = await closedEngine.scanLibraries
        try check(closedAsked == [false], "without Full Disk Access core is not asked for the libraries macOS would ask about")
        try check(sheet.leftOut.places.contains { $0.name == "Photos, Music and TV libraries" }, "and the panel says they are left out")
        try check(sheet.leftOut.places.last?.why.hasPrefix("app. ") == true, "a project git could not check is named")
        try check(sheet.ageLabel == "Any age", "the age filter starts on any age")
        try check(!BoardLargeFilesSheet.otherLargeNote(closed).contains("90"), "no age rule is claimed")

        let (open, openEngine) = await scanned(access: true)
        sheet = BoardLargeFilesSheet.make(files: open, folder: nil, now: now)
        let openAsked = await openEngine.scanLibraries
        try check(openAsked == [true] && !sheet.leftOut.places.contains { $0.name.hasPrefix("Photos") }, "with it they are measured")
        // The panel speaks of the scan that made the list.
        open.readsMediaLibraries = { false }
        try check(!open.librariesLeftOut, "access turned off later does not reword a list already shown")
    }

    private static func theAgeFilterHidesByChangeDateAndKeepsPicks() async throws {
        let (state, _) = await scanned()
        state.toggle("new")
        state.setAgeFilter(.quarter)
        try check(state.files.map(\.id) == ["old", "undated"], "only what is old enough or undated shows: \(state.files.map(\.id))")
        try check(state.isPicked("new") && state.pickLine.hidden == 1, "a hidden pick stays a pick and is said")
        let sheet = BoardLargeFilesSheet.make(files: state, folder: nil, now: now)
        try check(sheet.counts == "in 2 files" && sheet.share == 0, "the card counts what the filters show: \(sheet.counts)")
        state.setSizeFilter(500 * megabyte)
        try check(state.filter.age == .quarter, "the size filter keeps the age")
        state.showKind(.video)
        try check(state.filter.age == .quarter && state.filter.emptyTitle == "No video files at this size and age", "so does a chip")
        state.showAll()
        try check(state.filter.age == .any && state.files.contains { $0.id == "new" }, "Show All ends the age filter")
    }

    private static func theMachinesChipShowsItsSize() async throws {
        let (state, _) = await scanned()
        let chip = BoardLargeFilesSheet.chips(state).first { $0.id == LargeFilesLens.virtualMachine.rawValue }
        let size = LargeFilesFigure(bytes: 12_000 * megabyte, isExact: true).text
        try check(chip?.count == 1 && chip?.note == "· \(size), not in the total", "the chip: \(chip?.note ?? "none")")
    }

    private static func theLeftOutPanelNamesUncheckedProjects() throws {
        let plain = LargeFilesLeftOut(unchecked: [])
        try check(plain.places.map(\.name) == ["App data", "Hidden folders", "Build folders", "Files git tracks", "Files only in iCloud"],
                  "each place left out: \(plain.places.map(\.name))")
        let many = LargeFilesLeftOut(unchecked: ["/a/one", "/a/two", "/a/three", "/a/four"])
        try check(many.places.last?.why.hasPrefix("one, two, three and 1 more. ") == true, "a long list is cut with its count")
    }
}

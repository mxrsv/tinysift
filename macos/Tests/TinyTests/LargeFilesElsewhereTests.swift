import Foundation
import TinyEngine

/// Large Files, "Remove these elsewhere" (GR1 group 5, GR2, OW1 without "anyway", FN1, LR1; the
/// non-"anyway" half of AC-L7): the group comes last, its rows have no pick circle and can never be picked or previewed for a move,
/// the panel says what core checked (the library, the clone's partner, the sizes) and its main action opens the owning app.
@MainActor enum LargeFilesElsewhereTests {
    private static let megabyte: UInt64 = 1_000_000

    private static func installer() -> FfiLargeFile {
        FfiLargeFile(id: "l1-0", path: "/Users/alice/Downloads/Cap-0.dmg", name: "Cap installer", group: "installers",
                     reason: "Cap is installed in Applications", freesBytes: 600 * megabyte, freesIsExact: true, matchedAppPath: "/Applications/Cap.app")
    }

    private static func vm(preview: String? = "/Users/alice/Library/Containers/com.utmapp.UTM/Data/Documents/Windows.utm/screenshot.png") -> FfiLargeFile {
        FfiLargeFile(id: "l1-1", path: "/Users/alice/Library/Containers/com.utmapp.UTM/Data/Documents/Windows.utm", name: "Windows · UTM virtual machine",
                     group: "elsewhere", reason: "Remove it in UTM, not here · it sits in UTM's library", freesBytes: 32_000 * megabyte,
                     freesIsExact: true, matchedAppPath: "/Applications/UTM.app", kind: "Virtual machine", appName: "UTM",
                     appBundleId: "com.utmapp.UTM", appRunning: false, previewPath: preview, sharedBytes: nil, sharedWith: nil, lastChanged: 1_799_000_000)
    }

    private static func recording() -> FfiLargeFile {
        FfiLargeFile(id: "l1-2", path: "/Users/alice/Library/Application Support/so.cap.desktop/recordings/DELL (Display) 2026-10-30 05.10 PM.cap",
                     name: "Cap recording · 30 Oct, 5:10 PM", group: "elsewhere", reason: "Remove it in Cap, not here · it sits in Cap's library",
                     freesBytes: 2_200 * megabyte, freesIsExact: true, matchedAppPath: nil, kind: "Screen recording", appName: "Cap",
                     appBundleId: "so.cap.desktop", appRunning: true, previewPath: nil, sharedBytes: nil, sharedWith: nil, lastChanged: nil)
    }

    private static func iso(sharedWith: String? = "UTM's Windows VM", app: String? = "UTM") -> FfiLargeFile {
        FfiLargeFile(id: "l1-3", path: "/Users/alice/Downloads/Windows11.iso", name: "Windows11", group: "elsewhere",
                     reason: "Frees nothing: UTM's Windows VM holds the same data", freesBytes: 0, freesIsExact: true,
                     matchedAppPath: app.map { "/Applications/\($0).app" }, kind: "Installer", appName: app,
                     appBundleId: app.map { _ in "com.utmapp.UTM" }, appRunning: false, previewPath: nil, sharedBytes: 8_530_000_000,
                     sharedWith: sharedWith, lastChanged: nil)
    }

    static func run() async throws {
        try await group5IsLastHasNoPickAndNeverMoves()
        try figuresAndIcons()
        try detailsSaySomethingCheckedForEachKind()
        try theMainActionOpensTheOwningApp()
        print(
            "PASS: 3 Large Files elsewhere checks (group 5 last with no pick, no total and no Pick all, never picked or previewed for a move; 0 MB for a file that frees nothing and the item's picture with the app as a mark; panel sentences from core's facts for a VM, a recording and a clone with and without a known partner; the main action opens the app)"
        )
    }

    private static func make(_ files: [FfiLargeFile]) async -> (LargeFilesState, FakeLargeFilesEngine, URL) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-large-elsewhere-\(UUID().uuidString)")
        let engine = FakeLargeFilesEngine()
        await engine.use(files)
        let actions = ActionState(terminate: { _, _ in .exited }, quitApp: { _ in .exited },
                                  marker: InFlightMarker(directory: folder.appendingPathComponent("markers")))
        let state = LargeFilesState(engine: engine, actions: actions)
        await state.scan()?.value
        return (state, engine, folder)
    }

    private static func group5IsLastHasNoPickAndNeverMoves() async throws {
        // Core hands group 5 first; the page draws it last (GR1).
        let (state, engine, folder) = await make([vm(), iso(), installer(), recording()])
        defer { try? FileManager.default.removeItem(at: folder) }
        let sections = state.sections
        try check(sections.map(\.group) == [.installers, .elsewhere] && sections[1].group.title == "Remove these elsewhere",
                  "group 5 comes after the others: \(sections.map(\.group))")
        try check(sections[1].files.map(\.id) == ["l1-1", "l1-3", "l1-2"], "rows keep core's order inside the group")
        try check(!LargeFilesGroup.elsewhere.canPick && !LargeFilesGroup.elsewhere.canPickAll, "no pick circle, no total and no Pick all")
        state.togglePickAll(.elsewhere)
        for id in ["l1-1", "l1-2", "l1-3"] { state.toggle(id) }
        try check(state.picked.isEmpty && state.pickedFiles.isEmpty && !state.canMove, "a group 5 row can never be picked, so the bar never holds it")
        state.toggle("l1-0")
        try check(state.picked == ["l1-0"], "an installer still picks beside them")
        try check(state.requestMove(only: "l1-1", present: { _, _ in }) == nil, "its modal cannot start a move either")
        let previews = await engine.previewRequests
        try check(previews.isEmpty, "core was asked nothing for a group 5 row: \(previews)")
        state.focus("l1-1")
        try check(state.focusedFile?.id == "l1-1" && state.detailsFile == nil, "a row click only focuses it; its chevron opens the modal")
        state.openDetails("l1-1")
        try check(state.detailsFile?.id == "l1-1", "the chevron opens its modal (last button `Open in <app>`)")
        state.moveFocus(1)
        try check(state.focusedID == "l1-3", "↓ moves through group 5 in the list's order")
        let (only, _, other) = await make([vm()])
        defer { try? FileManager.default.removeItem(at: other) }
        try check(only.sections.map(\.group) == [.elsewhere] && only.files.count == 1, "a scan with only group 5 draws only it")
    }

    private static func figuresAndIcons() throws {
        try check(LargeFilesFigure(files: [iso()]).text == "0\u{00A0}MB", "a file that frees nothing reads 0 MB: \(LargeFilesFigure(files: [iso()]).text)")
        let big = vm(), plain = vm(preview: nil)
        try check(big.listIcon.layout == .marked && big.listIcon.sources == [.thumbnail(big.previewPath!), .app(URL(fileURLWithPath: "/Applications/UTM.app"))],
                  "a VM shows its screenshot with UTM as a small mark")
        try check(plain.listIcon == .marked(.file(plain.path), app: .app(URL(fileURLWithPath: "/Applications/UTM.app"))),
                  "without a picture the item's own icon stands in")
        let noApp = recording()
        try check(noApp.listIcon == .single(.file(noApp.path)), "an app that is not installed leaves no mark")
        try check(installer().listIcon == .single(.app(URL(fileURLWithPath: "/Applications/Cap.app"))), "an installer still shows its app")
        try check(big.quickLookPath == big.previewPath && noApp.quickLookPath == noApp.path, "Quick Look shows the picture when the app keeps one")
    }

    private static func detailsSaySomethingCheckedForEachKind() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let machine = LargeFilesDetails(file: vm(), modified: nil, now: now)
        try check(machine.kind == "Virtual machine · managed by UTM" && machine.openTitle == "Open in UTM", "VM kind line and action: \(machine.kind)")
        try check(machine.figureNumber == ResourceFormat.decimal(32, digits: 1) && machine.figureUnit == "GB" && machine.onDisk == nil, "a VM's figure is what it frees: \(machine.figureNumber) \(machine.figureUnit)")
        try check(machine.age == "1 week ago", "the age is the newest change inside, not the folder's date: \(String(describing: machine.age))")
        try check(machine.whatItIs == "A virtual machine that UTM manages: one bundle in UTM’s library.", machine.whatItIs)
        try check(machine.ifRemoved == "Remove it in UTM so UTM’s own list stays right. Everything saved inside the machine goes with it.", machine.ifRemoved)
        try check(!machine.ifRemoved.contains("Trash"), "nothing promises a Trash it does not use")
        let cap = LargeFilesDetails(file: recording(), modified: now.addingTimeInterval(-86_400 * 3), now: now)
        try check(cap.kind == "Screen recording · managed by Cap" && cap.openTitle == "Open in Cap" && cap.age == "3 days ago",
                  "Cap's kind line, action and the date the panel was given: \(cap.kind) \(String(describing: cap.age))")
        try check(cap.ifRemoved == "Remove it in Cap so Cap’s own list stays right. The video and screenshots inside it go with it.", cap.ifRemoved)
        // The figure is written in this Mac's locale ("8.53" or "8,53").
        let shared = LargeFilesFigure(bytes: 8_530_000_000, isExact: true).text
        let clone = LargeFilesDetails(file: iso(), modified: nil, now: now)
        try check(clone.kind == "Installer · .iso · frees nothing" && clone.figureNumber == "0" && clone.figureUnit == "MB freed",
                  "FN1's kind line and figure: \(clone.kind) \(clone.figureNumber) \(clone.figureUnit)")
        try check(clone.onDisk == "\(shared), shared with UTM's Windows VM", "On disk names the size and the partner: \(String(describing: clone.onDisk))")
        try check(clone.ifRemoved == "Nothing is freed while UTM's Windows VM keeps its copy. To get \(shared) back, remove that copy in UTM first, then this file.",
                  clone.ifRemoved)
        try check(clone.whatItIs.contains("shared with UTM's Windows VM") && clone.openTitle == "Open in UTM", "what it is names the partner: \(clone.whatItIs)")
        let size = LargeFilesFigure(bytes: 8_530_000_000, isExact: true).text
        try check(iso().displayReason == "Frees nothing: UTM's Windows VM uses the same \(size)" && vm().displayReason == vm().reason,
                  "the row's size is written in the app's locale, from shared_bytes: \(iso().displayReason)")
        let alone = LargeFilesDetails(file: iso(sharedWith: nil, app: nil), modified: nil, now: now)
        try check(alone.openTitle == nil && alone.onDisk == "\(shared), shared with other files on this Mac" && !alone.ifRemoved.contains("UTM"),
                  "without a known partner no sentence names one or offers an app: \(alone.ifRemoved)")
        let installed = LargeFilesDetails(file: installer(), modified: nil, now: now)
        try check(installed.openTitle == nil && installed.onDisk == nil, "other groups gain no group 5 line")
    }

    private static func theMainActionOpensTheOwningApp() throws {
        var opened: [URL] = []
        try check(LargeFilesOwnerApp.open(vm(), opener: { opened.append($0) }) && opened == [URL(fileURLWithPath: "/Applications/UTM.app")],
                  "Open in UTM opens the app core found")
        var none: [URL] = []
        var unknown = iso(sharedWith: nil, app: nil)
        unknown = FfiLargeFile(id: unknown.id, path: unknown.path, name: unknown.name, group: unknown.group, reason: unknown.reason, freesBytes: 0,
                               freesIsExact: true, matchedAppPath: nil)
        try check(!LargeFilesOwnerApp.open(unknown, opener: { none.append($0) }) && none.isEmpty, "with no app known nothing opens (the view falls back to Reveal in Finder)")
    }
}

import Foundation
import TinyEngine

/// Large Files' hub while the page has no list (LV-L8, LV-B1's second exception, A16;
/// SH3, SH9): every state's ring, mark, words, actions, figure, quiet line and foot, from the
/// state `LargeFilesState` holds, without drawing (`LookLargeFilesHubModel`).
@MainActor enum LookLargeFilesHubTests {
    static func run() async throws {
        try await idleOffersStartScanInTheBodyAndNamesTheScope()
        try await scanningTurnsTheArcAndCountsWithoutAPercentage()
        try await finishedStatesSayWhatHappened()
        try unreadableFoldersAreCappedAtTwoNames()
        try await theFootGivesWayToTheNotice()
        try await actionsWaitAndKeysFollowTheState()
        try stopIgnoresTheSecondClickOfStartScan()
        print("PASS: 7 Large Files hub checks (Idle's Start Scan in the body with its scope and the chips, scanning's turning ring with the count as a figure, read once and no percentage, no large files spoken as such, unreadable, stopped, busy and failed with their marks and folder lines, unreadable names capped at two, the foot only on Idle and scanning and never under a notice, scans waiting while held and never Stop, ⌘R and Escape per state, Stop ignoring a double-click's second click)")
    }

    // MARK: Fixtures

    private static let downloads = "/Users/alice/Downloads"

    /// A scan that lists nothing, names `unreadable`, fails with `error`, or (`held`) reports 18,420 entries and waits to be stopped.
    private struct HubEngine: LargeFilesEngine {
        var unreadable: [String] = []
        var unchecked: [String] = []
        var error: FfiError?
        var held = false

        func largeFilesScan(root: String?, groups34MinBytes: UInt64, mediaLibraries: Bool, compareContents: Bool, token: CancellationToken, progress: any ProgressListener) async throws
            -> FfiLargeFilesScan {
            if held {
                for completed: UInt64 in [0, 18_420] {
                    progress.onProgress(progress: FfiProgress(operation: "scan", completed: completed, total: nil, message: "", foundBytes: nil,
                                                              category: nil, currentCategory: nil))
                }
                while !token.isCancelled() { try await Task.sleep(for: .milliseconds(5)) }
                throw FfiError.Cancelled
            }
            if let error { throw error }
            return FfiLargeFilesScan(scanId: "h1", files: [], unreadableFolders: unreadable, uncheckedProjects: unchecked)
        }

        func largeFilesPreview(_ fileIds: [String]) async throws -> FfiLargeFilesPreview { throw FfiError.Busy }
        func largeFilesMove(_ previewId: String, token: CancellationToken, progress: any ProgressListener) async throws -> FfiLargeFilesMoveReport {
            throw FfiError.Busy
        }
        func largeFilesUndo(_ moveId: String) async throws -> FfiLargeFilesUndoReport { throw FfiError.Busy }
    }

    private static func make(_ engine: any LargeFilesEngine) -> (LargeFilesState, () -> Void) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tinysift-large-files-hub-\(UUID().uuidString)")
        let actions = ActionState(terminate: { _, _ in .exited }, quitApp: { _ in .exited }, marker: InFlightMarker(directory: folder))
        let state = LargeFilesState(engine: engine, actions: actions)
        state.runRecorder.store = CleanRunReportStore(directory: folder.appendingPathComponent("runs"))
        state.runRecorder.readFreeSpace = { 100 }
        state.runRecorder.settleDelay = .milliseconds(1)
        return (state, { try? FileManager.default.removeItem(at: folder) })
    }

    private static func hub(_ state: LargeFilesState, permissions: Bool = true) -> LookLargeFilesHubModel {
        LookLargeFilesHubModel.of(state, reviewsPermissions: permissions)
    }

    private static func installer(_ index: Int) -> FfiLargeFile {
        FfiLargeFile(id: "h-\(index)", path: "\(downloads)/App-\(index).dmg", name: "App \(index) installer", group: "installers",
                     reason: "App is installed in Applications", freesBytes: 600_000_000, freesIsExact: true, matchedAppPath: "/Applications/App.app")
    }

    // MARK: Checks

    /// LV-L8 Idle, LV-B1's second exception: the page's one filled button is `Start Scan` in the hub (the toolbar's `primary` returns
    /// nil without a list; it is a view, so this checks the hub's side).
    private static func idleOffersStartScanInTheBodyAndNamesTheScope() async throws {
        let (state, cleanup) = make(HubEngine())
        defer { cleanup() }
        let idle = hub(state)
        try check(idle.phase == .idle && idle.mark == AppState.Screen.largeFiles.icon && idle.value == nil, "Idle: the empty ring, the page's mark")
        try check(idle.title == "Find the large files worth removing" && idle.sentence == nil, "Idle keeps the page's words: \(idle.title)")
        let asks = LookLargeFilesHubModel.of(state, reviewsPermissions: true, asksAccess: true)
        try check(asks.sentence?.hasPrefix("Without Full Disk Access, macOS asks about places such as Desktop") == true,
                  "the first scan's question names the access, since no title does, and announces what macOS will ask")
        try check(idle.actions == [.start] && idle.actions[0].title == "Start Scan" && idle.actions[0].symbol == "magnifyingglass"
                  && idle.actions[0].scans, "Idle's one action is Start Scan in the body, which waits like any scan")
        try check(idle.quiet == LookLargeFilesHubModel.QuietLine(symbol: "checkmark.shield", text: "Home folder · read-only scan"),
                  "the quiet line names the whole home and that the scan only reads: \(String(describing: idle.quiet))")
        try check(idle.showsFoot, "the kind chips show at the foot before a scan")
        try check(LookLargeFilesHubModel.footValue() == "Video, Installer or disk image, Archive, Virtual machine, Audio, Other"
                  && LookLargeFilesHubModel.footLabel == "What the scan looks for", "the foot reads as the list of what the scan looks for")
    }

    /// LV-L8 Scanning, A16, SH9: the ring turns without measuring, Stop alone, the count as a figure under the title once core reports
    /// one, and under Stop only a folder scan's folder.
    private static func scanningTurnsTheArcAndCountsWithoutAPercentage() async throws {
        let (state, cleanup) = make(HubEngine(held: true))
        defer { cleanup() }
        let task = state.scan()
        let early = hub(state)
        try check(early.phase == .counting && early.hero?.turns == true && early.value == nil, "scanning turns the ring; before a count the ring says Scanning")
        try check(early.title == LargeFilesCopy.scanning && early.sentence == nil && early.actions == [.stop]
                  && early.actions[0].symbol == "stop.fill" && !early.actions[0].scans, "Stop is the one action while scanning")
        try check(early.figure?.shown == false && early.figure?.label == "Checked" && early.quiet == nil,
                  "the count's room is kept and empty before the first report; a whole-home scan has no line under Stop")
        try check(early.showsFoot, "the chips stay at the foot while scanning")
        for _ in 0..<200 where state.checked <= 1 { try await Task.sleep(for: .milliseconds(5)) }
        let counted = hub(state)
        let words = LargeFilesCopy.checked(18_420)
        try check(counted.value == words && counted.figure == ScanHeroFigure(value: LargeFilesCopy.count(18_420), label: "Checked"),
                  "the ring's VoiceOver value and the figure carry the count: \(String(describing: counted.value))")
        try check(counted.quiet == nil, "VoiceOver reads the count once, as the ring's value: no line repeats it")
        try check(!(counted.value ?? "").contains("%") && !counted.phase.value(counted.value).contains("%") && !(counted.figure?.value ?? "").contains("%"),
                  "the scanning ring is never spoken as a percentage")
        state.cancel()
        await task?.value

        let (folder, cleanupFolder) = make(HubEngine(held: true))
        defer { cleanupFolder() }
        let inFolder = folder.scan(in: downloads)
        for _ in 0..<200 where folder.checked <= 1 { try await Task.sleep(for: .milliseconds(5)) }
        try check(hub(folder).quiet == LookLargeFilesHubModel.QuietLine(text: "In Downloads") && hub(folder).value == words,
                  "a folder's scan names the folder under Stop, which says more than the ring: \(String(describing: hub(folder).quiet))")
        folder.cancel()
        await inFolder?.value
        let stopped = hub(folder)
        try check(stopped.phase == .idle && stopped.mark == AppState.Screen.largeFiles.icon && stopped.title == "Scan stopped"
                  && stopped.sentence == nil && stopped.actions == [.scanAgain], "Stopped: the empty ring and Scan Again")
        try check(stopped.quiet == LookLargeFilesHubModel.QuietLine(text: "In Downloads") && !stopped.showsFoot,
                  "a finished folder scan says where it looked; no chips once finished")
    }

    /// LV-L8 No large files, unreadable and failed: the ring's state and the mark's state colour, today's words, Scan Again.
    private static func finishedStatesSayWhatHappened() async throws {
        let (none, cleanupNone) = make(HubEngine())
        defer { cleanupNone() }
        await none.scan()?.value
        let nothing = hub(none)
        try check(nothing.phase == .done(freed: false) && nothing.title == "No large files found" && nothing.sentence == nil
                  && nothing.actions == [.scanAgain] && nothing.quiet == nil && !nothing.showsFoot, "No large files: the quiet full ring, Scan Again")
        try check(nothing.value == "No large files found" && nothing.phase.value(nothing.value) == "No large files found",
                  "the ring speaks the hub's words, not a clean's \"Done, nothing freed\": \(String(describing: nothing.value))")
        await none.scan(in: downloads)?.value
        try check(hub(none).quiet == LookLargeFilesHubModel.QuietLine(text: "In Downloads"), "a folder's scan that found nothing names the folder")

        let (unread, cleanupUnread) = make(HubEngine(unreadable: ["/Users/alice/Downloads"]))
        defer { cleanupUnread() }
        await unread.scan()?.value
        let blocked = hub(unread)
        try check(blocked.phase == .flagged(.warning) && blocked.mark == "exclamationmark.triangle" && blocked.title == LargeFilesCopy.unreadTitle,
                  "Unreadable: the warning mark inside the empty ring")
        try check(blocked.sentence == "TinySift could not read Downloads. \(LargeFilesCopy.unreadRest)", "today's sentence: \(String(describing: blocked.sentence))")
        try check(blocked.actions == [.reviewPermissions, .scanAgain] && blocked.actions[0].title == PermissionCopy.scanWarningAction
                  && blocked.actions[0].symbol == "lock.open", "the permission guide first, then Scan Again")
        try check(hub(unread, permissions: false).actions == [.scanAgain], "no guide without the permissions state")

        let (both, cleanupBoth) = make(HubEngine(unreadable: ["/Users/alice/Downloads"], unchecked: ["/Users/alice/film"]))
        defer { cleanupBoth() }
        await both.scan()?.value
        try check(hub(both).sentence?.contains("Downloads. film. ") == true, "both gaps are said: \(String(describing: hub(both).sentence))")

        let (unanswered, cleanupUnanswered) = make(HubEngine(unchecked: ["/Users/alice/film"]))
        defer { cleanupUnanswered() }
        await unanswered.scan()?.value
        let project = hub(unanswered)
        try check(project.phase == .flagged(.warning) && project.title == LargeFilesCopy.uncheckedTitle && project.actions == [.scanAgain]
                  && project.sentence == "film. TinySift cannot tell which of their files git has. \(LargeFilesCopy.unreadRest)",
                  "a project git could not answer for is never `No large files found`: \(String(describing: project.sentence))")

        let (busy, cleanupBusy) = make(HubEngine(error: .Busy))
        defer { cleanupBusy() }
        await busy.scan()?.value
        let held = hub(busy)
        try check(held.phase == .idle && held.mark == AppState.Screen.largeFiles.icon && held.title == "Another operation is running"
                  && held.sentence == "Nothing was scanned. Scan again when it finishes." && held.actions == [.scanAgain],
                  "a refused scan keeps today's words on the quiet ring")
        try check(held.phase.value(held.value) == "Another operation is running", "the ring speaks the state, not Idle's \"Not scanned\"")
        await busy.scan(in: downloads)?.value
        try check(hub(busy).title == "Another operation is running" && hub(busy).quiet == LookLargeFilesHubModel.QuietLine(text: "In Downloads"),
                  "a refused folder scan says where it would have looked: \(String(describing: hub(busy).quiet))")

        let detail = "The volume stopped answering while the scan read ~/Documents."
        let (failed, cleanupFailed) = make(HubEngine(error: .Io(detail: detail)))
        defer { cleanupFailed() }
        await failed.scan()?.value
        let broke = hub(failed)
        guard case .failed(let message) = failed.phase else { throw CheckFailure(message: "the I/O error fails the scan") }
        try check(broke.phase == .flagged(.critical) && broke.mark == "exclamationmark.octagon" && broke.title == "The scan couldn’t finish"
                  && broke.sentence == message && broke.actions == [.scanAgain] && !broke.showsFoot,
                  "Failed: the critical mark, core's message as the sentence")
    }

    /// Section 5: two names, then "and N more", so a long list never pushes the actions down.
    private static func unreadableFoldersAreCappedAtTwoNames() throws {
        let one = LookLargeFilesHubModel.unreadable(["/Users/alice/Downloads"])
        let two = LookLargeFilesHubModel.unreadable(["/Users/alice/Downloads", "/Users/alice/Movies"])
        let three = LookLargeFilesHubModel.unreadable(["/Users/alice/Downloads", "/Users/alice/Movies", "/Users/alice/Desktop"])
        let five = LookLargeFilesHubModel.unreadable(["/Users/alice/Downloads", "/Users/alice/Movies", "/Users/alice/Desktop",
                                                      "/Users/alice/Pictures", "/Volumes/T7/Archive"])
        try check(one == "TinySift could not read Downloads.", one)
        try check(two == "TinySift could not read Downloads or Movies.", two)
        try check(three == "TinySift could not read Downloads, Movies and 1 more.", three)
        try check(five == "TinySift could not read Downloads, Movies and 3 more.", five)
    }

    /// LV-L8: the floating notice takes the chips' place; the page under it after every file moved is No large files.
    private static func theFootGivesWayToTheNotice() async throws {
        // A stale list sends the page back to Idle with a notice; a folder's scope stays in Idle's quiet line.
        let stale = FakeLargeFilesEngine()
        await stale.use([installer(0)])
        let (idle, cleanupIdle) = make(stale)
        defer { cleanupIdle() }
        await idle.scan(in: downloads)?.value
        idle.toggle("h-0")
        await stale.refusePreview(.PreviewInvalid(detail: "expired"))
        await idle.requestMove { _, _ in }?.value
        let noticed = hub(idle)
        try check(idle.phase == .idle && LargeFilesToast.of(idle) != nil, "a stale list leaves Idle under a notice")
        try check(noticed.actions == [.start] && !noticed.showsFoot, "the notice takes the chips' place on Idle")
        try check(noticed.quiet?.text == "Downloads · read-only scan", "Idle names the folder the next scan reads: \(String(describing: noticed.quiet))")

        let moving = FakeLargeFilesEngine()
        await moving.use([installer(0)])
        let (moved, cleanupMoved) = make(moving)
        defer { cleanupMoved() }
        await moved.scan()?.value
        moved.toggle("h-0")
        var previewId: String?
        await moved.requestMove { previewId = $1 }?.value
        if let previewId { await moved.finishConfirmation(true, previewId: previewId)?.value }
        let after = hub(moved)
        try check(moved.phase == .found && moved.found.isEmpty && LargeFilesToast.of(moved) != nil, "every file moved, the notice shows")
        try check(after.phase == .done(freed: false) && after.title == "No large files found" && after.actions == [.scanAgain] && !after.showsFoot,
                  "the page under the notice is No large files, without chips")
        try check(after.value == "No large files found", "under the move's notice the ring says no large files, not that nothing was freed")
    }

    /// The buttons' enabled states and the hub's keys, read from the model: a scan waits while another operation holds it (`scanBlocked`),
    /// Stop and the permission guide never wait; ⌘R is the state's scan and nothing while scanning; Escape only while scanning.
    private static func actionsWaitAndKeysFollowTheState() async throws {
        let (free, cleanupFree) = make(HubEngine())
        defer { cleanupFree() }
        let idle = hub(free)
        try check(idle.enabled(.start) && idle.commandR == .start && !idle.escapeStops, "Idle: Start Scan acts, ⌘R starts the scan, no Escape")

        let (held, cleanupHeld) = make(HubEngine(unreadable: [downloads]))
        defer { cleanupHeld() }
        await held.scan()?.value
        let open = hub(held)
        try check(open.enabled(.reviewPermissions) && open.enabled(.scanAgain) && open.commandR == .scanAgain && !open.escapeStops,
                  "finished: Scan Again acts and ⌘R scans again; no Escape")
        held.writeElsewhere = { true }
        let blocked = hub(held)
        try check(blocked.scanBlocked && !blocked.enabled(.scanAgain) && blocked.enabled(.reviewPermissions),
                  "a write elsewhere holds Scan Again (and so its ⌘R), never Review Permissions")
        try check(blocked.commandR == .scanAgain && !blocked.enabled(blocked.commandR ?? .scanAgain), "⌘R waits with the button it stands for")

        let (idleHeld, cleanupIdleHeld) = make(HubEngine())
        defer { cleanupIdleHeld() }
        idleHeld.writeElsewhere = { true }
        let waiting = hub(idleHeld)
        try check(waiting.actions == [.start] && !waiting.enabled(.start) && waiting.commandR == .start && !waiting.enabled(waiting.commandR ?? .start),
                  "a held Idle: Start Scan and its ⌘R wait")

        let (scanning, cleanupScanning) = make(HubEngine(held: true))
        defer { cleanupScanning() }
        let task = scanning.scan()
        let running = hub(scanning)
        try check(running.scanBlocked && running.enabled(.stop), "the scan holds further scans, never its own Stop")
        try check(running.commandR == nil && running.escapeStops, "while scanning ⌘R does nothing and Escape stops")
        scanning.cancel()
        await task?.value
    }

    /// A double-click on Start Scan must not cancel the scan it started: Stop appears where Start Scan was, so a click on it within the
    /// double-click interval of the hub starting the scan is ignored. Escape is not guarded (the view binds it straight to `cancel()`).
    private static func stopIgnoresTheSecondClickOfStartScan() throws {
        let interval = 0.5
        try check(!LookLargeFilesHubModel.takesStopClick(sinceStart: 0, interval: interval), "a click the moment the scan started is ignored")
        try check(!LookLargeFilesHubModel.takesStopClick(sinceStart: 0.3, interval: interval), "a click within the interval is ignored")
        try check(LookLargeFilesHubModel.takesStopClick(sinceStart: interval, interval: interval)
                  && LookLargeFilesHubModel.takesStopClick(sinceStart: 4, interval: interval), "a click after the interval stops the scan")
        try check(LookLargeFilesHubModel.takesStopClick(sinceStart: nil, interval: interval),
                  "a scan the hub did not start (Storage's Find Large Files Here) stops at the first click")
        var stop = StopClickGuard()
        try check(stop.takesStop(at: 10, interval: interval), "a scan the view did not start stops at the first click")
        stop.started(at: 10)
        try check(!stop.takesStop(at: 10.2, interval: interval) && stop.takesStop(at: 10.6, interval: interval),
                  "the view's own scan ignores only the double-click's second click")
    }
}


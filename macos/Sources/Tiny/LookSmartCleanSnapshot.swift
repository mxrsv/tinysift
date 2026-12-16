#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// Scenes for Smart Clean's page in look v2 (task 09; A5, A10, A12):
/// `SmartCleanRefreshPage` drawn by `LookSmartCleanPage` (`-glass` for Liquid Glass), on the busy Mac of `SmartCleanFixture`
/// through a real `CleanState` and the fixture engines, never a real cleanup. Each state, the ticked set at one, five and seven
/// categories (A5), nothing found, the worst case (every category ticked, a prune's `up to`, a 1024 × 640 window), a queued scan and a failed
/// scan's notice. The page beside the mock's 200 pt sidebar; dark only. A scene render, not the running app.
extension Main {
    static let lookSmartCleanScenes: Set<SnapshotScene> = Set(LookSmartCleanShot.all.keys).union([.lookSmartCleanSidebar])

    @MainActor static func renderLookSmartClean(_ scene: SnapshotScene, markers: URL, to url: URL) async throws {
        if scene == .lookSmartCleanSidebar { return try await renderLookSmartCleanSidebar(to: url) }
        guard let shot = LookSmartCleanShot.all[scene] else { throw CocoaError(.fileNoSuchFile) }
        let actions = ActionState(terminate: { _, _ in .alreadyExited }, quitApp: { _ in .alreadyExited }, marker: InFlightMarker(directory: markers))
        var found = shot.state == .empty ? [] : shot.scene(SmartCleanFixture.busy)
        if shot.heldByProcess { found = SmartCleanRefreshScene.withHeldItem(found) }
        let live = CleanCardsLiveEngine(found: found)
        let engine: any CleanEngine = switch shot.state {
        case .cleaning: CleanCardsLiveEngine(runsNamingItems: SmartCleanRefreshScene.namedItems, found: found)
        case .done: SmartCleanRefreshFinishingEngine(inner: live, ending: shot.ending)
        case .doneStopped: SmartCleanRefreshFinishingEngine(inner: live, ending: .stopped)
        case .doneTrash: SmartCleanRefreshFinishingEngine(inner: live, ending: .noAccess)
        case .failed: LookSmartCleanFailingEngine(inner: live)
        default: live
        }
        let clean = CleanState(engine: engine, actions: actions, defaults: cleanDefaults)
        // The free space before the run, and after it: up by the freed bytes and more, or (the Trash scene) barely, so macOS holds part.
        // A run that frees nothing leaves the disk as it was: it reads the same twice.
        let after = shot.ending == .nothingFreed ? LookSmartCleanScene.freeBefore : LookSmartCleanScene.freeAfter
        var readings: [Int64] = shot.state == .doneTrash ? SmartCleanRefreshScene.freeSpaceHeld : [LookSmartCleanScene.freeBefore, after]
        clean.runRecorder.readFreeSpace = { readings.isEmpty ? nil : readings.removeFirst() }
        if shot.state.scans { await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value }
        if shot.state == .doneTrash || shot.trashRebuilt { clean.setTrashesRebuilt(true) }
        if let ticked = shot.ticked { LookSmartCleanScene.tick(ticked, in: clean) }
        // The Finder consent note shows once the ticked Trash has its preview; macOS has refused TinySift's automation of Finder.
        if shot.finderBlocked { await clean.requestPreview()?.value }
        var plan: SmartCleanRefreshRunPlan?
        var began: SmartCleanRefreshResults?
        if shot.state.runs {
            plan = SmartCleanRefreshRunPlan(clean: clean)
            began = SmartCleanRefreshResults.make(clean: clean)
            try await SmartCleanRefreshScene.clean(clean, finishing: shot.state != .cleaning)
        }
        let status: SmartCleanStatus = switch shot.state {
        case .scanning: SmartCleanStatus(mode: .scanning, isWaiting: false, inertReason: "A scan is running")
        case .waiting: SmartCleanStatus(mode: .idle, isWaiting: true)
        default: SmartCleanStatus.of(clean)
        }
        let drawn: SmartCleanRefreshDrawn = shot.state == .scanning
            ? .scanning(startedAt: Date().addingTimeInterval(-SmartCleanRefreshScene.elapsed))
            : .make(.of(clean, status: status, ranHere: true), clean: clean, scanStartedAt: Date(), plan: plan, began: began)
        let tracker = SmartCleanRefreshScene.tracker(checked: shot.longestPlace ? SmartCleanRefreshScene.longestPlace : SmartCleanRefreshScene.checked)
        var column = SmartCleanReviewColumn()
        if shot.state == .review { column.review(shot.reviewing ?? SmartCleanRefreshScene.reviewedCard) }
        if shot.selected, let table = drawn.table { column.reviewSelected(table) }
        let reviewing = column.shown(table: drawn.opensReview, phase: clean.phase, cards: drawn.cards)
        let free = shot.state == .doneTrash ? SmartCleanRefreshScene.freeSpaceHeld.last ?? 0
            : shot.state.runs ? after : LookSmartCleanScene.freeBefore
        let disk = CleanDiskReading(capacity: LookSmartCleanScene.capacity, free: free)
        let page = SmartCleanRefreshPage(drawn: drawn, clean: clean, status: status, actions: SmartCleanActions(), tracker: { tracker },
                                         meter: { clean.runMeter },
                                         manual: [.idle, .scanning].contains(drawn.state) ? [] : SmartCleanManual.lines(clean: clean, xcode: .absent),
                                         reviewing: reviewing, notices: SmartCleanRefreshPageRules.showsNotices(state: drawn.state, clean: clean),
                                         entering: shot.reduceMotion ? drawn.state : nil, disk: disk,
                                         panel: { SmartCleanRefreshReviewPanel(shown: reviewing, table: drawn.table, clean: clean, close: {}) })
        // The held line's Quit: the running apps it names, behind the app's one confirmation; nothing is clicked, so no app is asked to quit.
        let heldQuit = SmartCleanHeldQuit(groups: { LookSmartCleanScene.running(held: shot.heldApps, tools: shot.tools) }, actions: actions)
        var shown = AnyView(page.environment(\.reviewHome, ReviewFixture.home).environment(\.smartCleanHeldQuit, heldQuit)
            .environment(\.cleanReviewPreviewedRow, shot.hoveredRow).environment(\.openKeepPath) { _ in })
        let domain = "tinysift-look-smart-clean-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }
        if shot.finderBlocked {
            let permissions = PermissionsState(defaults: defaults, probes: PermissionProbes(
                fullDiskAccess: { .observed(PermissionCopy.fullDiskObserved("~/Library/Safari")) },
                finderAutomation: { .blocked(PermissionCopy.finderBlocked) }), open: { _ in true })
            await permissions.refresh().value
            shown = AnyView(page.environment(\.permissions, permissions).environment(\.reviewHome, ReviewFixture.home)
                .environment(\.smartCleanHeldQuit, heldQuit))
        }
        // With Reduce Motion the router never says a state entered; these scenes say it did, so the page's own guard is what holds.
        let motion = SmartCleanMotionRead()
        if shot.reduceMotion {
            shown = AnyView(SmartCleanMotionProbe(read: motion) { shown }.environment(\._accessibilityReduceMotion, true)
                .environment(\.playsEntryMotion, true))
        }
        try await render(shown, size: shot.page, to: url)
        if clean.phase == .executing { clean.cancel() }
        let hero = drawn.table.map { LookSmartCleanHero($0) }
        print("Rendered \(scene.rawValue) (\(drawn.state), \(hero.map { "\($0.ticked.count) ticked, \($0.steps.segments.count) segments, " } ?? "")"
              + "a \(Int(shot.drawnWindow.width)) × \(Int(shot.drawnWindow.height)) window beside a \(Int(shot.sidebar)) pt sidebar"
              + "\(motion.reduceMotion == true ? ", Reduce Motion on as the page reads it" : "")) to \(url.path)")
    }
}

extension Main {
    /// UR-S2: Smart Clean's sidebar row with the figures that used to be cut, rounded to fit beside the name in the 200 pt sidebar, and the
    /// exact figure the page keeps, which the name now gives way to.
    @MainActor fileprivate static func renderLookSmartCleanSidebar(to url: URL) async throws {
        let figures: [(bytes: UInt64, mark: CleanSizeMark)] = [(45_250_000_000, .exact), (3_900_000_000, .atLeast), (1_284_900_000_000, .exact),
                                                               (99_480_000_000, .upTo), (600_000_000, .exact),
                                                               (19_400_000_000, .upTo), (1_240_000_000_000, .upTo)]
        let exact = CleanFigure.amount(1_284_900_000_000, mark: .atLeast)
        let view = VStack(alignment: .leading, spacing: Theme.Space.s1) {
            ForEach(Array(figures.enumerated()), id: \.offset) { _, figure in
                row(SmartCleanBand.sidebarFigure(bytes: figure.bytes, mark: figure.mark), selected: figure.bytes == 45_250_000_000)
            }
            Text("The exact figure, if the row drew it").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).padding(.top, Theme.Space.s2)
            row(exact, selected: false)
        }
        .frame(width: SmartCleanRefreshScene.sidebar - Theme.Space.s3 * 2)
        .padding(Theme.Space.s3)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .lookAppearance()
        .lookSurface(.panel)
        try await render(view, size: NSSize(width: SmartCleanRefreshScene.sidebar + Theme.Space.s3 * 2, height: 320), to: url)
        print("Rendered \(SnapshotScene.lookSmartCleanSidebar.rawValue) to \(url.path)")
    }

    @MainActor private static func row(_ words: String, selected: Bool) -> some View {
        SidebarRowFace(glyph: AppState.Screen.smartClean.glyph, title: "Smart Clean", value: nil, mark: .result(words), severity: .normal,
                       selected: selected, tone: Theme.Look.pageTile(.smartClean))
    }
}

struct LookSmartCleanShot {
    enum State: Equatable {
        case idle, waiting, failed, scanning, results, empty, review, cleaning, done, doneStopped, doneTrash

        var scans: Bool { ![.idle, .waiting, .scanning].contains(self) }
        var runs: Bool { [.cleaning, .done, .doneStopped, .doneTrash].contains(self) }
    }

    let state: State
    /// The categories ticked before the page draws, largest first; nil keeps the start selection (SL6).
    var ticked: LookSmartCleanScene.Ticked?
    var window = SmartCleanRefreshScene.reference
    /// The sidebar the page sits beside: the mock's 200 pt, or dragged to its widest.
    var sidebar = SmartCleanRefreshScene.sidebar
    /// Reduce Motion on, with motion played as in the app (scenes otherwise draw still).
    var reduceMotion = false
    /// A running process holds one item of the reviewed group (`SmartCleanRefreshScene.withHeldItem`).
    var heldByProcess = false
    /// Part of App Caches could not be read: its figure, and the band's, are a floor.
    var floor = false
    /// How a finished run ended (a `.done` scene).
    var ending = SmartCleanRefreshFinishingEngine.Ending.complete
    /// The scan is on its longest place name; macOS refuses Finder.
    var longestPlace = false
    var finderBlocked = false
    /// UR-M3: open apps held groups back (Chrome and Slack), and the held line offers Quit.
    var heldApps: [String] = []
    /// The held names that are command-line tools, not apps: run from a terminal, so the Mac's only app behind them is that terminal (no Quit).
    var tools: Set<String> = []
    /// UR-M4: groups macOS refused to read (the busy Mac's Browser Caches and Mail Attachments).
    var refused = false
    /// UR-M2: `Use Trash for rebuilt items` on, so the Review panel's box has no for-good line.
    var trashRebuilt = false
    /// UR-M1: the Review panel's row drawn as hovered, with its `Always keep…` and folder buttons.
    var hoveredRow: String?
    /// A figure of 1,3 TB on one group, for the sidebar and the table's widest column.
    var huge = false
    /// The card a `.review` scene opens; nil opens `SmartCleanRefreshScene.reviewedCard` (App Caches).
    var reviewing: String?
    /// `Review Selected…` opens the modal on every ticked category (RM5).
    var selected = false
    /// A Mac with little to clean: only `fewFound` hold anything, so most groups are listed dimmed with why.
    var few = false

    /// What the `few` Mac's scan finds: App Caches, Package Caches, AI & Automation, Logs and Agent Transcripts.
    private static let fewFound: Set<String> = ["user-caches", "cargo", "npm", "puppeteer", "user-logs", "agent-transcripts"]

    /// The busy Mac's scan with this scene's groups held back, refused or enormous.
    func scene(_ busy: [FfiCleanCategory]) -> [FfiCleanCategory] {
        busy.map { category in
            var category = category
            switch category.id {
            case "browser-caches" where !heldApps.isEmpty || refused:
                category.candidates = []
                category.totalBytes = 0
                if refused { category.unreadable = [FfiUnreadablePath(path: "~/Library/Safari", entries: 4, detail: "Operation not permitted")] }
                else { category.status = .appRunning(app: heldApps[0]) }
            case "browser-profiles" where !heldApps.isEmpty || refused:
                // Gated on the same browsers as Browser Caches, on the same card: held back or left unread with it.
                category.candidates = []
                category.totalBytes = 0
                if !refused { category.status = .appRunning(app: heldApps[0]) }
            case "chat-caches" where heldApps.count > 1:
                category.candidates = []
                category.totalBytes = 0
                category.status = .appRunning(app: heldApps[1])
            case "mail-attachments" where refused:
                category.candidates = []
                category.totalBytes = 0
                category.unreadable = [FfiUnreadablePath(path: "~/Library/Mail", entries: 2, detail: "Operation not permitted")]
            case "ios-simulators" where huge:
                category.candidates = category.candidates.map { var item = $0; item.sizeBytes = 1_284_900_000_000; return item }
                category.totalBytes = 1_284_900_000_000
            default: break
            }
            if few, !Self.fewFound.contains(category.id) {
                category.candidates = []
                category.totalBytes = 0
            }
            // The floor scene: part of App Caches could not be read, so the band, its Clean and the group read as at least (SM1).
            if floor, floorIDs.contains(category.id), !category.candidates.isEmpty { category.candidates[0].unreadableEntries = 3 }
            return category
        }
    }

    private var floorIDs: Set<String> {
        Set(CleanCatalog.smartCards.first { $0.card.id == SmartCleanRefreshScene.reviewedCard }?.card.categoryIDs ?? [])
    }

    /// The window the scene draws: its own, or the 1024 × 640 minimum when the name ends in `-1024`.
    @MainActor var drawnWindow: NSSize { Main.snapshotAtMinimum ? SmartCleanRefreshScene.small : window }
    @MainActor var page: NSSize { NSSize(width: drawnWindow.width - sidebar, height: drawnWindow.height) }

    static let all: [Main.SnapshotScene: Self] = [
        .lookSmartCleanIdle: Self(state: .idle), .lookSmartCleanWaiting: Self(state: .waiting), .lookSmartCleanFailed: Self(state: .failed),
        .lookSmartCleanScanning: Self(state: .scanning), .lookSmartCleanResults: Self(state: .results),
        .lookSmartCleanTicked1: Self(state: .results, ticked: .largest(1)), .lookSmartCleanTicked5: Self(state: .results, ticked: .largest(5)),
        .lookSmartCleanTicked7: Self(state: .results, ticked: .largest(7)), .lookSmartCleanEmpty: Self(state: .empty),
        .lookSmartCleanWorst: Self(state: .results, ticked: .all, window: SmartCleanRefreshScene.small),
        .lookSmartCleanReview: Self(state: .review), .lookSmartCleanCleaning: Self(state: .cleaning), .lookSmartCleanDone: Self(state: .done),
        .lookSmartCleanDoneStopped: Self(state: .doneStopped), .lookSmartCleanDoneTrash: Self(state: .doneTrash),
        // The page × state checklist's gaps (task 16b). Scanning / Worst-case: the longest place name in `Currently checking`, 1024 × 640.
        .lookSmartCleanScanningWorst: Self(state: .scanning, window: SmartCleanRefreshScene.small, longestPlace: true),
        // Results / Permission: the Finder consent note over a ticked Trash.
        .lookSmartCleanResultsFinder: Self(state: .results, ticked: .only("trash"), finderBlocked: true),
        // Cleaning / Worst-case. Cleaning / Empty is not drawn: a group with nothing to free has no tick (`SmartCleanCards.make`), so a
        // run cannot start with nothing ticked.
        .lookSmartCleanCleaningWorst: Self(state: .cleaning, ticked: .all, window: SmartCleanRefreshScene.small),
        // Done / Empty (0 KB freed: everything the scan listed was gone by the run), Worst-case (every cause at 1024 × 640) and Error and
        // Permission (one line per cause, administrator among them).
        .lookSmartCleanDoneEmpty: Self(state: .done, ticked: .all, ending: .nothingFreed),
        .lookSmartCleanDoneWorst: Self(state: .done, ticked: .all, window: SmartCleanRefreshScene.small, ending: .causes),
        .lookSmartCleanDoneFailed: Self(state: .done, ticked: .all, ending: .causes),
        // The Review panel's box with and without the for-good line (UR-M2); a row drawn as hovered (UR-M1). At the 1024 pt window
        // (`smart-clean-review-1024`) the table's columns share what is left (UR-M5).
        .lookSmartCleanReviewTrash: Self(state: .review, trashRebuilt: true),
        .lookSmartCleanReviewKeep: Self(state: .review, hoveredRow: "uc-0"),
        // The held line with its Quit (UR-M3), the groups macOS refused (UR-M4), and a group of 1,3 TB (UR-M5).
        .lookSmartCleanResultsHeld: Self(state: .results, heldApps: ["Google Chrome", "Slack"]),
        // The line names an app and a command-line tool (`cargo`): no Quit, only the sentence and Scan Again.
        .lookSmartCleanResultsHeldTool: Self(state: .results, heldApps: ["Google Chrome", "cargo"], tools: ["cargo"]),
        .lookSmartCleanResultsRefused: Self(state: .results, refused: true),
        .lookSmartCleanResultsHuge: Self(state: .results, huge: true),
        // Clean coverage wave A: the new cards' Review, a transcript with the longest
        // folder Claude Code writes and a project it runs in, toolchains, and Project Output with a `target/deploy` never offered.
        .lookSmartCleanReviewTranscripts: Self(state: .review, reviewing: "agent-transcripts"),
        .lookSmartCleanReviewToolchains: Self(state: .review, reviewing: "tools"),
        .lookSmartCleanReviewOutput: Self(state: .review, reviewing: "out"),
        .lookSmartCleanReviewAgents: Self(state: .review, reviewing: "agent-versions"),
        // The Review modal (RM5, RM7): Package Caches (the tool named first in each row's line, the
        // flat list; `-1024` for 1024 × 640), `Review Selected…` (one head per ticked category).
        .lookSmartCleanReviewPackages: Self(state: .review, reviewing: "pkg"),
        .lookSmartCleanReviewSelected: Self(state: .results, selected: true),
        .lookSmartCleanReviewTrashList: Self(state: .review, reviewing: "trash"),
        // The Review panel beside the sidebar dragged to its widest in a 1024 pt window: the narrowest page the app leaves.
        .lookSmartCleanReviewNarrow: Self(state: .review, window: SmartCleanRefreshScene.small, sidebar: SmartCleanRefreshScene.widestSidebar),
        // A running process (a background helper, not an app to quit) holds one item of App Caches: listed, unticked, its row naming it.
        .lookSmartCleanReviewInUse: Self(state: .review, heldByProcess: true),
        // AI Models' Review panel: Hugging Face and LM Studio rows to tick, an Ollama row listed only (AM2, AM6).
        .lookSmartCleanReviewModels: Self(state: .review, reviewing: "models"),
        // Part of App Caches could not be read, so the band, its Clean and the group read as at least (SM1).
        .lookSmartCleanResultsFloor: Self(state: .results, floor: true),
        // A Mac with little to clean (owner, 2026-12-11): six groups found, the other scanned groups dimmed under them with why, Browser
        // Caches held by an open Chrome among them. `-1024` for the narrow table.
        .lookSmartCleanResultsFew: Self(state: .results, heldApps: ["Google Chrome"], few: true),
        // Reduce Motion on, with motion played as in the app (other scenes draw still): the page's own guard holds it (SC-M06, AC-SC9).
        .lookSmartCleanScanningStill: Self(state: .scanning, reduceMotion: true),
        .lookSmartCleanResultsStill: Self(state: .results, reduceMotion: true),
    ]
}

enum LookSmartCleanScene {
    private static func process(_ pid: UInt32, _ name: String, executable: String) -> FfiProcessInfo {
        FfiProcessInfo(pid: pid, name: name, user: nil, isCurrentUser: true, parentPid: nil, startTime: 1, cpuPercent: 0, cpuMeasured: true,
                       memoryBytes: 1, executablePath: executable, refusal: nil)
    }

    /// The app groups of the sample behind a held line: an app by name with its main executable in its bundle, as the app's list of groups
    /// holds it; a command-line tool (`tools`) is a member of the terminal that started it, outside that terminal's bundle.
    @MainActor static func running(held: [String], tools: Set<String>) -> [AppGroup] {
        var groups: [AppGroup] = []
        for (at, name) in held.enumerated() {
            if tools.contains(name) {
                let terminal = "iTerm2"
                groups.append(AppGroup(id: terminal, name: terminal, bundlePath: "/Applications/\(terminal).app", members: [
                    process(UInt32(100 + at), terminal, executable: "/Applications/\(terminal).app/Contents/MacOS/\(terminal)"),
                    process(UInt32(200 + at), name, executable: "/Users/me/.cargo/bin/\(name)")]))
            } else {
                groups.append(AppGroup(id: name, name: name, bundlePath: "/Applications/\(name).app", members: [
                    process(UInt32(300 + at), name, executable: "/Applications/\(name).app/Contents/MacOS/\(name)")]))
            }
        }
        return groups
    }

    enum Ticked: Equatable {
        case largest(Int)
        case all
        /// Only this card (its id in the page's rows).
        case only(String)
    }

    /// The busy Mac's disk, the same one Overview and Storage draw (`DiskBreakdownSnapshot`: 494.4 GB, 424.9 GB used): 69.5 GB free before a
    /// run and 117.5 GB after it (more than half of what the run frees, so no holds line). One disk across scenes, so the marketing shots agree.
    static let capacity: Int64 = 494_400_000_000
    static let freeBefore: Int64 = 69_500_000_000
    static let freeAfter: Int64 = 117_500_000_000

    /// Clears every tick, then ticks the largest `n` rows (or all), each with its own tick box's click (FG4), as a person would.
    @MainActor static func tick(_ ticked: Ticked, in clean: CleanState) {
        let rows = SmartCleanRefreshResults.make(clean: clean).rows
        for row in rows where row.check != .off { clean.toggle(card: row.id) }
        if case .only(let id) = ticked {
            for row in rows where row.id == id { clean.toggle(card: row.id) }
            return
        }
        let count = if case .largest(let n) = ticked { n } else { rows.count }
        for row in rows.prefix(count) { clean.toggle(card: row.id) }
    }
}

/// The busy Mac's engine whose scan fails, so the page stays on Idle with the error's notice (owner item 24) and `Scan failed`.
private struct LookSmartCleanFailingEngine: CleanEngine {
    let inner: CleanCardsLiveEngine

    func cleanDiscover(_ options: FfiCleanOptions, token: CancellationToken, progress: any ProgressListener) async throws -> FfiDiscovery {
        throw FfiError.Unsupported(detail: "The scan couldn't read the disk")
    }

    func cleanPreview(_ candidateIds: [String], mode: FfiDeleteMode) async throws -> FfiPreview { try await inner.cleanPreview(candidateIds, mode: mode) }
    func cleanProtection() async throws -> FfiProtection { try await inner.cleanProtection() }
    func cleanKeep(_ candidateId: String, expectedRevision: UInt64) async throws -> FfiProtection {
        try await inner.cleanKeep(candidateId, expectedRevision: expectedRevision)
    }
    func cleanUnkeep(_ ruleId: String, expectedRevision: UInt64) async throws -> FfiProtection {
        try await inner.cleanUnkeep(ruleId, expectedRevision: expectedRevision)
    }
    func cleanRemove(_ previewId: String, token: CancellationToken, progress: any ProgressListener) async throws -> FfiRemovalReport {
        try await inner.cleanRemove(previewId, token: token, progress: progress)
    }
}
#endif

#if TINY_SNAPSHOTS
/// What the page read for Reduce Motion, so the scene's line says the setting reached it.
@MainActor private final class SmartCleanMotionRead {
    var reduceMotion: Bool?
}

private struct SmartCleanMotionProbe<Content: View>: View {
    let read: SmartCleanMotionRead
    @ViewBuilder var content: Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View { content.onAppear { read.reduceMotion = reduceMotion } }
}
#endif

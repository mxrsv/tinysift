#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The Smart Clean Result sheet's scenes (spec 2026-12-13-widget-board, track A; D39, D70 to D77, D83, D84) over the board, on the busy Mac
/// of `SmartCleanFixture` through a real `CleanState`, a Clean confirmed at once and the fixture engine that finishes it; nothing is cleaned.
/// Each is a render, not the running app.
/// `board-result`: a run that left four causes and Slack's in-use caches (the render "Sift — Result Sheet — Stayed").
/// `board-result-clean`: the four largest groups cleaned, nothing left behind, the GitHub invite ("— All clean").
/// `board-result-trash`: App Caches alone with rebuilt items going to the Trash, so nothing was freed and what moved leads in white (D76).
/// `board-result-older`: the same run, with the Trash holding things from before it (spec 2026-12-24-empty-trash-step, D5).
/// `board-result-put-back`: `board-result-trash` with its largest item put back (spec 2026-12-25-smart-clean-put-back).
/// `board-put-back`: the list Put Back… opens, on items of its own, before a press; `board-put-back-after`: one of them back, one that stayed
/// because a new one is in its place, one whose app is open and one no longer in the Trash.
/// `board-put-back-many`: the same list with 60 more items, scrolling.
/// `board-put-back-past`: what two past cleans left, run by run, and `board-review-past-cleans`: the Review sheet's line that opens it.
/// `board-result-worst`: every group ticked, every cause, at the window's minimum width.
/// `board-review-after-clean`: the Review sheet after that run, led by what it freed, with Show Result and its one next step (D84, D302).
/// `board-result-stayed-open`: `board-result` with its largest cause's twelve paths open inside its row, one gone since the run, the parts
/// scrolling under a fixed header (D156; render "— Stayed Open").
/// `board-result-low-space`, `-on`, `-off`: `board-result` with the low space offer, turned on, and with macOS showing no notification, the
/// last at the window's minimum width (spec 2026-12-27-low-space-clean, L19).
/// `board-result-unread` (release 0.17 T3): `board-result-clean` after a scan without Full Disk Access, at the window's minimum width.
extension Main {
    static let boardResultScenes: Set<SnapshotScene> = [.boardResult, .boardResultClean, .boardResultTrash, .boardResultOlder, .boardResultWorst,
                                                       .boardReviewAfterClean, .boardResultStayedOpen, .boardResultUnread,
                                                       .boardResultPutBack, .boardPutBack, .boardPutBackAfter, .boardPutBackMany,
                                                       .boardPutBackPast, .boardReviewPastCleans,
                                                       .boardResultLowSpace, .boardResultLowSpaceOn, .boardResultLowSpaceOff]

    @MainActor static func renderBoardResult(_ scene: SnapshotScene, markers: URL, to url: URL) async throws {
        let worst = scene == .boardResultWorst || scene == .boardResultUnread || scene == .boardResultLowSpaceOff
        let ending: SmartCleanRefreshFinishingEngine.Ending = switch scene {
        case .boardResultClean, .boardResultTrash, .boardResultOlder, .boardResultUnread: .complete
        case .boardResultPutBack, .boardPutBack, .boardPutBackAfter, .boardPutBackMany, .boardPutBackPast: .complete
        default: .causes
        }
        let lists: Set<SnapshotScene> = [.boardPutBack, .boardPutBackAfter, .boardPutBackMany, .boardPutBackPast]
        let movesOnly = scene == .boardResultTrash || scene == .boardResultOlder || scene == .boardResultPutBack || lists.contains(scene)
        let actions = ActionState(terminate: { _, _ in .alreadyExited }, quitApp: { _ in .alreadyExited }, marker: InFlightMarker(directory: markers))
        let engine = SmartCleanRefreshFinishingEngine(inner: CleanCardsLiveEngine(found: scene == .boardResultUnread ? BoardFixture.unread : SmartCleanFixture.busy), ending: ending)
        let clean = CleanState(engine: engine, actions: actions, defaults: cleanDefaults, now: { BoardFixture.now })
        // The free space before the run and after it, as Smart Clean's Done scenes read it; nothing freed leaves it as it was.
        let after = movesOnly ? LookSmartCleanScene.freeBefore : LookSmartCleanScene.freeAfter
        var readings: [Int64] = [LookSmartCleanScene.freeBefore, after]
        clean.runRecorder.readFreeSpace = { readings.isEmpty ? nil : readings.removeFirst() }
        clean.readsContainers = { true }
        await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        if movesOnly { clean.setTrashesRebuilt(true) }
        switch scene {
        case .boardResultWorst: LookSmartCleanScene.tick(.all, in: clean)
        case .boardResultClean, .boardResultUnread: LookSmartCleanScene.tick(.largest(4), in: clean)
        // App Caches alone, its rebuilt items to the Trash: the run frees nothing.
        case .boardResultTrash, .boardResultOlder, .boardResultPutBack, .boardPutBack, .boardPutBackAfter, .boardPutBackMany, .boardPutBackPast:
            LookSmartCleanScene.tick(.only("user-caches"), in: clean)
        default: break
        }
        // The Review sheet's Clean, its confirmation answered Yes at once (the dialog needs a window), under Smart Clean's hooks.
        BoardReviewClean.request(clean: clean, busy: false, present: { _, _, _, decide in decide(true) })
        for _ in 0..<300 where clean.report == nil || clean.phase == .executing { try await Task.sleep(for: .milliseconds(20)) }
        guard let done = SmartCleanRefreshDone.make(clean: clean) else { throw CocoaError(.fileNoSuchFile) }
        let free = LookSmartCleanFreeSpace(before: LookSmartCleanScene.freeBefore, now: after, capacity: LookSmartCleanScene.capacity)
        let older: FfiTrashOlder? = switch scene {
        case .boardResultOlder: FfiTrashOlder(items: 6, bytes: 2_700_000_000, incomplete: false)
        // Without Full Disk Access the Trash cannot be read either.
        case .boardResultUnread: FfiTrashOlder(items: 0, bytes: 0, incomplete: true)
        default: nil
        }
        var result = BoardResult.make(done: done, freeSpace: free, left: BoardResult.left(clean: clean), unread: BoardResult.unread(clean: clean),
                                      finishedAt: clean.runRecorder.current?.finishedAt, now: BoardFixture.now, home: ReviewFixture.home,
                                      trashOlder: older,
                                      putBack: scene == .boardResultPutBack ? clean.report.map(largestBack) : nil)
        // The fixture run leaves one path per cause; the opened cause here held twelve caches, which add up to its figure, and one of
        // them is gone since the run.
        if scene == .boardResultStayedOpen, let first = result.stayed.first {
            result.stayed[0].items = stayedPaths(adding: first.items.reduce(UInt64(0)) { $0 + $1.bytes })
        }
        // The board behind follows the same run: the disk's free space after it, and CLEAN's groups as the scan lists them now.
        var board = BoardFixture.busy()
        // The Trash tile holds what the run moved and what was there before it, less what went back, as the Smart Clean tile says.
        let back = scene == .boardResultPutBack ? clean.report.map(largestBack)?.putBackBytes ?? 0 : 0
        let held = TrashTileState.Phase.holds(bytes: (clean.report?.bytesMovedToTrash ?? 0) + (older?.bytes ?? 0) - back,
                                              items: UInt64(clean.report?.movedCount ?? 0) + (older?.items ?? 0) - (back > 0 ? 1 : 0), mark: .exact)
        var freed = BoardFreed.of(clean)
        if let moved = freed?.moved { freed?.moved = moved - min(back, moved) }
        board.system = BoardFixture.system(free: Double(after) / 1_000_000_000, trash: scene == .boardResultUnread ? .needsAccess : held)
        let source = OverviewCleanLists.source(clean: clean, now: BoardFixture.now)
        board.clean = BoardClean(phase: source.phase, cards: source.cards, lastScan: clean.lastScan, pills: BoardFixture.pills,
                                 cleanable: true, freed: freed, now: BoardFixture.now)
        // A star invite never asked before, with no `gh`: the words a first result shows.
        let domain = "tinysift-snapshot-board-result-" + UUID().uuidString
        let starDefaults = UserDefaults(suiteName: domain)!
        defer { starDefaults.removePersistentDomain(forName: domain) }
        let star = GitHubStar(tool: nil, run: { _, _ in false }, openPage: {}, defaults: starDefaults)
        let lowSpace: LowSpaceInviteRow? = switch scene {
        case .boardResultLowSpace: .ask(levelGB: AppSettings.lowSpaceLevel.standard)
        case .boardResultLowSpaceOn: .on(levelGB: AppSettings.lowSpaceLevel.standard)
        case .boardResultLowSpaceOff: .turnedOff
        default: nil
        }
        let sheet: AnyView = if scene == .boardReviewAfterClean || scene == .boardReviewPastCleans {
            AnyView(BoardSheetFrame(close: {}) {
                BoardReviewSheetView(review: BoardReview.make(clean: clean, busy: false, now: BoardFixture.now, xcode: .absent),
                                     cleaned: BoardReviewCleaned(result),
                                     pastCleans: scene == .boardReviewPastCleans ? PastCleans.make(pastRuns) : nil)
            })
        } else if lists.contains(scene) {
            AnyView(BoardSheetFrame(close: {}, hugsContent: true) {
                BoardPutBackSheetView(sheet: scene == .boardPutBackPast ? BoardPutBack.make(past: pastRuns, kept: [:], now: BoardFixture.now, home: ReviewFixture.home)
                                        : putBackList(after: scene == .boardPutBackAfter, more: scene == .boardPutBackMany ? 60 : 0),
                                      trail: [BoardCrumbStep(name: scene == .boardPutBackPast ? BoardReview.title : BoardResult.completeTitle, steps: 1)])
            })
        } else {
            // `board-result-stayed-open`: the largest cause opened inside its row, as a click on its disclosure leaves it (D156).
            AnyView(BoardSheetFrame(close: {}, hugsContent: true) {
                BoardResultSheetView(result: result, star: star, lowSpace: lowSpace, access: scene == .boardResultUnread ? .blocked : .unknown,
                                     opening: scene == .boardResultStayedOpen ? Set(result.stayed.prefix(1).map(\.id)) : [],
                                     exists: { !$0.hasSuffix(goneName) })
            })
        }
        let size = worst ? NSSize(width: WindowLayout.minimumWidth, height: BoardLayout.height(rows: 5))
            : NSSize(width: BoardLayout.defaultWindow.width, height: BoardLayout.defaultWindow.height)
        try await renderInTitledWindow(
            BoardView(content: board, openSearch: {})
                .overlay { sheet }
                .ignoresSafeArea(.container, edges: .top).environment(\.colorScheme, .dark),
            size: size, to: url, pageScrolls: scene == .boardReviewAfterClean || scene == .boardReviewPastCleans)
        print("Rendered \(scene.rawValue) (\(result.spokenFigures); \(result.stayed.count) stayed; left \(result.left?.line ?? "nothing")) to \(url.path)")
    }

    /// The run's moves with the largest one put back.
    private static func largestBack(_ report: FfiRemovalReport) -> SmartCleanPutBack {
        let moved = report.results.filter { $0.outcome == .movedToTrash }
        let largest = moved.map(\.sizeBytes).max()
        return SmartCleanPutBack.make(FfiPutBackRun(runId: "b1", at: 0, items: moved.map {
            FfiPutBackItem(itemId: $0.candidateId, categoryId: $0.categoryId, path: $0.path, sizeBytes: $0.sizeBytes,
                           state: $0.sizeBytes == largest ? .putBack : .inTrash)
        }))
    }

    /// Two cleans of the last week, six items.
    private static var pastRuns: [FfiPutBackRun] {
        func run(_ id: String, daysAgo: Double, _ items: [(String, UInt64)]) -> FfiPutBackRun {
            FfiPutBackRun(runId: id, at: UInt64(BoardFixture.now.timeIntervalSince1970 - daysAgo * 86_400), items: items.map { path, bytes in
                FfiPutBackItem(itemId: path, categoryId: "user-caches", path: "\(ReviewFixture.home)/\(path)", sizeBytes: bytes, state: .inTrash)
            })
        }
        return [run("b2", daysAgo: 0, [(".lmstudio/models/Qwen3-8B-GGUF", 3_100_000_000), ("Downloads/Brand video raw.mov", 1_300_000_000),
                                       ("Library/Caches/com.northlight.render", 620_000_000),
                                       ("Library/Developer/Xcode/Archives/Orbit 12-03-2026.xcarchive", 180_000_000)]),
                run("b1", daysAgo: 6, [("Downloads/Demo recording.mov", 1_500_000_000), ("Library/Caches/com.papertrail.sync", 300_000_000)])]
    }

    /// Five items a run moved and `more` small ones, as its list shows them before and after the presses.
    private static func putBackList(after: Bool, more: Int) -> BoardPutBack {
        var items: [(String, UInt64, FfiPutBackState)] = [
            (".lmstudio/models/Qwen3-8B-GGUF", 3_100_000_000, .inTrash), ("Downloads/Brand video raw.mov", 1_300_000_000, .putBack),
            ("Library/Caches/com.northlight.render", 620_000_000, .inTrash), ("Library/Caches/com.tinyspeck.slackmacgap", 240_000_000, .inTrash),
            ("Library/Developer/Xcode/Archives/Orbit 12-03-2026.xcarchive", 180_000_000, .gone),
        ]
        items += (0..<more).map { ("Downloads/Scan \($0 + 1).pdf", UInt64(120 - $0) * 1_000_000, .inTrash) }
        let run = FfiPutBackRun(runId: "b1", at: 0, items: items.map { path, bytes, state in
            FfiPutBackItem(itemId: path, categoryId: "user-caches", path: "\(ReviewFixture.home)/\(path)", sizeBytes: bytes, state: after ? state : .inTrash)
        })
        let kept: [String: FfiPutBackOutcome] = [items[2].0: .originalExists, items[3].0: .appRunning(app: "Slack")]
        return BoardPutBack.make(run: run, kept: after ? kept : [:], deleted: CleanCopy.bytes(12_400_000_000), home: ReviewFixture.home)
    }

    /// The scene's one path gone since the run.
    private static let goneName = "com.apple.Safari.SafeBrowsing"

    /// Twelve caches under the fixture's home, largest first, whose sizes add up to `total`.
    private static func stayedPaths(adding total: UInt64) -> [BoardResult.StayedItem] {
        let names = ["Google", "com.spotify.client", "com.tinyspeck.slackmacgap", "Homebrew", "com.microsoft.VSCode", goneName,
                     "com.figma.Desktop", "JetBrains", "com.apple.Music", "Yarn", "pip", "com.docker.docker"]
        let weights: [UInt64] = (1...UInt64(names.count)).reversed().map { $0 * $0 }
        let sum = weights.reduce(0, +)
        var left = total
        return names.enumerated().map { index, name in
            let bytes = index == names.count - 1 ? left : total / sum * weights[index]
            left -= bytes
            return BoardResult.StayedItem(id: index, path: "\(ReviewFixture.home)/Library/Caches/\(name)", name: name, folder: "~/Library/Caches",
                                          bytes: bytes, size: CleanCopy.bytes(bytes))
        }
    }
}
#endif

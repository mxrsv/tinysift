#if TINY_SNAPSHOTS
import AppKit
import os
import SwiftUI
import TinyEngine

/// Scenes for Smart Clean's new page (plan tasks 04 to 09): `SmartCleanRefreshPage` in each
/// state, drawn by the state views, on the busy Mac of `SmartCleanFixture` through a real `CleanState`. The page is rendered at its size in
/// the mock's windows (1024 × 640, 1180 × 760, 1440 × 850, SC-U81): the window less the mock's 200 pt sidebar, or less the widest sidebar
/// for the narrow Review scene. Dark only (NL-U66). A scene render, not the running app.
extension Main {
    static let smartCleanRefreshScenes: Set<SnapshotScene> = Set(SmartCleanRefreshShot.all.keys)

    @MainActor static func renderSmartCleanRefresh(_ scene: SnapshotScene, markers: URL, to url: URL) async throws {
        guard let shot = SmartCleanRefreshShot.all[scene] else { throw CocoaError(.fileNoSuchFile) }
        let actions = ActionState(terminate: { _, _ in .alreadyExited }, quitApp: { _ in .alreadyExited }, marker: InFlightMarker(directory: markers))
        var found = SmartCleanFixture.busy
        // The floor scene: part of App Caches could not be read, so the band, its Clean and the group read as at least (SM1).
        if shot.floor {
            let ids = Set(CleanCatalog.smartCards.first { $0.card.id == SmartCleanRefreshScene.reviewedCard }?.card.categoryIDs ?? [])
            found = found.map { category in
                var held = category
                if ids.contains(held.id), !held.candidates.isEmpty { held.candidates[0].unreadableEntries = 3 }
                return held
            }
        }
        if shot.heldByProcess { found = SmartCleanRefreshScene.withHeldItem(found) }
        let engine: any CleanEngine = switch shot.state {
        case .cleaning: CleanCardsLiveEngine(runsNamingItems: SmartCleanRefreshScene.namedItems, found: found)
        case .doneStopped: SmartCleanRefreshFinishingEngine(inner: CleanCardsLiveEngine(found: found), ending: .stopped)
        case .doneTrash: SmartCleanRefreshFinishingEngine(inner: CleanCardsLiveEngine(found: found), ending: .noAccess)
        case .done: SmartCleanRefreshFinishingEngine(inner: CleanCardsLiveEngine(found: found))
        case .idle, .scanning, .results, .review, .reviewSelected: CleanCardsLiveEngine(found: found)
        }
        let clean = CleanState(engine: engine, actions: actions, defaults: cleanDefaults)
        var plan: SmartCleanRefreshRunPlan?
        var began: SmartCleanRefreshResults?
        if shot.state != .idle, shot.state != .scanning {
            await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value
        }
        // The Settings switch that moves rebuilt items to the Trash (OC1): Done names what moved there, with Empty Trash (SC-F71).
        if shot.state == .doneTrash { clean.setTrashesRebuilt(true) }
        // No scene reads this Mac's disk: only the Trash scene's readings say macOS kept part of the space (HC2, SC-F70).
        var freeSpace: [Int64] = shot.state == .doneTrash ? SmartCleanRefreshScene.freeSpaceHeld : []
        clean.runRecorder.readFreeSpace = { freeSpace.isEmpty ? nil : freeSpace.removeFirst() }
        if shot.state.runs {
            // As the page does when Clean is confirmed: the plan and the table are read before the run, then the band's selection is cleaned.
            plan = SmartCleanRefreshRunPlan(clean: clean)
            began = SmartCleanRefreshResults.make(clean: clean)
            try await SmartCleanRefreshScene.clean(clean, finishing: shot.state != .cleaning)
        }
        // The longest labels (AC-SC8): Docker's prune ticked too, so the band, its Clean and Docker's row carry `up to`; on Done, after the run.
        if shot.longest { clean.toggle(card: SmartCleanRefreshScene.longestCard) }
        let scanning = shot.state == .scanning
        let status = scanning ? SmartCleanStatus(mode: .scanning, isWaiting: false, inertReason: "A scan is running") : SmartCleanStatus.of(clean)
        let drawn: SmartCleanRefreshDrawn = scanning
            ? .scanning(startedAt: Date().addingTimeInterval(-SmartCleanRefreshScene.elapsed))
            : .make(.of(clean, status: status, ranHere: true), clean: clean, scanStartedAt: Date(), plan: plan, began: began)
        let tracker = SmartCleanRefreshScene.tracker()
        // Review on App Caches, as the mock; `Review Selected…` on the groups the busy Mac starts with ticked (SC-F40).
        var column = SmartCleanReviewColumn()
        if shot.state == .review { column.review(shot.reviewed) }
        if shot.state == .reviewSelected, let table = drawn.table { column.reviewSelected(table) }
        let reviewing = column.shown(table: drawn.opensReview, phase: clean.phase, cards: drawn.cards)
        // With Reduce Motion the router never says a state entered; the Results scene says it did, so the page's own guard is what holds.
        let page = SmartCleanRefreshPage(drawn: drawn, clean: clean, status: status, actions: SmartCleanActions(), tracker: { tracker },
                                         meter: { clean.runMeter }, manual: SmartCleanManual.lines(clean: clean, xcode: .absent), reviewing: reviewing,
                                         entering: shot.reduceMotion ? drawn.state : nil,
                                         panel: { SmartCleanRefreshReviewPanel(shown: reviewing, table: drawn.table, clean: clean, close: {}) })
        let motion = SmartCleanRefreshMotionRead()
        let view = SmartCleanRefreshMotionProbe(read: motion) { page.environment(\.reviewHome, ReviewFixture.home) }
        try await render(shot.reduceMotion ? AnyView(view.environment(\._accessibilityReduceMotion, true).environment(\.playsEntryMotion, true))
                                           : AnyView(view),
                         size: shot.page, to: url)
        if clean.phase == .executing { clean.cancel() }
        let still = motion.reduceMotion == true ? ", Reduce Motion on as the page reads it" : ""
        print("Rendered \(scene.rawValue) (\(drawn.state), the page of a \(Int(shot.window.width)) × \(Int(shot.window.height)) window beside a "
              + "\(Int(shot.sidebar)) pt sidebar\(still)) to \(url.path)")
    }
}

/// What a scene draws: the page's state, the window and the sidebar it sits beside, and whether Reduce Motion is on (SC-M06, AC-SC9).
private struct SmartCleanRefreshShot {
    enum State: Equatable {
        case idle, scanning, results, review, reviewSelected, cleaning, done, doneStopped, doneTrash

        /// The band's Clean is confirmed and run before the page is drawn.
        var runs: Bool { [.cleaning, .done, .doneStopped, .doneTrash].contains(self) }
    }

    let state: State
    var window = SmartCleanRefreshScene.reference
    var sidebar = SmartCleanRefreshScene.sidebar
    /// Reduce Motion on, with motion played as in the app (scenes otherwise draw still).
    var reduceMotion = false
    /// A running process holds one item of the reviewed group (`SmartCleanRefreshScene.withHeldItem`).
    var heldByProcess = false
    /// The group the review state opens.
    var reviewed = SmartCleanRefreshScene.reviewedCard
    /// Part of one group could not be read: its figure, and the band's, are a floor.
    var floor = false

    /// The page beside the sidebar.
    var page: NSSize { NSSize(width: window.width - sidebar, height: window.height) }
    /// The size scenes carry the longest labels (AC-SC8) wherever the band offers Clean; the run's figures stay the reference's.
    var longest: Bool { window != SmartCleanRefreshScene.reference && state != .cleaning }

    private typealias Scene = SmartCleanRefreshScene

    static let all: [Main.SnapshotScene: Self] = [
        .smartCleanRefreshIdle: Self(state: .idle), .smartCleanRefreshIdleSmall: Self(state: .idle, window: Scene.small),
        .smartCleanRefreshIdleLarge: Self(state: .idle, window: Scene.large),
        .smartCleanRefreshScanning: Self(state: .scanning), .smartCleanRefreshScanningSmall: Self(state: .scanning, window: Scene.small),
        .smartCleanRefreshScanningLarge: Self(state: .scanning, window: Scene.large),
        .smartCleanRefreshResults: Self(state: .results), .smartCleanRefreshResultsSmall: Self(state: .results, window: Scene.small),
        .smartCleanRefreshResultsLarge: Self(state: .results, window: Scene.large),
        .smartCleanRefreshReview: Self(state: .review), .smartCleanRefreshReviewSmall: Self(state: .review, window: Scene.small),
        .smartCleanRefreshReviewLarge: Self(state: .review, window: Scene.large),
        .smartCleanRefreshReviewNarrow: Self(state: .review, window: Scene.small, sidebar: Scene.widestSidebar),
        .smartCleanRefreshReviewInUse: Self(state: .review, heldByProcess: true),
        // AI Models' Review panel: Hugging Face and LM Studio rows to tick, an Ollama row listed only (AM2, AM6).
        .smartCleanRefreshReviewModels: Self(state: .review, reviewed: "models"),
        .smartCleanRefreshReviewSelected: Self(state: .reviewSelected),
        .smartCleanRefreshReviewSelectedSmall: Self(state: .reviewSelected, window: Scene.small),
        .smartCleanRefreshReviewSelectedLarge: Self(state: .reviewSelected, window: Scene.large),
        .smartCleanRefreshCleaning: Self(state: .cleaning), .smartCleanRefreshCleaningSmall: Self(state: .cleaning, window: Scene.small),
        .smartCleanRefreshCleaningLarge: Self(state: .cleaning, window: Scene.large),
        .smartCleanRefreshDone: Self(state: .done), .smartCleanRefreshDoneSmall: Self(state: .done, window: Scene.small),
        .smartCleanRefreshDoneLarge: Self(state: .done, window: Scene.large),
        .smartCleanRefreshDoneStopped: Self(state: .doneStopped), .smartCleanRefreshDoneStoppedSmall: Self(state: .doneStopped, window: Scene.small),
        .smartCleanRefreshDoneStoppedLarge: Self(state: .doneStopped, window: Scene.large),
        .smartCleanRefreshDoneTrash: Self(state: .doneTrash), .smartCleanRefreshDoneTrashSmall: Self(state: .doneTrash, window: Scene.small),
        .smartCleanRefreshDoneTrashLarge: Self(state: .doneTrash, window: Scene.large),
        .smartCleanRefreshScanningStill: Self(state: .scanning, reduceMotion: true), .smartCleanRefreshResultsStill: Self(state: .results, reduceMotion: true),
        .smartCleanRefreshResultsFloor: Self(state: .results, floor: true),
    ]
}

/// What the page read for Reduce Motion, so the scene's line says the setting reached it.
@MainActor private final class SmartCleanRefreshMotionRead {
    var reduceMotion: Bool?
}

private struct SmartCleanRefreshMotionProbe<Content: View>: View {
    let read: SmartCleanRefreshMotionRead
    @ViewBuilder var content: Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View { content.onAppear { read.reduceMotion = reduceMotion } }
}

/// The scenes' sizes and fixtures.
enum SmartCleanRefreshScene {
    /// The mock's sidebar: a scene draws the page that sits beside it.
    static let sidebar: CGFloat = 200
    /// The sidebar dragged to its widest: the narrowest page a 1024 pt window leaves.
    static let widestSidebar: CGFloat = 320
    static let reference = NSSize(width: 1180, height: 760)
    static let small = NSSize(width: 1024, height: 640)
    static let large = NSSize(width: 1440, height: 850)
    /// The mock's still frame: 27 of 43 places checked, 29 s in.
    static let checked = 27
    static let elapsed: TimeInterval = 29
    /// The group whose Review panel the review scene opens: App Caches, as the mock.
    static let reviewedCard = "user-caches"
    /// The item of the reviewed group a process holds in the in-use scene, and that process: a background helper, not an app to quit.
    static let heldItem = "uc-1"
    static let heldBy = "figma_agent"
    /// Ticked too in the size scenes: a prune, so its `up to` lengthens the band and its Clean.
    static let longestCard = "docker"
    /// A held run names this many items, then waits for Stop (`CleanCardsLiveEngine`).
    static let namedItems = 6
    /// Free space before and after the run: up 100 MB for gigabytes freed, so macOS still holds part of it.
    static let freeSpaceHeld: [Int64] = [100_000_000_000, 100_100_000_000]

    /// `found` as a scan reports it while `heldBy` holds `heldItem`: the item is listed, unticked, and its row names the process.
    static func withHeldItem(_ found: [FfiCleanCategory]) -> [FfiCleanCategory] {
        found.map { category in
            var category = category
            category.candidates = category.candidates.map { candidate in
                var candidate = candidate
                if candidate.id == heldItem { candidate.inUseBy = heldBy }
                return candidate
            }
            return category
        }
    }

    /// The place whose plain name is the longest: the scan sits on it for the worst-case `Currently checking`.
    static var longestPlace: Int {
        let ids = SmartCleanPlaces.scanIDs
        return ids.indices.max { CleanCatalog.displayName(of: ids[$0], engineLabel: ids[$0]).count < CleanCatalog.displayName(of: ids[$1], engineLabel: ids[$1]).count } ?? checked
    }

    /// A scan `checked` places into `SmartCleanPlaces.scanIDs`, the next one under way, `Found` what the busy Mac holds in the places
    /// checked; core's updates as it sends them (each names the place it starts and the one it finished).
    @MainActor static func tracker(checked: Int = checked) -> SmartCleanScanTracker {
        let ids = SmartCleanPlaces.scanIDs
        let sizes = Dictionary(SmartCleanFixture.busy.map { ($0.id, $0.candidates.reduce(UInt64(0)) { $0 + $1.sizeBytes }) },
                               uniquingKeysWith: { first, _ in first })
        var tracker = SmartCleanScanTracker()
        var found: UInt64 = 0
        for index in 0...min(checked, ids.count - 1) {
            let finished = index > 0 ? ids[index - 1] : nil
            found += finished.flatMap { sizes[$0] } ?? 0
            tracker.observe(FfiProgress(operation: "scan", completed: UInt64(index), total: UInt64(ids.count),
                                        message: CleanCatalog.displayName(of: ids[index], engineLabel: ids[index]), foundBytes: found,
                                        category: finished, currentCategory: ids[index]))
        }
        return tracker
    }

    /// The band's Clean, its confirmation answered Yes at once (the dialog needs a window), as `CleanFlowScreen` runs it. A held run is
    /// caught once its level has reached what the engine reported; a finishing one once its report is in.
    @MainActor static func clean(_ clean: CleanState, finishing: Bool) async throws {
        var operations = CleanCardsOperations(clean: clean, navigation: CleanCardsNavigation(), screen: .cachesLogs,
                                              hooks: CleanRowsHooks())
        operations.screenScoped = false
        operations.showConfirmation = { _, _, _, decide in decide(true) }
        let selection = SmartCleanCards.make(clean: clean, basis: clean.cachedHeadroomBasis).selection
        operations.requestClean(SmartCleanRefreshConfirmation.scope(removal: selection, clean: clean), rowID: nil, busy: false)
        if finishing {
            for _ in 0..<300 where clean.report == nil || clean.phase == .executing { try await Task.sleep(for: .milliseconds(20)) }
        } else {
            for _ in 0..<300 where clean.phase != .executing || (clean.runMeter?.processedBytes ?? 0) == 0 {
                try await Task.sleep(for: .milliseconds(20))
            }
            // Past the pace (1.2 s), as the round button's scene waits.
            try await Task.sleep(for: .milliseconds(1500))
        }
    }
}

/// `CleanCardsLiveEngine`'s Mac, with a run that finishes: every item deleted for its size (or moved to the Trash where the preview says
/// so), except what Slack holds open, so Done shows `<size> in use by Slack` (HC4). `stopped`: the person's Stop after half the items, the
/// rest not attempted (SC-F61). `noAccess`: User logs could not be read without Full Disk Access, a cause Done names on its own line (HC4).
/// It never touches a file.
struct SmartCleanRefreshFinishingEngine: CleanEngine {
    /// `causes`: one line per cause, each from its own category: an administrator, Full Disk Access, macOS's protection and a change since
    /// the scan, besides the one app that holds its files. `nothingFreed`: every item already gone when the run reached it, so no byte is freed.
    enum Ending { case complete, stopped, noAccess, causes, nothingFreed }

    let inner: CleanCardsLiveEngine
    var ending = Ending.complete
    private let lastPreview = OSAllocatedUnfairLock<FfiPreview?>(initialState: nil)
    private static let heldCategory = "chat-caches"
    private static let heldBy = "Slack"
    private static let deniedCategory = "user-logs"
    private static let causes: [String: FfiFailureCause] = [
        "user-logs": .needsAdministrator, "browser-caches": .noPermission, "android-sdk": .protectedByMacos, "vscode": .changedSinceScan,
    ]

    init(inner: CleanCardsLiveEngine, ending: Ending = .complete) {
        self.inner = inner
        self.ending = ending
    }

    func cleanDiscover(_ options: FfiCleanOptions, token: CancellationToken, progress: any ProgressListener) async throws -> FfiDiscovery {
        try await inner.cleanDiscover(options, token: token, progress: progress)
    }

    func cleanPreview(_ candidateIds: [String], mode: FfiDeleteMode) async throws -> FfiPreview {
        let preview = try await inner.cleanPreview(candidateIds, mode: mode)
        lastPreview.withLock { $0 = preview }
        return preview
    }

    func cleanProtection() async throws -> FfiProtection { try await inner.cleanProtection() }

    func cleanKeep(_ candidateId: String, expectedRevision: UInt64) async throws -> FfiProtection {
        try await inner.cleanKeep(candidateId, expectedRevision: expectedRevision)
    }

    func cleanUnkeep(_ ruleId: String, expectedRevision: UInt64) async throws -> FfiProtection {
        try await inner.cleanUnkeep(ruleId, expectedRevision: expectedRevision)
    }

    func cleanRemove(_ previewId: String, token: CancellationToken, progress: any ProgressListener) async throws -> FfiRemovalReport {
        guard let preview = lastPreview.withLock({ $0 }) else { throw FfiError.Unsupported(detail: "no preview to run") }
        let reached = ending == .stopped ? preview.items.count / 2 : preview.items.count
        let results = preview.items.enumerated().map { index, item in
            let result = { (outcome: FfiRemovalOutcome, extent: FfiRemovalExtent?, freed: UInt64, left: UInt64, cause: FfiFailureCause?) in
                FfiRemovalResult(candidateId: item.candidateId, categoryId: item.categoryId, path: item.path, sizeBytes: item.sizeBytes,
                                 outcome: outcome, extent: extent, bytesFreed: freed, bytesLeft: left, cause: cause)
            }
            if index >= reached { return result(.notAttempted, nil, 0, 0, nil) }
            if item.categoryId == Self.heldCategory { return result(.skipped(reason: .appRunning, detail: Self.heldBy), .notRemoved, 0, 0, .inUse) }
            if ending == .noAccess, item.categoryId == Self.deniedCategory {
                return result(.failed(reason: .deleteFailed, detail: "Operation not permitted", sourceStillPresent: true), .notRemoved, 0, item.sizeBytes,
                              .noPermission)
            }
            if ending == .causes, let cause = Self.causes[item.categoryId] {
                return result(.failed(reason: .deleteFailed, detail: "Operation not permitted", sourceStillPresent: true), .notRemoved, 0, item.sizeBytes,
                              cause)
            }
            if ending == .nothingFreed { return result(.skipped(reason: .missing, detail: ""), nil, 0, 0, nil) }
            return item.permanent ? result(.deleted, .removed, item.sizeBytes, 0, nil) : result(.movedToTrash, .movedToTrash, 0, 0, nil)
        }
        func count(_ keep: (FfiRemovalOutcome) -> Bool) -> UInt64 { UInt64(results.filter { keep($0.outcome) }.count) }
        let moved = results.filter { $0.outcome == .movedToTrash }
        return FfiRemovalReport(results: results, bytesSelected: preview.bytesSelected, bytesFreed: results.reduce(UInt64(0)) { $0 + $1.bytesFreed },
                                bytesFreedIsUpperBound: false, bytesMovedToTrash: moved.reduce(UInt64(0)) { $0 + $1.sizeBytes },
                                deletedCount: count { $0 == .deleted }, movedCount: UInt64(moved.count),
                                failedCount: count { if case .failed = $0 { true } else { false } },
                                skippedCount: count { if case .skipped = $0 { true } else { false } },
                                notAttemptedCount: count { $0 == .notAttempted }, stopped: ending == .stopped ? .cancelled : nil, bytesRequested: 0,
                                authenticationCancelled: false)
    }
}
#endif

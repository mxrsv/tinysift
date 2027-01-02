#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The Smart Clean Review sheet's scenes (spec 2026-12-13-widget-board, D28 to D30, D55) over the board, on the busy Mac of
/// `SmartCleanFixture` through a real `CleanState` and the fixture engine; nothing is cleaned. Each is a render, not the running app.
/// `board-review`: this session's scan with the ticks it starts with, the every-group tick box in the
/// footer's split and Clean. `board-review-kept`: after a relaunch, the last scan's figures from 2 days ago with no ticks and Scan Again. `board-review-worst`:
/// the owner's Mac with an open app holding a group back, what TinySift cannot remove, and every group ticked, at the window's minimum
/// width. `board-empty-trash`: the Trash alone ticked and Clean pressed: "Empty the Trash?" over the sheet (D28); the dialog is its own
/// window in the app, so the scene draws its card over the scrim, with the names it lists. `board-empty-trash-unread`: Empty Trash on a
/// Result sheet without Full Disk Access, when macOS lets no one read what is in the Trash; the sheet behind is this one.
/// `board-clean-tick` (spec 2026-12-26-delete-for-good): caches and files of yours ticked and Clean pressed, its box off; `board-clean-ticked`:
/// the box on, every file by name, and the cache no app claims still bound for the Trash. `board-review-never`: the sheet reached before any scan, with the
/// tile's own start in its footer. `board-review-nothing`: a scan that found nothing to clean.
/// `board-review-items` (track A, D79 to D81, D85): a link opened the sheet at App Caches, its 49 items open inside the row, the ten
/// largest with Slack's in use and 1Password's looking private, the second under the pointer with its buttons, then `Show 39 more` (the
/// render "TinySift — Review Sheet — App Caches" has 38: the busy Mac's two Electron caches are App Caches too).
/// `board-review-items-worst`: the same group at the window's minimum width with long
/// names, after `Show 39 more`, ending in `Show fewer`. `board-review-items-models`: AI Models open, each line naming its tool first (the
/// group spans three), and Ollama's report-only model with no tick and why.
/// `board-review-build-output` (spec 2026-12-24-smart-clean-build-output): on the approved mock's Mac.
/// Project Output is open on its three lines, `Merged or idle` alone ticked; Recent Projects, the largest, is last and counts nowhere.
/// `board-review-build-output-open`: the same after `Show 7 folders`, each saying why it is ticked or not. `board-review-build-output-clean`:
/// `Hard to get back` ticked too and Clean pressed: the dialog names it in orange and does not say that everything comes back.
/// `board-review-held` (D152; render "TinySift — Review Sheet — Held"): Large Files' scan holds Clean up, so the footer says why in place of
/// the split and Clean is off; the board behind shows that scan with its count. `board-review-scanning` (D153; render "— Scanning"): the
/// first scan part way in, every group listed with where it stands (D280), the footer saying to wait. `board-review-rescanning` (D281): Scan
/// Again pressed on the busy Mac, its groups dimmed under how far the new scan is. `board-review-cleaning` (D315): a Clean part way in, every
/// group in it listed with where it stands.
/// `board-review-unread` (release 0.17 T3): the busy Mac scanned without Full Disk Access, macOS refusing the Trash and Mail's folder.
/// `board-review-unread-open` (D255): the same Mac with Visual Studio Code open too, which the list does not mention, the warning row
/// opened on every group and its reason.
/// `board-review-ask` (spec 2026-12-24-onboarding-and-tour, D1): `Scan this Mac` pressed before the Full Disk Access question was answered.
/// It and `board-review-never` draw the body alone, with no footer.
/// `board-review-held-caches` (spec 2026-12-25-held-app-caches): Chrome open and holding all of Browser Caches, Slack and an sccache server
/// a build uses holding part of App Caches, all in the one line `Caches of open apps`. `board-review-held-only`: nothing else was found, so one line
/// says what the open apps hold. `board-review-held-quitting`: Chrome closing and Clean waiting. `board-review-open-apps`: Clean's confirmation over that list,
/// one line for the apps it skips. `board-review-open-apps-added`: the same after Chrome quit and what it held was scanned.
/// `board-review-open-apps-many`: seven open apps. `board-review-open-apps-all`: the same after Show.
/// `board-review-app-caches` (spec 2026-12-25-sandbox-chromium-caches): App Caches open with one row per app, WhatsApp holding its part, and
/// the two new groups unticked. `board-review-no-containers`: the same Mac without Full Disk Access. `board-review-offline-apps`: Offline
/// App Data open with one of its two apps ticked.
/// `board-review-locked` (spec 2026-12-25-pnpm-stores-headless-chrome): Unused pnpm packages open, one pnpm store offered and one no installed pnpm
/// can clean; headless Chrome's leftovers locked while it runs.
/// `board-review-found-more` (spec 2026-12-27-found-more-unticked): the approved picture's Mac: 24.9 GB found and
/// 2.8 GB ready to clean, in two sections; the tile behind says both. `board-review-found-more-open`: Simulators open and ticked, so the second
/// heading no longer says nothing there is. `board-review-goal` (D371): the same Mac opened from a size typed in Search: how far the ticks reach,
/// and Add for what would cover the rest, its group lit.
extension Main {
    static let boardReviewScenes: Set<SnapshotScene> = [.boardReview, .boardReviewKept, .boardReviewWorst, .boardEmptyTrash, .boardEmptyTrashUnread, .boardCleanTick, .boardCleanTicked, .boardCleanTickedApps, .boardReviewItems,
                                                        .boardReviewItemsWorst, .boardReviewItemsModels, .boardReviewBuildOutput,
                                                        .boardReviewBuildOutputOpen, .boardReviewBuildOutputClean, .boardReviewNever, .boardReviewNothing,
                                                        .boardReviewHeld, .boardReviewAsk, .boardReviewScanning, .boardReviewRescanning, .boardReviewCleaning,
                                                        .boardReviewFromDisk, .boardReviewFolder,
                                                        .boardReviewUnread, .boardReviewUnreadOpen,
                                                        .boardReviewHeldCaches, .boardReviewHeldQuitting, .boardReviewHeldOnly,
                                                        .boardReviewOpenApps, .boardReviewOpenAppsAdded, .boardReviewOpenAppsMany, .boardReviewOpenAppsAll, .boardReviewLocked,
                                                        .boardReviewFoundMore, .boardReviewFoundMoreOpen, .boardReviewGoal,
                                                        .boardReviewAppCaches, .boardReviewNoContainers, .boardReviewOfflineApps]

    /// 15 GB free and 20 GB wanted; the simulator systems stand for core's pick.
    @MainActor private static func spaceGoal(_ clean: CleanState) -> SpaceGoalStrip {
        let picks = clean.categories.filter { $0.id.hasPrefix("simulator-runtime") }.flatMap(\.candidates).map(\.id)
        return .make(.make(clean: clean, target: 20_000_000_000, free: 15_000_000_000, picks: picks), answered: true)
    }

    @MainActor static func renderBoardReview(_ scene: SnapshotScene, markers: URL, to url: URL) async throws {
        let worst = scene == .boardReviewWorst || scene == .boardReviewItemsWorst
        let kept = scene == .boardReviewKept
        let never = scene == .boardReviewNever || scene == .boardReviewScanning || scene == .boardReviewAsk
        let folderScope = scene == .boardReviewFolder ? "~/Developer" : nil
        let opened: String? = switch scene {
        case .boardReviewItems, .boardReviewItemsWorst: "user-caches"
        case .boardReviewItemsModels: "models"
        case .boardReviewAppCaches: "user-caches"
        case .boardReviewOfflineApps: "app-offline-data"
        case .boardReviewLocked: "pnpm"
        case .boardReviewFoundMoreOpen: FoundMore.simulatorsID
        case .boardReviewBuildOutput, .boardReviewBuildOutputOpen, .boardReviewBuildOutputClean: CleanCatalog.projectOutputID
        default: nil
        }
        if kept { BoardFixture.lastScan(BoardFixture.cleanBytes, at: BoardFixture.twoDaysAgo).save(to: cleanDefaults) }
        let actions = ActionState(terminate: { _, _ in .alreadyExited }, quitApp: { _ in .alreadyExited }, marker: InFlightMarker(directory: markers))
        let found: [FfiCleanCategory] = switch scene {
        case .boardReviewItems: BoardFixture.manyCaches(long: false)
        case .boardReviewItemsWorst: BoardFixture.manyCaches(long: true)
        case .boardReviewWorst: SmartCleanFixture.mine
        case .boardReviewNothing: []
        case .boardReviewBuildOutput, .boardReviewBuildOutputOpen, .boardReviewBuildOutputClean: BoardFixture.buildOutput
        case .boardReviewUnread, .boardEmptyTrashUnread: BoardFixture.unread
        case .boardEmptyTrash: BoardFixture.fullTrash
        case .boardReviewHeldCaches, .boardReviewHeldQuitting, .boardReviewOpenApps: BoardFixture.heldCaches
        case .boardReviewHeldOnly: BoardFixture.heldCachesAlone
        case .boardReviewOpenAppsAdded: BoardFixture.heldCachesAfterQuit
        case .boardReviewOpenAppsMany, .boardReviewOpenAppsAll: BoardFixture.heldByManyApps
        case .boardReviewAppCaches, .boardReviewOfflineApps: BoardFixture.sandboxAndWebCaches(readable: true)
        case .boardReviewNoContainers: BoardFixture.sandboxAndWebCaches(readable: false)
        case .boardReviewLocked: BoardFixture.lockedCaches
        case .boardReviewFoundMore, .boardReviewFoundMoreOpen, .boardReviewGoal: BoardFixture.foundMore
        case .boardReviewUnreadOpen: BoardFixture.unreadAndHeld
        case .boardReviewFolder:
            [DisplayCleanEngine.category("node-modules", "Node modules", "Sample", .safe, .appRecreates, [
                DisplayCleanEngine.item("nm-1", "\(ReviewFixture.home)/Developer/landing-site/node_modules", 1_850_000_000, .safe, []),
                DisplayCleanEngine.item("nm-2", "\(ReviewFixture.home)/Developer/playground/node_modules", 940_000_000, .safe, []),
            ]), DisplayCleanEngine.category("rust-targets", "Rust targets", "Sample", .safe, .appRecreates, [
                DisplayCleanEngine.item("rt-1", "\(ReviewFixture.home)/Developer/tinysift-core/target", 4_200_000_000, .safe, []),
            ])]
        default: SmartCleanFixture.busy
        }
        let engine = CleanCardsLiveEngine(found: found)
        let clean = CleanState(engine: engine, actions: actions, defaults: cleanDefaults, now: { BoardFixture.now },
                               recordsLastScan: folderScope == nil)
        clean.readsContainers = { scene != .boardReviewNoContainers }
        if !kept, !never {
            if folderScope != nil { await clean.scan()?.value } else { await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value }
        }
        switch scene {
        case .boardReviewWorst: LookSmartCleanScene.tick(.all, in: clean)
        case .boardReviewOfflineApps:
            if let lark = BoardReviewItems(clean: clean, cardID: "app-offline-data", home: ReviewFixture.home)?.items.first {
                BoardReviewItems.toggle(lark, in: clean)
            }
        case .boardReviewFoundMoreOpen: clean.toggle(card: FoundMore.simulatorsID)
        case .boardReviewBuildOutputClean:
            if let hard = BoardReviewItems(clean: clean, cardID: CleanCatalog.projectOutputID, home: ReviewFixture.home)?.parts.last {
                BoardReviewItems.toggle(hard, in: clean)
            }
        case .boardEmptyTrash: LookSmartCleanScene.tick(.only(CleanCardsOperations.trashID), in: clean)
        case .boardCleanTick, .boardCleanTicked, .boardCleanTickedApps:
            clean.setTicks(in: Set(clean.categories.map(\.id)), to: ["dd-0", "uc-2", "dl-0", "sh-0"])
        default: break
        }
        // Large Files' scan holds core's gate, so Clean waits for it (parallel-scans PR10): the board's own path to the footer's reason.
        if scene == .boardReviewHeld { clean.scanElsewhere = { RunningScan.largeFiles.holdsUp } }
        let heldQuitting = scene == .boardReviewHeldQuitting
        var review = BoardReview.make(clean: clean, busy: false, now: BoardFixture.now, xcode: .absent, folder: folderScope, heldLine: { held in
            let isTool = held.process == "sccache"
            return SmartCleanHeldCaches.Line(held: held, action: isTool ? (heldQuitting ? .stop : .inUse) : .quit,
                                             working: heldQuitting && held.process == "Google Chrome" ? .quitting : nil)
        }, adding: heldQuitting ? "Adding Browser Caches" : nil,
                              xcodeBuild: BoardFixture.foundMoreScenes.contains(scene) ? .init(bytes: 3_400_000_000, scanned: true) : nil)
        if scene == .boardReviewScanning {
            // An offscreen render cannot hold core's scan open: the sheet's model as `make` builds it 21 places into a first scan.
            review = BoardReview(body: .scanning, subtitle: BoardTileContent.scanning, rows: [])
            review.scanning = true
            review.scan = BoardFixture.line(of: BoardFixture.scanPlaces)
            review.scanList = SmartCleanScanList(places: BoardFixture.scanPlaces, entries: clean.smartCards)
        }
        if scene == .boardReviewRescanning {
            // As above: the finished scan's sheet as `make` builds it while the next one runs.
            review.scanning = true
            review.rescan = BoardFixture.line(of: BoardFixture.scanPlaces)
            review.locked = CleanCopy.waitForScan
            review.cleanHeld = CleanCopy.waitForScan
        }
        var board = BoardFixture.busy()
        if scene == .boardReviewCleaning, let list = BoardFixture.runList {
            review = BoardReview.running(list)
            let caption = [list.line, list.percent].compactMap { $0 }.joined(separator: " · ")
            board.clean = BoardClean(phase: .results, cards: [], lastScan: clean.lastScan, pills: BoardFixture.pills,
                                     cleaning: BoardClean.Cleaning(processed: list.figure, caption: caption, level: list.level, stopHeld: false),
                                     now: BoardFixture.now)
        }
        if scene == .boardReviewScanning {
            board.clean = BoardClean(phase: .scanning, cards: [], lastScan: nil, pills: BoardFixture.pills, scan: review.scan,
                                     list: review.scanList, now: BoardFixture.now)
        } else if scene == .boardReviewRescanning {
            board.clean = BoardClean(phase: .scanning, cards: [], lastScan: clean.lastScan, pills: BoardFixture.pills, scan: review.rescan,
                                     now: BoardFixture.now)
        } else if !kept, folderScope == nil, scene != .boardReviewCleaning {
            let source = OverviewCleanLists.source(clean: clean, now: BoardFixture.now)
            board.clean = BoardClean(phase: source.phase, cards: source.cards, lastScan: clean.lastScan, pills: BoardFixture.pills,
                                     cleanable: SmartCleanStatus.of(clean).mode == .results, locked: clean.locksCleanTile,
                                     held: FoundMore.heldBytes(in: clean), now: BoardFixture.now)
        }
        if scene == .boardReviewHeld {
            board.tools = BoardTools(listed: NavigationSections.listed,
                                     found: [.largeFiles: BoardFixture.largeFilesScanning, .duplicates: BoardFixture.found(3_400_000_000),
                                             .projects: BoardFixture.found(8_400_000_000), .browsers: BoardFixture.found(2_600_000_000)],
                                     docker: .found(11_200_000_000, runtime: "Docker Desktop"), largeFilesFloor: "100 MB", now: BoardFixture.now)
        }
        var confirmation: ConfirmationCopy?
        if [.boardEmptyTrash, .boardEmptyTrashUnread, .boardReviewBuildOutputClean].contains(scene) {
            // An unread Trash has no size, so the sheet lists no row to tick: only `CleanCardsOperations.emptyTrash` asks for it, with this removal.
            let unread = scene == .boardEmptyTrashUnread
            let removal = unread ? clean.headroomBasis.ownClean(in: [CleanCardsOperations.trashID])
                : SmartCleanCards.make(clean: clean, basis: clean.cachedHeadroomBasis).selection
            let scope = unread ? CleanControlScope(name: BoardReviewClean.trashName, removal: removal) : BoardReviewClean.scope(removal: removal, clean: clean)
            let copy = CleanCardsConfirmation.copy(SmartCleanSelectedToClean.confirmationBase(removal: removal, clean: clean), scope: scope)
            confirmation = EmptyTrashConfirmation.copy(copy, scope: scope, categories: clean.categories,
                                                       cleanStartedAt: BoardFixture.now.addingTimeInterval(-60), now: BoardFixture.now)
            guard !unread || confirmation?.message.contains(EmptyTrashConfirmation.unread) == true else {
                throw NSError(domain: "Tiny", code: 3, userInfo: [NSLocalizedDescriptionKey: "\(scene.rawValue): the dialog does not say the Trash was not read"])
            }
        }
        if [.boardReviewOpenApps, .boardReviewOpenAppsAdded, .boardReviewOpenAppsMany, .boardReviewOpenAppsAll].contains(scene) {
            let removal = SmartCleanCards.make(clean: clean, basis: clean.cachedHeadroomBasis).selection
            let copy = CleanCardsConfirmation.copy(SmartCleanSelectedToClean.confirmationBase(removal: removal, clean: clean),
                                                   scope: BoardReviewClean.scope(removal: removal, clean: clean))
            confirmation = SmartCleanHeldCaches.confirmation(
                copy, apps: review.openApps,
                added: scene == .boardReviewOpenAppsAdded ? SmartCleanHeldCaches.added(from: "Google Chrome", bytes: 2_800_000_000) : nil,
                open: scene == .boardReviewOpenAppsAdded || scene == .boardReviewOpenAppsAll,
                icon: { _ in "/System/Applications/Utilities/Terminal.app" })
        }
        if [.boardCleanTick, .boardCleanTicked, .boardCleanTickedApps].contains(scene) {
            // The app's own press: the preview, then the words the dialog would open with.
            BoardReviewClean.request(clean: clean, busy: false, deletingForGood: scene != .boardCleanTick,
                                     present: { _, copy, _, _ in confirmation = copy })
            for _ in 0..<200 where confirmation == nil { try await Task.sleep(nanoseconds: 5_000_000) }
            guard confirmation?.tick != nil else {
                throw NSError(domain: "Tiny", code: 3, userInfo: [NSLocalizedDescriptionKey: "\(scene.rawValue): the dialog offers no box"])
            }
            if scene == .boardCleanTickedApps {
                let apps = SmartCleanHeldCaches.apps(categories: BoardFixture.heldByManyApps, entries: clean.smartCards, appName: OpenAppName { _ in nil },
                                                     line: { SmartCleanHeldCaches.Line(held: $0, action: .quit) })
                confirmation = confirmation.map {
                    SmartCleanHeldCaches.confirmation($0, apps: apps, open: true, icon: { _ in "/System/Applications/Utilities/Terminal.app" })
                }
            }
        }
        let size = worst ? NSSize(width: WindowLayout.minimumWidth, height: BoardLayout.height(rows: 5))
            : scene == .boardCleanTickedApps ? NSSize(width: WindowLayout.minimumWidth, height: WindowLayout.minimumHeight)
            : NSSize(width: BoardLayout.defaultWindow.width, height: BoardLayout.defaultWindow.height)
        try await renderInTitledWindow(
            BoardView(content: board, openSearch: {})
                .overlay {
                    BoardSheetFrame(close: {}) {
                        BoardReviewSheetView(review: review, focus: opened.map(BoardReviewFocus.group) ?? .top,
                                             trail: scene == .boardReviewFromDisk || scene == .boardReviewFolder
                                                 ? [BoardCrumbStep(name: "Macintosh HD", steps: 1)] : [],
                                             goal: scene == .boardReviewGoal ? spaceGoal(clean) : nil,
                                             access: [.boardReviewUnread, .boardReviewUnreadOpen, .boardEmptyTrashUnread].contains(scene) ? .blocked : .unknown,
                                             schedule: folderScope == nil ? (worst ? .monthly : .off) : nil,
                                             items: { BoardReviewItems(clean: clean, cardID: $0, home: ReviewFixture.home) }, ticked: clean.selection,
                                             expanded: scene == .boardReviewItemsWorst || scene == .boardReviewBuildOutputOpen,
                                             gapOpen: scene == .boardReviewUnreadOpen,
                                             ask: scene == .boardReviewAsk ? ScanAccessAsk(scanWithout: {}, allow: {}) : nil)
                    }
                }
                .overlay {
                    if let confirmation {
                        ZStack {
                            Theme.scrim
                            ConfirmDialogCard(copy: confirmation, respond: { _ in })
                        }
                    }
                }
                // An offscreen render has no pointer: the scene draws Google's item as hovered, with its buttons.
                .environment(\.cleanReviewPreviewedRow, scene == .boardReviewItems ? "uc-1" : nil)
                .environment(\.openKeepPath) { _ in }
                .ignoresSafeArea(.container, edges: .top).environment(\.colorScheme, .dark),
            // The sheet's list scrolls inside the sheet by design, as a table's does in its card.
            size: size, to: url, pageScrolls: true)
        let items = opened.flatMap { BoardReviewItems(clean: clean, cardID: $0, home: ReviewFixture.home) }
        print("Rendered \(scene.rawValue) (\(review.rows.count) groups, \(review.countWords)"
              + "\(items.map { "; \($0.items.count) items open, \($0.more ?? "no more line")" } ?? "")"
              + "\(confirmation.map { "; confirming “\($0.title) \($0.message)”" } ?? "")) to \(url.path)")
    }
}
extension BoardFixture {
    /// A first scan on its way through core's order, 29 places in: what each read place held, some of them with something left out.
    static let scanPlaces: [FfiScanPlace] = {
        let read: [(String, UInt64)] = [
            ("user-logs", 210_000_000), ("xcode-derived", 1_100_000_000), ("user-caches", 1_300_000_000), ("electron-app-caches", 600_000_000),
            ("sandbox-caches", 0), ("group-caches", 120_000_000), ("xcode-archives", 0), ("xcode-devicesupport", 500_000_000), ("xcode-previews", 0),
            ("xcode-caches", 0), ("cargo", 420_000_000), ("npm", 380_000_000), ("npx-packages", 0), ("pnpm", 0), ("yarn", 0), ("uv", 200_000_000), ("bun-cache", 0),
            ("pip-cache", 0), ("puppeteer", 0), ("playwright", 310_000_000), ("cypress", 0), ("huggingface", 1_400_000_000), ("lmstudio-models", 0),
            ("ollama-models", 0), ("codex-runtimes", 0), ("codex-releases", 240_000_000), ("agent-releases", 400_000_000), ("agent-transcripts", 0),
            ("agent-logs", 0),
        ]
        let waiting = ["node-modules", "python-caches", "rust-targets", "build-folders", "gradle-maven", "jetbrains", "vscode", "ios-simulators",
                       "simulator-devices", "system-simulator-caches", "simulator-runtimes", "simulator-runtime-images", "android-sdk", "go-cache",
                       "dev-tool-caches", "conda-cache", "nvm-versions", "rustup-toolchains", "homebrew", "downloads-old", "screenshots-old",
                       "mail-attachments", "device-updates", "macos-installers", "streaming-caches", "chat-caches", "browser-caches",
                       "browser-offline-data", "browser-profiles", "quarantine", "crash-reports", "font-quicklook-caches", "trash"]
        // Slack holds part of the Electron caches; an Ollama model is listed with no figure.
        return read.map { FfiScanPlace(category: $0.0, foundBytes: $0.1, more: ["electron-app-caches", "ollama-models"].contains($0.0), upperBound: false) }
            + waiting.map { FfiScanPlace(category: $0, foundBytes: nil, more: false, upperBound: false) }
    }()

    /// The scenes of the approved picture's Mac, whose Projects found Xcode's build files.
    static let foundMoreScenes: Set<Main.SnapshotScene> = [.boardReviewFoundMore, .boardReviewFoundMoreOpen, .boardReviewGoal]

    static func line(of places: [FfiScanPlace]) -> SmartCleanScanLine {
        SmartCleanScanLine(screen: nil, place: "node_modules", completed: places.filter { $0.foundBytes != nil }.count, total: places.count)
    }

    /// The busy Mac as core reports it without Full Disk Access: the Trash's one item is there with nothing read inside it, and Mail's
    /// folder cannot be listed.
    static var unread: [FfiCleanCategory] {
        SmartCleanFixture.busy.map { category in
            var category = category
            switch category.id {
            case "trash":
                category.candidates[0].sizeBytes = 0
                category.candidates[0].unreadableEntries = 1
                category.totalBytes = 0
            case "mail-attachments":
                category.candidates = []
                category.totalBytes = 0
                category.unreadable = [FfiUnreadablePath(path: "\(ReviewFixture.home)/Library/Mail", entries: 1, detail: "Operation not permitted")]
            default: break
            }
            return category
        }
    }

    /// The busy Mac with 53 things in its Trash, the five largest named as core reports them.
    static var fullTrash: [FfiCleanCategory] {
        let named: [(String, UInt64)] = [("Screen Recording 2026-12-09 at 14.02.11.mov", 6_300), ("landing-site-hero-video", 3_100),
                                         ("Xcode_26.1.xip", 2_900), ("obs-backup.zip", 1_400), ("Old Photos", 900)]
        return SmartCleanFixture.busy.map { category in
            guard category.id == "trash" else { return category }
            var category = category
            // The recording came with the clean a minute ago; the others were there, the site's folder since an hour, the rest for days.
            let ages: [TimeInterval] = [30, 3_600, 86_400, 12 * 86_400, 12 * 86_400]
            category.candidates[0].evidence = zip(named, ages).map { item, age in
                .trashEntry(name: item.0, bytes: item.1 * 1_000_000, addedAt: Int64(BoardFixture.now.addingTimeInterval(-age).timeIntervalSince1970))
            } + [.trashRest(count: 48, bytes: 1_300_000_000)]
            return category
        }
    }

    /// `unread` with Visual Studio Code open, so the scan skipped Editors.
    static var unreadAndHeld: [FfiCleanCategory] {
        unread.filter { !["vscode", "jetbrains"].contains($0.id) } + ["vscode", "jetbrains"].map { id in
            var category = DisplayCleanEngine.category(id, id, "Sample", .safe, .appRecreates, [])
            if id == "vscode" { category.status = .appRunning(app: "Code") }
            return category
        }
    }

    /// The busy Mac with Chrome, Slack and an sccache server running.
    static var heldCaches: [FfiCleanCategory] {
        SmartCleanFixture.busy.map { category in
            var category = category
            let caches = "\(ReviewFixture.home)/Library/Caches"
            switch category.id {
            case "browser-caches":
                category.candidates = []
                category.totalBytes = 0
                category.held = [FfiHeldCache(path: "\(caches)/Google/Chrome", process: "Google Chrome", sizeBytes: 2_800_000_000)]
            case "user-caches":
                category.held = [FfiHeldCache(path: "\(caches)/Mozilla.sccache", process: "sccache", sizeBytes: 5_600_000_000),
                                 FfiHeldCache(path: "\(caches)/com.tinyspeck.slackmacgap", process: "Slack", sizeBytes: 610_000_000)]
            default: break
            }
            return category
        }
    }

    /// `heldCaches` once Chrome has quit: its folder is an item again.
    static var heldCachesAfterQuit: [FfiCleanCategory] {
        let caches = "\(ReviewFixture.home)/Library/Caches"
        return heldCaches.map { category in
            guard category.id == "browser-caches" else { return category }
            return DisplayCleanEngine.category("browser-caches", "Browser caches", "Sample", .safe, .appRecreates, [
                DisplayCleanEngine.item("bc-chrome", "\(caches)/Google/Chrome", 2_800_000_000, .safe, [])])
        }
    }

    /// `heldCaches` with nothing else found.
    static var heldCachesAlone: [FfiCleanCategory] {
        heldCaches.filter { !$0.held.isEmpty }.map { category in
            var category = category
            category.candidates = []
            category.totalBytes = 0
            return category
        }
    }

    /// `heldCaches` with small apps open too, two of them named `Claude`: seven rows once those are one.
    static var heldByManyApps: [FfiCleanCategory] {
        let small: [(String, UInt64)] = [("Notion", 63), ("claude", 37), ("Figma", 23), ("Claude", 14), ("Linear", 8), ("Spotify", 6)]
        return heldCaches.map { category in
            guard category.id == "user-caches" else { return category }
            var category = category
            category.held = category.held.filter { $0.process != "sccache" } + small.map {
                FfiHeldCache(path: "\(ReviewFixture.home)/Library/Caches/\($0.0)-\($0.1)", process: $0.0, sizeBytes: $0.1 * 1_000_000)
            }
            return category
        }
    }

    /// The busy Mac with sandboxed apps, web profiles inside apps and their offline copies, as core reports them;
    /// `readable` is Full Disk Access.
    static func sandboxAndWebCaches(readable: Bool) -> [FfiCleanCategory] {
        typealias Engine = DisplayCleanEngine
        let library = "\(ReviewFixture.home)/Library"
        func item(_ id: String, _ path: String, _ megabytes: UInt64, _ app: String?) -> FfiCleanCandidate {
            Engine.item(id, "\(library)/\(path)", megabytes * 1_000_000, .review, app.map { [.owningApp(name: $0)] } ?? [])
        }
        let word = "Containers/com.microsoft.Word/Data/Library/Caches"
        var sandboxed = Engine.category("sandbox-caches", "Sandboxed app caches", "Sample", .review, .appRecreates, [
            item("sb-0", "\(word)/com.microsoft.Word", 520, "Microsoft Word"), item("sb-1", "\(word)/Cache.db", 280, "Microsoft Word")])
        sandboxed.held = [FfiHeldCache(path: "\(library)/Containers/net.whatsapp.WhatsApp/Data/Library/Caches/media", process: "WhatsApp",
                                       sizeBytes: 610_000_000)]
        let web = Engine.category("electron-app-caches", "App caches (Electron)", "Sample", .review, .appRecreates, [
            item("ea-0", "Application Support/Notion/Partitions/notion/Cache", 540, nil),
            item("ea-1", "Application Support/Notion/Partitions/notion/Code Cache", 160, nil),
            item("ea-2", "Application Support/Figma/DesktopProfile/v38/Cache", 400, nil)])
        let shared = Engine.category("group-caches", "Shared app caches", "Sample", .review, .appRecreates, [
            item("gc-0", "Group Containers/group.net.whatsapp.WhatsApp.shared/Library/Caches/thumbnails", 500, "group.net.whatsapp.WhatsApp.shared")])
        let offline = Engine.category("app-offline-data", "Offline app data", "Sample", .review, .trashOnly, [
            item("oa-0", "Application Support/LarkShell/aha/users/1/profile_explorer/Service Worker/CacheStorage", 1_600, nil),
            item("oa-1", "Application Support/Notion/Partitions/notion/Service Worker/CacheStorage", 500, nil)])
        return SmartCleanFixture.busy.filter { $0.id != "electron-app-caches" } + [web, offline] + (readable ? [sandboxed, shared] : [])
    }

    /// The approved picture's Mac: 2.8 GB ticked, and beside it 11.6 GB of simulator systems in use, 5.0 GB held by three open apps, 3.5 GB of
    /// caches no app claims, 2.0 GB npx downloaded and a pnpm store outside the total.
    static var foundMore: [FfiCleanCategory] {
        typealias Engine = DisplayCleanEngine
        let home = ReviewFixture.home, caches = "\(home)/Library/Caches"
        func system(_ id: String, _ platform: String, _ version: String, _ bytes: UInt64, _ users: UInt64) -> FfiCleanCandidate {
            Engine.item(id, "<simulator-runtime:\(id)>", bytes, .review, [
                .simulatorRuntime(identifier: "com.apple.CoreSimulator.SimRuntime.\(platform)", version: version, build: "23A8464"),
                .simulatorsUse(count: users)])
        }
        var apps = Engine.category("user-caches", "App caches", "Sample", .safe, .appRecreates, [
            Engine.item("uc-0", "\(caches)/com.spotify.client", 1_500_000_000, .safe, [.owningApp(name: "Spotify")]),
            Engine.item("uc-1", "\(caches)/com.figma.Desktop", 800_000_000, .safe, [.owningApp(name: "Figma")]),
            Engine.item("uc-2", "\(caches)/com.example.RetiredTool", 2_100_000_000, .safe, [.owningAppUnknown]),
            Engine.item("uc-3", "\(caches)/render-scratch", 1_400_000_000, .safe, [.owningAppUnknown])])
        apps.held = [FfiHeldCache(path: "\(caches)/Mozilla.sccache", process: "sccache", sizeBytes: 1_400_000_000),
                     FfiHeldCache(path: "\(caches)/com.tinyspeck.slackmacgap", process: "Slack", sizeBytes: 600_000_000)]
        var browsers = Engine.category("browser-caches", "Browser caches", "Sample", .safe, .appRecreates, [])
        browsers.held = [FfiHeldCache(path: "\(caches)/Google/Chrome", process: "Google Chrome", sizeBytes: 3_000_000_000)]
        var systems = Engine.category("simulator-runtimes", "Simulator runtimes", "Sample", .review, .redownload, [
            system("ios", "iOS-26-0", "26.0.1", 7_900_000_000, 4), system("tvos", "tvOS-26-0", "26.0", 3_700_000_000, 1)])
        systems.desktopAction = .requestRemoval
        var store = Engine.item("pnpm-0", "\(home)/Library/pnpm/store/v11", 1_800_000_000, .review, [])
        store.sizeIsUpperBound = true
        var pnpm = Engine.category("pnpm", "pnpm store", "Sample", .review, .redownload, [store])
        pnpm.desktopAction = .removeWithTool
        pnpm.prunes = true
        return [
            apps, browsers, systems, pnpm,
            Engine.category("npm", "npm", "Sample", .safe, .redownload, [Engine.item("npm-0", "\(home)/.npm/_cacache", 500_000_000, .safe, [])]),
            Engine.category("npx-packages", "npx packages", "Sample", .review, .redownload, [
                Engine.item("npx-0", "\(home)/.npm/_npx/3f1c9a", 1_300_000_000, .review, [.npxPackages(names: ["create-next-app"])]),
                Engine.item("npx-1", "\(home)/.npm/_npx/9d04be", 700_000_000, .review, [.npxPackages(names: ["typescript", "tsx"])])]),
        ]
    }

    /// Two pnpm stores, one with its pnpm, and headless Chrome running over its leftovers.
    static var lockedCaches: [FfiCleanCategory] {
        let library = "\(ReviewFixture.home)/Library"
        return SmartCleanFixture.busy.filter { $0.id != "pnpm" }.map { category in
            var category = category
            if category.id == "user-caches" {
                category.locked = [FfiLockedCache(path: "\(library)/Caches/Google/Chrome-headless", reason: .headlessChromeRunning,
                                                  sizeBytes: 640_000_000)]
            }
            return category
        } + [pnpmStores(in: "\(library)/pnpm/store")]
    }

    private static func pnpmStores(in folder: String) -> FfiCleanCategory {
        var store = DisplayCleanEngine.item("pnpm-0", "\(folder)/v11", 2_900_000_000, .safe, [.prunedBy(version: "12.18")])
        store.sizeIsUpperBound = true
        var category = DisplayCleanEngine.category("pnpm", "pnpm store", "Sample", .safe, .redownload, [store])
        category.desktopAction = .removeWithTool
        category.prunes = true
        category.locked = [FfiLockedCache(path: "\(folder)/v3", reason: .noMatchingPnpm, sizeBytes: 1_100_000_000)]
        return category
    }

    /// The approved mock's Mac: 3.0 GB of build output merged or idle, 1.5 GB outside git, 0.8 GB hard to get back, 19.5 GB in use, and 8.2 GB
    /// in three groups.
    static var buildOutput: [FfiCleanCategory] {
        typealias Engine = DisplayCleanEngine
        let projects = "\(ReviewFixture.home)/Developer", busy = Engine.day(2026, 12, 16), idle = Engine.day(2026, 11, 20)
        let folder = { (id: String, path: String, megabytes: UInt64, risk: FfiRisk, evidence: [FfiEvidence]) in
            Engine.item(id, "\(projects)/\(path)", megabytes * 1_000_000, risk, evidence)
        }
        return [
            Engine.category("node-modules", "node_modules", "Sample", .review, .rebuild(command: "npm install"), [
                folder("nm-0", "landing-site/node_modules", 1_100, .safe, [.lastActivity(at: idle)]),
                folder("nm-1", "client-portal/.claude/worktrees/checkout/node_modules", 700, .safe, [.lastActivity(at: busy), .mergedBranch]),
                folder("nm-2", "playground/node_modules", 900, .review, [.notGitRepo]),
                folder("nm-3", "client-portal/node_modules", 3_500, .review, [.lastActivity(at: busy)]),
                folder("nm-4", "old-client/node_modules", 500, .review, [.lastActivity(at: idle), .idleProject, .hardToRestore]),
                folder("nm-5", "patched-shop/node_modules", 300, .review, [.lastActivity(at: idle), .idleProject, .editedInside])]),
            Engine.category("rust-targets", "Rust target", "Sample", .review, .rebuild(command: "cargo build"), [
                folder("rt-0", "old-parser/target", 1_200, .safe, [.lastActivity(at: idle)]),
                folder("rt-1", "engine/target", 16_000, .review, [.workedIn])]),
            Engine.category("python-caches", "Python caches", "Sample", .review, .rebuild(command: "python"), [
                folder("pc-0", "notebooks/.venv", 600, .review, [.venvMarker, .notGitRepo])]),
            Engine.category("npm", "npm", "Sample", .safe, .redownload, [
                Engine.item("npm-0", "\(ReviewFixture.home)/.npm/_cacache", 4_100_000_000, .safe, [])]),
            Engine.category("user-caches", "App caches", "Sample", .safe, .appRecreates, [
                Engine.item("uc-0", "\(ReviewFixture.home)/Library/Caches/com.spotify.client", 2_600_000_000, .safe, [.owningApp(name: "Spotify")])]),
            Engine.category("trash", "Trash", "Sample", .destructive, .notRecoverable, [
                Engine.item("trash-0", "\(ReviewFixture.home)/.Trash", 1_500_000_000, .destructive, [])], desktop: .emptyTrash),
        ]
    }

    /// App Caches as the render "TinySift — Review Sheet — App Caches" lists them: ten named items (Slack's in use, 1Password's looking
    /// private, one no app claims, in a group of its own) and 38 smaller ones holding 590 MB. `long` gives every name the longest a bundle ID runs to.
    static func manyCaches(long: Bool) -> [FfiCleanCategory] {
        typealias Engine = DisplayCleanEngine
        let caches = "\(ReviewFixture.home)/Library/Caches"
        let today = Engine.day(2026, 12, 16)
        let named: [(String, String, UInt64, [FfiEvidence], String?)] = [
            ("com.spotify.client", "Spotify", 1_200, [.owningApp(name: "Spotify"), .modified(at: today)], nil),
            ("Google", "Google Chrome", 820, [.owningApp(name: "Google Chrome"), .modified(at: today)], nil),
            ("com.tinyspeck.slackmacgap", "Slack", 610, [.owningApp(name: "Slack"), .modified(at: today)], "Slack"),
            ("us.zoom.xos", "zoom.us", 540, [.owningApp(name: "zoom.us"), .modified(at: Engine.day(2026, 12, 4))], nil),
            ("com.figma.Desktop", "Figma", 430, [.owningApp(name: "Figma"), .modified(at: Engine.day(2026, 12, 14))], nil),
            ("com.agilebits.onepassword7", "1Password", 300, [.owningApp(name: "1Password"), .sensitive(reason: "a password manager's data")], nil),
            ("com.microsoft.VSCode", "Visual Studio Code", 260, [.owningApp(name: "Visual Studio Code"), .modified(at: Engine.day(2026, 12, 15))], nil),
            ("com.hnc.Discord", "Discord", 220, [.owningApp(name: "Discord"), .modified(at: Engine.day(2026, 12, 11))], nil),
            ("com.oldvendor.helper", "", 180, [.owningAppUnknown, .modified(at: Engine.day(2026, 7, 29))], nil),
            ("com.adobe.acc", "Adobe Creative Cloud", 150, [.owningApp(name: "Adobe Creative Cloud"), .modified(at: Engine.day(2026, 12, 13))], nil),
        ]
        let suffix = long ? ".helper.renderer.cache.storage.default.blob_storage" : ""
        var items = named.enumerated().map { index, entry in
            var item = Engine.item("uc-\(index)", "\(caches)/\(entry.0)\(suffix)", entry.2 * 1_000_000, .safe, entry.3)
            item.inUseBy = entry.4
            return item
        }
        // 38 more holding 590 MB between them: 15.5 MB each, the last 1 MB short.
        for index in 0..<38 {
            let bytes: UInt64 = index == 37 ? 14_500_000 : 15_500_000
            items.append(Engine.item("uc-more-\(index)", "\(caches)/com.example.tool\(index)\(suffix)", bytes, .safe,
                                     [.owningApp(name: "com.example.tool\(index)\(suffix)"), .modified(at: Engine.day(2026, 11, 1 + index % 28))]))
        }
        let appCaches = Engine.category("user-caches", "App caches", "Sample", .safe, .appRecreates, items)
        return SmartCleanFixture.busy.filter { $0.id != "user-caches" } + [appCaches]
    }
}
#endif

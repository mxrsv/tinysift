#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The Smart Clean Review sheet's scenes (spec 2026-12-13-widget-board, D28 to D30, D55) over the board, on the busy Mac of
/// `SmartCleanFixture` through a real `CleanState` and the fixture engine; nothing is cleaned. Each is a render, not the running app.
/// `board-review`: this session's scan with the ticks it starts with, the board's four groups above the divider, the footer's split and
/// Clean. `board-review-kept`: after a relaunch, the last scan's figures from 2 days ago with no ticks and Scan Again. `board-review-worst`:
/// the owner's Mac with an open app holding a group back, what TinySift cannot remove, and every group ticked, at the window's minimum
/// width. `board-empty-trash`: the Trash alone ticked and Clean pressed: "Empty the Trash?" over the sheet (D28); the dialog is its own
/// window in the app, so the scene draws its card over the scrim.
extension Main {
    static let boardReviewScenes: Set<SnapshotScene> = [.boardReview, .boardReviewKept, .boardReviewWorst, .boardEmptyTrash]

    @MainActor static func renderBoardReview(_ scene: SnapshotScene, markers: URL, to url: URL) async throws {
        let worst = scene == .boardReviewWorst
        let kept = scene == .boardReviewKept
        if kept { BoardFixture.lastScan(BoardFixture.cleanBytes, at: BoardFixture.twoDaysAgo).save(to: cleanDefaults) }
        let actions = ActionState(terminate: { _, _ in .alreadyExited }, quitApp: { _ in .alreadyExited }, marker: InFlightMarker(directory: markers))
        let engine = CleanCardsLiveEngine(found: worst ? SmartCleanFixture.mine : SmartCleanFixture.busy)
        let clean = CleanState(engine: engine, actions: actions, defaults: cleanDefaults, now: { BoardFixture.now })
        if !kept { await clean.scan(categoryIDs: SmartCleanPlaces.scanIDs)?.value }
        switch scene {
        case .boardReviewWorst: LookSmartCleanScene.tick(.all, in: clean)
        case .boardEmptyTrash: LookSmartCleanScene.tick(.only(CleanCardsOperations.trashID), in: clean)
        default: break
        }
        let review = BoardReview.make(clean: clean, busy: false, now: BoardFixture.now, xcode: .absent)
        var board = BoardFixture.busy()
        if !kept {
            let source = OverviewCleanLists.source(clean: clean, now: BoardFixture.now)
            board.clean = BoardClean(phase: source.phase, cards: source.cards, lastScan: clean.lastScan, pills: BoardFixture.pills,
                                     now: BoardFixture.now)
        }
        var confirmation: ConfirmationCopy?
        if scene == .boardEmptyTrash {
            let removal = SmartCleanCards.make(clean: clean, basis: clean.cachedHeadroomBasis).selection
            confirmation = CleanCardsConfirmation.copy(SmartCleanSelectedToClean.confirmationBase(removal: removal, clean: clean),
                                                       scope: BoardReviewClean.scope(removal: removal, clean: clean))
        }
        let heldQuit = SmartCleanHeldQuit(groups: { LookSmartCleanScene.running(held: ["Code"], tools: []) }, actions: actions)
        let listed = NavigationSections.listed
        let size = worst ? NSSize(width: WindowLayout.minimumWidth, height: BoardLayout.height(rows: 5))
            : NSSize(width: BoardLayout.defaultWindow(listed: listed).width, height: BoardLayout.defaultWindow(listed: listed).height)
        try await renderInTitledWindow(
            BoardView(content: board, openSearch: {}, openSettings: {})
                .overlay { BoardSheetFrame(close: {}) { BoardReviewSheetView(review: review) } }
                .overlay {
                    if let confirmation {
                        ZStack {
                            Theme.scrim
                            ConfirmDialogCard(copy: confirmation, respond: { _ in })
                        }
                    }
                }
                .environment(\.smartCleanHeldQuit, heldQuit)
                .ignoresSafeArea(.container, edges: .top).environment(\.colorScheme, .dark),
            // The sheet's list scrolls inside the sheet by design, as a table's does in its card.
            size: size, to: url, pageScrolls: true)
        print("Rendered \(scene.rawValue) (\(review.rows.count) groups, \(review.footer ?? "nothing ticked")"
              + "\(confirmation.map { "; confirming “\($0.title) \($0.message)”" } ?? "")) to \(url.path)")
    }
}
#endif

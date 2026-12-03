import SwiftUI
import TinyEngine

/// A Clean screen with everything that opens on top of it, wired in one place: Smart Clean's Review panel, the card screens' Review
/// sheet, and confirmation; Smart Clean's page draws its own Cleaning and Done. The screens themselves only hand their intent over (`review`,
/// `cleanRoundButton`); nothing here runs a cleanup except through `CleanCardsOperations`, so every
/// Clean takes the rows' one path: fresh preview of exactly the control's scope, `ConfirmDialog`, run (CS4).
struct CleanFlowScreen: View {
    enum Kind: Equatable {
        case smartClean
        case screen(CleanCatalog.Screen)
    }

    /// A card screen's Review sheet is open on `screen` (Smart Clean's Review is a panel instead).
    private struct ReviewTarget: Identifiable {
        let screen: CleanCatalog.Screen
        let groupID: String?
        var id: String { "\(screen.rawValue)/\(groupID ?? "")" }
    }

    let state: AppState
    let kind: Kind
    @Environment(\.permissions) private var permissions
    @State private var reviewing: ReviewTarget?
    /// The Smart Clean card whose Review panel is open.
    @State private var reviewingCard: String?

    var body: some View {
        content
            .sheet(item: $reviewing) { target in reviewSheet(target) }
    }

    @ViewBuilder private var content: some View {
        switch kind {
        case .smartClean:
            smartCleanPage
        case .screen(let screen):
            // The container's padding and the panel's canvas stand where the scenes use padding and a Backdrop. A finished run keeps
            // CS5 (dimmed rows and the result line); only Smart Clean has a done view.
            CleanCardsScreen(
                screen: screen, clean: state.clean, actions: state.actions, navigation: state.cleanNavigation,
                hooks: CleanRowsHooks(review: { reviewing = ReviewTarget(screen: $0, groupID: $1) }))
        }
    }

    /// Smart Clean's page. It reads the startup disk from Storage's reading, refreshed
    /// when it appears and when a scan or a clean ends, so `watchesCapacity` stays off here (no timer).
    /// On a folder (FS9) the page draws that folder's own `CleanState`, so the whole home's results,
    /// ticks and Last scan stay as they were; the confirmation names the folder.
    private var smartCleanPage: some View {
        let folder = state.smartCleanFolder
        let clean = folder?.clean ?? state.clean
        return SmartCleanRefreshScreen(
            clean: clean, refreshDisk: { _ = state.storage.refreshCapacity() }, disk: CleanDiskReading(state.storage.diskCapacity),
            reviewCard: reviewingCard, review: { reviewingCard = $0 }, closeReview: { reviewingCard = nil },
            // B7: `Browser Caches` opens the Browsers page, as its sidebar row does; the Review panel closes behind it.
            openPage: { reviewingCard = nil; state.screen = $0 },
            // The confirmation names the page's scope, the selected groups (SC-F50), or the folder.
            cleanRoundButton: {
                // The board names each ticked card with its consequence (R9).
                let scope = SmartCleanBoardSwitch.isOn && folder == nil ? SmartCleanRefreshConfirmation.boardScope(removal: $0, clean: clean)
                    : SmartCleanRefreshConfirmation.scope(removal: $0, clean: clean, folder: folder?.display)
                requestSmartClean(scope, clean: clean, screen: .cachesLogs)
            },
            folder: folder.map(folderView), pickFolder: { state.pickFolder(for: .smartClean) },
            pickFolderBlocked: state.smartCleanFolderHeldReason,
            // The Trash a folder's Clean filled is emptied as after a Large Files move: the Trash row's own preview and red dialog.
            emptyTrashElsewhere: folder == nil ? nil : { state.emptyTrashAfterLargeFilesMove {} })
            // UR-M3: the held line's Quit asks about the apps running now, through the app's one confirmation.
            .environment(\.smartCleanHeldQuit, SmartCleanHeldQuit(groups: { state.groups }, actions: state.actions))
            // Each state draws its own page: a run's plan or a held entrance never carries from the whole home to a folder or back.
            .id(ObjectIdentifier(clean))
            .onChange(of: ObjectIdentifier(clean)) { reviewingCard = nil }
    }

    private func folderView(_ folder: SmartCleanFolder) -> SmartCleanFolderView {
        SmartCleanFolderView(path: folder.path, fromStorage: folder.fromStorage, clear: { state.leaveSmartCleanFolder() },
                             backToStorage: { state.backToStorage(from: folder) },
                             findLargeFiles: { state.openLargeFiles(folder: folder.path, fromStorage: folder.fromStorage) },
                             findLargeFilesBlocked: state.largeFilesFolderHeldReason)
    }

    // MARK: Smart Clean

    private func operations(_ screen: CleanCatalog.Screen, smartClean: Bool, confirmed: @escaping @MainActor (CleanConfirmed) -> Void = { _ in })
        -> CleanCardsOperations
    {
        operations(screen, smartClean: smartClean, hooks: CleanRowsHooks(cleanConfirmed: confirmed))
    }

    private func operations(_ screen: CleanCatalog.Screen, smartClean: Bool, hooks: CleanRowsHooks, clean: CleanState? = nil) -> CleanCardsOperations {
        var operations = CleanCardsOperations(clean: clean ?? state.clean, navigation: state.cleanNavigation, screen: screen, permissions: permissions,
                                              hooks: hooks)
        operations.screenScoped = !smartClean
        return operations
    }

    /// The round button's Clean (HC15): its confirmation opens over the Review panel; confirming closes the panel, Cancel keeps it (RP13).
    /// The run it starts is marked as Smart Clean's, so the new page shows Cleaning and Done for it and for no other run.
    private func requestSmartClean(_ scope: CleanControlScope, clean: CleanState, screen: CleanCatalog.Screen) {
        let hooks = SmartCleanRefreshConfirmation.hooks(clean: clean, close: { reviewingCard = nil })
        operations(screen, smartClean: true, hooks: hooks, clean: clean).requestClean(scope, rowID: nil, busy: state.actions.isRunning)
    }

    // MARK: Review

    private func reviewSheet(_ target: ReviewTarget) -> some View {
        CleanReviewPanesSheet(
            clean: state.clean, screen: target.screen, groupID: target.groupID,
            onClean: { _, footer in cleanFromReview(target, footer: footer) },
            onClose: { reviewing = nil }
        )
    }

    /// RV3: the footer's Clean, through the same confirmation as the rows. The sheet closes once the run starts and stays open when the
    /// confirmation is cancelled, so the ticks are where the person left them.
    /// The scope is the footer the person is looking at, not one rebuilt from the IDs: a rebuild would see only this category's ticks
    /// and could count differently from the footer (RV3, CS3).
    private func cleanFromReview(_ target: ReviewTarget, footer: CleanReviewPanesModel.Footer) {
        guard !footer.isReportOnly, !footer.candidateIDs.isEmpty else { return }
        operations(target.screen, smartClean: false, confirmed: { _ in reviewing = nil })
            .requestClean(footer.scope, rowID: nil, busy: state.actions.isRunning)
    }
}

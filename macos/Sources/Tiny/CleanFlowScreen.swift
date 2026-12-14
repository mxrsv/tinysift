import SwiftUI
import TinyEngine

/// Smart Clean with everything that opens on top of it, wired in one place: its Review panel and confirmation; the page draws its own
/// Cleaning and Done. The page only hands its intent over (`review`, `cleanRoundButton`); nothing here runs a cleanup except through
/// `CleanCardsOperations`, so every Clean takes one path: fresh preview of exactly the control's scope, `ConfirmDialog`, run (CS4).
struct CleanFlowScreen: View {
    enum Kind: Equatable {
        case smartClean
    }

    let state: AppState
    let kind: Kind
    @Environment(\.permissions) private var permissions
    /// The Smart Clean card whose Review panel is open.
    @State private var reviewingCard: String?

    var body: some View { smartCleanPage }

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
                requestSmartClean(SmartCleanRefreshConfirmation.scope(removal: $0, clean: clean, folder: folder?.display), clean: clean,
                                  screen: .cachesLogs)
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
            // The Disk map's click on a card (`AppState.openCleanReview(card:)`), on opening or while the page is already shown.
            .onAppear { takeReviewRequest() }
            .onChange(of: state.smartCleanReviewRequest) { takeReviewRequest() }
    }

    private func takeReviewRequest() {
        guard let id = state.smartCleanReviewRequest else { return }
        state.smartCleanReviewRequest = nil
        reviewingCard = id
    }

    private func folderView(_ folder: SmartCleanFolder) -> SmartCleanFolderView {
        SmartCleanFolderView(path: folder.path, fromStorage: folder.fromStorage, clear: { state.leaveSmartCleanFolder() },
                             backToStorage: { state.backToStorage(from: folder) },
                             findLargeFiles: { state.openLargeFiles(folder: folder.path, fromStorage: folder.fromStorage) },
                             findLargeFilesBlocked: state.largeFilesFolderHeldReason)
    }

    // MARK: Smart Clean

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
}

import SwiftUI

/// Routes a screen to its new-look page (`ProcessesView` asks `AppState.newLookPage(for:)` first).
struct NewLookPageView: View {
    let state: AppState
    let page: NewLookPage

    var body: some View {
        switch page {
        case .overview: LookOverviewPage(state: state)
        case .memory: LookMemoryPage(state: state)
        case .cpu: LookCPUPage(state: state)
        case .storage: LookStorageMergedPage(state: state)
        case .largeFiles: LookLargeFilesPage(state: state)
        case .browsers: LookBrowsersPage(state: state)
        case .loginItems: LookLoginItemsPage(state: state)
        case .duplicates: LookDuplicatesPage(state: state)
        }
    }
}

import SwiftUI

/// The Large Files page (WL-U13; ledger DS85 to DS88;
/// LV-L1 to LV-L7), the screen's page: the toolbar page, `LookLargeFilesBoard`. The keyboard and the Move to Trash… flow go through
/// `LargeFilesPageActions`, Empty Trash through `AppState.emptyTrashAfterLargeFilesMove`. Opening the page never scans; nothing here
/// deletes for good.
struct LookLargeFilesPage: View {
    let state: AppState

    var body: some View {
        LookLargeFilesBoard(state: state)
    }
}

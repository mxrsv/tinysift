import SwiftUI
import TinyEngine

/// The full result of the last run, opened from the hero's Details (CL11): the existing per-item report in a sheet over the
/// list, which stays where it was. Scan Again here closes the sheet first.
struct CleanRunDetailsSheet: View {
    let clean: CleanState
    let report: FfiRemovalReport
    /// Fixture scenes only: the tab to show first.
    var firstTab: CleanOutcome?
    let close: () -> Void
    @Environment(\.permissions) private var permissions

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            CleanReportView(report: report, frees: clean.reportFrees, names: CleanCopy.runtimeNames(clean.categories),
                            adminItems: clean.adminItems, trashRows: CleanCopy.trashRows(clean.categories),
                            scanAgain: { close(); clean.scan() }, scanDisabled: clean.scanBlocked, firstTab: firstTab,
                            emptyTrash: report.bytesMovedToTrash > 0 ? { emptyTrash() } : nil,
                            perform: { runner($0) })
            HStack {
                Spacer()
                Button("Done", action: close).buttonStyle(.handDefault).keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(minWidth: CleanReviewSheet.minimumSize.width, idealWidth: CleanReviewSheet.defaultSize.width, maxWidth: .infinity,
               minHeight: CleanReviewSheet.minimumSize.height, idealHeight: CleanReviewSheet.defaultSize.height, maxHeight: .infinity)
    }

    private var runner: CleanFailureActionRunner {
        CleanFailureActionRunner(permissions: permissions, scanAgain: { [clean, close] in close(); clean.scan() })
    }

    /// FG3 on the release screen: the sheet closes, then the Trash row's own preview and red confirmation, over the Clean window.
    private func emptyTrash() {
        close()
        var operations = CleanCardsOperations(clean: clean, navigation: CleanCardsNavigation(), screen: .filesTrash, permissions: permissions)
        operations.screenScoped = false
        operations.emptyTrash()
    }
}

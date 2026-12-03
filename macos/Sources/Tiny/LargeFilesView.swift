import AppKit
import SwiftUI
import TinyEngine

/// The page's keyboard and its Move to Trash… flow, shared by today's page and the new look's (`LookLargeFilesPage`) so the two
/// cannot drift.
@MainActor enum LargeFilesPageActions {
    static func arrow(_ step: Int, in state: LargeFilesState) -> KeyPress.Result {
        guard !state.sections.isEmpty else { return .ignored }
        state.moveFocus(step)
        return .handled
    }

    /// Esc with the list focused closes the panel. With the panel focused it handles Esc itself.
    static func escape(_ state: LargeFilesState) -> KeyPress.Result {
        guard state.focusedFile != nil else { return .ignored }
        state.closeDetails()
        return .handled
    }

    static func quickLook(_ state: LargeFilesState) -> KeyPress.Result {
        guard let file = state.focusedFile else { return .ignored }
        QuickLookPanel.shared.show(file.quickLookPath)
        return .handled
    }

    /// `only` moves that one file from the details panel, through the same preview and the same dialog, with the panel's own words for that file.
    static func requestMove(_ state: LargeFilesState, only file: FfiLargeFile? = nil) {
        let single = file.map { LargeFilesDetails(file: $0, modified: nil).confirmation }
        state.requestMove(only: file?.id) { copy, previewId in
            ConfirmDialog.confirmMove(single ?? copy, unavailable: { state.finishConfirmation(false, previewId: previewId) },
                                      finish: { state.finishConfirmation($0, previewId: previewId) })
        }
    }

    /// Group 5's main action: the app that owns the item, or the item in Finder when that app cannot be opened.
    static func openOwner(_ file: FfiLargeFile) {
        if !LargeFilesOwnerApp.open(file) { Finder.reveal(file.path) }
    }
}

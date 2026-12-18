import SwiftUI

extension AppState {
    /// Large Files' Empty Trash, on today's page and the new look's (`LookLargeFilesPage`): the Trash row's own preview and red
    /// confirmation (FG3); `finished` runs when the Trash was emptied.
    /// `refused`: the run stopped because macOS refused TinySift's control of Finder; the move's notice then stays and says so
    /// instead of closing as `finished` does.
    func emptyTrashAfterLargeFilesMove(refused: @escaping @MainActor () -> Void = {}, _ finished: @escaping @MainActor () -> Void) {
        // Only this run's report counts: a run that never started leaves an earlier one readable.
        let earlier = clean.reportRun
        LargeFilesTrash.empty(clean: clean, navigation: cleanNavigation,
                              finished: {
                                  // Only a Trash that was emptied ends the move's line and its Undo; a run that never started, threw or
                                  // failed leaves them standing.
                                  switch LargeFilesTrash.outcome(ran: self.clean.reportRun != nil && self.clean.reportRun != earlier, report: self.clean.report) {
                                  case .refused:
                                      self.permissions.noteAutomationDenied()
                                      refused()
                                  case .emptied:
                                      // Core keeps a privacy clean's backup in the Trash: only an emptied Trash ends Browsers' Undo.
                                      self.browsers.trashEmptied()
                                      finished()
                                  case .notEmptied: break
                                  }
                                  // The sidebar's disk reading and dot follow what was just freed.
                                  _ = self.storage.refreshCapacity()
                              })
    }
}

extension AppState {
    /// A finished run on the shared clean state emptied the Trash (its Trash row's outcome): Browsers' Undo ends with the backup in it.
    func noteTrashEmptied() { browsers.trashEmptied(by: clean.report) }
}

private struct FindLargeFilesKey: EnvironmentKey { static let defaultValue: (@MainActor () -> Void)? = nil }

extension EnvironmentValues {
    /// Opens the Large Files page from Storage Explorer's capacity card; nil where the page is not offered.
    var findLargeFiles: (@MainActor () -> Void)? {
        get { self[FindLargeFilesKey.self] }
        set { self[FindLargeFilesKey.self] = newValue }
    }
}

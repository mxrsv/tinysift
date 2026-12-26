import Foundation
import TinyEngine

// Empty Trash pressed on a tool's sheet (Large Files, Duplicates, Projects, Browsers, Applications): the Trash row's own preview and red
// confirmation, then what the sheet says of it (spec 2026-12-24-empty-trash-step). Logic only.
//
// Public API
//   AppState.emptyTrashAfterLargeFilesMove(on:present:refused:_:)   the press; `on` is the sheet that then says what was freed
//   AppState.trashFreed(on:)                                        that sheet's line
//   AppState.emptyTrashHeld                                         why the press cannot start now

extension AppState {
    typealias TrashDialog = @MainActor (CleanState, ConfirmationCopy, String, @escaping @MainActor (Bool) -> Void) -> Void

    /// Large Files' Empty Trash, on today's page and the new look's (`LookLargeFilesPage`): the Trash row's own preview and red
    /// confirmation (FG3); `finished` runs when the Trash was emptied.
    /// `refused`: the run stopped because macOS refused TinySift's control of Finder; the move's notice then stays and says so
    /// instead of closing as `finished` does.
    /// `place`: the tool's sheet it was pressed on, which then says what was freed while it stays open (`EmptyTrashSwitch`). Leaving that
    /// sheet before the confirmation is up drops the press. `present` replaces the dialog in checks.
    func emptyTrashAfterLargeFilesMove(on place: BoardSheet.Kind? = nil,
                                       present: TrashDialog? = nil,
                                       refused: @escaping @MainActor () -> Void = {}, _ finished: @escaping @MainActor () -> Void) {
        // Only this run's report counts: a run that never started leaves an earlier one readable.
        let earlier = clean.reportRun
        let place = EmptyTrashSwitch.isOn ? place : nil
        LargeFilesTrash.empty(clean: clean, navigation: cleanNavigation, ask: place == nil ? CleanAsk() : boardCleanAsk(), confirm: present,
                              unasked: { if place != nil { self.sayTrashNotAsked() } },
                              finished: {
                                  // Only a Trash that was emptied ends the move's line and its Undo; a run that never started, threw or
                                  // failed leaves them standing.
                                  let ran = self.clean.reportRun != nil && self.clean.reportRun != earlier
                                  switch LargeFilesTrash.outcome(ran: ran, report: self.clean.report) {
                                  case .refused:
                                      self.permissions.noteAutomationDenied()
                                      refused()
                                      // Browsers' line has no words for it, and a sheet that closed has no line.
                                      if let place, place == .browsers || self.boardSheet?.kind != place {
                                          self.actions.post(ActionNotice(tone: .warning, text: PermissionCopy.trashNotEmptied))
                                      }
                                  case .emptied:
                                      // Core keeps a privacy clean's backup in the Trash: only an emptied Trash ends Browsers' Undo.
                                      self.browsers.trashEmptied()
                                      finished()
                                      guard let place, let report = self.clean.report else { return }
                                      self.sayTrashFreed(report, place: place)
                                  case .notEmptied:
                                      // The sheet's line and its Empty Trash stay as they were, so why it is still there is said beside them.
                                      guard place != nil else { return }
                                      self.sayTrashNotEmptied(ran: ran)
                                  }
                              })
    }

    /// An emptied Trash's figure: on the sheet it was pressed on, else once in a toast (that sheet went while Finder worked, or it was
    /// pressed on the board, `place` nil).
    func sayTrashFreed(_ report: FfiRemovalReport, place: BoardSheet.Kind?) {
        let record = clean.runRecorder.current
        let emptied = EmptiedTrash(place: place ?? .disk, freed: report.bytesFreed, upperBound: report.bytesFreedIsUpperBound, startedAt: record?.startedAt)
        guard place == nil || boardSheet?.kind != place else { emptiedTrash = emptied; return }
        let freed = TrashFreed.make(emptied, record: record)
        actions.post(ActionNotice(tone: .success, text: [freed.title, freed.detail].compactMap { $0 }.joined(separator: ". ")))
    }

    /// No confirmation came up, and nothing else says why. With no reason to give, something the person did meanwhile dropped the press (a
    /// tick, a second press).
    func sayTrashNotAsked() {
        guard let why = clean.error?.message ?? clean.scanFailure ?? clean.protection.blockedReason else { return }
        actions.post(ActionNotice(tone: .warning, text: why))
    }

    /// A confirmed Empty Trash that left the Trash as it was, or only partly emptied. `ran`: this press produced a report of its own.
    func sayTrashNotEmptied(ran: Bool) {
        guard ran, let report = clean.report else {
            // Core refused or broke off.
            if let error = clean.error { actions.post(ActionNotice(tone: .warning, text: error.message)) }
            return
        }
        let why = CleanFailureGroup.groups(report, trashRows: CleanCopy.trashRows(clean.categories)).first?.sentence
        actions.post(ActionNotice(tone: .warning, text: [BoardResult.notEmptiedTitle + ".", why].compactMap { $0 }.joined(separator: " ")))
    }
}

extension AppState {
    /// What the sheet `place` shows of the Trash it emptied; nil when it did not, or its line was closed or ended by a later write.
    func trashFreed(on place: BoardSheet.Kind) -> TrashFreed? {
        guard let emptied = emptiedTrash, emptied.place == place else { return nil }
        return TrashFreed.make(emptied, record: clean.runRecorder.current)
    }

    /// Why an Empty Trash on a tool's sheet cannot start now.
    var emptyTrashHeld: String? {
        if let scan = runningScans.first { return "\(scan.holdsUp). \(CleanCopy.waitForIt)" }
        if let write = runningWrite(besides: .clean) { return RunningScan.waitFor(write) }
        return clean.isBusy ? CleanCopy.waitForAction : nil
    }
}

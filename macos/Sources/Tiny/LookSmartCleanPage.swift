import SwiftUI

// Smart Clean's page (LV-S1 to LV-S5, LV-B1, LV-B4, LV-C3, LV-I3; plan task 09; function list
// section Smart Clean and owner items 21 to 29). Mock,
// `page=smart` with `view=default|sidle|sscan|sclean|sdone`. Drawn by `SmartCleanRefreshPage`. It reads the router state and actions and
// runs no cleanup of its own (CS4): the toolbar's Clean hands `layout.selection` to `cleanRoundButton`, so the confirmation, the FFI
// consent contract and the tick locks are unchanged.
//
// The frame: the toolbar (the name and its status, the page's controls, the one filled Clean at the trailing end; none on Idle, where
// Start Scan sits in the body, LV-B1's exception), then a main column and a right column 2.47 : 1. The main column is the hub on Idle,
// Scanning, Cleaning and Done (`LookSmartCleanHub`) and the hero with the table on Results (`LookSmartCleanResults`); the right column
// is one state card (`LookSmartCleanRail`) and `Scan automatically` last. A row's `›` opens Review as a modal over the page (RM1), so the columns never change width. Notices float over the page's foot (`LookFloatingNotice`, owner
// item 24) and shift nothing above them.

struct LookSmartCleanPage<Panel: View>: View {
    let page: SmartCleanRefreshPage<Panel>
    @Environment(\.permissions) private var permissions
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    static var cleanTitle: String { "Clean" }
    static var nothingTicked: String { "Tick a category to clean it." }
    static var stop: String { "Stop" }
    static var scanAgain: String { LookRescanButton.title }

    var body: some View {
        // Mock `.note` (index.html:391; owner, 2026-11-22): on Results the notice is a line right under the list; on every other state
        // it floats over the page's foot, as before.
        let notice = self.notice
        let inline = isResults ? notice : nil
        let floating = isResults ? nil : notice
        VStack(alignment: .leading, spacing: 0) {
            // R1 says the groups macOS left unread, the ones UR-M4 named beside the status
            // included: one pill, its sentence in the tooltip, and Review Permissions among the controls. On a folder the scope chip
            // follows the title (folder-scope FS7).
            LookPageToolbar(title: SmartCleanPlaces.title, status: status, primary: nil, scope: chip) { controls }
            columns(footRoom: floating == nil ? 0 : LookFloatingNotice.clearance, notice: inline)
        }
        .padding(.horizontal, LookFrame.side).padding(.bottom, LookFrame.bottom)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .lookReviewModal(isOpen: page.reviewing != nil, onClose: page.actions.closeReview) { page.panel }
        .lookFloatingNotice { if let floating { floating } }
        .animation(reduceMotion ? nil : Theme.Motion.base, value: notice?.title)
        .lookSurface(.panel)
        .lookAppearance()
    }

    // MARK: Toolbar

    private var status: LookPageStatus {
        let done: SmartCleanRefreshDone? = if case .done(let done) = page.drawn { done } else { nil }
        let rows = page.drawn.table?.rows.count ?? 0
        return LookSmartCleanStatus.make(state: page.drawn.state, waiting: page.status.isWaiting, rows: rows, byHand: page.manual.count,
                                         stopped: done?.stopped ?? false, failed: page.clean.error != nil, scanStopped: page.clean.stoppedScanSaid,
                                         leftSome: done?.leftSome ?? false, unread: unread, access: access)
    }

    /// The groups the last scan could not read in full, on Results only (R1).
    private var unread: [String] {
        guard isResults else { return [] }
        return SmartCleanUnread.names(categories: page.clean.categories, rowOrder: page.drawn.table?.rows.map(\.id) ?? [], cards: page.clean.smartCards)
    }

    /// What Full Disk Access reads (R8); unknown without the guides (snapshot fixtures that draw none).
    private var access: UnreadAccess { permissions.map { UnreadAccess($0.observation(.fullDiskAccess)) } ?? .unknown }

    /// Why Clean is inert: a scan or a clean runs, or another feature's scan holds every write up (PR10).
    private var cleanInertReason: String? { page.status.inertReason ?? page.status.cleanHeldBy }

    /// The toolbar carries no Clean on any Smart Clean state: on Results it is the hero's forward button, on Done the foot of `Left to clean`
    /// (owner, 2026-12-06), titled `Clean N selected…`.
    private var doneForward: LookToolbarPrimary? {
        guard case .done(let done) = page.drawn else { return nil }
        var button = cleanButton(for: done.table)
        button.figure = nil
        return LookToolbarPrimary(title: LookSmartCleanHero.doneCleanTitle(selected: done.table.selectedCount), symbol: button.symbol,
                                  enabled: button.enabled, help: button.help, keepsPanel: true, action: button.action)
    }

    /// Clean for the ticked set of `table`: the hero's forward button (Results), the foot of `Left to clean` (Done).
    private func cleanButton(for table: SmartCleanRefreshResults) -> LookToolbarPrimary {
        let band = table.band
        let inert = cleanInertReason
        return LookToolbarPrimary(title: Self.cleanTitle, figure: band.bytes > 0 ? band.figure : nil,
                                  symbol: removesForGood(table) ? Self.removeSymbol : Self.trashSymbol,
                                  enabled: band.canClean && inert == nil, help: inert ?? (band.canClean ? nil : Self.nothingTicked), keepsPanel: true) { [actions = page.actions] in actions.cleanRoundButton(table.layout.selection) }
    }

    static var trashSymbol: String { "trash" }
    static var removeSymbol: String { "xmark.bin" }

    /// DESIGN.md: `trash` when everything goes to the Trash, `xmark.bin` when something is removed for good. Read from what is known
    /// before the preview: the Trash switch, and the Trash category itself, which Empty Trash always deletes; the confirmation sheet
    /// has the exact split.
    private func removesForGood(_ table: SmartCleanRefreshResults) -> Bool {
        !page.clean.trashesRebuilt || table.rows.contains { $0.id == SmartCleanRefreshResults.trashCardID && $0.check != .off }
    }

    /// The folder the page lists, with its way back to the whole home (folder-scope FS7, FS8); not while its Clean or rule change runs, its
    /// preview is being built or its confirmation is open, as `AppState.leaveSmartCleanFolder` refuses then.
    private var chip: LookScopeChip? {
        page.folder.map { folder in LookScopeChip(path: folder.path, clearEnabled: !page.clean.holdsFolderPage, clear: folder.clear) }
    }

    /// `Scan Folder…` in every state (folder-scope FS6), then the state's own controls.
    @ViewBuilder private var controls: some View {
        if let pick = page.pickFolder {
            LookButton(title: FolderScopeCopy.scanFolder, leading: "folder", height: LookToolbarLayout.control, action: pick)
                .disabled(page.pickFolderBlocked != nil).help(page.pickFolderBlocked ?? FolderScopeCopy.smartCleanPickHelp)
        }
        stateControls
    }

    /// Results: the rescan (↻, ⌘R); Cleaning: Stop, on the toolbar only (owner item 27).
    @ViewBuilder private var stateControls: some View {
        switch page.drawn.state {
        case .results:
            let blocked = page.scanBlockedReason
            // R1: the guide left of the rescan, only where it has something to do (R8); the toolbar grows to the left, so ↻ and Clean
            // keep their place.
            if let permissions, !unread.isEmpty, access.offersReview { ReviewPermissionsButton(permissions: permissions) }
            LookRescanButton(held: blocked, action: page.actions.scan)
        case .cleaning:
            // Behind macOS's password dialog Stop cannot reach the run (`waitingForAuthentication`): off, and the tooltip says where to cancel.
            let held = SmartCleanRefreshPageRules.stopHeld(page.clean)
            LookButton(title: Self.stop, height: LookToolbarLayout.control, action: page.actions.stop)
                .disabled(held != nil).help(held ?? Self.stop)
        case .idle, .scanning, .done:
            EmptyView()
        }
    }

    // MARK: Columns

    private var isResults: Bool {
        if case .results = page.drawn { true } else { false }
    }

    private func columns(footRoom: CGFloat, notice: LookFloatingNotice?) -> some View {
        GeometryReader { proxy in
            let beside = showsRail
            let room = max(0, proxy.size.width - (beside ? LookFrame.columns : 0))
            let side = beside ? railWidth(room: room) : 0
            HStack(alignment: .top, spacing: beside ? LookFrame.columns : 0) {
                main(footRoom: footRoom, notice: notice).frame(width: max(0, room - side), height: proxy.size.height)
                if beside { LookSmartCleanRail(page: page, forward: doneForward).frame(width: side, height: proxy.size.height, alignment: .top) }
            }
        }
    }

    /// On a folder the page is one column (folder-scope FS9) but while a Clean runs and once it is done, when the rail holds what the run
    /// takes and `Left to clean`.
    private var showsRail: Bool {
        guard page.folder != nil else { return true }
        switch page.drawn {
        case .cleaning, .done: return true
        case .idle, .scanning, .results: return false
        }
    }

    /// The rail's width beside the main column. Done's `Left to clean` rows keep their names and figures: there the rail is never narrower
    /// than `LookSmartCleanTableLayout.doneRailMinimum`, which leaves the main column room for its figure in a 1024 pt window.
    private func railWidth(room: CGFloat) -> CGFloat {
        let share = room / (SmartCleanRefreshPage<Panel>.mainShare + 1)
        if case .done = page.drawn { return max(share, LookSmartCleanTableLayout.doneRailMinimum) }
        return share
    }

    @ViewBuilder private func main(footRoom: CGFloat, notice: LookFloatingNotice?) -> some View {
        let folder = page.folder
        switch page.drawn {
        case .idle:
            // A folder's first scan asks for nothing: the Welcome page's skipped permission step is the whole home's (R7).
            LookSmartCleanHub.Idle(waiting: page.status.isWaiting, blockedReason: page.scanBlockedReason, folder: folder != nil,
                                   asksAccess: page.status.isWaiting || folder != nil ? nil
                                       : ScanAccessAsk.of(permissions, pending: .smartClean, scan: page.actions.scan),
                                   scan: page.actions.scan)
        case .scanning(let startedAt, let finished):
            LookSmartCleanHub.Scanning(tracker: page.tracker, startedAt: startedAt, finished: finished, folder: folder != nil, stop: page.actions.stop)
        case .results(let results) where folder != nil && results.rows.isEmpty:
            // FS9: a folder with no build output offers the other tool on the same folder.
            LookSmartCleanHub.FolderEmpty(scanBlockedReason: page.scanBlockedReason, scan: page.actions.scan,
                                          findLargeFiles: folder?.findLargeFiles ?? {}, findLargeFilesBlocked: folder?.findLargeFilesBlocked)
                .padding(.bottom, footRoom)
        case .results(let results):
            LookSmartCleanResults(results: results, clean: page.clean, scanBlockedReason: page.scanBlockedReason, actions: page.actions,
                                  reviewing: page.reviewing?.groupID,
                                  enters: page.entering == .results, freeNow: page.disk?.free, notice: notice,
                                  heroLabel: folder == nil ? SmartCleanBand.label : FolderScopeCopy.heroLabel,
                                  forward: cleanButton(for: results))
                .padding(.bottom, footRoom)
        case .cleaning(_, let plan, _):
            LookSmartCleanHub.Cleaning(plan: plan, meter: page.meter, waitingForAuthentication: page.clean.waitingForAuthentication)
        case .done(let done):
            LookSmartCleanHub.Done(done: done, freeSpace: freeSpace, scanBlockedReason: page.scanBlockedReason, scan: page.actions.scan,
                                   emptyTrash: page.emptyTrash, perform: page.perform, folder: folder)
        }
    }

    /// Done's before/after: the reading before the run, the disk now.
    private var freeSpace: LookSmartCleanFreeSpace? {
        LookSmartCleanFreeSpace(before: page.clean.runRecorder.current?.freeSpace.first?.freeBytes, now: page.disk?.free,
                                capacity: page.disk?.capacity)
    }

    // MARK: Notice

    /// The notices (`CleanCardsStatusBars`), one at a time on the shared floating notice (owner item 24): another feature's run with
    /// Stop, then a failed scan, preview or run with Scan Again, then the Finder consent note before a clean that empties the Trash.
    private var notice: LookFloatingNotice? {
        guard page.notices else { return nil }
        let clean = page.clean
        if clean.phase == .executing {
            let progress = clean.progress
            let line = progress.map { update in update.total.map { "\(update.completed) of \($0) · \(update.message)" } ?? update.message }
            let waiting = clean.waitingForAuthentication
            let text = waiting ? "\(CleanCopy.waitingForAuthentication) \(CleanCopy.authenticationNote)"
                : (clean.reportFrees ? "Cleaning…" : "Moving items to the Trash…") + (line.map { " " + $0 } ?? "")
            return LookFloatingNotice(mark: .running, title: text, actions: waiting ? [] : [LookNoticeAction(title: Self.stop, action: page.actions.stop)],
                                      announces: false)
        }
        if let error = clean.error {
            return LookFloatingNotice(mark: clean.stoppedScanSaid ? .info : .warning, title: error.message, actions: error.needsRescan
                ? [LookNoticeAction(title: Self.scanAgain, enabled: page.scanBlockedReason == nil, action: page.actions.scan)] : [])
        }
        if clean.previewUsesFinder, clean.phase == .ready, !clean.previewSelection.isEmpty, let permissions {
            let blocked: Bool
            switch permissions.observation(.finderAutomation) {
            case .observed: return nil
            case .blocked: blocked = true
            case .checking, .notVerified: blocked = false
            }
            let text = PermissionCopy.finderConsent(blocked: blocked, removesForGood: clean.removesForGood, emptiesTrash: clean.previewEmptiesTrash)
            return LookFloatingNotice(mark: .info, title: text, actions: blocked
                ? [LookNoticeAction(title: "Open Automation Settings") { permissions.openSystemSettings(.finderAutomation) }] : [], wraps: true)
        }
        return nil
    }
}

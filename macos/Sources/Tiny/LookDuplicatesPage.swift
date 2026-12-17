import SwiftUI
import TinyEngine

// The Duplicates page (spec tiny-cli 2026-12-04-duplicates-page; mock `mock/src/mock.js`): the toolbar (`Duplicates`, the status,
// `Scan Folder…`, Review Permissions where folders could not be read, `Scan again`), then either the hub (not scanned, scanning,
// empty, failed) or the results: the hero with `Move <size> to Trash…`, the strip and its legend, the kind chips with Select all and
// one row per group. Past the hero one line sticks to the page's top with the figure, the strip and the button. A group's copies open in
// the shared Review modal; the move runs under a floating notice that turns into the result with Undo. The page draws
// `DuplicatesState`; nothing here moves a file except `requestMove`, the one path (fresh preview, confirmation, move).
//
// Public API
//   LookDuplicatesPage(state:)    the page, listed in development builds only (`DuplicatesSwitch`)
//   DuplicatesMetrics             the sizes the mock fixes that no token holds

struct LookDuplicatesPage: View {
    let state: AppState
    @Environment(\.permissions) private var permissions
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The hero has scrolled away: the folded line shows.
    @State private var folded = false

    /// The folder the page lists (R1), whose own state it draws; nil on the whole home.
    private var folder: DuplicatesFolder? { state.duplicatesFolder }
    private var page: DuplicatesState { folder?.state ?? state.duplicates }

    /// A list is on screen: under review, confirming, moving or after a run.
    private var listed: Bool {
        switch page.phase {
        case .results, .confirming, .moving, .done: true
        case .notScanned, .scanning, .empty, .failed: false
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            LookPageToolbar(title: AppState.Screen.duplicates.title, status: DuplicatesPageStatus.of(page), scope: chip) { controls }
                .padding(.horizontal, LookFrame.side)
            if listed {
                results
            } else {
                LookDuplicatesHub(page: page, folder: folder?.display)
                    .padding(.horizontal, LookFrame.side)
            }
        }
        // Each state draws its own page: the fold and an open modal never carry between the whole home and a folder.
        .id(ObjectIdentifier(page))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .lookSurface(.panel)
        .lookReviewModal(isOpen: page.detailsShown != nil, onClose: page.closeDetails) { modal }
        .lookFloatingNotice { toast }
        .animation(reduceMotion ? nil : Theme.Motion.base, value: page.phase)
    }

    // MARK: Toolbar

    private var chip: LookScopeChip? {
        folder.map { folder in LookScopeChip(path: folder.path, clearEnabled: !folder.state.holdsFolderPage) { state.leaveDuplicatesFolder() } }
    }

    /// `Scan Folder…` and `Scan again` in every state, off while a scan or a move runs (rulebook "Buttons stay put"); the permissions
    /// guide between them where folders could not be read.
    @ViewBuilder private var controls: some View {
        let held = state.duplicatesFolderHeldReason
        LookButton(title: FolderScopeCopy.scanFolder, height: LookToolbarLayout.control) { state.pickFolder(for: .duplicates) }
            .disabled(held != nil).help(held ?? FolderScopeCopy.duplicatesPickHelp)
        if let permissions, !page.unreadableFolders.isEmpty, page.phase != .scanning, page.phase != .notScanned {
            ReviewPermissionsButton(permissions: permissions)
        }
        let blocked = page.scanBlocked || page.phase == .confirming || page.phase == .moving
        LookRescanButton(held: blocked ? scanHeld : nil) { page.scan() }
    }

    private var scanHeld: String {
        if page.isScanning { return DuplicatesCopy.scanning }
        if page.phase == .moving { return DuplicatesCopy.movingStatus }
        return page.scanElsewhere() ?? state.runningWrite(besides: .duplicates).map(RunningScan.waitFor) ?? DuplicatesCopy.busyTitle
    }

    // MARK: Results

    private var results: some View {
        let max = page.groups.map(\.extra).max() ?? 0
        return ZStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 0) {
                LookDuplicatesHero(page: page, folded: false, move: requestMove)
                    .background {
                        // The hero's foot in the page's own space: once it is above the top, the folded line shows.
                        GeometryReader { geometry in
                            Color.clear.preference(key: DuplicatesHeroFoot.self, value: geometry.frame(in: .named(Self.space)).maxY)
                        }
                    }
                if page.phase == .done, let problem = page.problem {
                    LookDuplicatesSkipped(lines: problem.components(separatedBy: "\n")).padding(.top, Theme.Space.s3)
                }
                if page.phase != .done {
                    LookDuplicatesChips(page: page).padding(.top, Theme.Space.s5)
                }
                LookDuplicatesTable(page: page, largest: max).padding(.top, Theme.Space.s3)
                if page.sharedGroups > 0 {
                    HStack(spacing: Theme.Space.s1) {
                        Image(systemName: "info.circle").font(.icon(.small)).accessibilityHidden(true)
                        Text(DuplicatesCopy.shared(page.sharedGroups))
                    }
                    .font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(1)
                    .padding(.top, Theme.Space.s3).padding(.leading, Theme.Space.s2)
                }
            }
            .padding(.top, Theme.Space.s1)
            .padding(.bottom, LookFloatingNotice.clearance)
            // The side margin is inside the scroll, so its scroller sits at the window's edge and not on the rows.
            .padding(.horizontal, LookFrame.side)
            .lookTableScroll(rows: page.phase == .done ? page.groups.count : page.visibleGroups.count)
            if folded {
                LookDuplicatesHero(page: page, folded: true, move: requestMove)
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: -Theme.Space.s2)))
            }
        }
        .coordinateSpace(.named(Self.space))
        .onPreferenceChange(DuplicatesHeroFoot.self) { foot in
            let fold = foot < 0
            guard fold != folded else { return }
            withAnimation(reduceMotion ? nil : Theme.Motion.quick) { folded = fold }
        }
    }

    private static let space = "duplicates-page"

    private func requestMove() { DuplicatesPageActions.requestMove(page) }

    // MARK: The group's modal

    @ViewBuilder private var modal: some View {
        if let group = page.detailsShown {
            LookDuplicatesModal(group: group, page: page).id(group.id)
        }
    }

    // MARK: The floating notice: the move, its result with Undo, a problem

    @ViewBuilder private var toast: some View {
        if page.phase == .moving {
            LookFloatingNotice(mark: .running, title: movingLine,
                               actions: [LookNoticeAction(title: DuplicatesCopy.stop, enabled: !page.stopping) { page.stopMove() }])
        } else if let notice = page.notice {
            // The result names what stayed in the hero's lines, so the notice's mark warns when a group was skipped.
            LookFloatingNotice(mark: page.lastRun != nil ? (page.skippedNow.isEmpty ? .ok : .warning) : .info, title: notice,
                               actions: page.canUndo ? [LookNoticeAction(title: DuplicatesCopy.undo) { page.undo() }] : [], wraps: true,
                               dismiss: page.isWorking ? nil : { page.dismissNotice() })
        } else if page.phase != .done, let problem = page.problem {
            LookFloatingNotice(mark: .warning, title: problem, wraps: true, dismiss: { page.dismissNotice() })
        }
    }

    /// `Moving 8 of 41 copies · 6,40 GB of 17,40 GB`: copies done of the total (estimated from core's link count, `DuplicatesState`)
    /// and the share of the ticked figure they stand for.
    private var movingLine: String {
        let total = page.tickedFigure
        let share = page.moved.total > 0 ? Double(page.moved.done) / Double(page.moved.total) : 0
        let freed = LargeFilesFigure(bytes: UInt64(Double(total.bytes) * share), isExact: total.isExact)
        return DuplicatesCopy.moving(page.moved.done, of: page.moved.total, freed: freed.text, of: total.text)
    }
}

/// Duplicates' one move, for the page and the board's sheet: a fresh preview of the ticked copies, the confirmation naming the keepers,
/// then the move.
@MainActor enum DuplicatesPageActions {
    static func requestMove(_ page: DuplicatesState) {
        page.requestMove { copy, previewID in
            ConfirmDialog.confirmMove(copy, unavailable: { page.finishConfirmation(false, previewId: previewID) }) { confirmed in
                page.finishConfirmation(confirmed, previewId: previewID)
            }
        }
    }
}

/// The hero's foot in the page's space, for the folded line.
private struct DuplicatesHeroFoot: PreferenceKey {
    static let defaultValue: CGFloat = .infinity
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = min(value, nextValue()) }
}

/// The sizes the mock fixes that no token holds (mock `stage.css`, 1 px = 1 pt).
enum DuplicatesMetrics {
    /// A group's row (mock `.row`, 52) and its columns: the tick, the file icon, `N files`, the bar, the figure, the chevron.
    static let row: CGFloat = 52, tickColumn: CGFloat = 22, icon: CGFloat = 24, filesColumn: CGFloat = 64, barColumn: CGFloat = 76,
               figureColumn: CGFloat = 84, chevronColumn: CGFloat = 20
    /// The folded line's height (mock `.mini`, 48).
    static let foldedLine: CGFloat = 48
    /// The strip under the hero (mock `.meter`, 10).
    static let strip: CGFloat = 10
    /// A copy's row in the modal (mock `.mrow`, 38) and its radio (16).
    static let copyRow: CGFloat = 38, radio: CGFloat = 16
}

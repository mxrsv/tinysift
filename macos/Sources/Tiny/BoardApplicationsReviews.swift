import AppKit
import SwiftUI
import TinyEngine

// What takes the Applications sheet's place in its frame (spec 2026-12-13-widget-board, D97, D212, D213; render "TinySift — Applications
// Sheet — Uninstall"): the uninstall review and its run, Homebrew's update review and the uninstall report, each with Back and Esc to the
// list. The words are today's (`UninstallCopy`, `CaskCopy`) and so is every step: Move goes through `UninstallState.requestMove` and
// `ConfirmDialog.confirmMove`, Update through `CaskState.update`; the report only reads the run's kept result.
//
// Public API
//   BoardUninstallReview(sheet:group:close:)        one app and its leftovers before anything moves, then the move with Stop
//   BoardUpdateReview(sheet:running:close:)         the updates to run, ticked, and Update
//   BoardUninstallReport(sheet:payoff:report:close:)   Show Details: each item of the run and what happened to it

/// The header of what took the list's place: Back, the app's icon when there is one, the title over one sentence, and Close. Esc is Back
/// (⌘[ too); with no way back (a move under way) neither shows and Close waits.
struct BoardApplicationsFaceHeader: View {
    var appPath: String?
    let title: String
    let text: String
    var backLabel = BoardApplicationsFaceHeader.backTitle
    let back: (() -> Void)?
    let close: () -> Void

    static let backTitle = "Back to Applications"

    /// Where the title starts, for the sentence under it: after Back and the icon, each with its gap.
    private var textLead: CGFloat {
        (back == nil ? 0 : BoardLayout.sheetButton + Theme.Space.s3) + (appPath == nil ? 0 : BoardLayout.sheetButton + Theme.Space.s3)
    }

    var body: some View {
        // The title centred on the buttons' 28 pt line, as every board sheet's heading is (`BoardSheetHeading`); the sentence under it.
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Theme.Space.s3) {
                if let back {
                    BoardSheetButton(symbol: "chevron.left", label: backLabel, action: back)
                        .keyboardShortcut(.cancelAction)
                        .help(backLabel)
                        .background { MenuShortcut(key: "[", disabled: false, action: back) }
                }
                if let appPath {
                    Image(nsImage: InstalledAppIcons.icon(for: appPath)).resizable()
                        .frame(width: BoardLayout.sheetButton, height: BoardLayout.sheetButton).accessibilityHidden(true)
                }
                Text(title).font(.scaled(.title, .title)).foregroundStyle(Theme.Look.Board.value)
                    .lineLimit(1).truncationMode(.middle).mayCutOff().accessibilityAddTraits(.isHeader)
                Spacer(minLength: Theme.Space.s3)
                BoardSheetButton(symbol: "xmark", label: "Close", action: close)
                    .disabled(back == nil)
                    .help("Close")
            }
            .frame(minHeight: BoardLayout.sheetButton)
            Text(text).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.caption).fixedSize(horizontal: false, vertical: true)
                .padding(.leading, textLead)
        }
        .padding(.horizontal, BoardLayout.sheetInset)
        .padding(.top, BoardLayout.sheetInset - BoardLayout.handleTop - BoardLayout.handleHeight)
        .padding(.bottom, Theme.Space.s3)
    }
}

/// A group's or a list's own line: its name over what to expect.
struct BoardApplicationsGroupTitle: View {
    let title: String
    var text = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.scaled(.body, .title)).foregroundStyle(Theme.Look.Board.value)
            if !text.isEmpty {
                Text(text).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        // On the rows' inset, where their ticks start, as a tool sheet's group line and the Review sheet's section labels are.
        .padding(.horizontal, BoardLayout.sheetRowInset)
        .padding(.top, Theme.Space.s2).padding(.bottom, Theme.Space.s1)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// One row's face in a review or the report: the board's row fill, 28 pt or as tall as its words.
extension View {
    func boardApplicationsRow() -> some View {
        padding(.horizontal, BoardLayout.sheetRowInset).padding(.vertical, Theme.Space.s1)
            .frame(maxWidth: .infinity, minHeight: BoardLayout.sheetRow, alignment: .leading)
            .boardRowFace()
    }
}

/// A warning with its step (a running app, an expired review, a refusal): the orange triangle, the sentence, the buttons, in the face of
/// a tool sheet's warning line.
struct BoardApplicationsBanner<Actions: View>: View {
    let text: String
    var symbol = Severity.warning.symbol
    @ViewBuilder var actions: Actions

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
            Image(systemName: symbol).font(.icon(.micro)).foregroundStyle(Theme.Look.Board.warning).accessibilityHidden(true)
            Text(text).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.label).fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
            Spacer(minLength: Theme.Space.s2)
            actions
        }
        // The face of a tool sheet's warning line (`BoardToolNotice`, Browsers' held line): no fill, its triangle and buttons on the
        // list's own edges.
        .padding(.vertical, Theme.Space.s2)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }
}

// MARK: Uninstall

struct BoardUninstallReview: View {
    let sheet: BoardApplicationsSheet
    let group: @MainActor (String) -> AppGroup?
    let close: () -> Void
    /// Why the banner's Quit was refused, in the running banner until the next check.
    @State private var quitRefusal: String?
    @FocusState private var focus: String?

    private var uninstall: UninstallState { sheet.uninstall }
    private var appName: String { uninstall.app?.name ?? "app" }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch uninstall.phase {
            // Finished only for the moment before the host closes the review: the run shows as complete, never as a report.
            case .executing, .finished: moving
            case .reviewing, .closed: review
            }
        }
        .onChange(of: uninstall.previewLoading) { _, loading in if loading { quitRefusal = nil } }
    }

    @ViewBuilder private var review: some View {
        BoardApplicationsFaceHeader(appPath: uninstall.app?.path, title: "Uninstall \(appName)",
                                    text: uninstall.preview?.homebrew.map { $0.refusal == nil } ?? false
                                        ? UninstallCopy.homebrewReview
                                        : "Choose what moves to the Trash. It stays there until you empty the Trash; nothing is deleted here.",
                                    backLabel: sheet.returnsOnBack ? BoardSheetCrumb.backTitle : BoardApplicationsFaceHeader.backTitle,
                                    back: { sheet.back() }, close: close)
        if let preview = uninstall.preview {
            groups(preview)
            footer(preview)
        } else {
            VStack(alignment: .leading, spacing: 0) { banners }
                .padding(.horizontal, BoardLayout.sheetInset)
            if uninstall.previewLoading {
                BoardSheetCentred { BoardToolMessage(title: "Checking \(appName) and the files it leaves behind…", spinning: true) { EmptyView() } }
            } else {
                Spacer(minLength: 0)
            }
        }
    }

    @ViewBuilder private var banners: some View {
        if let preview = uninstall.preview {
            switch preview.runState {
            case .running:
                BoardApplicationsBanner(text: quitRefusal ?? UninstallCopy.running(appName)) {
                    if let running = uninstall.app.flatMap({ group($0.path) }) {
                        // The one Quit path: it asks through the app's confirmation; once the app has quit, the review checks again.
                        BoardSheetButton(title: AppQuitLabel.title(for: appName)) { quit(running) }
                            .disabled(uninstall.previewLoading || uninstall.actions.blocker != nil)
                            .help(AppQuitLabel.spoken(for: appName))
                    }
                    checkAgain
                }
            case .unknown(let detail):
                BoardApplicationsBanner(text: UninstallCopy.runStateUnknown(appName, detail: detail), symbol: "questionmark.circle.fill") { checkAgain }
            case .notRunning: EmptyView()
            }
            // The list had it as removable; the review found that only Terminal removes it.
            if let cask = preview.homebrew, let refusal = cask.refusal {
                let words = UninstallCopy.homebrewRefusal(refusal, app: appName)
                BoardApplicationsBanner(text: "\(words.title) \(words.text)") {
                    if refusal != .neededByAnother { copyCommand(cask.command) }
                }
            }
            if !preview.leftoversSearched {
                BoardApplicationsBanner(text: UninstallCopy.leftoversNotSearched(preview.leftoversSkippedReason), symbol: "magnifyingglass") { EmptyView() }
            }
        }
        if let message = uninstall.message {
            BoardApplicationsBanner(text: message.text) {
                switch uninstall.recovery {
                case .none: EmptyView()
                case .reviewAgain:
                    BoardSheetButton(title: "Review Again") { uninstall.requestPreview(keepingMessage: false) }.disabled(uninstall.previewLoading)
                case .listAgain:
                    BoardSheetButton(title: "Close and Refresh") {
                        uninstall.close()
                        uninstall.list()
                    }
                }
            }
        }
    }

    private var checkAgain: some View {
        BoardSheetButton(title: "Check Again") { uninstall.requestPreview(keepingMessage: false) }.disabled(uninstall.previewLoading)
    }

    private func quit(_ group: AppGroup) {
        let uninstall = uninstall
        Task {
            switch await AppQuitControl.quit(group, actions: uninstall.actions) {
            case .declined, .blocked: break
            case .refused(let why): quitRefusal = why
            case .gone, .stillOpen, .unconfirmed: uninstall.requestPreview(keepingMessage: false)
            }
        }
    }

    private func groups(_ preview: FfiUninstallPreview) -> some View {
        let locked = preview.runState != .notRunning
        return BoardToolList(ids: [], rows: preview.items.count, focus: $focus, path: { _ in nil }, content: {
            banners
            ForEach(UninstallCopy.Group.allCases, id: \.self) { kind in
                let items = preview.items.filter { UninstallCopy.group(of: $0) == kind }
                if !items.isEmpty {
                    BoardApplicationsGroupTitle(title: kind.title, text: kind.subtitle)
                    BoardRows(items, id: \.itemId) { item in
                        BoardUninstallItemRow(item: item, kind: kind, uninstall: uninstall, locked: locked)
                    }
                }
            }
        })
    }

    /// The code's footer and button words (D212).
    private func footer(_ preview: FfiUninstallPreview) -> some View {
        let data = preview.items.filter(\.ownership.isPersonsData)
        let caption = UninstallCopy.selectionCaption(dataSelected: data.filter { uninstall.selection.contains($0.itemId) }.count,
                                                     hasData: !data.isEmpty, expires: uninstall.expiresAt)
        return HStack(alignment: .center, spacing: Theme.Space.s4) {
            VStack(alignment: .leading, spacing: Theme.Space.s1) {
                Text(UninstallCopy.selectionSummary(count: uninstall.selection.count, bytes: uninstall.selectedBytes))
                    .font(.scaled(.body)).foregroundStyle(Theme.Look.Board.value).numerals()
                Text(caption).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).numerals()
                    .fixedSize(horizontal: false, vertical: true)
                // A running or unknown app, and one only Terminal removes, is explained in the banner above.
                if preview.runState == .notRunning, preview.homebrew?.refusal == nil, let blocked = uninstall.moveBlockedReason {
                    Text(blocked).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.warning).fixedSize(horizontal: false, vertical: true)
                }
                FinderConsentNote()
            }
            Spacer(minLength: Theme.Space.s2)
            BoardActionButton(title: UninstallCopy.moveTitle(uninstall.selection.count), action: confirm).disabled(!uninstall.canMove)
        }
        .padding(.horizontal, BoardLayout.sheetInset)
        .padding(.vertical, BoardLayout.sheetCard)
        .overlay(alignment: .top) { Rectangle().fill(Theme.Look.Board.sheetRim).frame(height: 1) }
    }

    private func confirm() {
        let uninstall = uninstall
        guard let copy = uninstall.requestMove(), let previewId = uninstall.pendingConfirmation else { return }
        ConfirmDialog.confirmMove(copy, unavailable: { uninstall.confirmationUnavailable(previewId) },
                                  finish: { uninstall.finishConfirmation($0, previewId: previewId) })
    }

    // MARK: The move

    @ViewBuilder private var moving: some View {
        let update = uninstall.progress
        let total = max(update?.total ?? UInt64(uninstall.executedItems.count), 1)
        let done = uninstall.phase == .finished || uninstall.homebrewRuns ? total : min(update?.completed ?? 0, total)
        BoardApplicationsFaceHeader(appPath: uninstall.app?.path, title: "Moving to the Trash", text: progressLine(update, done: done, total: total),
                                    back: nil, close: {})
        VStack(alignment: .leading, spacing: Theme.Space.s4) {
            ProgressView(value: Double(done), total: Double(total)).progressViewStyle(.linear).accessibilityLabel("Uninstall progress")
            HStack(spacing: Theme.Space.s3) {
                BoardSheetButton(title: uninstall.stopping ? "Stopping…" : "Stop") { uninstall.stop() }
                    .keyboardShortcut(.cancelAction)
                    .disabled(uninstall.phase != .executing || uninstall.stopping || uninstall.homebrewRuns)
                Text("Stopping finishes the current item; the rest are not attempted.").font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, BoardLayout.sheetInset)
        Spacer(minLength: 0)
    }

    private func progressLine(_ update: FfiProgress?, done: UInt64, total: UInt64) -> String {
        if uninstall.homebrewRuns { return UninstallCopy.removingFromHomebrew(appName) }
        let current = update.map(\.message).flatMap { $0.hasPrefix("/") ? ($0 as NSString).lastPathComponent : nil }
            ?? uninstall.executedItems.first.map { ($0.path as NSString).lastPathComponent } ?? appName
        return "Checking \(current) again before it moves… \(done) of \(total) done"
    }
}

@MainActor private func copyCommand(_ command: String) -> some View {
    BoardSheetButton(title: "Copy Command") { SmartCleanManual.copy(command, to: .general) }.help(command)
}

/// One item of the review: its tick (the app's is fixed, an item that never moves keeps the slot empty so paths line up), the path over
/// what it holds or why it stays, its tag and its size. Selection goes through `UninstallState.toggle`.
private struct BoardUninstallItemRow: View {
    let item: FfiUninstallItem
    let kind: UninstallCopy.Group
    let uninstall: UninstallState
    let locked: Bool

    private var name: String { (item.path as NSString).lastPathComponent }
    private var included: Bool { uninstall.selection.contains(item.itemId) }

    var body: some View {
        HStack(spacing: BoardLayout.sheetRowSpace) {
            tick.frame(width: BoardLayout.sheetTick)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                    Text(verbatim: CleanReviewPresentation.abbreviate(item.path)).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.value)
                        .lineLimit(1).truncationMode(.middle).mayCutOff().help(item.path)
                    if item.kind == .appBundle, item.selectable { note("Always included").layoutPriority(1) }
                }
                if let held = item.heldBy { note(CleanCopy.protection(held), warns: !CleanCopy.protectionIsPlainFact(held)) }
                if let words = UninstallCopy.note(for: item, app: uninstall.app?.name, identifier: uninstall.app?.bundleId) { note(words) }
                if item.kind == .appBundle, let cask = uninstall.preview?.homebrew { note(UninstallCopy.installedWithHomebrew(cask.token)) }
            }
            Spacer(minLength: Theme.Space.s2)
            if let held = item.heldBy {
                Text(CleanCopy.protectionPill(held)).font(.scaled(.caption, .value)).foregroundStyle(Theme.Look.Board.label)
                    .lineLimit(1).fixedSize()
                    .padding(.horizontal, BoardLayout.sheetRowSpace).frame(height: BoardLayout.rowButton)
                    .background(Theme.Look.Board.button, in: Capsule())
            }
            Text(kind.tag).font(.scaled(.micro, .value)).foregroundStyle(Theme.Look.Board.caption).lineLimit(1).fixedSize()
                .frame(minWidth: BoardLayout.appsTag, alignment: .trailing)
            Text(CleanCopy.bytes(item.sizeBytes)).font(.scaled(.body, .value)).numerals().lineLimit(1).fixedSize()
                .foregroundStyle(included ? Theme.Look.Board.value : Theme.Look.Board.caption)
                .frame(minWidth: BoardLayout.appsSize, alignment: .trailing)
        }
        .boardApplicationsRow()
        .accessibilityElement(children: .contain)
    }

    private func note(_ text: String, warns: Bool = false) -> some View {
        Text(text).font(.scaled(.caption)).foregroundStyle(warns ? Theme.Look.Board.warning : Theme.Look.Board.caption)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var tick: some View {
        if item.selectable, item.kind == .appBundle {
            // The app is always part of an uninstall: a solid tick, not a disabled box that reads as unavailable.
            LookTickBox(mark: .on, size: BoardLayout.sheetTick)
                .help("Always included")
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(name), always included")
        } else if item.selectable {
            SmartCleanRefreshTick(check: included ? .on : .off, label: "Move \(name), \(CleanCopy.bytes(item.sizeBytes))",
                                  locked: locked || uninstall.pendingConfirmation != nil) { uninstall.toggle(item.itemId) }
        } else {
            Color.clear.frame(height: 1)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(name) is never moved")
        }
    }
}

// MARK: Updates

struct BoardUpdateReview: View {
    let sheet: BoardApplicationsSheet
    /// Bundle paths of the apps running now.
    var running: Set<String> = []
    let close: () -> Void
    @FocusState private var focus: String?

    private var cask: CaskState { sheet.cask }
    private var updates: [CaskUpdate] { cask.updatePreview?.updates ?? [] }
    /// Newer versions from anywhere but Homebrew, under review with them.
    private var releases: [AppRelease] { sheet.releases?.reviewed ?? [] }
    private var here: [AppRelease] { releases.filter { $0.way == .here } }
    private var chosen: Int { sheet.chosenUpdates(running: running) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            let count = updates.count + releases.count
            BoardApplicationsFaceHeader(title: CaskCopy.updateSheetTitle(count == 0 ? nil : count),
                                        text: releases.isEmpty ? CaskCopy.updateLine : AppReleasesCopy.headline(count),
                                        back: { sheet.back() }, close: close)
            if cask.previewLoading || cask.updatePreview == nil && releases.isEmpty {
                VStack(alignment: .leading, spacing: 0) { message }
                    .padding(.horizontal, BoardLayout.sheetInset)
                if cask.previewLoading {
                    BoardSheetCentred { BoardToolMessage(title: CaskCopy.checkingUpdates, spinning: true) { EmptyView() } }
                } else {
                    Spacer(minLength: 0)
                }
            } else {
                BoardToolList(ids: [], rows: count, focus: $focus, path: { _ in nil }) {
                    message
                    if !releases.isEmpty, !(updates.isEmpty && here.isEmpty) {
                        BoardApplicationsGroupTitle(title: AppReleasesCopy.here, text: hereText)
                    }
                    BoardRows(updates) { update in row(update) }
                    if let state = sheet.releases, !releases.isEmpty { BoardReleaseRows(releases: state, running: running) }
                    ForEach(Array((cask.updatePreview?.warnings ?? []).enumerated()), id: \.offset) { warning in
                        BoardApplicationsBanner(text: CaskCopy.envWarning(warning.element)) { EmptyView() }
                    }
                }
                // With nothing TinySift can update, each row's own button is the way on.
                if !(updates.isEmpty && here.isEmpty) { footer }
            }
        }
    }

    private var hereText: String {
        here.isEmpty ? AppReleasesCopy.onlyHomebrew : updates.isEmpty ? AppReleasesCopy.hereText : AppReleasesCopy.hereWithHomebrew
    }

    /// The state's notice with the one step it offers: a fresh review, or closing to read the list again.
    @ViewBuilder private var message: some View {
        if let notice = cask.message {
            BoardApplicationsBanner(text: notice.text) {
                switch cask.recovery {
                case .none: EmptyView()
                case .reviewAgain: BoardSheetButton(title: CaskCopy.reviewAgain) { cask.reviewAgain() }
                case .listAgain:
                    BoardSheetButton(title: CaskCopy.closeAndRefresh) {
                        cask.close()
                        cask.loadOutdated()
                    }
                }
            }
        }
    }

    private func row(_ update: CaskUpdate) -> some View {
        let ticked = cask.selection.contains(update.id)
        return HStack(spacing: BoardLayout.sheetRowSpace) {
            SmartCleanRefreshTick(check: ticked ? .on : .off, label: CaskCopy.updateRowSpoken(update), locked: false) { cask.toggle(update.id) }
                .frame(width: BoardLayout.sheetTick)
            CaskIconView(token: update.id, name: update.name, icon: AppsFlows.icon(cask), size: BoardLayout.sheetPicture)
            VStack(alignment: .leading, spacing: 2) {
                // Neither version is cut off: where the three do not fit one line, the versions take a line of their own.
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                        names(of: update)
                        versions(of: update).fixedSize()
                    }
                    VStack(alignment: .leading, spacing: BoardLayout.sheetRowLine) {
                        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) { names(of: update) }
                        versions(of: update).fixedSize(horizontal: false, vertical: true)
                    }
                }
                if update.isRunning { warning(CaskCopy.quitFirst) }
                if update.appMissing { warning(CaskCopy.appMissingNote) }
                if let refusal = update.refusal { warning(CaskStateCopy.refusal(refusal)) }
            }
            Spacer(minLength: Theme.Space.s2)
        }
        .boardApplicationsRow()
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private func names(of update: CaskUpdate) -> some View {
        Text(verbatim: update.name).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.value).lineLimit(1).truncationMode(.middle).mayCutOff()
            .help(update.name)
        Text(verbatim: releases.isEmpty ? update.id : AppReleasesCopy.withHomebrew).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption)
            .lineLimit(1).mayCutOff().help(update.id)
    }

    private func versions(of update: CaskUpdate) -> some View {
        Text(CaskCopy.versions(update)).font(.scaled(.caption, design: .monospaced)).foregroundStyle(Theme.Look.Board.label)
    }

    private func warning(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s1) {
            Image(systemName: Severity.warning.symbol).font(.icon(.micro)).accessibilityHidden(true)
            Text(text).font(.scaled(.caption)).fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Theme.Look.Board.warning)
    }

    private var footer: some View {
        HStack(spacing: Theme.Space.s4) {
            VStack(alignment: .leading, spacing: Theme.Space.s1) {
                Text(CaskCopy.selected(chosen, of: updates.count + here.count)).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.value).numerals()
                Text(CaskCopy.needsNetwork).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption).fixedSize(horizontal: false, vertical: true)
                if let blocked = sheet.updateBlocked(running: running) {
                    Text(blocked).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.warning).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: Theme.Space.s2)
            if cask.updateBlockedByRunning && !cask.previewLoading {
                BoardSheetButton(title: CaskCopy.reviewAgain) { cask.reviewAgain() }
            }
            BoardActionButton(title: CaskCopy.updateForward(chosen)) { sheet.updateChosen(running: running) }
                .disabled(!sheet.canUpdate(running: running))
        }
        .padding(.horizontal, BoardLayout.sheetInset)
        .padding(.vertical, BoardLayout.sheetCard)
        .overlay(alignment: .top) { Rectangle().fill(Theme.Look.Board.sheetRim).frame(height: 1) }
    }
}

// MARK: Report

struct BoardUninstallReport: View {
    let sheet: BoardApplicationsSheet
    let payoff: UninstallPayoff
    let report: FfiUninstallReport
    let close: () -> Void
    @FocusState private var focus: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            BoardApplicationsFaceHeader(appPath: payoff.appPath, title: UninstallCopy.reportTitle(report, app: payoff.appName),
                                        text: UninstallCopy.payoffRecovery(report), back: { sheet.back() }, close: close)
            BoardToolList(ids: [], rows: report.results.count, focus: $focus, path: { _ in nil }) {
                if let stopped = UninstallCopy.stopped(report.stopped) {
                    BoardApplicationsBanner(text: stopped) {
                        if report.stopped == .automationDenied { FinderRecoveryAction() }
                    }
                }
                if let homebrew = sheet.uninstall.homebrew, let left = UninstallCopy.homebrewLeft(homebrew.outcome, app: payoff.appName,
                                                                                                  emptied: sheet.uninstall.payoffTrash == .emptied) {
                    BoardApplicationsBanner(text: "\(left.title). \(left.text)" + UninstallCopy.homebrewSaid(homebrew.outcome)) {
                        if UninstallCopy.homebrewOffersCommand(homebrew.outcome) { copyCommand(homebrew.command) }
                    }
                }
                BoardRows(report.results, id: \.itemId) { result in BoardMoveResultRow(result: result) }
                if !payoff.left.isEmpty {
                    BoardApplicationsGroupTitle(title: UninstallCopy.leftTitle, text: UninstallCopy.leftText)
                    BoardRows(payoff.left) { left in row(left) }
                }
                // What is not listed above: shared, unverified and kept items, and an unticked cache.
                let others = payoff.unselectedCount - payoff.left.count
                if others > 0 {
                    Text(UninstallCopy.notSelected(others)).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption)
                        .frame(maxWidth: .infinity, alignment: .leading).padding(.top, Theme.Space.s2)
                }
            }
            HStack(spacing: Theme.Space.s4) {
                Text("Nothing is retried automatically.").font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption)
                Spacer(minLength: Theme.Space.s2)
                BoardActionButton(title: "Done") { sheet.back() }
            }
            .padding(.horizontal, BoardLayout.sheetInset)
            .padding(.vertical, BoardLayout.sheetCard)
            .overlay(alignment: .top) { Rectangle().fill(Theme.Look.Board.sheetRim).frame(height: 1) }
        }
    }

    private func row(_ left: UninstallPayoff.Left) -> some View {
        HStack(spacing: BoardLayout.sheetRowSpace) {
            // The review's tick column, empty: nothing was asked of this item.
            Color.clear.frame(width: BoardLayout.sheetTick, height: 1).accessibilityHidden(true)
            Text(verbatim: CleanReviewPresentation.abbreviate(left.path)).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.value)
                .lineLimit(1).truncationMode(.middle).mayCutOff().help(left.path)
            Spacer(minLength: Theme.Space.s2)
            Text(left.status).font(.scaled(.caption, .value)).foregroundStyle(Theme.Look.Board.label).lineLimit(1).fixedSize()
            Text(CleanCopy.bytes(left.sizeBytes)).font(.scaled(.body, .value)).numerals().lineLimit(1).fixedSize()
                .foregroundStyle(Theme.Look.Board.caption)
                .frame(minWidth: BoardLayout.appsSize, alignment: .trailing)
        }
        .boardApplicationsRow()
        .accessibilityElement(children: .combine)
    }
}

/// One item of a run and what happened to it: the uninstall report's row, and the Leftovers report's.
struct BoardMoveResultRow: View {
    let result: FfiUninstallItemResult
    var words: (FfiItemOutcome) -> String = UninstallCopy.outcome

    var body: some View {
        let outcome: ReportOutcome = switch result.outcome {
        case .movedToTrash: .moved
        case .failed: .failed
        case .skipped: .skipped
        case .notAttempted: .notAttempted
        }
        let warns = outcome == .failed || outcome == .skipped
        return HStack(spacing: BoardLayout.sheetRowSpace) {
            Image(systemName: outcome.symbol).font(.icon(.small, .value))
                .foregroundStyle(warns ? Theme.Look.Board.warning : Theme.Look.Board.label)
                // The review's tick column, so the paths do not move when the review turns into the report.
                .frame(width: BoardLayout.sheetTick).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: CleanReviewPresentation.abbreviate(result.path)).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.value)
                    .lineLimit(1).truncationMode(.middle).mayCutOff().help(result.path)
                if outcome != .moved {
                    Text(words(result.outcome)).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: Theme.Space.s2)
            Text(outcome == .moved ? "Moved to the Trash" : outcome.title).font(.scaled(.caption, .value))
                .foregroundStyle(warns ? Theme.Look.Board.warning : Theme.Look.Board.label).lineLimit(1).fixedSize()
            Text(CleanCopy.bytes(result.sizeBytes)).font(.scaled(.body, .value)).numerals().lineLimit(1).fixedSize()
                .foregroundStyle(Theme.Look.Board.caption)
                .frame(minWidth: BoardLayout.appsSize, alignment: .trailing)
        }
        .boardApplicationsRow()
        .accessibilityElement(children: .combine)
    }
}

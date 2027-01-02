import AppKit
import SwiftUI
import TinyEngine

// The Applications sheet's Leftovers list (`LeftoversState`): one row per app no longer on this Mac, with what it left, a tick and Show in
// Finder, then what may still be in use, only shown; the footer moves the ticked apps' files to the Trash after a confirmation. Every
// step is `LeftoversState`'s.
//
// Public API
//   BoardLeftoversView(leftovers:...)     the list or the message in its place, under the sheet's header and segments
//   BoardLeftoversRunView(leftovers:...)  the move with Stop, then its report, in the whole sheet

struct BoardLeftoversView: View {
    let leftovers: LeftoversState
    /// Opens the Full Disk Access guide; nil where it has nothing to do.
    var reviewAccess: (() -> Void)?
    @FocusState private var focus: String?
    @Environment(\.windowVisible) private var windowVisible

    /// The list's own scan waits for a window the person can see; it starts as the window comes back.
    private var scans: Bool { leftovers.needsScan && windowVisible }

    var body: some View {
        content.task(id: scans) { if scans { leftovers.scan(keepingMessage: true) } }
    }

    @ViewBuilder private var content: some View {
        switch leftovers.phase {
        case .idle:
            message(leftovers.scanHeld ?? LeftoversCopy.scanningTitle, spinning: true)
        case .scanning:
            message(leftovers.stopping ? LeftoversCopy.stoppingTitle : LeftoversCopy.scanningTitle, spinning: true)
        case .stopped:
            message(LeftoversCopy.stoppedTitle, text: leftovers.message)
        case .failed(let why):
            message(LeftoversCopy.failedTitle, text: [leftovers.message, why].compactMap { $0 }.joined(separator: " "))
        case .moving, .moved:
            // `BoardLeftoversRunView` has the sheet.
            EmptyView()
        case .loaded(let found, let containers):
            if let message = leftovers.message { BoardToolNotice(text: message) { EmptyView() } }
            if !containers {
                BoardToolNotice(text: LeftoversCopy.containersUnread) {
                    if let reviewAccess { BoardSheetButton(title: PermissionCopy.scanWarningAction, action: reviewAccess) }
                }
            }
            // Without containers or with an app nobody could identify, another notice says that nothing can be moved.
            let locked = containers && !found.movable && found.unidentifiedApps.isEmpty && !found.apps.isEmpty
            if !found.unreadPlaces.isEmpty { BoardToolNotice(text: locked ? LeftoversCopy.placesLock(found.unreadPlaces) : LeftoversCopy.placesUnread) { EmptyView() } }
            if !found.apps.isEmpty, !found.unidentifiedApps.isEmpty {
                BoardToolNotice(text: LeftoversCopy.unidentified(found.unidentifiedApps)) { EmptyView() }
            }
            if found.apps.isEmpty, found.unsure.isEmpty {
                message(LeftoversCopy.noneTitle, text: LeftoversCopy.noneText)
            } else {
                BoardToolList(ids: found.apps.map(\.appId) + found.unsure.map(\.rowID), rows: found.apps.count + found.unsure.count, lazy: true,
                              focus: $focus, path: { id in path(id, in: found) }, content: {
                    BoardRows(found.apps, id: \.appId) { app in
                        BoardLeftoversRow(leftovers: leftovers, app: app, apps: found.apps, movable: found.movable, focus: $focus).id(app.appId)
                    }
                    if !found.unsure.isEmpty {
                        unsureHeader.padding(.top, found.apps.isEmpty ? 0 : Theme.Space.s3).padding(.bottom, Theme.Space.s1)
                        BoardRows(found.unsure, id: \.rowID) { shown in BoardUnsureLeftoversRow(shown: shown, focus: $focus).id(shown.rowID) }
                    }
                })
                if found.movable, !found.apps.isEmpty { footer(count: found.apps.count) }
            }
        }
    }

    private func path(_ id: String, in found: FfiGoneApps) -> String? {
        found.apps.first { $0.appId == id }?.paths.first ?? found.unsure.first { $0.rowID == id }?.paths.first
    }

    private var unsureHeader: some View {
        VStack(alignment: .leading, spacing: BoardLayout.sheetRowLine) {
            Text(LeftoversCopy.unsureTitle).font(.scaled(.body, .title)).foregroundStyle(Theme.Look.Board.value).accessibilityAddTraits(.isHeader)
            Text(LeftoversCopy.unsureCaption).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.bottom, Theme.Space.s1)
    }

    private func footer(count: Int) -> some View {
        HStack(alignment: .center, spacing: Theme.Space.s4) {
            VStack(alignment: .leading, spacing: Theme.Space.s1) {
                Text(LeftoversCopy.selection(leftovers.selected, of: count)).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.value).numerals()
                Text(LeftoversCopy.selectionCaption).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption)
                    .fixedSize(horizontal: false, vertical: true)
                if let held = leftovers.moveHeld {
                    Text(held).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.warning).fixedSize(horizontal: false, vertical: true)
                }
                FinderConsentNote()
            }
            Spacer(minLength: Theme.Space.s2)
            BoardActionButton(title: LeftoversCopy.moveTitle, action: confirm).disabled(!leftovers.canMove)
        }
        .padding(.horizontal, BoardLayout.sheetInset)
        .padding(.vertical, BoardLayout.sheetCard)
        .overlay(alignment: .top) { Rectangle().fill(Theme.Look.Board.sheetRim).frame(height: 1) }
    }

    private func confirm() {
        let leftovers = leftovers
        guard let copy = leftovers.requestMove(), let listingId = leftovers.pendingConfirmation else { return }
        ConfirmDialog.confirmMove(copy, unavailable: { leftovers.confirmationUnavailable() },
                                  finish: { leftovers.finishConfirmation($0, listingId: listingId) })
    }

    private func message(_ title: String, text: String? = nil, spinning: Bool = false) -> some View {
        BoardSheetCentred { BoardToolMessage(title: title, text: text, spinning: spinning) { EmptyView() } }
    }
}

/// The move and its report, in the place of the list: a move under way offers only Stop, and nothing is retried.
struct BoardLeftoversRunView: View {
    let leftovers: LeftoversState
    let close: () -> Void
    @FocusState private var focus: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if case .moved(let report) = leftovers.phase { finished(report) } else { moving }
        }
    }

    @ViewBuilder private var moving: some View {
        let update = leftovers.progress
        BoardApplicationsFaceHeader(title: LeftoversCopy.movingTitle, text: line(update), back: nil, close: {})
        VStack(alignment: .leading, spacing: Theme.Space.s4) {
            // The new scan comes first and has no measure.
            ProgressView(value: update.map { Double($0.completed) }, total: Double(max(update?.total ?? 1, 1)))
                .progressViewStyle(.linear).accessibilityLabel("Move progress")
            HStack(spacing: Theme.Space.s3) {
                BoardSheetButton(title: leftovers.stopping ? "Stopping…" : "Stop") { leftovers.stop() }
                    .keyboardShortcut(.cancelAction)
                    .disabled(leftovers.stopping)
                Text("Stopping finishes the current item; the rest are not attempted.").font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.horizontal, BoardLayout.sheetInset)
        Spacer(minLength: 0)
    }

    private func line(_ update: FfiProgress?) -> String {
        guard let update, let total = update.total else { return LeftoversCopy.recheckLine }
        return "\(min(update.completed, total)) of \(total) done"
    }

    @ViewBuilder private func finished(_ report: FfiUninstallReport?) -> some View {
        BoardApplicationsFaceHeader(title: LeftoversCopy.reportTitle(report), text: report.map(UninstallCopy.payoffRecovery) ?? UninstallCopy.unknownDetail,
                                    back: { leftovers.done() }, close: close)
        BoardToolList(ids: [], rows: report?.results.count ?? 0, focus: $focus, path: { _ in nil }, content: {
            if let report {
                if let stopped = LeftoversCopy.stopped(report.stopped) {
                    BoardApplicationsBanner(text: stopped) {
                        if report.stopped == .automationDenied { FinderRecoveryAction() }
                    }
                }
                BoardRows(report.results, id: \.itemId) { result in BoardMoveResultRow(result: result, words: LeftoversCopy.outcome) }
            }
        })
        HStack(spacing: Theme.Space.s4) {
            Text("Nothing is retried automatically.").font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption)
            Spacer(minLength: Theme.Space.s2)
            BoardActionButton(title: "Done") { leftovers.done() }
        }
        .padding(.horizontal, BoardLayout.sheetInset)
        .padding(.vertical, BoardLayout.sheetCard)
        .overlay(alignment: .top) { Rectangle().fill(Theme.Look.Board.sheetRim).frame(height: 1) }
    }
}

/// One app that is gone: its tick, a placeholder for the icon that went with it, its name (`LeftoversCopy.title`), what it left
/// and when that last changed, the size, and Show in Finder. The button opens the largest item; the context menu names every one. An app a kept
/// path holds has no tick and says so; a list that is only for looking has none at all.
private struct BoardLeftoversRow: View {
    let leftovers: LeftoversState
    let app: FfiGoneApp
    /// The whole list, so two apps that would read the same are told apart.
    let apps: [FfiGoneApp]
    let movable: Bool
    var focus: FocusState<String?>.Binding

    var body: some View {
        HStack(spacing: BoardLayout.sheetRowSpace) {
            if movable { tick.frame(width: BoardLayout.sheetTick) }
            BoardLeftoversLine(title: LeftoversCopy.title(app, among: apps), whole: app.bundleId, reason: LeftoversCopy.reason(app, among: apps),
                               bytes: app.sizeBytes, heldBy: app.heldBy, ticks: movable)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(LeftoversCopy.spoken(app))
            BoardApplicationsRowAction(finder: true, label: BoardFinderButton.title, focus: focus, id: app.appId) { revealFirst(app.paths) }
        }
        .modifier(BoardLeftoversRowFrame(paths: app.paths, name: app.bundleId))
    }

    @ViewBuilder private var tick: some View {
        if app.heldBy == nil {
            SmartCleanRefreshTick(check: leftovers.selection.contains(app.appId) ? .on : .off, label: "Move what \(LeftoversCopy.spoken(app)) left",
                                  locked: !leftovers.canSelect(app)) { leftovers.toggle(app) }
        } else {
            Color.clear.frame(height: 1).accessibilityHidden(true)
        }
    }
}

/// Something that may still be in use: why, its size and Show in Finder, with no tick (core gives it no ID to move it by).
private struct BoardUnsureLeftoversRow: View {
    let shown: FfiUnsureLeftovers
    var focus: FocusState<String?>.Binding

    var body: some View {
        HStack(spacing: BoardLayout.sheetRowSpace) {
            BoardLeftoversLine(title: LeftoversCopy.title(shown), whole: shown.bundleId ?? shown.name, reason: LeftoversCopy.reason(shown), bytes: shown.sizeBytes)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(LeftoversCopy.spoken(shown))
            BoardApplicationsRowAction(finder: true, label: BoardFinderButton.title, focus: focus, id: shown.rowID) { revealFirst(shown.paths) }
        }
        .modifier(BoardLeftoversRowFrame(paths: shown.paths, name: shown.bundleId ?? shown.name))
    }
}

/// The picture, title, reason and size both kinds of row show.
private struct BoardLeftoversLine: View {
    let title: String
    /// Its identifier whole, for the tooltip.
    let whole: String
    let reason: String
    let bytes: UInt64
    var heldBy: FfiProtectionGuard?
    /// The row has a tick, or its room, before this line.
    var ticks = false

    /// A name's room up to what the app left, which starts in one column down the sheet, ticked rows or not.
    private var nameWidth: CGFloat {
        let start = BoardLayout.sheetRowInset + (ticks ? BoardLayout.sheetTick + BoardLayout.sheetRowSpace : 0) + BoardLayout.sheetPicture + BoardLayout.sheetRowSpace
        return BoardLayout.sheetFileNoteColumn - start - BoardLayout.sheetRowSpace
    }

    var body: some View {
        HStack(spacing: BoardLayout.sheetRowSpace) {
            Image(systemName: "app.dashed").font(.icon(.medium)).foregroundStyle(Theme.Look.Board.caption)
                .frame(width: BoardLayout.sheetPicture, height: BoardLayout.sheetPicture)
            HStack(alignment: .firstTextBaseline, spacing: BoardLayout.sheetRowSpace) {
                Text(verbatim: title).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.value)
                    .lineLimit(1).truncationMode(.middle).mayCutOff().help(whole).frame(width: nameWidth, alignment: .leading)
                Text(verbatim: reason).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption)
                    .numerals().lineLimit(1).mayCutOff().help(reason).frame(maxWidth: .infinity, alignment: .leading)
            }
            if let heldBy {
                Text(CleanCopy.protectionPill(heldBy)).font(.scaled(.caption, .value)).foregroundStyle(Theme.Look.Board.label)
                    .lineLimit(1).fixedSize().help(CleanCopy.protection(heldBy))
            }
            Text(verbatim: CleanCopy.bytes(bytes)).font(.scaled(.body, .value)).foregroundStyle(Theme.Look.Board.value)
                .numerals().lineLimit(1).fixedSize()
        }
    }
}

/// A row's fill, hover and context menu, which shows each item in Finder and copies the identifier.
private struct BoardLeftoversRowFrame: ViewModifier {
    let paths: [String]
    let name: String
    @State private var hovering = false

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, BoardLayout.sheetRowInset)
            .frame(minHeight: BoardLayout.sheetRow)
            .boardRowFace(hovering ? Theme.Look.Board.rowHover : Theme.Look.Board.row)
            .onHover { hovering = $0 }
            .contextMenu {
                Section("Show in Finder") {
                    ForEach(paths, id: \.self) { path in Button(LeftoversCopy.place(path)) { Finder.reveal(path) } }
                }
                Divider()
                Button("Copy Name") { Finder.copy(name) }
            }
    }
}

@MainActor private func revealFirst(_ paths: [String]) {
    if let path = paths.lazy.compactMap({ Finder.existing($0) }).first { Finder.reveal(path) }
}

extension FfiUnsureLeftovers {
    /// Its place on screen: core gives it no ID.
    fileprivate var rowID: String { "unsure:\(paths.first ?? name)" }
}

import AppKit
import SwiftUI
import TinyEngine

// The Applications sheet's Leftovers list (`LeftoversState`): one row per app no longer on this Mac, with what it left, a tick and Show in
// Finder; the footer moves the ticked apps' files to the Trash after a confirmation. Every step is `LeftoversState`'s.
//
// Public API
//   BoardLeftoversView(leftovers:...)     the list or the message in its place, under the sheet's header and segments
//   BoardLeftoversRunView(leftovers:...)  the move with Stop, then its report, in the whole sheet

struct BoardLeftoversView: View {
    let leftovers: LeftoversState
    /// Opens the Full Disk Access guide; nil where it has nothing to do.
    var reviewAccess: (() -> Void)?
    @FocusState private var focus: String?

    var body: some View {
        content.task(id: leftovers.needsScan) { if leftovers.needsScan { leftovers.scan(keepingMessage: true) } }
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
            if found.apps.isEmpty {
                message(LeftoversCopy.noneTitle)
            } else {
                BoardToolList(ids: found.apps.map(\.appId), rows: found.apps.count, lazy: true, focus: $focus,
                              path: { id in found.apps.first { $0.appId == id }?.paths.first }, content: {
                    ForEach(found.apps, id: \.appId) { app in
                        BoardLeftoversRow(leftovers: leftovers, app: app, movable: found.movable, focus: $focus).id(app.appId)
                    }
                })
                if found.movable { footer(count: found.apps.count) }
            }
        }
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
        .padding(.vertical, Theme.Space.s4)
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
                ForEach(report.results, id: \.itemId) { result in BoardMoveResultRow(result: result, words: LeftoversCopy.outcome) }
            }
        })
        HStack(spacing: Theme.Space.s4) {
            Text("Nothing is retried automatically.").font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption)
            Spacer(minLength: Theme.Space.s2)
            BoardActionButton(title: "Done") { leftovers.done() }
        }
        .padding(.horizontal, BoardLayout.sheetInset)
        .padding(.vertical, Theme.Space.s4)
        .overlay(alignment: .top) { Rectangle().fill(Theme.Look.Board.sheetRim).frame(height: 1) }
    }
}

/// One app that is gone: its tick, a placeholder for the icon that went with it, its name (`FfiGoneApp.bundleId`), what it left and when
/// that last changed, the size, and Show in Finder. The button opens the largest item; the context menu names every one. An app a kept
/// path holds has no tick and says so; a list that is only for looking has none at all.
private struct BoardLeftoversRow: View {
    let leftovers: LeftoversState
    let app: FfiGoneApp
    let movable: Bool
    var focus: FocusState<String?>.Binding
    @State private var hovering = false

    var body: some View {
        HStack(spacing: Theme.Space.s3) {
            if movable { tick.frame(width: LookTickBox.side) }
            HStack(spacing: Theme.Space.s3) {
                Image(systemName: "app.dashed").font(.icon(.medium)).foregroundStyle(Theme.Look.Board.caption)
                    .frame(width: BoardLayout.sheetPicture, height: BoardLayout.sheetPicture)
                VStack(alignment: .leading, spacing: BoardLayout.sheetRowLine) {
                    Text(verbatim: app.bundleId).font(.scaled(.label)).foregroundStyle(Theme.Look.Board.value)
                        .lineLimit(1).truncationMode(.middle).mayCutOff()
                    Text(verbatim: LeftoversCopy.reason(app)).font(.scaled(.caption)).foregroundStyle(Theme.Look.Board.caption)
                        .numerals().lineLimit(1).mayCutOff()
                }
                Spacer(minLength: Theme.Space.s2)
                if let held = app.heldBy {
                    Text(CleanCopy.protectionPill(held)).font(.scaled(.caption, .value)).foregroundStyle(Theme.Look.Board.label)
                        .lineLimit(1).fixedSize().help(CleanCopy.protection(held))
                }
                Text(verbatim: CleanCopy.bytes(app.sizeBytes)).font(.scaled(.label, .value)).foregroundStyle(Theme.Look.Board.value)
                    .numerals().lineLimit(1).fixedSize()
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(LeftoversCopy.spoken(app))
            BoardApplicationsRowAction(symbol: "folder", label: "Show in Finder", focus: focus, id: app.appId, action: reveal)
        }
        .padding(.horizontal, BoardLayout.sheetRowInset)
        .frame(minHeight: BoardLayout.sheetRow)
        .background(hovering ? Theme.Look.Board.rowHover : Theme.Look.Board.row, in: RoundedRectangle(cornerRadius: Theme.Look.Board.rowRadius))
        .onHover { hovering = $0 }
        .contextMenu {
            Section("Show in Finder") {
                ForEach(app.paths, id: \.self) { path in Button(LeftoversCopy.place(path)) { Finder.reveal(path) } }
            }
            Divider()
            Button("Copy Name") { Finder.copy(app.bundleId) }
        }
    }

    @ViewBuilder private var tick: some View {
        if app.heldBy == nil {
            SmartCleanRefreshTick(check: leftovers.selection.contains(app.appId) ? .on : .off, label: "Move what \(LeftoversCopy.spoken(app)) left",
                                  locked: !leftovers.canSelect(app)) { leftovers.toggle(app) }
        } else {
            Color.clear.frame(height: 1).accessibilityHidden(true)
        }
    }

    private func reveal() { if let path = app.paths.lazy.compactMap({ Finder.existing($0) }).first { Finder.reveal(path) } }
}

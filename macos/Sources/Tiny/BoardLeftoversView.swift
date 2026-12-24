import AppKit
import SwiftUI
import TinyEngine

// The Applications sheet's Leftovers list (`LeftoversState`): one row per app no longer on this Mac, with what it left. It only shows:
// no tick, no footer, nothing that moves a file. Finder is the one way on from a row.
//
// Public API
//   BoardLeftoversView(leftovers:...)   the list or the message in its place, under the sheet's header and segments

struct BoardLeftoversView: View {
    let leftovers: LeftoversState
    /// Opens the Full Disk Access guide; nil where it has nothing to do.
    var reviewAccess: (() -> Void)?
    @FocusState private var focus: String?

    var body: some View {
        content.task(id: leftovers.needsScan) { if leftovers.needsScan { leftovers.scan() } }
    }

    @ViewBuilder private var content: some View {
        switch leftovers.phase {
        case .idle:
            message(leftovers.scanHeld ?? LeftoversCopy.scanningTitle, spinning: true)
        case .scanning:
            message(leftovers.stopping ? LeftoversCopy.stoppingTitle : LeftoversCopy.scanningTitle, spinning: true)
        case .stopped:
            message(LeftoversCopy.stoppedTitle)
        case .failed(let why):
            message(LeftoversCopy.failedTitle, text: why)
        case .loaded(let found, let containers):
            if !containers {
                BoardToolNotice(text: LeftoversCopy.containersUnread) {
                    if let reviewAccess { BoardSheetButton(title: PermissionCopy.scanWarningAction, action: reviewAccess) }
                }
            }
            if !found.unreadPlaces.isEmpty { BoardToolNotice(text: LeftoversCopy.placesUnread) { EmptyView() } }
            if !found.apps.isEmpty, !found.unidentifiedApps.isEmpty {
                BoardToolNotice(text: LeftoversCopy.unidentified(found.unidentifiedApps)) { EmptyView() }
            }
            if found.apps.isEmpty {
                message(LeftoversCopy.noneTitle)
            } else {
                BoardToolList(ids: found.apps.map(\.bundleId), rows: found.apps.count, lazy: true, focus: $focus,
                              path: { id in found.apps.first { $0.bundleId == id }?.paths.first }) {
                    ForEach(found.apps, id: \.bundleId) { app in BoardLeftoversRow(app: app, focus: $focus).id(app.bundleId) }
                }
            }
        }
    }

    private func message(_ title: String, text: String? = nil, spinning: Bool = false) -> some View {
        BoardSheetCentred { BoardToolMessage(title: title, text: text, spinning: spinning) { EmptyView() } }
    }
}

/// One app that is gone: a placeholder for the icon that went with it, its bundle identifier, what it left and when that last changed,
/// the size, and Show in Finder. The button opens the largest item; the context menu names every one.
private struct BoardLeftoversRow: View {
    let app: FfiGoneApp
    var focus: FocusState<String?>.Binding
    @State private var hovering = false

    var body: some View {
        HStack(spacing: Theme.Space.s3) {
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
                Text(verbatim: CleanCopy.bytes(app.sizeBytes)).font(.scaled(.label, .value)).foregroundStyle(Theme.Look.Board.value)
                    .numerals().lineLimit(1).fixedSize()
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(LeftoversCopy.spoken(app))
            BoardApplicationsRowAction(symbol: "folder", label: "Show in Finder", focus: focus, id: app.bundleId, action: reveal)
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
            Button("Copy Bundle Identifier") { Finder.copy(app.bundleId) }
        }
    }

    private func reveal() { if let path = app.paths.lazy.compactMap({ Finder.existing($0) }).first { Finder.reveal(path) } }
}

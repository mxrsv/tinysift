import AppKit
import SwiftUI

/// The rows of the update review for apps Homebrew does not manage (D322): those TinySift replaces, ticked, then those only the App Store or
/// the app itself updates, each with the button that opens it.
struct BoardReleaseRows: View {
    let releases: AppReleasesState
    /// Bundle paths of the apps running now.
    let running: Set<String>

    var body: some View {
        let all = releases.reviewed
        let store = all.filter { if case .appStore = $0.way { true } else { false } }, itself = all.filter { $0.way == .itself }
        BoardRows(all.filter { $0.way == .here }) { release in
            row(release) { tick(release) } trailing: { EmptyView() }
        }
        if !store.isEmpty {
            BoardApplicationsGroupTitle(title: AppReleasesCopy.store, text: AppReleasesCopy.storeText)
            BoardRows(store) { release in
                row(release) { Color.clear.frame(height: 1).accessibilityHidden(true) } trailing: {
                    BoardRowButton(title: AppReleasesCopy.openStore) {
                        if case .appStore(let page) = release.way { NSWorkspace.shared.open(page) }
                    }
                }
            }
        }
        if !itself.isEmpty {
            BoardApplicationsGroupTitle(title: AppReleasesCopy.itself, text: AppReleasesCopy.itselfText)
            BoardRows(itself) { release in
                row(release) { Color.clear.frame(height: 1).accessibilityHidden(true) } trailing: {
                    BoardRowButton(title: AppReleasesCopy.open(release.name)) {
                        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: release.path), configuration: NSWorkspace.OpenConfiguration())
                    }
                }
            }
        }
    }

    /// An open app keeps its row with the tick off: TinySift quits nothing for an update.
    private func tick(_ release: AppRelease) -> some View {
        let open = running.contains(release.path)
        return SmartCleanRefreshTick(check: releases.selection.contains(release.path) && !open ? .on : .off,
                                     label: AppReleasesCopy.spoken(release) + (open ? ", running. \(CaskCopy.quitFirst)" : ""), locked: open) {
            releases.toggle(release.path)
        }
    }

    private func row<Lead: View, Trail: View>(_ release: AppRelease, @ViewBuilder lead: () -> Lead, @ViewBuilder trailing: () -> Trail) -> some View {
        HStack(spacing: BoardLayout.sheetRowSpace) {
            lead().frame(width: BoardLayout.sheetTick)
            ItemIcon(source: .app(URL(fileURLWithPath: release.path)), size: CGSize(width: BoardLayout.sheetPicture, height: BoardLayout.sheetPicture))
                .frame(width: BoardLayout.sheetPicture, height: BoardLayout.sheetPicture)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: BoardLayout.sheetRowLine) {
                HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s2) {
                    Text(verbatim: release.name).font(.scaled(.body)).foregroundStyle(Theme.Look.Board.value).lineLimit(1).truncationMode(.middle)
                        .mayCutOff().help(release.name)
                    Text(AppReleasesCopy.versions(release)).font(.scaled(.caption, design: .monospaced)).foregroundStyle(Theme.Look.Board.label).fixedSize()
                }
                if release.way == .here, running.contains(release.path) {
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Space.s1) {
                        Image(systemName: Severity.warning.symbol).font(.icon(.micro)).accessibilityHidden(true)
                        Text(CaskCopy.quitFirst).font(.scaled(.caption)).fixedSize(horizontal: false, vertical: true)
                    }
                    .foregroundStyle(Theme.Look.Board.warning)
                }
            }
            Spacer(minLength: Theme.Space.s2)
            trailing().fixedSize()
        }
        .boardApplicationsRow()
        .accessibilityElement(children: .contain)
    }
}

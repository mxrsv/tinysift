#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The Duplicates page (spec tiny-cli 2026-12-04-duplicates-page) in the real window, over `DuplicatesFixture` (nothing is read from this
/// Mac and nothing moves), at 1180 × 760, dark, so a render can sit beside the mock's shots (`mock/shots/`). Each is a render, not the
/// running app; each also renders at 1024 × 640 with `-1024`.
///
/// `duplicates`: 18 groups ticked (`results`). `-none`: just scanned, nothing ticked (`none`). `-modal`: Vacation 2024 Edit's copies
/// (`detail`). `-family`: the four groups, Interview cut's two clones that free one copy together (`family-modal`). `-confirm`: the
/// confirmation over the page (`confirm`). `-moving`: the move under way (`cleaning`). `-done`: the move finished, one group skipped
/// because its keeper changed (Docker.dmg; the mock's is Thesis-final.pdf, outside the 18 ticked here) (`done`). `-idle`, `-scanning`, `-empty`, `-empty-blocked`: the hub (`idle`, `scanning`, `empty`,
/// `blocked-empty`). `-worst`: 5,000 groups with a 412,6 GB file and a path of over 300 characters (`worst-1024`), `-worst-modal`: the
/// logo kept in 50 places (`worst-modal-1024`).
extension Main {
    static let lookDuplicatesScenes: Set<SnapshotScene> = [.duplicates, .duplicatesNone, .duplicatesModal, .duplicatesFamily, .duplicatesConfirm,
                                                           .duplicatesMoving, .duplicatesDone, .duplicatesIdle, .duplicatesScanning,
                                                           .duplicatesEmpty, .duplicatesEmptyBlocked, .duplicatesWorst, .duplicatesWorstModal]

    /// The groups the mock ticks (`rows.slice(0, 18)`).
    private static let tickedGroups = 18

    @MainActor static func renderLookDuplicates(_ scene: SnapshotScene, markers: URL, to url: URL) async throws {
        let data: DuplicatesFixture.Data = switch scene {
        case .duplicatesFamily: .few
        case .duplicatesWorst, .duplicatesWorstModal: .worst
        default: .typical
        }
        let groups = DuplicatesFixture.groups(data)
        let scan = DuplicatesFixture.scan(data, empty: scene == .duplicatesEmpty || scene == .duplicatesEmptyBlocked,
                                          blocked: scene == .duplicatesEmptyBlocked)
        let engine = DisplayDuplicatesEngine(scan: scan, groups: groups, stallsScan: scene == .duplicatesScanning,
                                             stallsMove: scene == .duplicatesMoving, keeperChanges: scene == .duplicatesDone ? "g4" : nil)
        let state = AppState(duplicatesEngine: engine, markerDirectory: markers, cleanDefaults: cleanDefaults)
        state.screen = .duplicates
        state.sidebarWidth = AppState.clampSidebar(204)
        let page = state.duplicates
        page.readFreeSpace = { DuplicatesFixture.free(data) }
        var running: Task<Void, Never>?
        if scene != .duplicatesIdle {
            let scanning = page.scan()
            if scene == .duplicatesScanning { running = scanning } else { await scanning?.value }
        }
        if [.duplicates, .duplicatesModal, .duplicatesConfirm, .duplicatesMoving, .duplicatesDone, .duplicatesWorst].contains(scene) {
            for group in page.groups.prefix(tickedGroups) { page.toggleGroup(group.id) }
        }
        var confirmation: ConfirmationCopy?
        switch scene {
        case .duplicatesModal: page.openDetails("g1")
        case .duplicatesFamily: page.openDetails("g9")
        case .duplicatesWorstModal: page.openDetails("w2")
        case .duplicatesConfirm:
            await page.requestMove { copy, _ in confirmation = copy }?.value
        case .duplicatesMoving, .duplicatesDone:
            var previewID: String?
            await page.requestMove { _, id in previewID = id }?.value
            if let previewID {
                let move = page.finishConfirmation(true, previewId: previewID)
                if scene == .duplicatesDone { await move?.value } else { running = move }
            }
        default: break
        }
        var shown = AnyView(ProcessesView(state: state, startsPolling: false))
        if let confirmation {
            // The dialog is its own window over the app's (`ConfirmDialog.present`), which no offscreen render captures: the scene draws
            // its card over the page on the scrim.
            shown = AnyView(ZStack {
                shown
                Theme.scrim
                ConfirmDialogCard(copy: confirmation, respond: { _ in })
            })
        }
        do {
            try await renderInTitledWindow(shown, size: snapshotWindow(NSSize(width: 1180, height: 760)), to: url)
        } catch NewLookRealFixture.Failure.scrolls {
            print("The list scrolls inside the page, as the mock's")
        }
        page.stopMove()
        page.cancel()
        running?.cancel()
        print("Rendered \(scene.rawValue) on \(page.groups.count) fixture groups, \(page.tickedGroups.count) ticked, to \(url.path)")
    }
}
#endif

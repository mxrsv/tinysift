#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// Specimen scenes of look v2's shared blocks, part A (task 07; Look v2 mock): the floating notice (LV-L4) and cards and controls on
/// the page in both materials (LV-G1, LV-G2, LV-C3).
/// Rendered plain and with `-glass` (scripts/stats-block-scenes.sh `LOOK_BLOCKS_A`). A scene is a render, not the running app;
/// offscreen, glass draws its tints flat.
extension Main {
    static let lookBlocksScenes: Set<SnapshotScene> = [.lookBlocksNotice, .lookBlocksSurfaces]

    @MainActor static func renderLookBlocks(_ scene: SnapshotScene, to url: URL) async throws {
        let size = switch scene {
        case .lookBlocksNotice: NSSize(width: 980, height: 600)
        default: NSSize(width: 980, height: 560)
        }
        try await render(LookBlocksGallery(scene: scene).lookAppearance(), size: size, to: url)
    }
}

private struct LookBlocksGallery: View {
    let scene: Main.SnapshotScene

    var body: some View {
        Group {
            switch scene {
            case .lookBlocksNotice: notices
            default: surfaces
            }
        }
        .padding(LookFrame.side)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .lookPanel(cornerRadius: WindowLayout.panelRadius)
        .background { WindowShell() }
    }

    /// The notice over a page's cards: Large Files' move with its second line and two buttons, a run in progress, a problem with its
    /// way out, `ActionToast` in look v2 with a long outcome, and a worst-case line that truncates.
    private var notices: some View {
        VStack(spacing: LookFrame.gap) {
            LookFloatingNotice(mark: .none, title: "3 files in the Trash · frees 1.31 GB once it is emptied",
                               detail: "Undo restores the last move only",
                               actions: [LookNoticeAction(title: "Undo") {}, LookNoticeAction(title: "Empty Trash") {}], announces: false, dismiss: {})
            LookFloatingNotice(mark: .running, title: "Large Files is moving 3 files to the Trash…",
                               actions: [LookNoticeAction(title: "Stop") {}], announces: false)
            LookFloatingNotice(mark: .warning, title: "The scan couldn't finish", detail: "macOS refused access to ~/Library/Containers",
                               actions: [LookNoticeAction(title: "Scan Again") {}], announces: false, dismiss: {})
            ActionToast(banner: .notice(ActionNotice(tone: .unknown,
                text: "Tiny stopped during: Quit Xcode. Its result is unknown. Check the target before trying again."))) {}
            ActionToast(banner: .notice(ActionNotice(tone: .info, text: "Slack had already quit."))) {}
            LookFloatingNotice(mark: .ok, title: "Moved Livestream · Jul 13, 11:57 and 27 other files with very long names to the Trash",
                               detail: "2 stayed where they were: they are open in QuickTime Player and Final Cut Pro",
                               actions: [LookNoticeAction(title: "Undo") {}], announces: false, dismiss: {})
                .frame(width: 520)
        }
        .frame(maxWidth: .infinity)
        .background(alignment: .leading) { Color.clear.lookCard().containerRelativeFrame(.horizontal) { width, _ in width / 2 } }
    }

    // MARK: Surfaces

    /// A card on the page and a card holding controls (solid in both looks, LV-G2);
    /// the filled button's steps; the focus tint on each surface; the tick box; an information and a warning callout.
    private var surfaces: some View {
        VStack(alignment: .leading, spacing: LookFrame.gap) {
            HStack(alignment: .top, spacing: LookFrame.gap) {
                VStack(alignment: .leading, spacing: Theme.Space.s3) {
                    Text("Card").font(.scaled(.label, .title))
                    Text("One step above the page, no edge").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
                    HStack(spacing: Theme.Space.s2) {
                        LookButton(title: "Quiet") {}
                        LookIconButton(symbol: "ellipsis", label: "More", boxed: true) {}
                    }
                    HStack(spacing: Theme.Space.s3) {
                        LookTickBox(mark: .on)
                        LookTickBox(mark: .mixed)
                        LookTickBox(mark: .off)
                    }
                }
                .lookCard(.page).frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .leading, spacing: Theme.Space.s3) {
                    Text("Filled steps and focus").font(.scaled(.label, .title))
                    HStack(spacing: Theme.Space.s2) {
                        LookButtonFace(filled: true, height: LookToolbarLayout.control) { Text("Action") }
                        LookButtonFace(filled: true, lively: true, lit: true, height: LookToolbarLayout.control) { Text("Hover") }
                        LookButtonFace(filled: true, lively: true, pressed: true, height: LookToolbarLayout.control) { Text("Pressed") }
                    }
                    HStack(spacing: Theme.Space.s2) {
                        focused(LookButtonFace(height: LookToolbarLayout.control) { Text("Focused quiet") })
                        focused(LookIconFace(symbol: "ellipsis", height: LookToolbarLayout.control))
                        focused(Text("Focused row").font(.scaled(.body)).padding(.horizontal, Theme.Space.s2)
                            .frame(height: LookToolbarLayout.control))
                    }
                }
                .lookCard(.page).frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack(spacing: Theme.Space.s3) {
                LookBar(share: 0.62).frame(width: Theme.LookSize.tableBarWidth)
                Text("A bar with no category: neutral").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
            }
        }
    }

    /// The keyboard focus tint as `statsActivatable` draws it over a control.
    private func focused(_ view: some View) -> some View {
        view.overlay { RoundedRectangle(cornerRadius: Theme.Radius.control).fill(Theme.Look.focus(.solid)) }
    }
}
#endif

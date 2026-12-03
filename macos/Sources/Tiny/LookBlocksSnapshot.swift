#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// Specimen scenes of look v2's shared blocks, part A (task 07; Look v2 mock)
/// : the page toolbar (LV-B1, LV-B4), the floating
/// notice (LV-L4), cards and controls on the page in both materials (LV-G1, LV-G2, LV-C3) and the window with its sidebar hidden (LV-B2).
/// Rendered plain and with `-glass` (scripts/stats-block-scenes.sh `LOOK_BLOCKS_A`). A scene is a render, not the running app;
/// offscreen, glass draws its tints flat.
extension Main {
    static let lookBlocksScenes: Set<SnapshotScene> = [.lookBlocksToolbar, .lookBlocksNotice, .lookBlocksSurfaces, .lookBlocksSidebarHidden]

    @MainActor static func renderLookBlocks(_ scene: SnapshotScene, to url: URL) async throws {
        if scene == .lookBlocksSidebarHidden {
            let state = try await NewLookPageFixture.state(hot: true)
            state.screen = .cpu
            state.sidebarHidden = true
            try await renderInTitledWindow(ProcessesView(state: state, startsPolling: false), size: NSSize(width: 1180, height: 760), to: url)
            print("Rendered \(scene.rawValue) to \(url.path)")
            return
        }
        let size = switch scene {
        case .lookBlocksToolbar: NSSize(width: 980, height: 640)
        case .lookBlocksNotice: NSSize(width: 980, height: 600)
        default: NSSize(width: 980, height: 560)
        }
        try await render(LookBlocksGallery(scene: scene).lookAppearance(), size: size, to: url)
    }
}

private struct LookBlocksGallery: View {
    let scene: Main.SnapshotScene
    @State private var range = LookRange.hour

    var body: some View {
        Group {
            switch scene {
            case .lookBlocksToolbar: toolbars
            case .lookBlocksNotice: notices
            default: surfaces
            }
        }
        .padding(LookFrame.side)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .lookPanel(cornerRadius: WindowLayout.panelRadius)
        .background { WindowShell() }
    }

    // MARK: Toolbar

    /// Each page kind's toolbar: a page that only shows, one with a warning and its controls, one with its filled button, the button
    /// unable to act, a neutral status that is a button, and worst-case words in a narrow window, where the status gives way first.
    private var toolbars: some View {
        let menu = [LookMenuItem(title: "Open in Activity Monitor") {}, LookMenuItem(title: "Monitor Settings…") {}]
        return VStack(alignment: .leading, spacing: LookFrame.gap) {
            LookPageToolbar(title: "Overview", status: LookPageStatus(.ok, "Nothing needs you"), menu: menu) {
                LookSince(date: Date(timeIntervalSince1970: 1_763_700_000))
                LookRangeControl(range: $range, covered: 3_600)
            }
            LookPageToolbar(title: "CPU", status: .severity(.warning, "High load"), statusAction: {}, menu: menu) {
                LookRangeControl(range: $range, covered: 86_400)
            }
            LookPageToolbar(title: "Smart Clean", status: LookPageStatus(.warning, "2 items need you"),
                            primary: LookToolbarPrimary(title: "Clean", figure: CleanFigure(bytes: 3_260_000_000, mark: .atLeast)) {}) {
                LookIconButton(symbol: "arrow.clockwise", label: "Scan again", boxed: true, height: LookToolbarLayout.control) {}
            }
            LookPageToolbar(title: "Smart Clean", status: LookPageStatus(.ok, "Cleanup complete"),
                            primary: LookToolbarPrimary(title: "Clean", enabled: false, help: "Nothing is ticked") {}) {}
            LookPageToolbar(title: "Applications", status: LookPageStatus(.symbol("arrow.down.circle"), "3 updates available"),
                            primary: LookToolbarPrimary(title: "Update All…") {}) {}
            LookPageToolbar(title: "Large Files", status: LookPageStatus(.critical, "The scan couldn't finish"), menu: menu,
                            primary: LookToolbarPrimary(title: "Move to Trash…", symbol: "trash") {}) {}
            LookPageToolbar(title: "Agents", status: nil) {}
            LookPageToolbar(title: "Storage Explorer",
                            status: LookPageStatus(.warning, "Getting full: 12.4 GB left on Macintosh HD, under 5% of 494.38 GB, and dropping"),
                            menu: menu, primary: LookToolbarPrimary(title: "Find Large Files") {}) {}
                .frame(width: 560)
        }
    }

    // MARK: Notice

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
            ActionToast(banner: .notice(ActionNotice(tone: .info, text: "Slack had already quit. Nothing was sent."))) {}
            LookFloatingNotice(mark: .ok, title: "Moved Livestream · Jul 13, 11:57 and 27 other files with very long names to the Trash",
                               detail: "2 stayed where they were: they are open in QuickTime Player and Final Cut Pro",
                               actions: [LookNoticeAction(title: "Undo") {}], announces: false, dismiss: {})
                .frame(width: 520)
        }
        .frame(maxWidth: .infinity)
        .background(alignment: .leading) { Color.clear.lookCard().containerRelativeFrame(.horizontal) { width, _ in width / 2 } }
    }

    // MARK: Surfaces

    /// A card on the page and a card holding controls (solid in both looks, LV-G2), beside a toolbar's controls (glass on Liquid
    /// Glass); the filled button's steps; the focus tint on each surface; the tick box; an information and a warning callout.
    private var surfaces: some View {
        VStack(alignment: .leading, spacing: LookFrame.gap) {
            LookPageToolbar(title: "Toolbar", status: LookPageStatus(.ok, "Controls here are glass on Liquid Glass"),
                            menu: [LookMenuItem(title: "More") {}], primary: LookToolbarPrimary(title: "Primary") {}) {
                LookRangeControl(range: $range, covered: 86_400)
            }
            HStack(alignment: .top, spacing: LookFrame.gap) {
                VStack(alignment: .leading, spacing: Theme.Space.s3) {
                    Text("Card").font(.scaled(.label, .title))
                    Text("One step above the page, no edge").font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3)
                    HStack(spacing: Theme.Space.s2) {
                        LookRangeControl(range: $range, covered: 86_400)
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
            LookCallout(tone: .info) { Text("Information is neutral in look v2: blue is the action only.") }
            LookCallout(tone: .warning) { Text("A warning keeps its state colour.") }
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

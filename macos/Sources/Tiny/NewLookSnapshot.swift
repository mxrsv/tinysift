#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// The shared toast block (`blocks-toast`), on sample data. Dark only. A scene is a render, not the running app.
extension Main {
    static let newLookScenes: Set<SnapshotScene> = [.newLookToast]

    @MainActor static func renderNewLook(_ scene: SnapshotScene, to url: URL) async throws {
        try await render(NewLookGallery().lookAppearance(), size: NSSize(width: 980, height: 420), to: url)
    }
}

private struct NewLookGallery: View {
    var body: some View {
        toasts
            .padding(.horizontal, LookFrame.side).padding(.bottom, LookFrame.bottom)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Theme.Look.page)
    }

    /// `ActionToast` in each state: a Quit waiting, then a success, an info, a failure and an unknown outcome.
    private var toasts: some View {
        let banners: [ActionState.Banner] = [
            .running(RunningAction(id: UUID(), summary: "Quitting Google Chrome")),
            .notice(ActionNotice(tone: .success, text: "Google Chrome quit.")),
            .notice(ActionNotice(tone: .info, text: "Slack had already quit.")),
            .notice(ActionNotice(tone: .failure, text: "macOS refused to quit WindowServer. Nothing was quit.")),
            .notice(ActionNotice(tone: .unknown, text: "Tiny stopped during: Quit Xcode. Its result is unknown. Check the target before trying again.")),
        ]
        // Over a card, as a toast sits over a page's cards: the right half shows it against the page.
        return VStack(spacing: LookFrame.gap) {
            ForEach(banners.indices, id: \.self) { ActionToast(banner: banners[$0]) {} }
        }
        .padding(.vertical, LookFrame.gap)
        .frame(maxWidth: .infinity)
        .background(alignment: .leading) { Color.clear.lookCard().containerRelativeFrame(.horizontal) { width, _ in width / 2 } }
    }
}
#endif

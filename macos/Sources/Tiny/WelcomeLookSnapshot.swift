#if TINY_SNAPSHOTS
import AppKit
import SwiftUI

/// The first-run look picker (LG-U10 to LG-U12) at the reference window's size, over the
/// backdrop drawn from tokens so the render never reads this Mac's desktop picture. `welcome` has Default picked; `welcome-glass` has
/// Liquid Glass picked: the page stays Default either way, only the pick moves. Offscreen, the Liquid Glass preview draws its tints
/// flat, not the glass; the running app shows the glass.
extension Main {
    @MainActor static func renderWelcome(to url: URL) async throws {
        let firstRun = FirstRunLookState(settings: AppSettings.unwired, showing: true)
        firstRun.pick = snapshotMaterial == .glass ? .liquidGlass : .standard
        try await render(WelcomeLookPage(firstRun: firstRun, backdrop: .drawn), size: NSSize(width: 1180, height: 760), to: url)
        print("Rendered the welcome page, \(firstRun.pick.title) picked, to \(url.path)")
    }
}
#endif

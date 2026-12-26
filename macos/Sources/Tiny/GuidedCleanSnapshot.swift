#if TINY_SNAPSHOTS
import AppKit
import SwiftUI

/// The onboarding cards (spec 2026-12-24-onboarding-and-tour) over the board, each demo at its last picture. A render, not the running app.
/// `onboarding-access-reopen`: the last card after System Settings was opened, with its three buttons. `onboarding-access-note`: the pane
/// did not open, so the card says where to go, its longest words.
extension Main {
    static let onboardingScenes: Set<SnapshotScene> = [.onboardingWelcome, .onboardingScan, .onboardingClean, .onboardingShare, .onboardingAccess,
                                                       .onboardingAccessReopen, .onboardingAccessNote]

    @MainActor static func renderOnboarding(_ scene: SnapshotScene, to url: URL) async throws {
        let card: GuidedClean.Card = switch scene {
        case .onboardingScan: .scan
        case .onboardingClean: .clean
        case .onboardingShare: .share
        case .onboardingAccess, .onboardingAccessReopen, .onboardingAccessNote: .access
        default: .welcome
        }
        let window = BoardLayout.defaultWindow(listed: NavigationSections.listed)
        try await renderInTitledWindow(
            BoardView(content: BoardFixture.busy(), openSearch: {}, openSettings: {})
                .overlay {
                    GuidedCardView(card: card, cards: GuidedClean.Card.allCases, relaunches: scene == .onboardingAccessReopen,
                                   note: scene == .onboardingAccessNote ? PermissionCopy.openedSettingsFallback(.fullDiskAccess) : nil,
                                   skip: {}, next: {}, share: {}, openSettings: {}, reopen: {})
                }
                .ignoresSafeArea(.container, edges: .top).environment(\.colorScheme, .dark),
            size: NSSize(width: window.width, height: window.height), to: url, pageScrolls: true)
        print("Rendered \(scene.rawValue) to \(url.path)")
    }
}
#endif

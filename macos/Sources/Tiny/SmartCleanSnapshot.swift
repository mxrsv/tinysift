#if TINY_SNAPSHOTS
import TinyEngine

/// What a Smart Clean window scene's scan finds (`Main.renderSmartCleanWindow`, `Main.renderStatusSidebar`): the standard sample, or the
/// honest Smart Clean mock's two Macs (`SmartCleanFixture`), the owner's with the manual section and a busy one with partial groups.
enum SmartCleanScene: CaseIterable {
    case idle, results, mine, busy

    /// What the scene's scan finds.
    static func categories(of scene: SmartCleanScene) -> [FfiCleanCategory] {
        switch scene {
        case .mine: SmartCleanFixture.mine
        case .busy: SmartCleanFixture.busy
        case .idle, .results: CleanCardsLiveEngine.categories
        }
    }
}
#endif

#if TINY_SNAPSHOTS
import SwiftUI

/// Search open on the board's field (D340), on invented apps, sessions and scans: before anything is typed, an app with what the scans hold of it,
/// the arrow keys in its actions, an uninstall, nothing found, more results than the list shows,
/// and a size typed (D371): what Smart Clean would take to reach it, and where else to look when that is not enough. Renders, not the running app; nothing
/// reads this Mac.
extension Main {
    static let searchPanelScenes: Set<SnapshotScene> = [
        .searchPanel, .searchPanelApp, .searchPanelActions, .searchPanelUninstall, .searchPanelNone, .searchPanelMany,
        .searchPanelGoal, .searchPanelGoalShort, .searchPanelFind,
    ]

    @MainActor static func renderSearchPanel(_ scene: SnapshotScene, to url: URL) async throws {
        // The size scenes show what the release shows; one shows Find space (D374), not on for release.
        FindSpaceSwitch.override = scene == .searchPanelFind
        defer { FindSpaceSwitch.override = nil }
        let window = BoardLayout.defaultWindow
        try await renderInTitledWindow(
            BoardView(content: BoardFixture.busy(), openSearch: {}, search: AnyView(SearchPanelScene(scene: scene)))
                .ignoresSafeArea(.container, edges: .top).environment(\.colorScheme, .dark),
            size: NSSize(width: window.width, height: window.height), to: url)
        print("Rendered \(scene.rawValue) on fixture readings to \(url.path)")
    }
}

private struct SearchPanelScene: View {
    @State private var query: String
    @State private var selection = SearchSelection()
    private let scene: Main.SnapshotScene

    private static func commands(_ scene: Main.SnapshotScene) -> SearchCommandSources {
        var held = SearchSampleData.commands
        if [.searchPanelGoal, .searchPanelGoalShort, .searchPanelFind].contains(scene) { held.goal = SearchSampleData.goal }
        return held
    }

    init(scene: Main.SnapshotScene) {
        self.scene = scene
        let query = switch scene {
        case .searchPanelApp, .searchPanelActions: "chrome"
        case .searchPanelUninstall: "uninstall fig"
        case .searchPanelNone: "wifi password"
        case .searchPanelMany: "s"
        case .searchPanelGoal: "40 GB"
        case .searchPanelGoalShort: "100 GB"
        case .searchPanelFind: "50 GB"
        default: ""
        }
        _query = State(initialValue: query)
        var selection = SearchSelection()
        let rows = SearchPanelView.rows(SearchCommands.results(SearchSampleData.sources(), Self.commands(scene), query: query))
        if scene == .searchPanelActions, let first = rows.first { selection.enterActions(of: first) }
        _selection = State(initialValue: selection)
    }

    var body: some View {
        SearchPanelView(query: $query, results: SearchCommands.results(SearchSampleData.sources(), Self.commands(scene), query: query),
                        selection: $selection, run: { _, _ in }, dismiss: {})
    }
}
#endif

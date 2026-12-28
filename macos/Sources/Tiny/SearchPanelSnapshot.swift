#if TINY_SNAPSHOTS
import SwiftUI

/// Search open on the board's field (D340), on invented apps, sessions and scans: before anything is typed, an app with what the scans hold of it,
/// the arrow keys in its actions, an uninstall, nothing found, and more results than the list shows. Renders, not the running app; nothing
/// reads this Mac.
extension Main {
    static let searchPanelScenes: Set<SnapshotScene> = [
        .searchPanel, .searchPanelApp, .searchPanelActions, .searchPanelUninstall, .searchPanelNone, .searchPanelMany,
    ]

    @MainActor static func renderSearchPanel(_ scene: SnapshotScene, to url: URL) async throws {
        let window = BoardLayout.defaultWindow(listed: NavigationSections.listed)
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

    init(scene: Main.SnapshotScene) {
        let query = switch scene {
        case .searchPanelApp, .searchPanelActions: "chrome"
        case .searchPanelUninstall: "uninstall fig"
        case .searchPanelNone: "wifi password"
        case .searchPanelMany: "s"
        default: ""
        }
        _query = State(initialValue: query)
        var selection = SearchSelection()
        let rows = SearchPanelView.rows(SearchCommands.results(SearchSampleData.sources(), SearchSampleData.commands, query: query))
        if scene == .searchPanelActions, let first = rows.first { selection.enterActions(of: first) }
        _selection = State(initialValue: selection)
    }

    var body: some View {
        SearchPanelView(query: $query, results: SearchCommands.results(SearchSampleData.sources(), SearchSampleData.commands, query: query),
                        selection: $selection, run: { _, _ in }, dismiss: {})
    }
}
#endif

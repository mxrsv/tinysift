#if TINY_SNAPSHOTS
import AppKit
import SwiftUI
import TinyEngine

/// Scenes for the search modal (R5), on the mock's sample Mac (`SearchSampleData`) fed to the
/// same index the window uses: results for `tiny`, ⌘K open, a Force Quit confirmation over it, no results, and (D284) an everyday word, an app that is not running and a setting. Each renders dark and
/// light at the mock's window size, over a plain placeholder window (the mock's grey tiles, not a design).
/// Nothing reads the Mac.
extension Main {
    static let searchScenes: Set<SnapshotScene> = [.searchResults, .searchActions, .searchConfirm, .searchNone, .searchWords, .searchInstalled, .searchSetting]

    @MainActor static func renderSearch(_ scene: SnapshotScene, to url: URL) async throws {
        try await render(SearchSceneView(scene: scene), size: SearchSceneView.size, to: url)
    }
}

private struct SearchSceneView: View {
    let scene: Main.SnapshotScene
    @State private var state = AppState()
    @State private var query: String
    @State private var selection: SearchSelection

    /// The mock's window.
    static let size = NSSize(width: 1280, height: 820)

    init(scene: Main.SnapshotScene) {
        self.scene = scene
        let query = switch scene {
        case .searchNone: "zzqx"
        case .searchWords: "uninstall"
        case .searchInstalled: "notion"
        case .searchSetting: "schedule"
        default: "tiny"
        }
        _query = State(initialValue: query)
        _selection = State(initialValue: SearchSelection(actionIndex: scene == .searchConfirm ? 2 : 0,
                                                          actionsOpen: scene == .searchActions || scene == .searchConfirm))
    }

    var body: some View {
        let results = SearchIndex.results(for: SearchIndex.items(SearchSampleData.sources(words: SearchWordsSwitch.isOn)), query: query)
        ZStack {
            window
            SearchModalView(query: $query, results: results, selection: $selection, run: { _, _ in }, dismiss: {})
            if scene == .searchConfirm { confirmation }
        }
        .onAppear {
            state.statsRegions = StatsPagesSwitch.built
        }
    }

    /// The window behind the modal: plain placeholder tiles.
    private var window: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: ResourceLayout.gap) {
                bar(width: 150, height: 22)
                HStack(spacing: Theme.Space.s3) {
                    ForEach(0..<3, id: \.self) { _ in
                        VStack(alignment: .leading, spacing: 10) {
                            bar(width: 90, height: 10)
                            bar(width: 130, height: 26)
                            Spacer(minLength: 0)
                        }
                        .padding(Theme.Space.s4).frame(height: 112).frame(maxWidth: .infinity, alignment: .topLeading).statsSurface()
                    }
                }
                Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity).statsSurface()
            }
            .padding(Theme.Space.s6).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Theme.Look.page)
            .clipShape(RoundedRectangle(cornerRadius: WindowLayout.panelRadius))
            .padding(WindowLayout.panelInset)
        }
        .background { WindowShell().ignoresSafeArea() }
    }

    private func bar(width: CGFloat, height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: 6).fill(Theme.Look.track).frame(width: width, height: height)
    }

    /// What `ConfirmDialog` shows over the window for a Force Quit of the session's own process: the shared card, on the shared scrim.
    private var confirmation: some View {
        let root = SearchSampleData.sessions.first { $0.label == "tinysift (2)" }?.rootProcess
        let copy = root.map { ActionCopy.request($0, kind: .force).copy }
            ?? ConfirmationCopy(title: "Force Quit", message: "", confirmLabel: "Force Quit", isDestructive: true)
        return ConfirmDialogScene(copy: copy, covers: true) { _ in }
    }
}
#endif

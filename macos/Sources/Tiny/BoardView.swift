import SwiftUI

// The widget board's window (spec 2026-12-13-widget-board, build steps 1 and 2 in part): the top bar and the live SYSTEM strip, drawn
// in place of the sidebar window while `WidgetBoardSwitch` is on (development builds only). The other strips, the warning chip and
// Edit Board come in later steps.
//
// Public API
//   BoardWindow(state:)      the board on the window's live readings: what `ProcessesView` draws while the switch is on
//   BoardView(system:...)    the board itself, from plain values, so a scene draws what the window draws

/// The board on the window's readings. Reads only what the samples already hold; `ProcessesView` keeps sampling and the disk's
/// capacity watch going.
struct BoardWindow: View {
    @Bindable var state: AppState
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        BoardView(system: system, searchable: state.shows(.search),
                  openSearch: { state.statsSearchOpen = true }, openSettings: { openSettings() })
    }

    private var system: BoardSystem {
        BoardSystem(usage: state.systemUsage, capacity: state.storage.diskCapacity ?? state.machine?.disk,
                    sampling: state.sampledAt == nil && state.listError == nil, awaitsDisk: state.awaitsDiskReading)
    }
}

/// The board: the top bar over the strips, centred in the window.
struct BoardView: View {
    let system: BoardSystem
    var searchable = true
    let openSearch: () -> Void
    let openSettings: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            BoardTopBar(searchable: searchable, openSearch: openSearch, openSettings: openSettings)
            // One strip fits any window, so nothing scrolls yet. A scrolling board needs the owner's yes and a line in
            // scripts/scroll-view-sites.txt (step 2, with the other strips).
            VStack(spacing: BoardLayout.stripGap) {
                BoardStrip(label: BoardSystem.label) {
                    ForEach(system.tiles) { BoardTile(content: $0) }
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, BoardLayout.stripGap)
            Spacer(minLength: 0)
        }
        .background(Theme.Look.Board.window)
        // ⌘K opens Search from anywhere on the board (D23); the `…` menu shows the key.
        .background(MenuShortcut(key: "k", disabled: !searchable, action: openSearch))
    }
}

/// The top bar (D2, D3, D23): the TinySift wordmark after the window's buttons, `Board · Agents` in the middle and the round `…`
/// with Search and Settings…. The Agents tab is not built yet, so its step is off; Edit Board and the warning chip come later.
private struct BoardTopBar: View {
    let searchable: Bool
    let openSearch: () -> Void
    let openSettings: () -> Void

    enum Tab: Hashable { case board, agents }

    var body: some View {
        ZStack {
            LookWindowDragArea()
            HStack(spacing: Theme.Space.s3) {
                Text(verbatim: "TinySift").font(.scaled(.label, .title)).foregroundStyle(Theme.Look.Board.value)
                    .padding(.leading, BoardLayout.windowButtons)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                LookMenuButton(items: menu, label: "More", boxed: true, height: LookToolbarLayout.control)
                    .padding(.trailing, Theme.Space.s4)
            }
            LookSegmented(items: [LookSegmented<Tab>.Item(id: .board, title: "Board"),
                                  LookSegmented<Tab>.Item(id: .agents, title: "Agents", enabled: false, help: "Not built yet")],
                          picked: .board, label: "View", compact: true) { _ in }
                .fixedSize()
        }
        .frame(height: BoardLayout.topBar)
    }

    private var menu: [LookMenuItem] {
        [LookMenuItem(title: "Search", enabled: searchable, key: "k", action: openSearch),
         LookMenuItem(title: "Settings…", key: ",", action: openSettings)]
    }
}

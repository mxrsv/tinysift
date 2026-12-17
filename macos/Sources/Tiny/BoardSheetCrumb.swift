import SwiftUI

// The one crumb line a board sheet draws (spec 2026-12-13-widget-board, D154, D158; render "TinySift — Review Sheet — From Disk"): Back, then
// where the person came from in caption gray, each a link, and the current level in white only where it is not the sheet's title. The
// Startup disk sheet draws it under its summary; a sheet with no summary under its header.
//
// Public API
//   BoardSheetCrumb(steps:back:)   the round Back (⌘[) and the steps; nil `open` marks the current level, which is no button
//   BoardSheetCrumb.trail(_:back:) the steps of the sheets a sheet was opened from (`AppState.boardCrumb`)

struct BoardSheetCrumb: View {
    struct Step: Identifiable {
        let id: Int
        let name: String
        /// Goes back to this step; nil for the current level, drawn in white.
        let open: (() -> Void)?
    }

    let steps: [Step]
    /// One step back: a level first, then the sheet it came from (D158).
    let back: () -> Void

    static let backTitle = "Back"

    /// The sheets a sheet was opened from, each a link that goes back to it.
    static func trail(_ crumb: [BoardCrumbStep], back: @escaping (Int) -> Void) -> [Step] {
        crumb.enumerated().map { index, step in Step(id: index, name: step.name, open: { back(step.steps) }) }
    }

    var body: some View {
        HStack(spacing: Theme.Space.s2) {
            Button(action: back) {
                Image(systemName: "chevron.left").font(.icon(.micro, .value)).foregroundStyle(Theme.Look.Board.value)
                    .frame(width: BoardLayout.rowButton, height: BoardLayout.rowButton)
                    .background(Theme.Look.Board.button, in: Circle())
            }
            .buttonStyle(.handPlain)
            .keyboardShortcut("[", modifiers: .command)
            .help(Self.backTitle)
            .accessibilityLabel(Self.backTitle)
            ForEach(steps) { step in
                if step.id > 0 {
                    Image(systemName: "chevron.right").font(.icon(.micro)).foregroundStyle(Theme.Look.Board.caption).accessibilityHidden(true)
                }
                if let open = step.open {
                    // A disk's name is the person's; a sheet's or a group's is the app's.
                    Button(action: open) {
                        Text(step.name).foregroundStyle(Theme.Look.Board.caption).lineLimit(1).truncationMode(.middle).mayCutOff()
                    }
                    .buttonStyle(.handPlain)
                } else {
                    Text(step.name).foregroundStyle(Theme.Look.Board.value).lineLimit(1).layoutPriority(1)
                }
            }
        }
        .font(.scaled(.body))
    }
}

import SwiftUI

/// ⌘K's list of the chosen result's actions (SR5): over the modal's foot, `Open in <page>` first, Force Quit in the destructive tone.
struct SearchActionsPanel: View {
    let item: SearchItem
    let chosen: Int
    let choose: (SearchAction) -> Void
    let point: (Int) -> Void

    static let width: CGFloat = 280

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.group)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(item.actions.enumerated()), id: \.offset) { index, action in
                row(action, index: index)
            }
        }
        .padding(6).frame(width: Self.width)
        .lookSurface(.floating(.raised), in: shape)
        .lookCastShadow(radius: 24, y: 12)
        .accessibilityElement(children: .contain).accessibilityLabel("Actions for \(item.title)")
    }

    private func row(_ action: SearchAction, index: Int) -> some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.control)
        let tint = action.isDestructive ? Theme.critical.text : Theme.text
        return HStack(spacing: 10) {
            Image(systemName: Self.symbol(action)).font(.icon(.small)).frame(width: 16)
                .foregroundStyle(action.isDestructive ? Theme.critical.text : Theme.textSecondary)
            Text(verbatim: action.title).font(.scaled(.body)).foregroundStyle(tint)
            Spacer(minLength: 0)
            if index == 0 { SearchKeyCap(key: "↵") }
        }
        .padding(.horizontal, 10).frame(height: 32)
        .background(index == chosen ? Theme.Selection.pickRow : .clear, in: shape)
        .contentShape(shape).handCursor()
        .onTapGesture { choose(action) }
        .onContinuousHover { phase in if case .active = phase { point(index) } }
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
        .accessibilityAction(.default) { choose(action) }
    }

    /// One symbol per action, each with one meaning.
    static func symbol(_ action: SearchAction) -> String {
        switch action {
        case .open, .openPage, .showIn, .openSettings: "arrow.up.right"
        case .quit: "power"
        case .forceQuit: "xmark.circle"
        case .copyPID: "doc.on.doc"
        case .revealInFinder: "folder"
        case .openRepo: "arrow.triangle.branch"
        case .run(let command, _):
            switch command {
            case .uninstall, .emptyTrash: "trash"
            case .updateApps, .updateApp: "arrow.down.circle"
            case .scanSmartClean, .scanEverything, .scan: "viewfinder"
            case .stopSmartClean: "stop.circle"
            case .turn, .turnLoginItem: "power"
            case .settings: "slider.horizontal.3"
            case .reviewSmartClean, .editBoard, .type: "arrow.up.right"
            }
        }
    }
}

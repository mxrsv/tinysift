import SwiftUI

extension View {
    /// A row's own tick: only the box ticks, the rest of the row opens its Review (owner, 2026-12-11). Takes clicks a little beyond
    /// the box; a box that cannot act still takes them, so a press on it never opens the row. `keyboard: false`: no focus stop, for
    /// a list whose rows are not focus stops and keep Space for Quick Look.
    func tickPress(enabled: Bool = true, keyboard: Bool = true, action: @escaping () -> Void) -> some View {
        modifier(TickPress(enabled: enabled, keyboard: keyboard, action: action))
    }
}

private struct TickPress: ViewModifier {
    let enabled: Bool
    let keyboard: Bool
    let action: () -> Void

    func body(content: Content) -> some View {
        let target = content.padding(SmartCleanRefreshTableLayout.tickReach).contentShape(Rectangle())
        Group {
            if !enabled {
                target.onTapGesture {}
            } else if keyboard {
                target.statsActivatable(cornerRadius: Theme.Radius.small, action: action)
            } else {
                target.onTapGesture(perform: action).handCursor()
            }
        }
        .padding(-SmartCleanRefreshTableLayout.tickReach)
    }
}

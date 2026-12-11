import SwiftUI

extension View {
    /// The new look's tick box in place of a system checkbox (WL-U02).
    func tickBoxToggleStyle() -> some View { toggleStyle(LookTickToggleStyle()) }
}

/// A `Toggle` drawn as `LookTickBox`. Several sources that disagree draw the dash. Click, Return and Space toggle it, the hand shows,
/// and VoiceOver reads what the system checkbox reads (the toggle's own label and value); a disabled one is drawn at the dim of a locked
/// tick (`SmartCleanRefreshTableLayout.lockedOpacity`) and does not act.
struct LookTickToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View { LookTickToggleFace(configuration: configuration) }
}

private struct LookTickToggleFace: View {
    let configuration: ToggleStyleConfiguration
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        let mark: SmartCleanCard.Mark = configuration.isMixed ? .mixed : configuration.isOn ? .on : .off
        let box = LookTickBox(mark: mark).opacity(enabled ? 1 : SmartCleanRefreshTableLayout.lockedOpacity)
        Group {
            if enabled {
                box.statsActivatable(cornerRadius: Theme.Radius.small) { configuration.$isOn.wrappedValue.toggle() }
            } else {
                box
            }
        }
        .accessibilityRepresentation { Toggle(configuration).toggleStyle(.checkbox) }
    }
}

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

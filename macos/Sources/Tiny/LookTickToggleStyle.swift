import SwiftUI

extension View {
    /// The new look's tick box in place of a system checkbox (WL-U02).
    func tickBoxToggleStyle() -> some View { toggleStyle(LookTickToggleStyle()) }
}

/// A `Toggle` drawn as `LookTickBox`. Several sources that disagree draw the dash. Click, Return and Space toggle it, the hand shows,
/// and VoiceOver reads what the system checkbox reads (the toggle's own label and value); a disabled one is drawn at the dim of a locked
/// tick (`SmartCleanRefreshTableLayout.lockedOpacity`) and does not act.
struct LookTickToggleStyle: ToggleStyle {
    /// The table rows' pick circle in place of the box, where the same thing is ticked in a row (the Browsers profile's parts).
    var pickCircle = false

    func makeBody(configuration: Configuration) -> some View { LookTickToggleFace(configuration: configuration, pickCircle: pickCircle) }
}

private struct LookTickToggleFace: View {
    let configuration: ToggleStyleConfiguration
    let pickCircle: Bool
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        let mark: SmartCleanCard.Mark = configuration.isMixed ? .mixed : configuration.isOn ? .on : .off
        let box = LookTickBox(mark: mark, pickCircle: pickCircle).opacity(enabled ? 1 : SmartCleanRefreshTableLayout.lockedOpacity)
        Group {
            if enabled {
                let corner = pickCircle ? Theme.LookSize.pickCircle / 2 : Theme.Radius.small
                box.statsActivatable(cornerRadius: corner) { configuration.$isOn.wrappedValue.toggle() }
            } else {
                box
            }
        }
        .accessibilityRepresentation { Toggle(configuration).toggleStyle(.checkbox) }
    }
}

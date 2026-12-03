import SwiftUI

/// The new look's slim switch (SW5): a 32 × 18 capsule. OFF is `track` with an `ink3` knob at the leading end; ON is `ink` with a
/// `page` knob at the trailing end; a switch that cannot be changed is the same picture dimmed as one group. VoiceOver is given the
/// system's switch, with the row's title and value. `SettingsSwitchStyle` is this style.
struct LookSwitchStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View { LookSwitchFace(configuration: configuration) }
}

struct LookSwitchFace: View {
    let configuration: ToggleStyleConfiguration
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let on = configuration.isOn
        // Look v2 controls (mock match, 2026-11-22; mock diff S15): the neutral switch, a 32 × 18 `track` with an `ink3` knob, `ink`
        // with a `page` knob when on (mock `.sw`, index.html:440-442); blue stays the filled button's (LV-C3).
        let track = Theme.LookSize.switchTrack
        let knob = Theme.LookSize.switchKnob
        // Both ends sit the same distance from the track's edge as from its top and bottom, so the knob is centred.
        let inset = (track.height - knob) / 2
        Capsule().fill(on ? Theme.Look.switchOn : Theme.Look.track)
            .frame(width: track.width, height: track.height)
            .overlay(alignment: .leading) {
                Circle().fill(on ? Theme.Look.switchKnobOn : Theme.Look.ink3)
                    .frame(width: knob, height: knob)
                    .offset(x: on ? track.width - knob - inset : inset)
            }
            .animation(reduceMotion ? nil : Theme.Motion.quick, value: on)
            .compositingGroup().opacity(enabled ? 1 : SettingsStyle.switchDisabledOpacity)
            .statsActivatable(cornerRadius: track.height / 2,
                              focusTint: (on ? Theme.Look.switchKnobOn : Theme.Look.switchOn).opacity(SettingsStyle.switchFocusShare)) {
                configuration.isOn.toggle()
            }
            .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label }.toggleStyle(.switch) }
    }
}

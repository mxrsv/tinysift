import SwiftUI

/// UR-G2, the Settings kit's level control (mock `.stepn`): `−`, a field that shows the level with its unit and takes a typed number, `+`.
/// Both buttons are the full 28 pt control height, neutral and in the app's own style. While the field is focused it shows the digits
/// alone; Return or leaving it commits once (`AlertLevelEntry`), and a text that is no number snaps back. Up and Down arrows step.
struct SettingsLevelStepper: View {
    let title: String
    /// What the number is, said before the title.
    var role = "Alert at"
    let spec: AlertLevel
    let value: Int
    let set: (Int) -> Void
    @State private var draft = ""
    @FocusState private var focused: Bool

    private static let fieldWidth: CGFloat = 84

    var body: some View {
        HStack(spacing: Theme.Space.s1) {
            LookIconButton(symbol: "minus", label: "Lower the level, \(title)", boxed: true, height: Theme.LookSize.iconButton) { step(by: -1) }
                .disabled(!AlertLevelEntry.canStep(value, by: -1, for: spec))
            field
            LookIconButton(symbol: "plus", label: "Raise the level, \(title)", boxed: true, height: Theme.LookSize.iconButton) { step(by: 1) }
                .disabled(!AlertLevelEntry.canStep(value, by: 1, for: spec))
        }
        .fixedSize()
        .onChange(of: value, initial: true) { _, level in if !focused { draft = String(level) } }
        .onChange(of: focused) { _, isFocused in if !isFocused { commit() } }
    }

    private var field: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.control)
        // Unfocused it reads `95% used`; focused, the digits being typed.
        let text = Binding(get: { focused ? draft : spec.text(value) },
                           set: { draft = AlertLevelEntry.digits($0, for: spec) })
        return TextField("", text: text)
            .textFieldStyle(.plain).multilineTextAlignment(.center).font(.scaled(.body)).numerals().foregroundStyle(Theme.Look.ink)
            .focused($focused).focusEffectDisabled()
            // Return leaves the field and the focus change commits, so a level is set once, not by Return and again by leaving.
            .onSubmit { focused = false }
            .onKeyPress(.upArrow) { step(by: 1); return .handled }
            .onKeyPress(.downArrow) { step(by: -1); return .handled }
            .padding(.horizontal, Theme.Space.s2)
            .frame(width: Self.fieldWidth, height: Theme.LookSize.iconButton)
            .lookSurface(.control(.well), in: shape)
            .overlay(shape.strokeBorder(Theme.Look.border))
            // Over the fill, which is opaque, and never in the way of a click.
            .overlay { if focused { shape.fill(Theme.Look.focus(.solid)).allowsHitTesting(false) } }
            .accessibilityLabel("\(role), \(title)")
            .accessibilityValue(spec.text(value))
            .accessibilityHint("Type a number, or press the up or down arrow to change it.")
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: step(by: 1)
                case .decrement: step(by: -1)
                @unknown default: break
                }
            }
    }

    /// The level a step starts from: what is typed, when the field is being edited.
    private var current: Int { focused ? AlertLevelEntry.committed(draft, for: spec, keeping: value) : value }

    private func step(by delta: Int) {
        let next = AlertLevelEntry.stepped(current, by: delta, for: spec)
        draft = String(next)
        if next != value { set(next) }
    }

    private func commit() {
        let next = AlertLevelEntry.committed(draft, for: spec, keeping: value)
        draft = String(next)
        if next != value { set(next) }
    }
}

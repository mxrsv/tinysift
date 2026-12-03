import SwiftUI

/// A search or plain text field in the new look: `control` high, `field` fill (`Glass.field` on Liquid Glass), a `border` edge, `ink` text, an `ink3` prompt and
/// leading symbol. Keyboard focus lightens the edge to `fieldFocusEdge`, the one soft ring the app draws (DESIGN.md); the fill stays,
/// so the prompt keeps its contrast. The trailing view is for a hint such as the sidebar's `⌘F`.
struct LookField<Trailing: View>: View {
    @Binding var text: String
    let prompt: String
    var symbol: String?
    /// A value other than 0, and every new one, gives the field the keyboard focus: the popover's search takes it on every open
    /// (QS-U10).
    var focusToken = 0
    /// `false` draws only the fill, in every state: for a field that holds the focus whenever it is shown, where a ring would never go
    /// away (the popover's search).
    var drawsEdge = true
    @ViewBuilder var trailing: Trailing
    @FocusState private var focused: Bool
    @Environment(\.isEnabled) private var enabled
    @Environment(\.lookMaterial) private var material

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.control)
        HStack(spacing: Theme.Space.s2) {
            if let symbol { Image(systemName: symbol).font(.icon(.small)).foregroundStyle(Theme.Look.ink3).accessibilityHidden(true) }
            TextField("", text: $text, prompt: Text(prompt).foregroundStyle(Theme.Look.ink3))
                .textFieldStyle(.plain).font(.scaled(.base)).foregroundStyle(Theme.Look.ink)
                .focused($focused).accessibilityLabel(prompt)
            trailing.foregroundStyle(Theme.Look.ink3)
        }
        .padding(.horizontal, Theme.Space.s2)
        .frame(height: Theme.LookSize.control)
        .background(Theme.Look.field(material), in: shape)
        .overlay { if drawsEdge { shape.strokeBorder(focused ? Theme.Look.fieldFocusEdge : Theme.Look.border) } }
        .opacity(enabled ? 1 : LookFieldDim.opacity)
        // `initial`: the popover's content is first laid out after its first open was counted. Let go first: a field that still reads
        // focused from the last open would ignore the same value.
        .onChange(of: focusToken, initial: true) {
            guard focusToken != 0 else { return }
            focused = false
            Task { @MainActor in focused = true }
        }
    }
}

/// A field or link that cannot act: the same dim as a segmented step that cannot be picked.
enum LookFieldDim {
    static var opacity: Double { LookSegmented<Int>.dimmed }
}

extension LookField where Trailing == EmptyView {
    init(text: Binding<String>, prompt: String, symbol: String? = nil) {
        self.init(text: text, prompt: prompt, symbol: symbol) { EmptyView() }
    }
}

/// A text link: `actionText` in caption type, the hand cursor, and the keyboard focus tint.
struct LookLink: View {
    let title: String
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        Text(title).font(.scaled(.caption, .value)).foregroundStyle(Theme.Look.actionText).lineLimit(1)
            .padding(.horizontal, Theme.Space.s1)
            .opacity(enabled ? 1 : LookFieldDim.opacity)
            .modifier(LookActivation<Int>(enabled: enabled, action: action))
            .accessibilityElement(children: .ignore).accessibilityLabel(title).accessibilityAddTraits(.isLink)
    }
}

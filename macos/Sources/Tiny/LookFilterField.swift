import SwiftUI

/// A table's filter field (UR-C2, mock `.fld`): a 28 pt capsule in `field`, a leading magnifier, the prompt, a clear button while there
/// is text; Escape clears it. It takes no ⌘F, which belongs to the app's Search. The field is as wide as its prompt needs (never under
/// 168 pt), so a long count is not cut, and it keeps that width while the clear button comes and goes.
struct LookFilterField: View {
    @Binding var text: String
    let prompt: String
    @FocusState private var focused: Bool
    @State private var hovering = false

    /// A capsule drawn as a rounded rectangle: a `Capsule` left tick marks at its ends under the surface's edge.
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Theme.LookSize.filterHeight / 2) }

    var body: some View {
        HStack(spacing: Theme.Space.s2) {
            Image(systemName: "magnifyingglass").font(.icon(.small)).foregroundStyle(Theme.Look.ink3).accessibilityHidden(true)
            // The prompt's own width sizes the field: a text field alone would take every point it is offered.
            Text(prompt).font(.scaled(.base)).lineLimit(1).fixedSize().hidden().accessibilityHidden(true)
                .overlay {
                    TextField("", text: $text, prompt: Text(prompt).foregroundStyle(Theme.Look.ink3))
                        .textFieldStyle(.plain).font(.scaled(.base)).foregroundStyle(Theme.Look.ink).lineLimit(1)
                        .focused($focused).focusEffectDisabled().accessibilityLabel(prompt)
                        // Only with text to clear: an empty field lets Escape through to the page's detail panel.
                        .onExitCommand(perform: text.isEmpty ? nil : { text = "" })
                }
            Button { text = "" } label: {
                Image(systemName: "xmark.circle.fill").font(.icon(.small)).foregroundStyle(Theme.Look.ink3)
            }
            .buttonStyle(.handPlain).accessibilityLabel("Clear filter")
            .opacity(text.isEmpty ? 0 : 1).disabled(text.isEmpty)
        }
        .padding(.horizontal, Theme.Space.s3)
        .frame(minWidth: Theme.LookSize.filterWidth, minHeight: Theme.LookSize.filterHeight, maxHeight: Theme.LookSize.filterHeight)
        .lookSurface(.control(.well), in: shape)
        // Keyboard focus and the pointer are a tint over the fill, never a ring.
        // It takes no clicks: the field and its clear button sit under it.
        .overlay { if focused { shape.fill(Theme.Look.focus(.solid)).allowsHitTesting(false) } else if hovering { shape.fill(Theme.Look.hover).allowsHitTesting(false) } }
        .onHover { hovering = $0 }
        .contentShape(shape)
        .fixedSize(horizontal: true, vertical: false)
    }
}

private struct LookFilterSeedKey: EnvironmentKey {
    static let defaultValue = ""
}

extension EnvironmentValues {
    /// What a page's filter field holds when the page appears: empty in the app; an offscreen scene sets it to draw a typed query.
    var lookFilterSeed: String {
        get { self[LookFilterSeedKey.self] }
        set { self[LookFilterSeedKey.self] = newValue }
    }
}

/// A table's filter (UR-C2): the typed text, the prompt, and where the field stands.
struct LookTableFilterOptions {
    enum Placement {
        /// In the name's place: the name is not drawn (CPU and Memory; the prompt carries the count, UR-C3).
        case inPlaceOfName
        /// At the trailing end of the name row (Applications).
        case trailing
    }

    let text: Binding<String>
    let prompt: String
    var placement = Placement.inPlaceOfName
}

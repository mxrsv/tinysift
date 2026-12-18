import AppKit
import SwiftUI
import TinyEngine

private struct QuitDropKey: EnvironmentKey {
    static var defaultValue: QuitDropContext? { nil }
}

extension EnvironmentValues {
    /// Drag to quit is on where a page sets this; a scene or a screen without one has nothing draggable.
    var quitDrop: QuitDropContext? {
        get { self[QuitDropKey.self] }
        set { self[QuitDropKey.self] = newValue }
    }
}

extension View {
    /// Makes this tile or line draggable onto `Drop to quit`, carrying only its identity; `nil` or no page context leaves it as it was.
    func quitDraggable(_ payload: QuitDragPayload?) -> some View { modifier(QuitDraggable(payload: payload)) }

    /// Turns drag to quit on for a page (SP89): its tiles and lines become draggable, and with no panel open the zone sits at the page's
    /// foot while a drag is in flight. With a panel open the panel carries it, above its action bar.
    func statsQuitDrop(_ context: QuitDropContext, panelOpen: Bool) -> some View {
        // The environment sits outside the overlay: an overlay is outside its content's scope, and a zone reading nil draws nothing.
        overlay(alignment: .bottom) {
            if !panelOpen { DropToQuitZone().frame(width: DropToQuitZone.floatingWidth).padding(.bottom, Theme.Space.s5) }
        }
        .environment(\.quitDrop, context)
    }
}

private struct QuitDraggable: ViewModifier {
    let payload: QuitDragPayload?
    @Environment(\.quitDrop) private var context

    @ViewBuilder func body(content: Content) -> some View {
        if let payload, let drag = context?.drag {
            content.onDrag {
                drag.begin(payload)
                return NSItemProvider(object: payload.encoded as NSString)
            }
        } else {
            content
        }
    }
}

/// `Drop to quit <target>` (mock `others-tiles.html`, `.dropq`): a dashed zone shown only while a drag is in flight, naming in one line
/// what a drop asks to quit, or `Can't quit <target>`. Both read alike, white on the quiet fill; red marks only the edge and the power
/// symbol of a drop that asks, grey and the no-entry symbol one that does nothing. A drop opens the same confirmation the panel's Quit opens.
struct DropToQuitZone: View {
    static var floatingWidth: CGFloat { 420 }

    @Environment(\.quitDrop) private var context
    @State private var over = false

    var body: some View {
        if let context, let payload = context.drag.active {
            let zone = context.zone(payload)
            let shape = RoundedRectangle(cornerRadius: Theme.Radius.control + 2, style: .continuous)
            let edge = zone.enabled ? Theme.Look.critical : Theme.Look.ink3
            HStack(spacing: Theme.Space.s2) {
                Image(systemName: zone.enabled ? "power" : "nosign").font(.icon(.small, weight: .semibold))
                    .foregroundStyle(zone.enabled ? Theme.Look.critical : Theme.Look.ink)
                Text(verbatim: zone.label).lineLimit(1).truncationMode(.middle)
            }
            .font(.scaled(.body, weight: .semibold))
            .foregroundStyle(Theme.Look.ink)
            .padding(.horizontal, Theme.Space.s3)
            .frame(maxWidth: .infinity, minHeight: 56, maxHeight: 56)
            .background(zone.enabled && over ? Theme.Look.quietHover : Theme.Look.quiet, in: shape)
            .overlay { shape.strokeBorder(edge, style: StrokeStyle(lineWidth: 1.5, dash: [5, 4])) }
            .zIndex(5)
            .dropDestination(for: String.self) { items, _ in context.drop(items) } isTargeted: { over = $0 }
            .accessibilityElement(children: .ignore).accessibilityLabel(zone.label)
        }
    }
}

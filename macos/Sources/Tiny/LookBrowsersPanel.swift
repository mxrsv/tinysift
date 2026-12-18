
import AppKit
import SwiftUI

extension View {
    /// Draws `panel` over this page on a scrim while `open`; a click on the scrim calls `close`.
    func lookBrowsersPanel<Panel: View>(open: Bool, close: @escaping () -> Void, @ViewBuilder panel: () -> Panel) -> some View {
        modifier(LookBrowsersPanelHost(open: open, close: close, panel: panel()))
    }
}

private struct LookBrowsersPanelHost<Panel: View>: ViewModifier {
    let open: Bool
    let close: () -> Void
    let panel: Panel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .overlay {
                if open {
                    ZStack(alignment: .trailing) {
                        Theme.Look.scrim.contentShape(Rectangle()).onTapGesture(perform: close).accessibilityHidden(true)
                        panel.padding(Theme.Space.s2).transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
                    }
                    .transition(.opacity)
                }
            }
            .animation(reduceMotion ? nil : Theme.Motion.base, value: open)
            // A click anywhere in the window outside the panel closes it too (`DetailPanelOutsideClick`).
            .detailPanelClicks(isOpen: open)
    }
}

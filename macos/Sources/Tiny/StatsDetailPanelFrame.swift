
import SwiftUI

extension View {
    /// Lays `panel` over the right edge of this page when `isOpen`, sliding in from the right (a fade for reduced motion). The page's
    /// content leaves room beside it, so the panel covers nothing. A click outside the panel closes it (`DetailPanelOutsideClick`). `pageSnaps`: the page takes its new width at once and only the panel
    /// slides, for a page whose layout is costly to redo on every frame (Smart Clean's card grid). Under Reduce Motion every page takes its
    /// new width at once and the panel only fades.
    func detailPanel<Panel: View>(isOpen: Bool, pageSnaps: Bool = false, width: CGFloat = StatsDetailPanelLayout.width,
                                  @ViewBuilder panel: () -> Panel) -> some View {
        modifier(DetailPanelOverlay(isOpen: isOpen, pageSnaps: pageSnaps, width: width, panel: panel()))
    }
}

private struct DetailPanelOverlay<Panel: View>: ViewModifier {
    let isOpen: Bool
    let pageSnaps: Bool
    let width: CGFloat
    let panel: Panel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        ZStack(alignment: .topTrailing) {
            content.padding(.trailing, StatsDetailPanelLayout.pagePadding(isOpen: isOpen, width: width))
                .animation(pageSnaps || reduceMotion ? nil : Theme.Motion.base, value: isOpen)
            if isOpen {
                panel.padding(.vertical, Theme.Space.s1).transition(reduceMotion ? .opacity : .move(edge: .trailing).combined(with: .opacity))
            }
        }
        .animation(Theme.Motion.base, value: isOpen)
        .detailPanelClicks(isOpen: isOpen)
    }
}

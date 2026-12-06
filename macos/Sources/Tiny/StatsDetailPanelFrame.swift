import SwiftUI

/// The chrome of the detail panel laid over the right of a page (PO1, SP87; Large Files DP1): 400 pt, raised surface, hairline and
/// shadow, a header (mark, title with an optional badge, kind line, ×), a body, and the action rows at the foot. Esc, and a click
/// outside it on a page that hears them (`DetailPanelOutsideClick`), close the panel; its actions ask through `ConfirmDialog`, over the
/// whole window. `ProcessDetailClustersView` and `LargeFilesDetailPanel` fill
/// the slots.
struct StatsDetailPanelFrame<Mark: View, Content: View, Actions: View>: View {
    let title: String
    /// The muted line under the title; nil leaves it out (Smart Clean's Review says the card's figure below instead).
    let kind: String?
    /// Beside the title, muted: the `×N` of a fold.
    var badge: String?
    /// When this changes the panel takes keyboard focus again: another tile or row switched it, the click left focus there,
    /// and Esc must still close it.
    var refocusKey: AnyHashable?
    /// The panel's width: `StatsDetailPanelLayout.width`, or the Agents page's narrower repo panel.
    var width = StatsDetailPanelLayout.width
    var onClose: () -> Void
    @ViewBuilder var mark: Mark
    @ViewBuilder var content: Content
    @ViewBuilder var actions: Actions
    @FocusState private var focused: Bool

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.group)
        VStack(alignment: .leading, spacing: Theme.Space.s3) {
            header
            content
            actions
        }
        .padding(.top, Theme.Space.s4).padding(.horizontal, 18).padding(.bottom, 14)
        .frame(width: width).frame(maxHeight: .infinity, alignment: .top)
        .lookSurface(.floating(.raised), in: shape)
        .lookCastShadow(radius: 25, x: -9)
        .contentShape(shape)
        .focusable().focusEffectDisabled().focused($focused)
        .onAppear { focused = true }
        .onChange(of: refocusKey) { focused = true }
        .onExitCommand(perform: onClose)
        .detailPanelSurface(close: onClose)
        .accessibilityElement(children: .contain).accessibilityLabel("\(title), details")
    }

    private var header: some View {
        HStack(spacing: 10) {
            mark
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(verbatim: title).font(.scaled(.lead, weight: .semibold)).lineLimit(1).truncationMode(.tail)
                    if let badge {
                        Text(verbatim: badge).font(.scaled(.caption)).foregroundStyle(Theme.textMuted).fixedSize()
                    }
                }
                if let kind {
                    Text(verbatim: kind).font(.scaled(.caption)).foregroundStyle(Theme.textMuted).lineLimit(1).truncationMode(.middle)
                }
            }
            Spacer(minLength: Theme.Space.s2)
            LookIconFace(symbol: "xmark", boxed: true, square: true)
                .statsActivatable(cornerRadius: Theme.Radius.control, action: onClose).accessibilityLabel("Close details")
        }
        .accessibilityElement(children: .contain)
    }
}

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

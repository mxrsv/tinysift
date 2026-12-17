import SwiftUI

// The Review modal's shell (RM1, RM7; the mock's `.scrim`
// `.modal`): a card centred over the page on a dim scrim, with a fixed header (a mark, the title, a trailing line, ×), a body that scrolls
// with its scroller always shown, and a fixed foot. ×, Escape and a click on the scrim close it. It fades in and out over 0.15 s and
// shows at once under Reduce Motion. The shell only frames: Smart Clean's list (`CleanReviewPanel`, `SmartCleanRefreshSelectedPanel`) and Large Files'
// details (`LookLargeFilesModal`) fill it.
//
// Public API
//   View.lookReviewModal(isOpen:onClose:card:)   hosts a modal over the view and tells the card how tall it may be
//   LookReviewModalCard(title:width:…)            the card: header, scrolling body, foot
//   EnvironmentValues.lookReviewModalShowing     a modal is open over the page: its content is disabled and its shortcuts wait
//   EnvironmentValues.lookReviewModalHeight       the tallest the hosted card may be (`LookReviewModalLayout.maxHeight`)
//   LookReviewModalLayout                         the shell's measures (the widths of Smart Clean's and Large Files' modals)

enum LookReviewModalLayout {
    /// Smart Clean's modal and Large Files' (RM1, RM7).
    static let smartCleanWidth = Theme.LookSize.modalWide
    static let largeFilesWidth = Theme.LookSize.modalNarrow
    /// 0.15 s (RM1): the fade of the scrim and the card.
    static let fade = 0.15

    /// The tallest the card may be: 440 pt, or the room the page leaves less the margin on each side.
    static func maxHeight(room: CGFloat) -> CGFloat {
        min(Theme.LookSize.modalMaxHeight, max(0, room - Theme.LookSize.modalMargin * 2))
    }
}

extension View {
    /// Draws `card` centred over this view on a dim scrim while `isOpen`. A click on the scrim calls `onClose`.
    func lookReviewModal<Card: View>(isOpen: Bool, onClose: @escaping () -> Void, @ViewBuilder card: @escaping () -> Card) -> some View {
        modifier(LookReviewModalHost(isOpen: isOpen, onClose: onClose, card: card))
    }
}

private struct LookReviewModalHost<Card: View>: ViewModifier {
    let isOpen: Bool
    let onClose: () -> Void
    @ViewBuilder let card: () -> Card
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            // The page under the modal stays out of the keyboard's reach: no Tab stop, no Space, no shortcut (`lookReviewModalShowing`).
            .disabled(isOpen)
            .environment(\.lookReviewModalShowing, isOpen)
            .overlay {
                if isOpen {
                    GeometryReader { proxy in
                        ZStack {
                            Theme.Look.scrim.contentShape(Rectangle()).onTapGesture(perform: onClose).accessibilityHidden(true)
                            card().environment(\.lookReviewModalHeight, LookReviewModalLayout.maxHeight(room: proxy.size.height))
                        }
                        .frame(width: proxy.size.width, height: proxy.size.height)
                    }
                    .transition(.opacity)
                    .accessibilityAddTraits(.isModal)
                }
            }
            .animation(reduceMotion ? nil : .easeOut(duration: LookReviewModalLayout.fade), value: isOpen)
    }
}

private struct LookReviewModalShowingKey: EnvironmentKey { static let defaultValue = false }

private struct LookReviewModalHeightKey: EnvironmentKey { static let defaultValue = Theme.LookSize.modalMaxHeight }

extension EnvironmentValues {
    /// A review modal is over this page: the page's keyboard shortcuts wait (`LookShortcutButton`), as under the search modal.
    var lookReviewModalShowing: Bool {
        get { self[LookReviewModalShowingKey.self] }
        set { self[LookReviewModalShowingKey.self] = newValue }
    }

    /// The tallest the hosted modal card may be: 440 pt, or the page's height less the margin on each side.
    var lookReviewModalHeight: CGFloat {
        get { self[LookReviewModalHeightKey.self] }
        set { self[LookReviewModalHeightKey.self] = newValue }
    }
}

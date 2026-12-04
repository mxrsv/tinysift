import SwiftUI

// The Review modal's shell (RM1, RM7; mock `~/scratch/tiny-cli/review-modal/mock.html`, `.scrim`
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

/// The card: the header and the foot are fixed, the body scrolls between them. A short body hugs its content; a long one fills what
/// `maxHeight` leaves. The card takes keyboard focus when it opens and when `refocusKey` changes, and Escape closes it.
struct LookReviewModalCard<Mark: View, Trailing: View, Content: View, Footer: View>: View {
    let title: String
    var width = LookReviewModalLayout.smartCleanWidth
    /// A quiet line under the title (Large Files: the file's kind).
    var subtitle: String?
    /// What VoiceOver calls the card, in place of `<title>, items`.
    var spoken: String?
    var refocusKey: AnyHashable?
    /// A row id the body scrolls into view, as the keys move over a long list.
    var scrollTarget: String?
    var onClose: () -> Void
    @ViewBuilder var mark: Mark
    @ViewBuilder var trailing: Trailing
    @ViewBuilder var content: Content
    @ViewBuilder var footer: Footer
    @FocusState private var focused: Bool
    @State private var contentHeight: CGFloat?
    @Environment(\.lookReviewModalHeight) private var maxHeight

    var body: some View {
        let room = max(0, maxHeight - Theme.LookSize.modalHeader - Theme.LookSize.modalFooter)
        VStack(spacing: 0) {
            header
            ScrollViewReader { proxy in
                ScrollView {
                    content
                        .padding(.horizontal, Theme.Space.s3).padding(.bottom, Theme.Space.s2)
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                        .onGeometryChange(for: CGFloat.self, of: \.size.height) { contentHeight = $0 }
                }
                .scrollIndicators(.visible)
                .frame(height: min(contentHeight ?? room, room))
                .onChange(of: scrollTarget) { _, id in if let id { proxy.scrollTo(id) } }
            }
            footer
                .padding(.horizontal, Theme.Space.s3)
                .frame(maxWidth: .infinity, minHeight: Theme.LookSize.modalFooter, alignment: .leading)
                .overlay(alignment: .top) { Rectangle().fill(Theme.Look.hairline).frame(height: 1) }
        }
        .frame(width: width)
        .lookSurface(.floating(.raised), in: RoundedRectangle(cornerRadius: Theme.Radius.group))
        .lookCastShadow(radius: LookFloating.shadowRadius, y: LookFloating.shadowOffset)
        .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.group))
        .focusable().focusEffectDisabled().focused($focused)
        .onAppear { focused = true }
        .onChange(of: refocusKey) { focused = true }
        .onExitCommand(perform: onClose)
        .accessibilityElement(children: .contain).accessibilityLabel(spoken ?? "\(title), items")
    }

    private var header: some View {
        HStack(spacing: Theme.Space.s2) {
            mark
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: title).font(.scaled(.label, .title)).foregroundStyle(Theme.Look.ink).lineLimit(1).truncationMode(.tail)
                    .accessibilityAddTraits(.isHeader)
                if let subtitle {
                    Text(verbatim: subtitle).font(.scaled(.caption, .text)).foregroundStyle(Theme.Look.ink3).lineLimit(1).truncationMode(.middle)
                }
            }
            Spacer(minLength: Theme.Space.s2)
            trailing
            LookReviewModalClose(action: onClose)
        }
        .padding(.leading, Theme.Space.s3).padding(.trailing, Theme.Space.s2)
        .frame(height: Theme.LookSize.modalHeader)
    }
}

/// The header's ×: a 24 pt soft face with a small glyph, in the tab loop like every Look button.
struct LookReviewModalClose: View {
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Image(systemName: "xmark").font(.icon(.small, .text)).foregroundStyle(Theme.Look.ink2)
            .frame(width: Theme.LookSize.modalClose, height: Theme.LookSize.modalClose)
            .background(hovering ? Theme.Look.hover : .clear, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
            .onHover { hovering = $0 }
            .statsActivatable(cornerRadius: Theme.Radius.row, action: action)
            .help("Close")
            .accessibilityLabel("Close")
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

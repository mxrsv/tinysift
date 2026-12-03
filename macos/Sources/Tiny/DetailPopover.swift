import SwiftUI

/// Snapshot scenes only: the id of one detail popover to draw inline, because an offscreen render has no popover window.
private struct PreviewedPopoverKey: EnvironmentKey { static let defaultValue: String? = nil }

extension EnvironmentValues {
    var previewedPopover: String? {
        get { self[PreviewedPopoverKey.self] }
        set { self[PreviewedPopoverKey.self] = newValue }
    }
}

extension View {
    /// Detail on demand (D2): a popover anchored to this view. Escape and a click outside dismiss it (the system's
    /// popover), focus returns to the anchor, and VoiceOver reads it as one named group. `card` is the content from
    /// `PopoverCard`. `previewAlignment` and `previewOffset` only place the inline drawing a snapshot scene makes,
    /// inside this view.
    func detailPopover<Card: View>(isPresented: Binding<Bool>, id: String, label: String, edge: Edge = .bottom,
                                   previewAlignment: Alignment = .topLeading,
                                   previewOffset: CGSize = CGSize(width: Theme.Space.s6, height: 64),
                                   @ViewBuilder card: @escaping () -> Card) -> some View {
        modifier(DetailPopover(isPresented: isPresented, id: id, label: label, edge: edge, alignment: previewAlignment,
                               offset: previewOffset, card: card))
    }
}

private struct DetailPopover<Card: View>: ViewModifier {
    @Binding var isPresented: Bool
    let id: String
    let label: String
    let edge: Edge
    let alignment: Alignment
    let offset: CGSize
    @ViewBuilder let card: () -> Card
    @Environment(\.previewedPopover) private var previewed
    @FocusState private var anchorFocused: Bool

    func body(content: Content) -> some View {
        if previewed == id {
            let shape = RoundedRectangle(cornerRadius: Theme.Radius.group)
            content.overlay(alignment: alignment) {
                card().lookSurface(.floating(.deep), in: shape)
                    .lookCastShadow(radius: 20, y: 10).offset(offset)
            }
            // Above the rows after it in the same stack, as the real popover window would be.
            .zIndex(1)
        } else {
            content
                .focused($anchorFocused)
                .popover(isPresented: $isPresented, arrowEdge: edge) {
                    card().onExitCommand { isPresented = false }
                        .accessibilityElement(children: .contain).accessibilityLabel(label)
                        // Default: solid, not the system's glass, which made the figures hard to read over the window behind.
                        // Liquid Glass keeps the popover's own glass (DESIGN.md, Liquid Glass).
                        .lookPresentationSurface(.floating(.sheet))
                }
                // Dismissing returns focus to the row or tile that opened it.
                .onChange(of: isPresented) { _, open in if !open { anchorFocused = true } }
        }
    }
}

/// The tallest height reported inside a scroll view, so the view can size to its content up to a cap.
struct ContentHeightKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = max(value, nextValue()) }
}

/// The inside of a detail popover. Past `maxHeight` the content scrolls: a long list stays in the popover, with no
/// extra sheet (provisional answer to open question 2). A `footer` (the popover's actions) stays below the scrolling
/// part, always in view, and counts toward `maxHeight`.
struct PopoverCard<Content: View, Footer: View>: View {
    var width: CGFloat = 300
    @ViewBuilder var content: Content
    @ViewBuilder var footer: Footer
    static var maxHeight: CGFloat { 420 }
    @State private var height: CGFloat = 0
    @State private var footerHeight: CGFloat = 0

    var body: some View {
        let room = Self.maxHeight - footerHeight
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Space.s2) { content }
                    // Fill the scroll viewport, never a fixed width: with always-visible scrollers the viewport is narrower
                    // than `width`, and a fixed-width child would overflow and be centred, pushing the padding off the left edge.
                    .padding(Theme.Space.s3).frame(maxWidth: .infinity, alignment: .leading)
                    .background(GeometryReader { Color.clear.preference(key: ContentHeightKey.self, value: $0.size.height) })
            }
            .scrollBounceBehavior(.basedOnSize)
            .onPreferenceChange(ContentHeightKey.self) { height = $0 }
            .frame(width: width, height: min(max(height, 48), room))
            if Footer.self != EmptyView.self {
                VStack(alignment: .leading, spacing: Theme.Space.s2) { footer }
                    .padding([.horizontal, .bottom], Theme.Space.s3).padding(.top, height > room ? Theme.Space.s3 : 0)
                    .frame(width: width, alignment: .leading)
                    // A hairline only when the part above scrolls, so the cut reads as an edge.
                    .overlay(alignment: .top) { if height > room { Rectangle().fill(Theme.hairline).frame(height: 1) } }
                    .onGeometryChange(for: CGFloat.self, of: \.size.height) { footerHeight = $0 }
            }
        }
    }
}

extension PopoverCard where Footer == EmptyView {
    init(width: CGFloat = 300, @ViewBuilder content: () -> Content) {
        self.init(width: width, content: content, footer: { EmptyView() })
    }
}

/// One fact: a label and its value, the value in tabular figures.
struct PopoverFact: View {
    let label: String
    let value: String

    init(_ label: String, _ value: String) { self.label = label; self.value = value }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(Theme.textSecondary)
            Spacer(minLength: Theme.Space.s3)
            Text(value).monospacedDigit().foregroundStyle(Theme.text).lineLimit(1).truncationMode(.middle)
        }
        .font(.scaled(.caption))
        .accessibilityElement(children: .combine)
    }
}

/// A muted section caption inside a popover.
struct PopoverSection: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title).font(.scaled(.caption, weight: .medium)).foregroundStyle(Theme.textMuted)
            .padding(.top, Theme.Space.s1).accessibilityAddTraits(.isHeader)
    }
}

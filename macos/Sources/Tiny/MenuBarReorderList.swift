import SwiftUI

/// What a row of a `MenuBarReorderList` needs to take part in a drag: the list hands it down through the environment and the row's
/// card (`MenuBarRowCard`) attaches it to its whole surface, so only the switch and `⋯` on top of it stay out of the drag.
///
/// `@unchecked Sendable`: an environment value must be, and these closures are made and called by the list's views on the main actor only.
struct MenuBarReorderGrab: @unchecked Sendable {
    let changed: (CGFloat) -> Void
    let ended: () -> Void
    /// The row cannot be dragged (the page's readings under `Logo`).
    var inert = false
}

private struct MenuBarReorderGrabKey: EnvironmentKey { static let defaultValue: MenuBarReorderGrab? = nil }

extension EnvironmentValues {
    var menuBarReorderGrab: MenuBarReorderGrab? {
        get { self[MenuBarReorderGrabKey.self] }
        set { self[MenuBarReorderGrabKey.self] = newValue }
    }
}

/// The list's own coordinate space: a drag is measured in it because it does not move with the row being dragged.
enum MenuBarReorderSpace { static let name = "menu-bar-reorder-list" }

private struct MenuBarRowHeights<Item: Hashable>: PreferenceKey {
    static var defaultValue: [Item: CGFloat] { [:] }
    static func reduce(value: inout [Item: CGFloat], nextValue: () -> [Item: CGFloat]) { value.merge(nextValue()) { $1 } }
}

/// Rows that reorder by dragging the whole row (PP2, SE-40). The dragged row lifts and follows the pointer, the others slide to open
/// its slot, and on release it settles into the gap and `commit` gets the new order. `onPreview` hears the order as it would be while
/// a row is held (and `nil` when nothing is), so the Preview can follow a drag. Reduce Motion: nothing slides or settles; the row
/// still follows the pointer and the order is applied on release.
///
/// A SwiftUI `List` with `.onMove` slides rows natively but draws its own row chrome and has no hook for the card look, the
/// per-row switch and `⋯`, or the live Preview; so this is a stack of the cards with a `DragGesture` on each card's surface (in the
/// list's own coordinate space, which does not move with the row), the rows' measured heights and the offsets of
/// `MenuBarReorder`, applied once on release.
struct MenuBarReorderList<Item: Hashable, Row: View>: View {
    let items: [Item]
    var inert = false
    let gap: CGFloat
    let onPreview: ([Item]?) -> Void
    let commit: ([Item]) -> Void
    @ViewBuilder let row: (Item) -> Row

    @State private var heights: [Item: CGFloat] = [:]
    @State private var held: Item?
    @State private var pull: CGFloat = 0
    @State private var slot = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: gap) {
            ForEach(items, id: \.self) { item in
                row(item)
                    .background { GeometryReader { Color.clear.preference(key: MenuBarRowHeights<Item>.self, value: [item: $0.size.height]) } }
                    .environment(\.menuBarReorderGrab, MenuBarReorderGrab(
                        changed: { lift(item, $0) }, ended: { drop(item) }, inert: inert))
                    .offset(y: offset(of: item))
                    .zIndex(item == held ? 1 : 0)
                    .modifier(MenuBarLifted(on: item == held))
            }
        }
        .coordinateSpace(name: MenuBarReorderSpace.name)
        .onPreferenceChange(MenuBarRowHeights<Item>.self) { heights = $0 }
        // A drag the system ends without `onEnded` (the page leaves, the list is rebuilt) must not leave a row held: nothing else
        // could be dragged and the Preview and the item would keep the held order.
        .onDisappear(perform: release)
        .onChange(of: inert) { if inert { release() } }
    }

    private var rowHeights: [CGFloat] { items.map { heights[$0] ?? 0 } }

    private var slide: Animation? { reduceMotion ? nil : .easeOut(duration: 0.16) }

    private func offset(of item: Item) -> CGFloat {
        guard let from = held.flatMap(items.firstIndex(of:)), let index = items.firstIndex(of: item) else { return 0 }
        if item == held { return pull }
        return reduceMotion ? 0 : MenuBarReorder.slide(of: index, from: from, to: slot, heights: rowHeights, gap: gap)
    }

    /// The pointer pulled the row `translation` from where it rests.
    private func lift(_ item: Item, _ translation: CGFloat) {
        guard !inert, let from = items.firstIndex(of: item) else { return }
        if held == nil {
            held = item
            slot = from
        }
        guard held == item else { return }
        let heights = rowHeights
        let next = MenuBarReorder.clamped(translation, from: from, heights: heights, gap: gap)
        var plain = Transaction()
        plain.disablesAnimations = true
        withTransaction(plain) { pull = next }
        let target = MenuBarReorder.target(from: from, translation: next, heights: heights, gap: gap)
        if target != slot {
            withAnimation(slide) { slot = target }
            onPreview(MenuBarReorder.moving(items, from: from, to: target))
        }
    }

    /// Lets go of a held row without applying its order.
    private func release() {
        guard held != nil else { return }
        held = nil
        pull = 0
        onPreview(nil)
    }

    /// The release: the order is applied under the row, then the row eases from where the pointer left it into its slot.
    private func drop(_ item: Item) {
        guard held == item, let from = items.firstIndex(of: item) else { return }
        let heights = rowHeights
        let to = slot
        if to != from {
            let rest = MenuBarReorder.settling(translation: pull, from: from, to: to, heights: heights, gap: gap)
            var plain = Transaction()
            plain.disablesAnimations = true
            withTransaction(plain) {
                commit(MenuBarReorder.moving(items, from: from, to: to))
                pull = rest
            }
        }
        onPreview(nil)
        guard !reduceMotion else {
            held = nil
            pull = 0
            return
        }
        withAnimation(slide, completionCriteria: .logicallyComplete) {
            pull = 0
        } completion: {
            held = nil
        }
    }
}

/// The held row stands off the page: a cast shadow and one step lighter.
private struct MenuBarLifted: ViewModifier {
    let on: Bool
    @Environment(\.lookMaterial) private var material

    func body(content: Content) -> some View {
        content.shadow(color: on ? Theme.Look.shadow(material) : .clear, radius: LookFloating.shadowRadius / 2, y: LookFloating.shadowOffset / 2)
    }
}

/// A row's card: the card surface at the group radius with `content` on it, and the card's whole surface (not only its padding)
/// both the drag's grip and, with `onTap`, the click that works the row's switch. The controls inside sit above this layer and keep
/// their own clicks. The grip, icon and texts of a row are passed through (`allowsHitTesting(false)`) by the row itself.
struct MenuBarRowCard<Content: View>: View {
    var height = SettingsStyle.rowMinHeight
    var onTap: (() -> Void)?
    @ViewBuilder var content: Content
    @Environment(\.menuBarReorderGrab) private var grab

    var body: some View {
        content
            .padding(.leading, SettingsStyle.rowLeading).padding(.trailing, SettingsStyle.rowTrailing)
            .padding(.vertical, SettingsStyle.rowVertical)
            .frame(maxWidth: .infinity, minHeight: height, alignment: .leading)
            .background { surface }
            .lookSurface(.card, in: RoundedRectangle(cornerRadius: Theme.Radius.group))
    }

    private var surface: some View {
        Color.clear.contentShape(Rectangle())
            .onTapGesture { onTap?() }
            .gesture(DragGesture(minimumDistance: Self.threshold, coordinateSpace: .named(MenuBarReorderSpace.name))
                .onChanged { grab?.changed($0.translation.height) }
                .onEnded { _ in grab?.ended() }, including: grab == nil || grab?.inert == true ? .subviews : .all)
    }

    /// The pointer moves this far before a press is a drag, so a click never starts one.
    private static var threshold: CGFloat { Theme.Space.s1 }
}


import AppKit
import SwiftUI

/// A borderless `⋯` beside a table's search icon (NL-F38), and the page's boxed `⋯` (`LookPageMenu`). It is a `statsActivatable` control,
/// so Tab reaches it without Full Keyboard Access and focus shows as the tint, never a ring (NL-U50); a click, Return or Space opens its
/// items as a menu under it. `opened` hears when the menu opens and closes, however it was opened, so a table can hold its order.
struct LookMenuButton: View {
    let items: [LookMenuItem]
    let label: String
    var boxed = false
    /// A `Sort by Size` control: the small quiet button with this title and a chevron, in place of the `⋯` (`[I 41]`).
    var title: String?
    /// The `⋯`'s height: the toolbar's controls are `LookToolbarLayout.control`.
    var height = LookIconButton.defaultHeight
    /// The `⋯`'s size (`LookIconFace.icon`).
    var icon: TypeScale.Icon = .medium
    var opened: (Bool) -> Void = { _ in }
    @State private var anchor = LookMenuAnchor()
    @State private var hovering = false

    var body: some View {
        if let title {
            LookButton(title: title, symbol: "chevron.down", height: Theme.LookSize.smallControl, action: show)
                .background(LookMenuAnchorView(anchor: anchor))
                .accessibilityLabel(label)
        } else {
            LookIconFace(symbol: "ellipsis", boxed: boxed, height: height, lit: hovering, icon: icon)
                .onHover { hovering = $0 }
                .background(LookMenuAnchorView(anchor: anchor))
                .statsActivatable(cornerRadius: Theme.Radius.control, focusTint: Theme.Look.focus(.solid), action: show)
                .accessibilityLabel(label)
        }
    }

    /// The menu opens on the next turn of the run loop, out of the click or key handler; `popUp` returns once it has closed.
    private func show() {
        guard let view = anchor.view, view.window != nil else { return }
        let menu = LookPopUpMenu(items: items)
        opened(true)
        Task { @MainActor in
            menu.popUp(under: view)
            opened(false)
        }
    }
}

/// The NSView under a `⋯`, for its menu to open beside.
@MainActor final class LookMenuAnchor {
    weak var view: NSView?
}

struct LookMenuAnchorView: NSViewRepresentable {
    let anchor: LookMenuAnchor

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        anchor.view = view
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) { anchor.view = nsView }
}

/// A list that scrolls inside its card (NL-U42), or whole rows as they are. Up and Down bring the row they move to into view. The one
/// scroll every list of rows uses (`.lookTableScroll`, enforced by scripts/check-scroll-views.py).
struct LookTableScroll: ViewModifier {
    let on: Bool
    /// How many rows the list holds; a scene render reports the longest (`LookTableCensus`).
    let rows: Int
    let target: String?
    var anchor: UnitPoint? = nil
    var indicators: ScrollIndicatorVisibility = .automatic
    /// The list's inset holds a scroll bar that takes room (System Settings: always show scroll bars): the rows keep the width they have
    /// without it, so they end where what stands over the list does.
    var barInInset = false
    /// The scroll view's width and what its bar leaves the list: the same where the bar floats.
    @State private var fullWidth: CGFloat = 0
    @State private var listWidth: CGFloat = 0
    /// The list's heights, for scene renders (`LookTableCensus`).
    @State private var probe = LookTableCensus.Probe()

    func body(content: Content) -> some View {
        #if TINY_SNAPSHOTS
        let _ = LookTableCensus.saw(rows: on ? rows : 0)
        #endif
        if on {
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    content.frame(maxWidth: barInInset ? .infinity : nil, alignment: .leading)
                        .padding(.trailing, barInInset && listWidth > 0 ? -max(0, fullWidth - listWidth) : 0)
                        .onGeometryChange(for: CGFloat.self, of: \.size.width) { if barInInset { listWidth = $0 } }
                        .modifier(Censused(probe: probe, part: \.content))
                }
                    .scrollIndicators(indicators).layoutPriority(1)
                    .onChange(of: target) { _, id in if let id { proxy.scrollTo(id, anchor: anchor) } }
                    .onGeometryChange(for: CGFloat.self, of: \.size.width) { if barInInset { fullWidth = $0 } }
                    .modifier(Censused(probe: probe, part: \.viewport))
            }
        } else {
            content
        }
    }
}

/// Scene renders only: reports a scrolling list's height or its viewport's to `LookTableCensus`; draws nothing and measures nothing in
/// the app.
private struct Censused: ViewModifier {
    let probe: LookTableCensus.Probe
    let part: ReferenceWritableKeyPath<LookTableCensus.Probe, CGFloat>

    func body(content: Content) -> some View {
        #if TINY_SNAPSHOTS
        content.onGeometryChange(for: CGFloat.self, of: \.size.height) { height in
            probe[keyPath: part] = height
            LookTableCensus.measured(probe)
        }
        #else
        content
        #endif
    }
}

/// A bar in a row (5.5 pt, `track` behind `data`), its length the row's share; never shorter than a sliver while there is a figure.
struct LookBar: View {
    let share: Double?
    /// A bar whose figure belongs to no category: `neutralMark` (`ink2`, LV-C3).
    var color = Theme.Look.neutralMark
    var height = Theme.LookSize.rowBar
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            let filled = share.map { max(Self.sliver, min(1, $0)) } ?? 0
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.Look.track)
                Capsule().fill(color).frame(width: geometry.size.width * filled)
            }
        }
        .frame(height: height)
        .animation(reduceMotion ? nil : Theme.Motion.base, value: share)
        .accessibilityHidden(true)
    }

    static let sliver = 0.04
}

/// A row's last five minutes as a small line, every row on one scale (`[I 37]`).
struct LookTrend: View {
    let values: [Double]
    let color: Color
    /// The line's width.
    static let lineWidth: CGFloat = 1.4

    var body: some View {
        GeometryReader { geometry in
            let points = values.enumerated().map { index, value in
                CGPoint(x: values.count > 1 ? CGFloat(index) / CGFloat(values.count - 1) * geometry.size.width : geometry.size.width,
                        y: geometry.size.height - CGFloat(min(max(value, 0), 1)) * geometry.size.height)
            }
            Path { path in
                guard let first = points.first else { return }
                path.move(to: first)
                for point in points.dropFirst() { path.addLine(to: point) }
            }
            .stroke(color, style: StrokeStyle(lineWidth: Self.lineWidth, lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }
}

extension View {
    /// Scrolls a list of rows the way `LookTable(scrolls: true)` does, for a list that draws its own rows; `rows` is how many it holds
    /// (the scene check reads it), `target` the row id to bring into view (Up and Down).
    /// `barInInset`: the list has an inset at its right that a scroll bar may stand in (a board sheet's 20 pt).
    /// `anchor`: where the target lands (`.top` puts it at the viewport's top edge); nil scrolls the least that shows it.
    func lookTableScroll(rows: Int, target: String? = nil, anchor: UnitPoint? = nil,
                         indicators: ScrollIndicatorVisibility = .automatic, barInInset: Bool = false) -> some View {
        modifier(LookTableScroll(on: true, rows: rows, target: target, anchor: anchor, indicators: indicators, barInInset: barInInset))
    }
}

/// What a scene drew on the shared scroll, printed after the render: the longest list's rows, and whether a list was taller than its
/// viewport. `scripts/test-native.sh` fails a scene listed in scripts/table-scenes.txt with fewer rows than it lists (60 by default) or
/// no list taller than its card: such a list fits and never shows the scroll working. Counted in scene renders only.
@MainActor enum LookTableCensus {
    /// One scrolling list's two heights.
    final class Probe {
        var content: CGFloat = 0
        var viewport: CGFloat = 0
    }

    static private(set) var longest = 0
    static private(set) var overflows = false
    static func saw(rows: Int) { longest = max(longest, rows) }
    static func measured(_ probe: Probe) { overflows = overflows || (probe.viewport > 0 && probe.content > probe.viewport + 1) }
}

import AppKit
import SwiftUI

/// A reading's small line chart (NL-U30, NL-U33, NL-F39): a smooth 1.9 pt line in the reading's colour over a fill that fades
/// downward (46% to 14%), each run of `LookLine` on its own so a gap stays a break; the live dot at the newest point; on hover, the
/// nearest sample's value and time beside a guide line. Hidden from assistive technology: its card speaks the value (NL-U52).
struct LookLineChart: View {
    let line: LookLine
    let color: Color
    /// The tooltip's value text for a sample, in the reading's unit.
    let format: (Double) -> String
    var showsLiveDot = true
    /// A second reading drawn over another chart's, on the same axis (look v2's lane chart, `LookLaneChart`: Network's upload over its
    /// download, mock `appChart`): a thinner dashed line with no fill, no seams and no hover of its own, so the chart under it keeps
    /// the one fill, seam and tooltip.
    var overlay = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geometry in
            // The plot stops a live dot's radius short of the right edge, so the dot on the last sample ends where the chart does
            // instead of hanging past it. Every chart keeps the same room, so an overlay stays on its base chart's axis.
            let size = CGSize(width: max(geometry.size.width - LookLiveDot.size / 2, 0), height: geometry.size.height)
            LookLineCanvas(line: line, color: color, showsLiveDot: showsLiveDot, overlay: overlay, size: size)
                .equatable()
                .overlay {
                    if !overlay {
                        // Keep hover pointer state isolated in an overlay so 60-120 Hz mouse movement never rebuilds the Bezier paths above.
                        LookLineHoverOverlay(line: line, color: color, size: size, format: format)
                    }
                }
                .allowsHitTesting(!overlay)
        }
        .animation(reduceMotion ? nil : Theme.Motion.base, value: line)
        .accessibilityHidden(true)
    }

    static let lineWidth: CGFloat = 1.9
    /// An overlay's line (mock `appChart`, a second series): 1.5 pt, dashed 5 on 5.
    static let overlayWidth: CGFloat = 1.5
    static let overlayDash: [CGFloat] = [5, 5]
    static let fillTop = Double(LookLinePaths.fillTop), fillBottom = Double(LookLinePaths.fillBottom), guideOpacity = 0.5
    /// DS83: the seam where time off was cut out, and how near (pt) the pointer must be to name it.
    static let seamOpacity = 0.35
    static let seamReach: CGFloat = 4

    static func place(_ point: LookLine.Point, in size: CGSize) -> CGPoint {
        LookLinePaths.place(point, in: size, inset: lineWidth)
    }

    static func curve(_ run: [LookLine.Point], in size: CGSize) -> Path { LookLinePaths.curve(run, in: size, inset: lineWidth) }

    static func area(_ run: [LookLine.Point], in size: CGSize) -> Path { LookLinePaths.area(run, in: size, inset: lineWidth) }
}

/// Pure equatable drawing layer separated from `LookLineChart`'s formatting closure so SwiftUI skips
/// rebuilding Bezier curves, gradient fills and live-dot geometry on 2 s totals ticks when `line` is unchanged.
private struct LookLineCanvas: View, Equatable {
    let line: LookLine
    let color: Color
    let showsLiveDot: Bool
    let overlay: Bool
    let size: CGSize

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array((overlay ? [] : line.seams).enumerated()), id: \.offset) { _, seam in
                Rectangle().fill(Theme.Look.ink3.opacity(LookLineChart.seamOpacity)).frame(width: 1, height: size.height)
                    .position(x: seam.x * size.width, y: size.height / 2)
            }
            ForEach(Array(line.runs.enumerated()), id: \.offset) { _, run in
                if !overlay {
                    LookLineChart.area(run, in: size)
                        .fill(LinearGradient(colors: [color.opacity(LookLineChart.fillTop), color.opacity(LookLineChart.fillBottom)], startPoint: .top, endPoint: .bottom))
                }
                LookLineChart.curve(run, in: size)
                    .stroke(color, style: overlay
                        ? StrokeStyle(lineWidth: LookLineChart.overlayWidth, lineCap: .round, lineJoin: .round, dash: LookLineChart.overlayDash)
                        : StrokeStyle(lineWidth: LookLineChart.lineWidth, lineCap: .round, lineJoin: .round))
            }
            if showsLiveDot, let live = line.live {
                // The line is a `Path`: it takes each sample at once. Its dot and the hover guide do the same, or they would
                // glide for `base` on their own and stand off the line after every sample.
                LookLiveDot(color: color).position(LookLineChart.place(live, in: size)).animation(nil, value: line)
            }
        }
    }
}

/// Hover guide and tooltip isolated from `LookLineChart` so pointer motion does not invalidate the chart's paths.
private struct LookLineHoverOverlay: View {
    let line: LookLine
    let color: Color
    let size: CGSize
    let format: (Double) -> String
    @State private var pointer: CGFloat?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            if let pointer, let seam = line.seam(near: Double(pointer / max(size.width, 1)), reach: Double(LookLineChart.seamReach / max(size.width, 1))) {
                LookTooltipPlacement(x: seam.x * size.width) {
                    LookTooltip(name: LookLine.offLength(seam), detail: LookLine.offSpan(seam))
                }
            } else if let pointer, let point = line.nearest(to: Double(pointer / max(size.width, 1))) {
                let spot = LookLineChart.place(point, in: size)
                Rectangle().fill(Theme.Look.ink3.opacity(LookLineChart.guideOpacity)).frame(width: 1, height: size.height).position(x: spot.x, y: size.height / 2)
                    .animation(nil, value: line)
                    .transition(.opacity)
                LookTooltipPlacement(x: spot.x) {
                    LookTooltip(swatch: color, form: .dot, figure: format(point.value), detail: ResourceFormat.clock(point.at))
                }
                .animation(nil, value: line)
            }
        }
        .contentShape(Rectangle())
        .onContinuousHover { phase in
            if case .active(let location) = phase { pointer = location.x } else { pointer = nil }
        }
        .lookTooltipFade(pointer != nil, reduceMotion: reduceMotion)
    }
}

/// NL-U33: a 6 pt pale core with a 1.5 pt ring in the line's colour, and a soft ring that breathes outward on a 2 s loop so the chart
/// reads as running. The breath is one Core Animation layer (`LookBreathView`) the window server plays on its own: nothing in the app
/// redraws per frame, where a `TimelineView` re-evaluated each dot 30 times a second (about 2.4% of a core for four dots, measured
/// 2026-11-16 in a scratch probe). It stops under Reduce Motion, in a hidden window, while the app is not active and in a scene render.
struct LookLiveDot: View {
    let color: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.windowVisible) private var windowVisible
    @Environment(\.playsEntryMotion) private var playsMotion
    @Environment(\.controlActiveState) private var activeState

    var body: some View {
        ZStack {
            LookBreath(color: NSColor(color), breathing: Self.breathes(reduceMotion: reduceMotion, visible: windowVisible, plays: playsMotion,
                                                                        active: activeState != .inactive))
                .frame(width: Self.room, height: Self.room)
                .allowsHitTesting(false)
            Circle().fill(Theme.Look.liveDotCore).frame(width: Self.size, height: Self.size)
                .overlay(Circle().strokeBorder(color, lineWidth: Self.ring))
        }
        .frame(width: Self.size, height: Self.size)
        .allowsHitTesting(false)
    }

    /// Whether the ring breathes: motion allowed, the window on screen, the app active, and not a scene render.
    static func breathes(reduceMotion: Bool, visible: Bool, plays: Bool, active: Bool) -> Bool {
        !reduceMotion && visible && plays && active
    }

    static let size: CGFloat = 6, ring: CGFloat = 1.5, halo: CGFloat = 4
    /// One breath every 2 s: the ring grows to 2.6 × over the first 70% and fades from 32%.
    static let period = 2.0, growth = 0.7, reach = 2.6, breathOpacity = 0.32
    /// The breathing ring's base size, and the square it grows in.
    static var breath: CGFloat { size + halo }
    static var room: CGFloat { breath * reach }
}

/// The breathing ring as one layer and one repeating animation group (scale and opacity).
private struct LookBreath: NSViewRepresentable {
    let color: NSColor
    let breathing: Bool

    func makeNSView(context: Context) -> LookBreathView { LookBreathView() }

    func updateNSView(_ view: LookBreathView, context: Context) { view.update(color: color, breathing: breathing) }
}

final class LookBreathView: NSView {
    private let ring = CALayer()
    private static let key = "breath"

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        ring.opacity = 0
        layer?.addSublayer(ring)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        let side = LookLiveDot.breath
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ring.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        ring.position = CGPoint(x: bounds.midX, y: bounds.midY)
        ring.cornerRadius = side / 2
        CATransaction.commit()
    }

    func update(color: NSColor, breathing: Bool) {
        ring.backgroundColor = color.cgColor
        if breathing {
            if ring.animation(forKey: Self.key) == nil { ring.add(Self.animation(), forKey: Self.key) }
        } else {
            ring.removeAnimation(forKey: Self.key)
        }
    }

    /// Grows to `reach` and fades from `breathOpacity` over the first `growth` of each `period`, then rests unseen.
    static func animation() -> CAAnimation {
        let grow = CABasicAnimation(keyPath: "transform.scale")
        grow.fromValue = 1
        grow.toValue = LookLiveDot.reach
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = LookLiveDot.breathOpacity
        fade.toValue = 0
        for part in [grow, fade] { part.duration = LookLiveDot.period * LookLiveDot.growth }
        let group = CAAnimationGroup()
        group.animations = [grow, fade]
        group.duration = LookLiveDot.period
        group.repeatCount = .infinity
        group.isRemovedOnCompletion = false
        return group
    }
}

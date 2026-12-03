import AppKit
import SwiftUI

// The arc that turns over a `LookProgressRing` for work that measures nothing (LV-L8, A16; the turning-arc mock)
// : a fifth of the ring in `tone`, turning clockwise at an
// even pace. One Core Animation layer and one repeating rotation the window server plays on its own, as `LookLiveDot`'s breath: nothing
// in the app redraws per frame. With motion off (Reduce Motion, a hidden window, the app inactive, a scene render) the arc is not drawn
// at all: held still it would read as a gauge a fifth full.
//
// `LookTurningTicks` is the same turn drawn in ticks (SH9; mock `.ticks.sweep`): Smart Clean's
// ticks stay where they are and a lit stretch runs over them, brightest at its head. One shape layer holds every tick in the tone,
// under a conic mask that turns; the same single repeating rotation, and absent with motion off like the arc.
//
// Public API
//   LookTurningArc(tone:)   the arc, sized to the frame it is given; lay it over the ring it turns on (`LookRingHub` does)
//   LookTurningArc.share    how much of the ring the arc covers
//   LookTurningArc.turn     seconds per turn
//   LookTurningArc.moves(reduceMotion:visible:plays:active:)   whether a turning mark draws: the arc's rule, shared with the ticks
//   LookTurningTicks(count:tone:)   the lit stretch over `count` ticks (`LookHubTicks`), sized to the frame it is given
//   LookTurningTicks.sweep  how much of the ring the stretch fades over

struct LookTurningArc: View {
    let tone: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.windowVisible) private var windowVisible
    @Environment(\.playsEntryMotion) private var playsMotion
    @Environment(\.controlActiveState) private var activeState

    var body: some View {
        if moving {
            LookTurningArcLayer(tone: NSColor(tone))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private var moving: Bool {
        Self.moves(reduceMotion: reduceMotion, visible: windowVisible, plays: playsMotion, active: activeState != .inactive)
    }

    /// Whether a turning mark draws: motion allowed, the window on screen, the app active, and not a scene render.
    static func moves(reduceMotion: Bool, visible: Bool, plays: Bool, active: Bool) -> Bool {
        // The native checks compile this file without the charts' blocks, and they never draw.
        #if TINY_LOGIC_CHECKS
        return false
        #else
        return LookLiveDot.breathes(reduceMotion: reduceMotion, visible: visible, plays: plays, active: active)
        #endif
    }

    /// The older look's scan arc (`LookLargeFilesHeroView`, mock `.lf-spin .arc`): 90 pt of a 465 pt ring, one turn every 1.6 s.
    static let share: CGFloat = 90.0 / 465
    static let turn = 1.6
}

/// The arc as one shape layer and one repeating rotation. It is made only while motion plays, so it starts turning when it appears.
private struct LookTurningArcLayer: NSViewRepresentable {
    let tone: NSColor

    func makeNSView(context: Context) -> LookTurningArcView { LookTurningArcView() }

    func updateNSView(_ view: LookTurningArcView, context: Context) { view.update(tone: tone) }
}

final class LookTurningArcView: NSView {
    private let arc = CAShapeLayer()
    /// The tone as given, a dynamic colour: resolved again under the view's appearance whenever it changes.
    private var tone: NSColor?
    private static let key = "turn"

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        arc.fillColor = nil
        arc.lineCap = .round
        layer?.addSublayer(arc)
        arc.add(Self.turning(), forKey: Self.key)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        // The same circle and stroke as `LookProgressRing`, so the arc lies on its track.
        let side = min(bounds.width, bounds.height)
        let centre = CGPoint(x: side / 2, y: side / 2)
        let radius = side / 2 - side * LookProgressRing.inset
        // The view is not flipped: 12 o'clock is a quarter turn up, and clockwise runs towards smaller angles.
        let top = CGFloat.pi / 2
        let path = CGMutablePath()
        path.addArc(center: centre, radius: radius, startAngle: top, endAngle: top - 2 * .pi * LookTurningArc.share, clockwise: true)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        arc.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        arc.position = CGPoint(x: bounds.midX, y: bounds.midY)
        arc.lineWidth = side * LookProgressRing.thickness
        arc.path = path
        CATransaction.commit()
    }

    /// Sharp on its first show: the window's scale is known only once the view is in it.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        matchScale()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        matchScale()
    }

    /// Light or dark, Increase Contrast: the stroke follows the appearance the view now draws in.
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        resolveTone()
    }

    func update(tone: NSColor) {
        self.tone = tone
        resolveTone()
    }

    private func matchScale() {
        guard let scale = window?.backingScaleFactor else { return }
        arc.contentsScale = scale
    }

    /// A `CGColor` is fixed: the dynamic tone is resolved under this view's appearance, not the app's current one.
    private func resolveTone() {
        guard let tone else { return }
        var stroke: CGColor?
        effectiveAppearance.performAsCurrentDrawingAppearance { stroke = tone.cgColor }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        arc.strokeColor = stroke
        CATransaction.commit()
    }

    /// One clockwise turn every `turn` seconds at an even pace (negative: the view is not flipped).
    static func turning() -> CAAnimation {
        let spin = CABasicAnimation(keyPath: "transform.rotation.z")
        spin.fromValue = 0
        spin.toValue = -2 * Double.pi
        spin.duration = LookTurningArc.turn
        spin.repeatCount = .infinity
        spin.timingFunction = CAMediaTimingFunction(name: .linear)
        spin.isRemovedOnCompletion = false
        return spin
    }
}

/// The lit stretch that turns over Smart Clean's ticks while its scan runs (SH9): drawn only while motion plays, as the arc.
struct LookTurningTicks: View {
    let count: Int
    let tone: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.windowVisible) private var windowVisible
    @Environment(\.playsEntryMotion) private var playsMotion
    @Environment(\.controlActiveState) private var activeState

    var body: some View {
        if LookTurningArc.moves(reduceMotion: reduceMotion, visible: windowVisible, plays: playsMotion, active: activeState != .inactive) {
            LookTurningTicksLayer(count: count, tone: NSColor(tone))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    /// The stretch fades from its head over 86° of the ring (mock `.ticks.sweep`), so about a fifth of it reads lit, as the arc's.
    static let sweep: CGFloat = 86.0 / 360
}

private struct LookTurningTicksLayer: NSViewRepresentable {
    let count: Int
    let tone: NSColor

    func makeNSView(context: Context) -> LookTurningTicksView { LookTurningTicksView() }

    func updateNSView(_ view: LookTurningTicksView, context: Context) { view.update(count: count, tone: tone) }
}

/// Every tick in the tone on one shape layer, seen through a conic mask that turns: the ticks never move, the light over them does.
final class LookTurningTicksView: NSView {
    private let ticks = CAShapeLayer()
    private let sweep = CAGradientLayer()
    private var count = 0
    /// The tone as given, a dynamic colour: resolved again under the view's appearance whenever it changes.
    private var tone: NSColor?
    private static let key = "turn"

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        ticks.fillColor = nil
        ticks.lineCap = .round
        // Opaque at the head, fading to nothing along the stretch behind it, clear for the rest of the ring. The gradient's angle
        // grows the way a positive rotation turns, and the mask turns the other way (`turning`), so the opaque end leads whichever
        // way the layer's y runs.
        sweep.type = .conic
        sweep.startPoint = CGPoint(x: 0.5, y: 0.5)
        sweep.endPoint = CGPoint(x: 0.5, y: 1)
        sweep.colors = [CGColor(gray: 0, alpha: 1), CGColor(gray: 0, alpha: 0), CGColor(gray: 0, alpha: 0)]
        sweep.locations = [0, NSNumber(value: Double(LookTurningTicks.sweep)), 1]
        ticks.mask = sweep
        layer?.addSublayer(ticks)
        sweep.add(LookTurningArcView.turning(), forKey: Self.key)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        redraw()
    }

    /// Sharp on its first show: the window's scale is known only once the view is in it.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        matchScale()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        matchScale()
    }

    /// Light or dark, Increase Contrast: the stroke follows the appearance the view now draws in.
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        resolveTone()
    }

    func update(count: Int, tone: NSColor) {
        self.tone = tone
        resolveTone()
        guard count != self.count else { return }
        self.count = count
        redraw()
    }

    /// The same ticks as `LookHubTicks`, so the lit ones lie on the neutral ones under them.
    private func redraw() {
        let side = min(bounds.width, bounds.height)
        let centre = CGPoint(x: side / 2, y: side / 2)
        let path = CGMutablePath()
        // The view is not flipped: y runs up, as `LookHubTicks.ends` gives it.
        for turn in ScanHero.riderAngles(count) {
            let ends = LookHubTicks.ends(turn: turn, side: side)
            path.move(to: CGPoint(x: centre.x + ends.inner.x, y: centre.y + ends.inner.y))
            path.addLine(to: CGPoint(x: centre.x + ends.outer.x, y: centre.y + ends.outer.y))
        }
        let frame = CGRect(x: 0, y: 0, width: side, height: side)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ticks.bounds = frame
        ticks.position = CGPoint(x: bounds.midX, y: bounds.midY)
        ticks.lineWidth = side * LookHubTicks.litWidth
        ticks.path = path
        sweep.bounds = frame
        sweep.position = centre
        CATransaction.commit()
    }

    private func matchScale() {
        guard let scale = window?.backingScaleFactor else { return }
        ticks.contentsScale = scale
        sweep.contentsScale = scale
    }

    /// A `CGColor` is fixed: the dynamic tone is resolved under this view's appearance, not the app's current one.
    private func resolveTone() {
        guard let tone else { return }
        var stroke: CGColor?
        effectiveAppearance.performAsCurrentDrawingAppearance { stroke = tone.cgColor }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ticks.strokeColor = stroke
        CATransaction.commit()
    }
}

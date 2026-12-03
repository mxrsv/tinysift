import SwiftUI

/// The round button of the Clean screens (SM1, SM2, SM4, CR5, RD1–RD10): the sphere of `CleanStage` as one view in two placements.
/// Centred it is the Scan this Mac sphere (idle: a magnifier; scanning: the ring is progress, the centre counts what was found).
/// Docked it is the 104 pt bottom-centre button that reads Scan, Stop, `Clean · <size>` or Review.
///
/// The docked face is dark like the scan sphere (light in the light appearance) for every label (RD1). The ring is a plain grey track,
/// except on the Clean face, where it carries one arc per card screen in that screen's tone (RD2). While a run is under way a grey
/// level rises inside the face with a gentle wave, the centre counts what is processed, the arcs shorten, and the pointer turns the
/// count into Stop (RD3, RD7); a check draws at the end (RD5). At rest nothing animates (RD6, AC8).
///
/// Docking: pass the same `namespace` to both placements and switch with `if/else` inside one `withAnimation`, and the sphere
/// shrinks and travels as one `matchedGeometryEffect`. Under Reduce Motion nothing moves: the two placements cross-fade.
struct CleanRoundButton: View {
    enum Placement: Hashable { case centred, docked }

    enum Face: Equatable {
        /// The magnifier of the idle sphere.
        case scan
        /// The scanning sphere's centre, which is the Stop button (SM2, SM4): the amount found so far with a small `found` under it (the
        /// magnifier while nothing is known yet). Under the pointer the small word, or the magnifier, becomes Stop.
        case found(UInt64?)
        /// The docked words: `title` and, under it, an amount (`Clean`, `37.13 GB`). One line when `detail` is nil.
        case label(String, detail: String? = nil)
    }

    let placement: Placement
    let face: Face
    /// 0...1 fills the ring from the top; nil leaves the ring whole and bare.
    var progress: Double?
    /// The Clean face's ring (RD2): one arc per card screen, or the one arc of a card screen. Empty leaves every other face a plain track.
    var arcs: [CleanRoundRing.Arc] = []
    /// A run under way, or one that has just ended and is settling. Nil at rest.
    var run: CleanRunMeter?
    /// The check of a finished run (RD5): the level fills the face and the check draws.
    var checked = false
    /// The docked size multiplier: the done view shows the button larger, where its own check used to be (RD5).
    var scale: CGFloat = 1
    /// Draws the run at this instant instead of following the clock; the scenes use it.
    var at: Date?
    /// Read by VoiceOver in place of the face (`Scan this Mac`, `Clean 37.13 GB`).
    let accessibilityLabel: String
    var namespace: Namespace.ID?
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The pointer is on the button: the scanning face says Stop, the Clean face previews its level, a run says Stop.
    @State private var hovering = false
    /// Keyboard focus says Stop as the pointer does, so a keyboard user sees what Space does.
    @FocusState private var focused: Bool
    private var pointsAtStop: Bool { hovering || focused }
    /// The check has started drawing: it grows from nothing the first time it shows.
    @State private var checkDrawn = false

    /// The face reads Clean (or a run is under way), so the ring carries arcs and hovering previews the level instead of lighting the face.
    private var onCleanFace: Bool { placement == .docked && (!arcs.isEmpty || run != nil) }
    /// During a run the ring is the run's own scope, the confirmed preview's bytes per screen, not the scope the button showed before.
    private var shownArcs: [CleanRoundRing.Arc] { run?.arcs ?? arcs }

    var body: some View {
        Button(action: action) { clock }
            .buttonStyle(RoundButtonStyle(placement: placement, hoverFill: !onCleanFace))
            .focusEffectDisabled()
            .focused($focused)
            .onHover { hovering = $0 }
            .accessibilityLabel(accessibilityLabel)
            // Reduce Motion: a new identity per placement, so the sphere cross-fades instead of resizing.
            .id(reduceMotion ? placement : nil)
            .transition(.opacity)
            .stageAnimation(Theme.Motion.slow, value: placement)
    }

    /// A run follows the clock, so the wave and the level move; everything else is drawn once. A settled run stops the clock.
    @ViewBuilder private var clock: some View {
        if let run, at == nil {
            let settled = run.settlement != nil && run.settleDelay(at: .now) == 0
            TimelineView(.animation(minimumInterval: reduceMotion ? 0.25 : nil, paused: settled)) { context in sphere(now: context.date) }
        } else {
            sphere(now: at ?? .now)
        }
    }

    private func sphere(now: Date) -> some View {
        let metrics = Metrics(placement, scale: scale)
        return ZStack {
            sphereBody(metrics, now: now)
            centre(metrics, now: now)
        }
        .frame(width: metrics.diameter, height: metrics.diameter)
        // Reduce Motion keeps only a brightness change on hover (RD6); everything else previews with the level.
        .brightness(onCleanFace && reduceMotion && hovering && run == nil ? 0.06 : 0)
        .modifier(MatchedSphere(namespace: reduceMotion ? nil : namespace))
    }

    // MARK: Body, level and ring

    @ViewBuilder private func sphereBody(_ metrics: Metrics, now: Date) -> some View {
        let inset = metrics.ring + metrics.gap
        ZStack {
            if placement == .centred {
                Circle().inset(by: inset)
                    .fill(RadialGradient(gradient: Orb.bodyFill, center: .top, startRadius: 0, endRadius: Metrics(.centred).diameter))
                    .overlay { Circle().inset(by: inset).strokeBorder(Theme.Track.hairline) }
            } else {
                // The shadow comes from a flat disc: a gradient-filled shape throws its shadow as a blurred square in a render.
                Circle().inset(by: inset).fill(RoundFace.base).shadow(color: .black.opacity(0.32), radius: 14, y: 8)
                Circle().inset(by: inset).fill(RoundFace.fill).overlay { Circle().inset(by: inset).strokeBorder(RoundFace.rim) }
                LevelShape(level: level(now), phase: wavePhase(now), amplitude: waveAmplitude(now))
                    .fill(RoundFace.level)
                    .clipShape(Circle().inset(by: inset))
                    .animation(reduceMotion ? nil : Theme.Motion.quick, value: level(now))
                    .allowsHitTesting(false)
            }
            ringLayers(metrics, now: now)
        }
        .accessibilityHidden(true)
    }

    /// What the grey level shows: the run's pace, the whole face once checked, a preview under the pointer on the Clean face, else nothing.
    private func level(_ now: Date) -> Double {
        if let run { return run.level(at: now) }
        if checked { return 1 }
        return onCleanFace && hovering && !reduceMotion ? 0.08 : 0
    }

    private func wavePhase(_ now: Date) -> Double { run == nil || reduceMotion ? 0 : now.timeIntervalSinceReferenceDate * 5 }
    private func waveAmplitude(_ now: Date) -> CGFloat { run == nil || reduceMotion || checked ? 0 : 2.2 }

    @ViewBuilder private func ringLayers(_ metrics: Metrics, now: Date) -> some View {
        let track = placement == .docked ? Theme.text.opacity(0.22) : Theme.Track.bar
        Circle().inset(by: metrics.ring / 2).stroke(track, lineWidth: metrics.ring)
        if let progress {
            Circle().inset(by: metrics.ring / 2).trim(from: 0, to: min(max(progress, 0), 1))
                .stroke(Theme.text, style: StrokeStyle(lineWidth: metrics.ring, lineCap: .round)).rotationEffect(.degrees(-90))
        }
        if placement == .docked {
            // A small gap parts the arcs of several screens; one arc is the whole ring.
            let gap = shownArcs.count > 1 ? 4.0 : 0
            ForEach(Array(shownArcs.enumerated()), id: \.offset) { _, arc in
                let share = remaining(arc, now)
                if share > 0.002 {
                    let from = (arc.start + gap / 2) / 360
                    let length = max(0, arc.sweep - gap) / 360 * share
                    Circle().inset(by: metrics.ring / 2).trim(from: from, to: from + length)
                        .stroke(Theme.cleanHue(arc.hue, run?.settlement == nil ? .full : .own),
                                style: StrokeStyle(lineWidth: metrics.ring, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
            }
        }
    }

    /// An arc is whole until its screen's items are processed; after the report it is what was not removed (RD8).
    private func remaining(_ arc: CleanRoundRing.Arc, _ now: Date) -> Double {
        guard let run, arc.ids.count == 1, let screen = CleanCatalog.Screen(rawValue: arc.ids[0]) else { return 1 }
        return run.remainingShare(of: screen, at: now)
    }

    // MARK: Centre

    @ViewBuilder private func centre(_ metrics: Metrics, now: Date) -> some View {
        let inner = metrics.diameter - 2 * (metrics.ring + metrics.gap)
        switch face {
        case .scan:
            Image(systemName: "magnifyingglass").font(.fitted(Orb.symbol, .text)).foregroundStyle(Theme.text)
                .accessibilityHidden(true)
        case .found(let bytes):
            let stop = pointsAtStop
            VStack(spacing: 2) {
                if let bytes {
                    let parts = CleanFigure(bytes: bytes)
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(parts.value).font(Theme.number(.total)).foregroundStyle(Theme.text)
                        Text(parts.unit).font(Theme.number(.lead)).foregroundStyle(Theme.textSecondary)
                    }
                    .lineLimit(1).minimumScaleFactor(0.5)
                    Text(stop ? "Stop" : "found").font(.scaled(.caption, weight: stop ? .semibold : .regular))
                        .foregroundStyle(stop ? Theme.text : Theme.textSecondary)
                } else if stop {
                    Image(systemName: "stop.fill").font(.icon(.large)).foregroundStyle(Theme.text)
                    Text("Stop").font(.scaled(.caption, weight: .semibold)).foregroundStyle(Theme.text)
                } else {
                    Image(systemName: "magnifyingglass").font(.fitted(Orb.symbol, .text)).foregroundStyle(Theme.textSecondary)
                }
            }
            .frame(maxWidth: inner - 16).stageAnimation(Theme.Motion.quick, value: stop).accessibilityHidden(true)
        case .label(let title, let detail):
            Group {
                if checked {
                    RoundCheck().trim(from: 0, to: checkDrawn || at != nil || reduceMotion ? 1 : 0)
                        .stroke(Theme.text, style: StrokeStyle(lineWidth: 3.2 * scale, lineCap: .round, lineJoin: .round))
                        .frame(width: 22 * scale, height: 22 * scale)
                        .animation(Theme.Motion.base, value: checkDrawn)
                        .onAppear { checkDrawn = true }
                } else if let run {
                    runCount(run, now: now)
                } else {
                    VStack(spacing: 0) {
                        Text(title).font(.scaled(.lead, .title)).tracking(-0.2)
                        if let detail { Text(detail).font(Theme.number(.caption)).foregroundStyle(Theme.textSecondary) }
                    }
                    .foregroundStyle(Theme.text)
                }
            }
            .lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: inner - 8).accessibilityHidden(true)
        }
    }

    /// `449 MB` over `done`, which Stop replaces under the pointer (RD3, RD7). The count is preview bytes processed, Trash moves and
    /// prunes included, so it never says "freed" (FG1); the done view's freed figure is measured.
    private func runCount(_ run: CleanRunMeter, now: Date) -> some View {
        let parts = CleanFigure(bytes: run.shownBytes(at: now))
        return VStack(spacing: 1) {
            Text("\(parts.value) \(parts.unit)").font(Theme.number(.lead)).fontWeight(.title).foregroundStyle(Theme.text)
            Text(pointsAtStop ? "Stop" : "done").font(.scaled(.caption, weight: pointsAtStop ? .semibold : .medium))
                .foregroundStyle(pointsAtStop ? Theme.text : Theme.textSecondary)
        }
    }

    /// The centred sphere is `CleanStage`'s `Orb`; the docked size is the mock's 104 pt.
    private struct Metrics {
        let diameter: CGFloat, ring: CGFloat, gap: CGFloat

        init(_ placement: Placement, scale: CGFloat = 1) {
            switch placement {
            case .centred: (diameter, ring, gap) = (Orb.diameter, Orb.ring, Orb.gap)
            case .docked: (diameter, ring, gap) = (104 * scale, 3 * scale, 4 * scale)
            }
        }
    }
}

/// The docked face (RD1, RD3): dark like the scan sphere's body, a light disc in the light appearance, and the grey the level rises in.
private enum RoundFace {
    static let fill = LinearGradient(
        colors: [Theme.adaptive(dark: NSColor(hex: 0x303036), light: NSColor(hex: 0xFFFFFF)),
                 Theme.adaptive(dark: NSColor(hex: 0x18181B), light: NSColor(hex: 0xE4E4E8))],
        startPoint: .top, endPoint: .bottom)
    static let base = Theme.adaptive(dark: NSColor(hex: 0x18181B), light: NSColor(hex: 0xE4E4E8))
    static let rim = Theme.adaptive(dark: NSColor(white: 1, alpha: 0.08), light: NSColor(white: 0, alpha: 0.08))
    static let level = Theme.adaptive(dark: NSColor(hex: 0x55555C), light: NSColor(hex: 0xC9C9CF))
}

/// The grey level inside the face: a rectangle from the bottom up to `level`, its top edge a gentle wave while the run goes on.
private struct LevelShape: Shape {
    var level: Double
    var phase: Double
    var amplitude: CGFloat

    var animatableData: Double {
        get { level }
        set { level = newValue }
    }

    func path(in rect: CGRect) -> Path {
        guard level > 0 else { return Path() }
        var path = Path()
        // A full face loses its wave: the edge goes above the rim.
        let full = level >= 0.995
        let top = full ? rect.minY - 4 : rect.maxY - CGFloat(min(level, 1)) * rect.height
        path.move(to: CGPoint(x: rect.minX, y: rect.maxY))
        for x in stride(from: rect.minX, through: rect.maxX, by: 2) {
            path.addLine(to: CGPoint(x: x, y: top + (full ? 0 : sin(x / 9 + phase) * amplitude)))
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// The check of the finished face, from the mock: three points about the centre.
private struct RoundCheck: Shape {
    func path(in rect: CGRect) -> Path {
        let size = min(rect.width, rect.height), centre = CGPoint(x: rect.midX, y: rect.midY)
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: centre.x + x * size, y: centre.y + y * size) }
        var path = Path()
        path.move(to: point(-0.42, 0))
        path.addLine(to: point(-0.12, 0.3))
        path.addLine(to: point(0.45, -0.32))
        return path
    }
}

private struct MatchedSphere: ViewModifier {
    let namespace: Namespace.ID?

    func body(content: Content) -> some View {
        if let namespace { content.matchedGeometryEffect(id: "cleanRoundButton", in: namespace) } else { content }
    }
}

/// Press scale, one fill for hover and keyboard focus on the centred sphere (a lift on the docked face unless the Clean face previews its
/// level instead), the hand, and half opacity while disabled. Reduce Motion drops the scale.
private struct RoundButtonStyle: ButtonStyle {
    let placement: CleanRoundButton.Placement
    let hoverFill: Bool

    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, placement: placement, hoverFill: hoverFill) }

    private struct Face: View {
        let configuration: ButtonStyleConfiguration
        let placement: CleanRoundButton.Placement
        let hoverFill: Bool
        @Environment(\.isEnabled) private var enabled
        @Environment(\.isFocused) private var focused
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @State private var hovering = false

        var body: some View {
            let pressed = configuration.isPressed && enabled
            let lit = (hovering || focused) && enabled && hoverFill
            configuration.label
                .overlay {
                    Circle().inset(by: placement == .docked ? 7 : 10).fill(placement == .docked ? Theme.text.opacity(0.08) : Theme.Soft.hover)
                        .opacity(lit ? 1 : 0).allowsHitTesting(false)
                }
                .scaleEffect(pressed && !reduceMotion ? Theme.Motion.pressScale : 1)
                .stageAnimation(Theme.Motion.quick, value: pressed)
                .stageAnimation(Theme.Motion.quick, value: lit)
                .opacity(enabled ? 1 : 0.5)
                .contentShape(Circle()).handCursor()
                .onHover { hovering = $0 }
        }
    }
}

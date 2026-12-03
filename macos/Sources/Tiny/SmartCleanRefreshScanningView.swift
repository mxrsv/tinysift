import SwiftUI

/// Scanning (SC-U20, SC-F20 to SC-F23, SC-M01 to SC-M03, SC-M06): the owner's hero in the
/// main column's card. The icon at 109 pt, with no disc behind it, inside a ring that is the scan's progress: a faint track, the arc and
/// its head dot follow places checked (ledger SR-13, SR-14); `Scanning this Mac` with no line under it (SR-17); `Found`, `Places checked`
/// as `n of N` and `Elapsed`, each value above its label; Stop; the placeholder for the results. No bar: the ring is the one progress.
/// Core's progress is read here through `tracker`, so a tick redraws this view, not the page.
///
/// Motion: from Idle the icon shrinks from 134 to 109 pt as it rises into the ring (0.7 s) and the rest rises in, staggered (SC-M01).
/// The ring and the figures ease toward each report and never pass it (SC-F21, SC-M02). While core scans, the head dot pulses, the
/// icon's small square wiggles and its glow breathes (SC-M03, SR-15, SR-16). At the end the ring fills, its glow brightens and the icon pops once, while the router
/// holds this view for about a second (SC-F23). Reduce Motion, a hidden window and a snapshot render: no entrance, no loops, no easing.
struct SmartCleanRefreshScanningView: View {
    let tracker: () -> SmartCleanScanTracker
    /// When the scan began, on the page's clock (`Elapsed`).
    let startedAt: Date
    /// The scan has checked every place and the router holds this view before Results (SC-F23).
    var finished = false
    let actions: SmartCleanActions

    static let title = "Scanning this Mac"
    static let stop = "Stop"
    static let placeholderTitle = "Scan results will appear here"
    static let placeholderLine = "We'll show what was found and what you can safely clean once the scan completes."
    /// The icon inside the ring (SC-U20).
    static let iconSize = SmartCleanHero.Scan.icon

    /// False until the entrance from Idle has started (on appearing).
    @State private var arrived = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.playsEntryMotion) private var playsEntryMotion
    @Environment(\.windowVisible) private var windowVisible

    /// Entrance, easing and the finish move; off under Reduce Motion and in snapshot renders (SC-M06).
    private var moves: Bool { playsEntryMotion && !reduceMotion }
    /// The loops run only while core scans and someone can see them (DESIGN.md Motion: loops only while work runs).
    private var loops: Bool { moves && windowVisible && !finished }

    var body: some View {
        let figures = SmartCleanScanFigures(tracker: tracker(), startedAt: startedAt, now: startedAt)
        // The router says every place is checked: the ring fills even if core's last update was not heard.
        let fraction = finished ? 1 : figures.fraction
        let checked = finished ? figures.places : figures.placesChecked
        // A scan that has checked nothing yet was just started from Idle; coming back mid-scan finds places checked and skips the
        // entrance. Read here, not in an initializer, so a progress tick redraws this view and not the page that builds it.
        let entering = moves && !arrived && !finished && figures.placesChecked == 0
        let easing = moves && windowVisible ? Theme.Motion.base : nil
        GeometryReader { proxy in
            let size = proxy.size
            let x = size.width / 2
            let y = SmartCleanHero.scanShift(height: size.height)
            let centre = SmartCleanHero.Scan.centre + y
            let text = max(0, size.width - 2 * Theme.Space.s5)
            ZStack {
                SmartCleanScanRing(fraction: fraction, finished: finished, pulses: loops)
                    .animation(easing, value: fraction)
                    .animation(moves ? .easeOut(duration: Self.glowTime) : nil, value: finished)
                    .opacity(entering ? 0 : 1)
                    .animation(moves ? .easeOut(duration: Self.ringIn) : nil, value: arrived)
                .position(x: x, y: centre)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Scan progress").accessibilityValue("\(finished ? 100 : figures.percent)%")
                icon(entering: entering, idleOffset: SmartCleanHero.Idle.centre + SmartCleanHero.idleShift(height: size.height) - centre)
                    .position(x: x, y: centre)
                SmartCleanHeroTitle(text: Self.title, step: .total)
                    .frame(width: text).heroRising(entering, after: Self.stagger[0], moves: moves, arrived: arrived)
                    .position(x: x, y: SmartCleanHero.Scan.title + y)
                SmartCleanScanFigureRow(found: figures.foundBytes, checked: checked, places: figures.places, startedAt: startedAt,
                                        running: windowVisible && !finished, easing: easing)
                    .frame(width: max(0, min(Self.figuresWidth, size.width - 2 * Theme.Space.s4)), height: Self.figuresHeight)
                    .heroRising(entering, after: Self.stagger[1], moves: moves, arrived: arrived)
                    .position(x: x, y: SmartCleanHero.Scan.figures + y)
                SmartCleanRefreshButton(title: Self.stop, kind: .quiet, size: .heroStop, action: actions.stop)
                    .disabled(finished)
                    .heroRising(entering, after: Self.stagger[2], moves: moves, arrived: arrived)
                    .position(x: x, y: SmartCleanHero.Scan.stop + y)
                if SmartCleanHero.showsPlaceholder(height: size.height) {
                    placeholder(width: max(0, min(Self.placeholderWidth, size.width - 2 * Theme.Space.s5)))
                        .heroRising(entering, after: Self.stagger[3], moves: moves, arrived: arrived)
                        .position(x: x, y: SmartCleanHero.Scan.placeholder + y)
                }
            }
            .multilineTextAlignment(.center)
            .frame(width: size.width, height: size.height)
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.group))
        .lookCard()
        .onAppear { arrived = true }
    }

    /// The icon, its square wiggling and its glow breathing while core scans (SC-M03). Entering, it starts as Idle's icon (134 pt at Idle's centre) and
    /// settles into the ring in 0.7 s (SC-M01); at the finish it pops once (SC-M05, Q1's default: as shown).
    private func icon(entering: Bool, idleOffset: CGFloat) -> some View {
        KeyframeAnimator(initialValue: CGFloat(1), trigger: moves && finished) { scale in
            SmartCleanRefreshIcon(size: Self.iconSize, pace: loops ? .running : .still).scaleEffect(scale)
        } keyframes: { _ in
            // The mock's `pop`: 1.07 at 40 % of 0.6 s, back to 1, each step on `cubic-bezier(.3, .7, .3, 1)`.
            KeyframeTrack {
                LinearKeyframe(1.07, duration: 0.24, timingCurve: Self.popCurve)
                LinearKeyframe(1, duration: 0.36, timingCurve: Self.popCurve)
            }
        }
        .scaleEffect(entering ? SmartCleanHero.Idle.icon / Self.iconSize : 1)
        .offset(y: entering ? idleOffset : 0)
        .animation(moves ? Theme.Motion.ease(Self.iconIn) : nil, value: arrived)
    }

    private func placeholder(width: CGFloat) -> some View {
        HStack(spacing: Theme.Space.s4) {
            Image(systemName: "list.bullet").font(.icon(.medium)).foregroundStyle(Theme.Look.ink3)
                .frame(width: Self.placeholderTile.width, height: Self.placeholderTile.height)
                .background(Theme.Look.quiet, in: RoundedRectangle(cornerRadius: Theme.Radius.control))
            VStack(alignment: .leading, spacing: Theme.Space.s1) {
                Text(Self.placeholderTitle).font(.scaled(.label, weight: .semibold)).foregroundStyle(Theme.Look.ink2).lineLimit(1)
                // Two lines when the narrower box cannot hold it on one, never cut.
                Text(Self.placeholderLine).font(.scaled(.caption)).foregroundStyle(Theme.Look.ink3).lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.horizontal, Theme.Space.s5)
        .frame(width: width, height: SmartCleanHero.Scan.placeholderHeight)
        .background(SmartCleanHero.Ink.placeholder, in: RoundedRectangle(cornerRadius: Theme.Radius.group))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.group).strokeBorder(Theme.Look.border))
        .accessibilityElement(children: .combine)
    }

    /// The figures 440 pt by 42, the placeholder at most 520 wide with its tile 40 × 34 (SR-18: smaller than the mock's first 520 × 50 and 54 × 45).
    private static let figuresWidth: CGFloat = 440
    private static let placeholderWidth: CGFloat = 520
    private static let figuresHeight: CGFloat = 42
    private static let placeholderTile = CGSize(width: 40, height: 34)
    /// The entrance's timings (the mock's `from-idle`): the icon 0.7 s, the ring fades in 0.6 s, then the title, the figures, Stop and
    /// the placeholder rise in from these delays.
    private static let iconIn = 0.7
    private static let ringIn = 0.6
    private static let stagger = [0.08, 0.22, 0.28, 0.34]
    /// The arc's glow brightening at the finish (the mock's `.fin .arcw`).
    private static let glowTime = 0.4
    private static let popCurve = UnitCurve.bezier(startControlPoint: UnitPoint(x: 0.3, y: 0.7), endControlPoint: UnitPoint(x: 0.3, y: 1))
}

/// SC-M01's staggered rise (the mock's `fu`): 10 pt below and clear, then up and in over 0.5 s.
enum SmartCleanHeroRise {
    static let distance: CGFloat = 10
    static let time = 0.5
}

extension View {
    /// SC-M01's staggered rise: 10 pt below and clear while `entering`, then up and in over 0.5 s after `delay`.
    func heroRising(_ entering: Bool, after delay: Double, moves: Bool, arrived: Bool) -> some View {
        opacity(entering ? 0 : 1).offset(y: entering ? SmartCleanHeroRise.distance : 0)
            .animation(moves ? Theme.Motion.ease(SmartCleanHeroRise.time).delay(delay) : nil, value: arrived)
    }
}

// MARK: Ring

/// The scan's ring at `fraction` (SC-U20, ledger SR-13): a faint full track, the arc from twelve o'clock in its gradient (solid from its
/// start) with a glow, and the bright head dot centred on the arc's stroke. Animatable, so the arc and the dot ease together toward each
/// report and never pass it (SC-F21): the curve has no overshoot.
struct SmartCleanScanRing: View, Animatable {
    var fraction: Double
    let finished: Bool
    /// The head dot's glow pulses (SC-M03).
    let pulses: Bool

    nonisolated var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    var body: some View {
        let share = min(1, max(0, fraction))
        let turn = 360 * share
        let ring = SmartCleanHero.Scan.ring
        let width = SmartCleanHero.Scan.ringWidth
        // The dot rides the stroke's centre line, not its outer edge.
        let path = ring - width / 2
        ZStack {
            SmartCleanRingBand(from: 0, to: 360, inner: ring - width, outer: ring).fill(Theme.Look.track)
            if share > 0 {
                SmartCleanRingBand(from: 0, to: turn, inner: ring - width, outer: ring)
                    .fill(AngularGradient(stops: SmartCleanHero.Ink.arc, center: .center, startAngle: .degrees(-90), endAngle: .degrees(turn - 90)))
                    .shadow(color: SmartCleanHero.Ink.arcGlow, radius: finished ? 5.5 : 3)
                    .shadow(color: SmartCleanHero.Ink.arcCore, radius: finished ? 1.5 : 1)
            }
            SmartCleanScanHead(pulses: pulses)
                .offset(x: path * sin(turn * .pi / 180), y: -path * cos(turn * .pi / 180))
                .opacity(share > Self.headShown.lowerBound && share < Self.headShown.upperBound ? 1 : 0)
        }
        .frame(width: 2 * ring, height: 2 * ring)
        .accessibilityHidden(true)
    }

    /// The head shows once the arc has begun and goes when it closes (the mock's).
    private static let headShown = 0.004...0.999
}

/// A band of the ring between two radii, from `from` to `to` degrees clockwise from twelve o'clock.
struct SmartCleanRingBand: Shape {
    let from: Double
    let to: Double
    let inner: CGFloat
    let outer: CGFloat

    func path(in rect: CGRect) -> Path {
        let centre = CGPoint(x: rect.midX, y: rect.midY)
        let start = Angle.degrees(from - 90), end = Angle.degrees(to - 90)
        var path = Path()
        // SwiftUI's y runs down, so `clockwise: false` turns clockwise on screen.
        path.addArc(center: centre, radius: outer, startAngle: start, endAngle: end, clockwise: false)
        path.addArc(center: centre, radius: inner, startAngle: end, endAngle: start, clockwise: true)
        path.closeSubpath()
        return path
    }
}

/// The bright dot at the arc's head, its blue glow pulsing in a 1.6 s loop while `pulses` (the mock's `pulse`); still, it rests at the
/// mock's still frame. Only the glow's scale and opacity move, so the blur is drawn once.
private struct SmartCleanScanHead: View {
    let pulses: Bool

    var body: some View {
        Circle().fill(.white).frame(width: Self.dot, height: Self.dot)
            .background {
                KeyframeAnimator(initialValue: Self.rest, repeating: pulses) { pulse in
                    Circle().fill(SmartCleanHero.Ink.head).frame(width: Self.glow, height: Self.glow).blur(radius: Self.blur)
                        .scaleEffect(Self.lowScale + (Self.highScale - Self.lowScale) * pulse)
                        .opacity(Self.lowOpacity + (Self.highOpacity - Self.lowOpacity) * pulse)
                } keyframes: { _ in
                    KeyframeTrack {
                        LinearKeyframe(1, duration: 0.4, timingCurve: .easeInOut)
                        LinearKeyframe(0, duration: 0.8, timingCurve: .easeInOut)
                        LinearKeyframe(Self.rest, duration: 0.4, timingCurve: .easeInOut)
                    }
                }
            }
    }

    /// The dot (8 pt) and its glow: `0 0 6px 2px #5aafffb3` at rest of the loop, `0 0 13px 5px #5aafffeb` at its peak.
    private static let dot: CGFloat = 8
    private static let glow: CGFloat = 14
    private static let blur: CGFloat = 4
    private static let rest = 0.5
    private static let lowScale: CGFloat = 0.85
    private static let highScale: CGFloat = 1.3
    private static let lowOpacity = 0.7
    private static let highOpacity = 0.92
}

// MARK: Figures

/// `Found`, `Places checked` (`n of N`) and `Elapsed` with their icons, between dividers, each value above its label (SC-U20, SC-F20,
/// ledger SR-13, SR-17). `Found` eases toward each report;
/// `Elapsed` ticks once a second from the page's start, and stops while hidden or once the scan has ended.
private struct SmartCleanScanFigureRow: View {
    let found: UInt64
    let checked: Int
    let places: Int
    let startedAt: Date
    let running: Bool
    let easing: Animation?

    var body: some View {
        HStack(spacing: 0) {
            cell("cylinder", label: "Found") {
                SmartCleanEasedBytes(bytes: Double(found)).animation(easing, value: found)
            }
            divider
            cell("square.3.layers.3d", label: "Places checked") { Text("\(checked) of \(places)") }
            divider
            cell("clock", label: "Elapsed") {
                TimelineView(SmartCleanElapsedSchedule(start: startedAt, running: running)) { context in
                    Text(SmartCleanScanFigures.elapsedText(Int(context.date.timeIntervalSince(startedAt).rounded(.down))))
                }
            }
        }
    }

    private var divider: some View {
        Rectangle().fill(Theme.Look.border).frame(width: 1, height: Self.dividerHeight).accessibilityHidden(true)
    }

    private func cell<Value: View>(_ symbol: String, label: String, @ViewBuilder value: () -> Value) -> some View {
        let figure = value().font(.scaled(.subfigure, .title)).numerals().lineLimit(1)
        let name = Text(label).font(.scaled(.body)).foregroundStyle(Theme.Look.ink2).lineLimit(1)
        return HStack(spacing: Theme.Space.s3) {
            Image(systemName: symbol).font(.icon(.medium)).foregroundStyle(Theme.Look.ink2).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                figure
                name
            }
            .fixedSize()
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private static let dividerHeight: CGFloat = 36
}

/// A byte figure that eases toward its value (SC-F21), in the page's own format.
struct SmartCleanEasedBytes: View, Animatable {
    var bytes: Double

    nonisolated var animatableData: Double {
        get { bytes }
        set { bytes = newValue }
    }

    var body: some View { Text(CleanFigure.sizeText(UInt64(max(0, bytes).rounded(.down)))) }
}

/// `Elapsed`'s clock: each whole second after `start` while `running`, else only the moment it was asked.
struct SmartCleanElapsedSchedule: TimelineSchedule {
    let start: Date
    let running: Bool

    func entries(from startDate: Date, mode: TimelineScheduleMode) -> AnyIterator<Date> {
        var next: Date? = startDate
        let start = start, running = running
        return AnyIterator {
            guard let now = next else { return nil }
            next = running ? start.addingTimeInterval(now.timeIntervalSince(start).rounded(.down) + 1) : nil
            return now
        }
    }
}
